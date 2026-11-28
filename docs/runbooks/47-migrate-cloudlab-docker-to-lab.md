# Migrate the Docker Workload Stack from cloudlab to lab — Portainer first, public access last

> The cloudlab → `lab` Docker host move ([#44](https://github.com/jaroslaw-bagnicki/Homelab/issues/44)) — the step that precedes the k3s initiative ([#199](https://github.com/jaroslaw-bagnicki/Homelab/issues/199), [ADR 22](../decisions/22-k3s-arc-homelab.md)): the cloudlab Docker stack — `docker_services` (Portainer, origin Caddy, hello), the OpenCode instances, and Zot — moves to `lab` **as-is** ("as is" = same Compose files, same `cloud5.ovh` public hostnames and the workloads' AKV secrets; the OpenCode and Zot data is carried, Portainer is redeployed fresh (§2) because it has no state worth the move). The **public Cloudflare Tunnel moves to `edge`** ([ADR 24 (2026-11-14 amendment)](../decisions/24-edge-ingress-appliance.md), unblocking #81). The **lab Docker → k3s** step stays postponed (§8).
>
> **Two ordering rules govern this run:**
>
> 1. **Portainer is the pilot.** It is the smallest workload on the host and **the only one with no state worth carrying** — its volume holds one BoltDB file of configuration and an empty `compose/` directory, so it is redeployed from scratch rather than cloned. That makes it a pure test of the deploy path: the base roles, `docker_host`, and a single-service `docker_services` subset on a host that has never run a workload. Nothing else starts on `lab` until §2's checks pass.
> 2. **Public access comes last.** `lab` runs the whole stack on the LAN first (§2–§3), and only then does the edge appliance take over the public plane (§4). Until then `cloud5.ovh` keeps answering from cloudlab, so every intermediate state is a working state rather than an outage.
>
> **What happens to cloudlab, and when:** nothing on it is stopped before §3b and nothing is deleted before §5. It keeps serving the public hostnames until §4b, and its data stays the rollback source right through the cutover. The only intended public gaps are the OpenCode instances and Zot, which stop in §3b–§3c for consistent copies and stay down until the tunnel moves (§4), and the few seconds of the dashboard edit in §4b.

The IaC side is already repointed in the repo:

- `ansible/playbooks/playbook-lab.yml` includes `docker_services` (after `docker_host`); `playbook.yml` (cloudlab) no longer does. `ansible/playbooks/playbook-docker.yml` (new) applies `docker_services` alone, so a Docker change no longer costs a full node run — and its recap is the honest idempotency signal. `docker_services` no longer ships `cloudflared` — the origin Caddy publishes on `192.168.2.200:8080` (`docker_services_caddy_bind` in `host_vars/lab.yml`, DOCKER-USER: 8080 from `192.168.2.240` only).
- `docker_services_enabled` (default: all three) narrows the Compose file to a subset — that is what makes the Portainer pilot a single-service deploy.
- The `portainer_data` volume is pinned by name in the Compose file, so the volume name is stable across hosts even though it is created fresh on `lab` rather than adopted.
- `ansible/workloads/opencode/opencode-playbook.yml` and `ansible/workloads/zot/zot-playbook.yml` target `hosts: lab`; `opencode_public_domain` and `opencode_instances` live in `ansible/host_vars/lab.yml`, as do `docker_services_public_domain` (`cloud5.ovh`) and the `:8080` origin bind.
- `ansible/roles/cloudflared/` (new) installs the tunnel bare-metal on `edge`, wired into `playbook-edge.yml` after `caddy`; the edge Caddy gains the public zone via `caddy_public_sites` in `host_vars/edge.yml`.

## Prerequisites

- [ ] A **LAN-side control host** with the repo and `ansible-playbook` — the dev container counts, it reaches `lab`, `edge` and `cloudlab` on `:22`. One shell, all of it: `./scripts/Initialize-HomelabFleetSession.ps1` (automation certificate + `AZURE_*`), or the `fleet-connect` skill by hand.
- [ ] The Key Vault Python deps on that controller: `ansible.azcollection`'s lookups need `azure-identity` and `azure-keyvault-secrets` — without them every `azure_keyvault_secret` lookup fails halfway through a run.
- [ ] `cloudlab` reachable with the **break-glass fleet key** (`Import-HomelabFleetKey.ps1`) — it is outside the SSH CA (ADR 41: it has no LAN route), so no certificate opens it. The older per-host loader `Import-HomelabCloudlabKey.ps1` (`cloudlab-vps-key-priv`) is **rejected** by the VPS: that key is no longer in `~/.ssh/authorized_keys`. The script and the secret retire with the decommission (§5) rather than here.
- [ ] A restic-compatible copy of the stateful data per [ADR 49](../decisions/49-backup-3-2-1-strategy.md). The tarballs in §2/§3 are the working copies for the move, not the standing backup.

**Not a prerequisite — the §4 gate.** The **new Cloudflare Tunnel for `edge`** (Zero Trust → Networks → Tunnels → Create, public hostnames `cloud5.ovh` and `*.cloud5.ovh` → `http://127.0.0.1:80`, token in AKV as `cloudflared-tunnel-token-edge`) is needed **only by §4**, and §4 is the last step of this run. Since the whole point of the ordering is that public access moves last, a missing tunnel must not hold up §1–§3: **do not create it before §3 is signed off**, and do not treat its absence as a reason the run cannot start. Keep its UUID for §4c.

## 1. Preflight — read cloudlab before touching lab

On **cloudlab**:

```sh
# `fleetadm` is not in the `docker` group on cloudlab (host_vars keeps docker_users
# empty), so every docker command below needs sudo.
sudo docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'   # the three stacks, and what is running
sudo docker volume ls | grep -i portainer                             # confirms the volume name — see the note below
sudo du -sh /var/lib/opencode /var/lib/zot /var/lib/docker/volumes/*portainer*
```

- [ ] The two stateful data sets are sized and recorded: `/var/lib/opencode` (bind-mounted per instance) and `/var/lib/zot` (bind-mounted registry data). These are the only things this run copies.

> **What is and is not migrated.** Only `opencode` and `zot` carry data worth moving. Portainer's volume is **not** copied: it holds `portainer.db` (configuration — users, endpoints, settings) and an empty `compose/` ln -s directory, and §2 rebuilds it from scratch instead. The volume's actual name (`docker_portainer_data`, not `portainer_data` — Compose prefixes with the project name) matters only for the `du` above; the `lab` side creates its own `portainer_data`.

On **lab**:

```sh
docker --version && free -h && df -h /var/lib/docker
python3 -c 'import docker; print(docker.__version__)'   # the SDK community.docker needs on the target
```

- [ ] `python3 -c 'import docker'` prints a version. `docker_host` installs `python3-docker` — the SDK `community.docker.docker_network` needs — so this only fails before the base role has run; it precedes `docker_services` in the same playbook.

## 2. Pilot — deploy Portainer fresh on lab

The point of the pilot is the **deploy** path, not a copy path: prove the base roles, `docker_host`, and a single-service `docker_services` run against a host that has never carried a workload.

**Portainer's state is deliberately not migrated.** Its volume holds `portainer.db` — one BoltDB file of configuration (admin user, endpoints, settings) — plus an empty `compose/` directory and a 512 KB backup of the same database. Nothing in it is a record: no stacks were ever deployed through it on cloudlab (`compose/` is empty), and the admin user is created by the role from Key Vault anyway. Copying it would carry a stale endpoint pointing at cloudlab's Docker socket into the new host and leave the single most security-sensitive secret in the stack — the admin password — a migrated artefact rather than a declared one. Recreating it costs one `users/admin/init` call, which §2b already performs.

### 2a. Deploy Portainer alone

```bash
ansible-playbook ansible/playbooks/playbook-docker.yml -e '{"docker_services_enabled": ["portainer"]}'
```

`playbook-docker.yml` runs **only** `docker_services` — no base roles, no `azure_arc`, no Fluent Bit. That matters for the gate below: `azure_arc` re-asserts on every run, so a full `playbook-lab.yml` can never report `changed=0`. On the first deployment the base roles are not yet on `lab`; run `playbook-lab.yml` with the same `-e` instead, then use `playbook-docker.yml` from here on.

This brings up Portainer **only** — no Caddy, no DOCKER-USER rules, no public listener. It also installs `python3-docker`, so the `community.docker` tasks in this and every later run have their SDK.

- [ ] `sudo docker ps` on `lab` lists `portainer` and nothing else from this stack
- [ ] The playbook's **`Init Portainer admin user`** task reports **changed** — a 200, because this is a new database. A **409** here would mean an existing `portainer.db` survived from an earlier attempt, so the volume was not clean; see the gate below.
- [ ] UI answers on the loopback bind: `curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:9000/` → `200`
- [ ] The API reports the instance identity: `curl -s http://127.0.0.1:9000/api/system/status` → `{"Version":"2.45.4","InstanceID":"…"}`. A **fresh** `InstanceID` is the positive proof the database is new rather than adopted.
- [ ] Second run of the same command reports **`changed=0`** — and this time `Init Portainer admin user` is **ok, not changed** (the 409), which is the idempotency proof

**Accessing the UI from outside `lab` — read this before trying a tunnel.** Portainer is bound to `127.0.0.1:9000`, and the fleet's SSH certificates **cannot open a tunnel**: `/etc/ssh/auth_principals/fleetadm` carries `no-port-forwarding` for both `automation` and `agent-ai` (ADR 41's blast-radius rule), so `ssh -L` fails with `open failed: administratively prohibited`. That is the security model working, not a fault to route around. Verify from `lab` itself, or wait for §3a-bis, where `https://portainer.internal` becomes the real access path. Only the break-glass fleet key forwards.

The pilot's own check, no tunnel and no key escalation:

```bash
ssh fleetadm@192.168.2.200 'curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:9000/; curl -s http://127.0.0.1:9000/api/system/status'
```

**Gate:** if the deploy fails or the UI does not answer, `sudo docker compose down` in `/opt/docker` on `lab`, remove the volume, and rerun. Nothing else in this runbook depends on a wrong pilot. Note that cloudlab's Portainer is never touched in this step — it keeps serving `portainer.cloud5.ovh` until §4.

### 2b. Note: Portainer's SSO path is a follow-up, not a blocker

Do not gate this migration on [Authentik (#165)](https://github.com/jaroslaw-bagnicki/Homelab/issues/165): the pilot is a deploy test, and moving a state-free container has no dependency on the IdP existing.

The standing goal is SSO on **every** LAN service, Portainer included — [ADR 44](../decisions/44-authentik-identity-provider.md) decision #6 admits management planes behind a rehearsed break-glass path rather than exempting them. Two facts make Portainer the interesting case rather than the settled one:

- **Portainer's OAuth/OIDC and LDAP connections are Business Edition capabilities.** Homelabs can run BE free for up to 3 nodes, or stay on CE with internal auth. (The greyed-out-OAuth behaviour in CE is **not yet verified** on the running instance — see [idea 21](../ideas/21-arcane-as-portainer-replacement.md); treat it as strongly indicated, not proven.)
- **So "SSO to everything" for this service is a licence-or-replace decision**, tracked separately: pay for BE (free at this node count, but with a licence key to register and renew), or swap the console for one whose SSO is free.

The replacement candidates, verified 2026-11-28:

| Tool | Licence | Free OIDC | Free RBAC / group→role | Break-glass |
|---|---|---|---|---|
| **Arcane 3.x** | BSD-3-Clause | ✅ | ✅ | ✅ `/login/backup` never redirects |
| **Dockhand 1.0.60** | BSL 1.1 → Apache 2.0 | ✅ | ❌ Enterprise only | ✅ local accounts stay in Free |
| **Komodo** | GPL-3.0 | ✅ | partial | ✅ local auth optional |

**Decision for this run:** deploy Portainer now. It is the cheapest possible throwaway — no state, no stacks, one recreated admin user — so it proves the deploy path without prejudging the console choice. Swapping it later costs one `docker_services` template change; that evaluation is [idea 21](../ideas/21-arcane-as-portainer-replacement.md), and it does not block this migration.

## 3. The rest of the stack — still LAN-only

### 3a. Origin Caddy and hello

```bash
ansible-playbook ansible/playbooks/playbook-docker.yml
```

`playbook-docker.yml` with no `-e` renders the full default set — `portainer`, `caddy` and `hello` — and is the entry point for every Docker change from here on. Use `playbook-lab.yml` only when the node itself needs to converge.

- [ ] `docker ps` on `lab` (sudo): `portainer`, `caddy`, `hello` all `Up`
- [ ] Origin Caddy answers: `curl -s -H 'Host: cloud5.ovh' http://192.168.2.200:8080` → `lab — …`
- [ ] The DOCKER-USER chain allows only the edge IP: `sudo iptables -L DOCKER-USER -n` shows allow-from-`192.168.2.240` plus a drop, and a `curl` to `192.168.2.200:8080` **from another LAN host** is refused (host UFW does not filter Docker DNAT traffic, runbook 02 §2)
  - The positive case has to be tested **on `edge`**, not on the controller: `ssh fleetadm@192.168.2.240 'curl -s -H "Host: cloud5.ovh" http://192.168.2.200:8080'` → `lab — …`. The dev container sits on `192.168.2.228` and the allow rule admits only `.240`, so a refusal there is correct behaviour, not a failure.
- [ ] `sudo netfilter-persistent save` ran, so the rules survive a reboot: `sudo cat /etc/iptables/rules.v4 | grep -A2 DOCKER-USER`

### 3a-bis. Give the stack its LAN names

The names live on `edge`, but only its Caddy role — the caddy-only playbook stops short of `cloudflared`, so no public traffic can move until §4. Note that this run also introduces the Caddyfile's `http://cloud5.ovh` public-zone blocks on `edge`: a listener appears on `edge:80`, but nothing routes to it because `cloudflared` is not installed yet, and `cloud5.ovh` still answers from cloudlab.

Take a copy of the Caddyfile first — it is the rollback artefact §4a leans on, and the role overwrites it in place:

```bash
ssh fleetadm@192.168.2.240 'sudo cp /etc/caddy/Caddyfile /home/fleetadm/Caddyfile.pre-47'
scp fleetadm@192.168.2.240:/home/fleetadm/Caddyfile.pre-47 /tmp/
```

```bash
ansible-playbook ansible/playbooks/playbook-caddy.yml     # edge: caddy role only, no tunnel
```

`caddy_workload_sites` in `host_vars/edge.yml` proxies `portainer.internal`, `zot.internal`, `hello.internal` and the `*-oc.internal` instance names to the stack's own Caddy on `192.168.2.200:8080`, `Host` preserved, and step-ca issues each leaf on first request. Technitium's existing `*.internal` record already points all of them at `edge` — **no DNS change**.

- [ ] From a LAN client that trusts the fleet root (runbook 39): `curl -sI https://portainer.internal` → `200`
- [ ] `curl -s -o /dev/null -w '%{http_code}' https://zot.internal/v2/` → `401` (htpasswd challenge, not a proxy error)
- [ ] `curl -s https://homelab-oc.internal/global/health` → `{"healthy":true,…}`
- [ ] `https://cloud5.ovh` still answers from **cloudlab** — the public plane has not moved (§4)

### 3b. Zot — rebuilt empty, nothing transferred

**Nothing is copied.** Zot's 5 GB on cloudlab is not 5 GB of irreplaceable content, and none of it needs to make the trip:

| Path | Size | What it is | Migrate? |
|---|---|---|---|
| `_trivy/` | 3.3 GB | Trivy CVE database cache | ❌ regenerates — `config.json` sets `search.cve.updateInterval: 24h` |
| `ghcr/` | 253 MB | pull-through cache of `ghcr.io` (incl. `project-zot/zot` itself) | ❌ regenerates on the next pull |
| `dockerhub/` | 30 MB | pull-through cache of `alpine`, `hello-world` | ❌ regenerates on the next pull |
| `mcr/` | — | pull-through cache of `mcr.microsoft.com` | ❌ regenerates on the next pull |
| `opencode/` | 1.6 GB | the `oc-*` custom images from [ADR 21](../decisions/21-opencode-instance-images.md) | ❌ **dropped by decision** — see below |
| `meta.db` | 344 KB | manifest index | ❌ the role writes a fresh one |

The three caches are declared `onDemand: true` with `preserveDigest: true`, so anything pulled again comes back with **identical digests** — nothing downstream can tell the difference.

**Two different things are called "OpenCode" here — keep them apart:**

- **`/var/lib/zot/opencode/`** (this section) — an OCI **namespace in the registry**, holding seven built images (`oc-base`, `oc-homelab`, `oc-prospera`, plus four test images). It is **not** migrated. ADR 21 is dormant per [ADR 53](../decisions/53-retire-opencode-use-mistral-vibe.md) ("no new images or tooling investment"), and nothing ran from these images — the containers pulled `ghcr.io/anomalyco/opencode:latest` directly, never a Zot-hosted build. Dropping them is consistent with the retire decision and is what §5 makes final.
- **`/var/lib/opencode/`** on the **host** (not in Zot) — the three dormant *instance* data trees, 3.2 GB of `data/`, `state/`, `config/`, `workspace/`. These are a different thing entirely, and they are §3c.

Note on sizing: `docker images` reports ~11.5 GB for the `oc-*` tags, but that double-counts the shared parent layers. On disk in Zot the namespace is **1.6 GB**.

Deploy the empty registry:

```bash
ansible-playbook ansible/workloads/zot/zot-playbook.yml
```

The role creates `/var/lib/zot` and `/etc/zot`, templates `config.json` with the same three pull-through caches, and writes the htpasswd entry from Key Vault (`zot-registry-user` / `zot-registry-password`).

- [ ] `curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:5000/v2/` → `401` (htpasswd challenge, not a proxy error)
- [ ] Pull through the cache to prove the sync config works: `docker login 127.0.0.1:5000` with the AKV credential, then `docker pull 127.0.0.1:5000/dockerhub/library/alpine:3.24` → succeeds, and `/var/lib/zot/dockerhub` is no longer empty
- [ ] Second run reports **`changed=0`**
- [ ] `https://zot.internal/v2/` from a LAN client that trusts the fleet root → `401`, not `502`

> **Point of no return, deliberately.** Once §5 removes cloudlab, the seven `oc-*` images are gone and would have to be rebuilt — base image over the WAN plus build time. [ADR 53](../decisions/53-retire-opencode-use-mistral-vibe.md) says not to invest there, and nothing referenced them, so this is the intended outcome rather than an accident. If that judgement ever changes, the images must be rescued **before** §5, not after.

At this point every **active** service runs on `lab` and is reachable from the LAN. **The public plane has not moved yet** — `cloud5.ovh` still answers from cloudlab, and nothing on `lab` is exposed beyond `192.168.2.240`.

### 3c. OpenCode instance databases — deferred, not on the critical path

**Skipped in this run (operator decision, 2026-11-28).** This is the **host tree** `/var/lib/opencode` (3.2 GB of `data/`, `state/`, `config/`, `workspace/` for the `homelab`, `prospera` and `test` instances) — **not** the `/var/lib/zot/opencode/` image namespace that §3b drops. The instances are dormant per [ADR 53](../decisions/53-retire-opencode-use-mistral-vibe.md): nothing uses them, no public hostname depends on them, and no effort is going into the agent. They therefore do not gate §4 — the public plane can cut over with the instances still on cloudlab, or without them at all.

What this defers is **session history only** (3.2 GB under `/var/lib/opencode`). Two consequences to keep in mind:

- **§5 deletes it.** `docker compose down` on cloudlab removes the containers, and the teardown drops the volumes. If the session history is ever wanted, run the block below **before** §5, not after.
- **The `*-oc.internal` names stay 502** on `edge` until the workload lands — expected, not a fault.

Run this only if that history is worth 3.2 GB on the NAS. The procedure, if taken:

```sh
# on cloudlab — quiesce so the SQLite DBs are consistent
sudo docker stop opencode-homelab opencode-prospera opencode-test

# Consistent copies. There is no `instances/` level: the tree is
# /var/lib/opencode/<instance>/{data,state,config,workspace}, and the DB lives in
# data/. `sqlite3` is not installed, so Python's sqlite3 module does the backup —
# it folds the -wal file into the snapshot.
for i in homelab prospera test; do
  sudo python3 -c "
import sqlite3
src = sqlite3.connect('/var/lib/opencode/$i/data/opencode.db')
dst = sqlite3.connect('/var/lib/opencode/$i/data/backup-consistent.db')
src.backup(dst); dst.close(); src.close()
print('$i: backup written')"
done

# Stage in fleetadm's home so it can be pulled (cloudlab cannot push itself).
sudo tar -C /var/lib -czf /home/fleetadm/opencode.tgz opencode
sudo chown fleetadm:fleetadm /home/fleetadm/opencode.tgz
```

```sh
# on the LAN-side host
scp fleetadm@173.249.27.13:/home/fleetadm/opencode.tgz /tmp/
scp /tmp/opencode.tgz fleetadm@192.168.2.200:/tmp/
```

```sh
# on lab — extracted as root, which is the ownership the role expects
sudo tar -C /var/lib -xzf /tmp/opencode.tgz
for i in homelab prospera test; do
  sudo python3 -c "
import sqlite3
print('$i:', sqlite3.connect('/var/lib/opencode/$i/data/opencode.db').execute('PRAGMA integrity_check;').fetchone()[0])"
done
```

```bash
ansible-playbook ansible/workloads/opencode/opencode-playbook.yml
```

- [ ] Each migrated DB reports `ok`
- [ ] `auth.json` (provider keys) travelled with `data/` — no re-login needed
- [ ] `sudo docker exec caddy-opencode wget -qO- http://opencode-homelab:4096/global/health` → `{"healthy":true,…}`
- [ ] The WebUI lists the pre-migration sessions

## 4. Public access — the edge appliance takes over (last)

> **Gate: §1–§3 are signed off before this section starts.** The **active** stack runs on `lab`, its LAN names answer through `edge`, the workload playbooks report `changed=0`, and `https://cloud5.ovh` is still served by cloudlab. OpenCode is deferred (§3c) and does not gate this section. Until the gate is met this section does not begin — the tunnel is created here, not earlier, because the ordering rule is that public access moves last.

### 4a. Prepare the edge box

No eMMC snapshot before this step: runbook 24 already produces a restorable image, and the change here is additive (a package, a config dir and a new Caddy listener) with a clean reverse — stop `cloudflared`, drop its unit and restore `/etc/caddy/Caddyfile` from the copy taken in §3a-bis.

- [ ] The `edge` tunnel exists in the Zero Trust dashboard, its public hostnames are set on **it** (`cloud5.ovh`, `*.cloud5.ovh` → `http://127.0.0.1:80`), and its token is in AKV as `cloudflared-tunnel-token-edge` (Prerequisites)

### 4b. Bring the new tunnel up and prove it before any DNS change

The two tunnels are independent, so nothing here disturbs cloudlab: its connector keeps serving `cloud5.ovh` from the old tunnel while the new one is verified. That is the whole reason for building a dedicated tunnel instead of reusing the UUID — a shared tunnel would put both connectors behind one service target, and the half of the traffic that landed on `edge` would fail until the target changed.

```bash
ansible-playbook ansible/playbooks/playbook-edge.yml   # technitium → caddy (idempotent) → cloudflared
```

The `caddy` role is already converged from §3a-bis, so this run re-applies it and adds the DNS, tunnel, NUT, Netdata and Fluent Bit roles.

- [ ] `systemctl is-active cloudflared` → `active`; `journalctl -u cloudflared | grep -i 'connection.*registered'`
- [ ] Zero Trust → Tunnels → the **`edge`** tunnel → Connectors shows `edge` **Active**
- [ ] The edge Caddy reaches the lab origin: `curl -s -H 'Host: cloud5.ovh' http://127.0.0.1:80` → `lab — …` — a real 200, not the 502 an empty origin would give, because §3 is already done

Prove the new tunnel end-to-end while production DNS still points at cloudlab: add a hostname to the **`edge`** tunnel (`edge-check.cloud5.ovh` → `http://127.0.0.1:80`) and a proxied `edge-check` CNAME to `<new-uuid>.cfargotunnel.com`, then

```bash
curl -sI https://edge-check.cloud5.ovh    # 200, body `lab — cloud5.ovh`
```

- [ ] The check hostname answers 200 through the new tunnel, and `https://cloud5.ovh` is still served by cloudlab

### 4c. Cut the DNS over — and keep the old tunnel for rollback

1. Repoint `cloud5.ovh` and `*.cloud5.ovh` from `<old-uuid>.cfargotunnel.com` to `<new-uuid>.cfargotunnel.com` (the apex is a flattened CNAME, as it is today).
2. Delete the temporary `edge-check` record and its hostname on the new tunnel.
3. Verify from the internet: `curl -sI https://cloud5.ovh` → 200 (`lab — …` body), `https://portainer.cloud5.ovh`, `https://homelab-oc.cloud5.ovh/global/health` (basic auth), `https://zot.cloud5.ovh/v2/` → 401. The edge Caddy access log shows the proxied requests; the lab origin Caddy logs the `Host`-routed hops.

DNS propagation is the only gap, and cloudlab's tunnel stays up (with its containers) until §5 — so rollback is a second DNS flip, not a rebuild.

## 5. Teardown on cloudlab

**Only after §4c is verified**, not before: until then cloudlab's containers and volumes are the rollback target, and it is the copy that makes §6 real rather than theoretical.

- [ ] `cd /opt/docker && sudo docker compose down` on cloudlab; remove leftover containers and volumes (the data lives on `lab` now)
- [ ] Once the public hostnames have answered from `edge` for a day and nothing needed flipping back: delete cloudlab's tunnel in Zero Trust and stop its `cloudflared` service — the old tunnel is dead weight and its leaked connector would keep trying
- [ ] cloudlab keeps its base (`playbook.yml`: common → security → ca_trust → azure_arc → docker_host) and Arc enrolment — **decommission of the VPS is a separate step** (ADR 13, #44). It serves no public traffic from here on. The `cloudlab-vps-key-priv` secret and its `scripts/Import-HomelabCloudlabKey.ps1` loader retire **with that decommission**, not here: until the VPS is gone, the fleet key is what opens it (§Prerequisites) and the loader is only dead weight, not a security gap.

## 6. Rollback

- **Pilot (§2):** `sudo docker compose down` in `/opt/docker` on `lab` and remove the `portainer_data` volume — nothing left cloudlab in this step, so there is nothing to undo there.
- **Stack (§3):** `sudo docker compose down` in `/opt/docker` on `lab`, then `sudo docker start` the containers stopped during the copies on cloudlab (the OpenCode instances, Zot, `caddy`, `cloudflared`) — its volumes were never modified, only read. The public plane has not moved yet, so `cloud5.ovh` resumes answering from cloudlab.
- **Public plane (§4):** repoint the two CNAMEs back to `<old-uuid>.cfargotunnel.com` — cloudlab's tunnel and containers are still running until §5, so this is a DNS edit, not a rebuild. Only after §5's tunnel deletion does rollback need the old tunnel recreated.
- **IaC:** revert the merge of this branch.

## 7. Post-migration state

- Workload rows in `docs/overview.md` show `lab` (stack) and `edge` (tunnel + public Caddy zone); the lab origin hop is ADR 34's temporary exception (edge→lab :8080, edge-IP-only DOCKER-USER rule).
- Routing splits on ownership: `edge` owns **zones and TLS** (`*.internal` from step-ca, the public zone on loopback), the stack's own Caddy owns **service routing** inside the workload. Migrating the stack therefore reads as one upstream IP in `caddy_workload_sites` — nothing else on `edge` names a lab service.
- Fluent Bit on `lab` ships Docker json-file logs (`fluentbit_collect_docker: true`); `edge` ships journald logs of `cloudflared.service` — both flow to VictoriaLogs.

## 8. Postponed: lab Docker → k3s

Deliberately **not** part of this step (ADR 22 decision #5; re-planned from scratch in #199):

- swap `docker_host` → `k3s_host` in `playbook-lab.yml` (k3s ships its own containerd — Docker is replaced, not coexisted);
- install `chrony` on `lab` (the `common` role auto-detects it via `service_facts` — #199 note, runbook 28 §4);
- repoint Fluent Bit from Docker json-file logs to containerd/`/var/log/pods`;
- move the public plane into the cluster ingress (removes the ADR 34 edge→lab exception) and re-point the edge `caddy_public_sites` upstreams;
- open the k3s ports (6443 etc.) in the `security` role UFW rules;
- migrate each workload's Compose → manifests, then decommission Docker on `lab`.

---

## Execution record

_Not yet executed._ Fill in as each section runs — the `docs/overview.md` "What's Next" row is the board view of the same record:

- §1 preflight: `du -sh` of `/var/lib/opencode` and `/var/lib/zot`, `python3 -c 'import docker'` on lab
- §2 pilot — **executed 2026-11-28** by the AI agent (branch `feat/migrate-cloudlab-docker-to-lab`):
  - first run: `Init Portainer admin user` **changed** (200), Portainer **2.45.4**, `InstanceID` `fd037fd3-6827-4840-bc22-f569e07883a7` — a fresh database, not an adopted one
  - re-run: **`changed=0`**, that task **ok** (409) — idempotent
  - UI `GET /` on `127.0.0.1:9000` → **200**; container `Up`, published `127.0.0.1:9000->9000/tcp` only
  - two fixes came out of the pilot: `playbook-docker.yml` (targeted entrypoint — `azure_arc` in the node playbook made `changed=0` unreachable) and `changed_when` on the compose tasks (`pull: always` reported a pull as a change every run)
- §3a stack — **executed 2026-11-28**: `playbook-docker.yml` with no `-e`, `ok=18 changed=9 failed=0`
  - `portainer`, `caddy` and `hello` all `Up`; origin Caddy on `192.168.2.200:8080` answers `lab — cloud5.ovh`
  - DOCKER-USER enforces the edge-only rule, verified from **both** sides: controller `192.168.2.228` → refused (`000`), `edge` `192.168.2.240` → `lab — cloud5.ovh`
  - both rules persisted to `/etc/iptables/rules.v4`, so they survive a reboot
  - `https://cloud5.ovh` still served by **cloudlab** — the public plane has not moved (§4)
- §3a-bis LAN names — **executed 2026-11-28**: Caddyfile backed up to `/home/fleetadm/Caddyfile.pre-47` first (2169 B, 5 sites — the §4a rollback artefact), then `playbook-caddy.yml`, `ok=17 changed=2`
  - `https://portainer.internal` → **HTTP/2 200**, leaf issued by `Homelab Intermediate CA` — the browser access path, so the §2 tunnel workaround is no longer needed
  - `https://hello.internal` → **200**
  - `zot.internal` and the `*-oc.internal` names → **502**, which is correct at this point: their containers arrive in §3b/§3c. The names, TLS and routing are already proven — only the upstreams are missing
  - `edge:80` now listens (the public-zone blocks in the template), but `cloudflared` is **inactive**, so nothing routes to it and `https://cloud5.ovh` still answers from cloudlab
- §3b Zot — **executed 2026-11-28**: deployed empty, **0 bytes transferred** (`ok=12 changed=7`)
  - `zot` `Up`, `127.0.0.1:5000->5000/tcp`; `/v2/` → **401**; storage starts with only its own scaffolding (`cache.db`, `meta.db`, `_sessions`, `_trivy`)
  - pull-through proven: `docker pull 127.0.0.1:5000/dockerhub/library/alpine:3.24` succeeded (digest `sha256:f59abe65…`), and `/var/lib/zot/dockerhub` went to **30 MB** — matching cloudlab's, so `onDemand` + `preserveDigest` behave as configured
  - `https://zot.internal/v2/` → **401** from `edge`, previously **502** — the route now has a live upstream
  - second run **`changed=0`**
  - `_trivy` (3.3 GB) and the `opencode/` image namespace (1.6 GB on disk, not the 11.5 GB `docker images` reports) were both **deliberately not migrated**; the caches regenerate and ADR 21 is dormant
- §3 stack: per-workload `changed=0` on the second run, LAN-name curls (`portainer.internal` 200, `zot.internal/v2/` 401, `*-oc.internal` healthy), `https://cloud5.ovh` still served by cloudlab
- §4 public: **new tunnel UUID**, `edge-check.cloud5.ovh` 200 before the flip, CNAMEs repointed, public URLs verified, old tunnel deleted in §5
- §5 teardown: `docker compose down` on cloudlab, old tunnel deleted, `cloudlab-vps-key-priv` retired
- dates and the executor's name per section

## Related

- [#44 — Migrate the Docker workload stack from cloudlab to lab as-is (this runbook)](https://github.com/jaroslaw-bagnicki/Homelab/issues/44) · [#199 — Kubernetes on lab: research/design from scratch](https://github.com/jaroslaw-bagnicki/Homelab/issues/199) · [#81 — move public ingress to edge](https://github.com/jaroslaw-bagnicki/Homelab/issues/81)
- [ADR 24 (2026-11-14 amendment) — Remote access: Cloudflare Tunnel on edge](../decisions/24-edge-ingress-appliance.md) · [ADR 22 — k3s + Arc](../decisions/22-k3s-arc-homelab.md) · [ADR 19 — tunnel HTTP origin](../decisions/19-cloudflare-tunnel-http-origin.md) · [ADR 34 — LAN TLS only](../decisions/34-lan-tls-only.md)
- [Runbook 16 — docker_services role](16-docker-services-ansible-role.md) · [Runbook 17 — OpenCode on lab](17-deploy-opencode-on-lab.md) · [Runbook 20 — Zot](20-deploy-zot.md) · [Runbook 24 — edge appliance](24-edge-appliance.md)
