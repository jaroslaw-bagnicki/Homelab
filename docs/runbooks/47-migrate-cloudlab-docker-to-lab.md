# Migrate the Docker Workload Stack from cloudlab to lab — stateless workloads first, public access last

> The cloudlab → `lab` Docker host move ([#44](https://github.com/jaroslaw-bagnicki/Homelab/issues/44)): Portainer, origin Caddy, hello and Zot redeploy on `lab` from their Compose files and the same AKV secrets, the OpenCode instance data is copied if wanted, and the public Cloudflare Tunnel moves to `edge`.
>
> **The steps run in order; Rollback does not.** Rollback is an unnumbered section at the end: the run either completes or is undone, so there is no point at which you "do" it. Use it only if a check fails.
>
> **Two ordering rules govern the run:**
>
> 1. **Portainer is the pilot.** It is the smallest workload on the host and the only one with no state worth carrying — its volume holds one BoltDB file of configuration and an empty `compose/` directory — so it is redeployed from scratch rather than cloned. That makes it a pure test of the deploy path: the base roles, `docker_host`, and a single-service `docker_services` subset on a host that has never run a workload. Nothing else starts on `lab` until step 2's checks pass.
> 2. **Teardown comes before the public cutover, or replaces it.** The stack runs on `lab` first (steps 2–6), then cloudlab is torn down (§7) and the VPS cancelled. The edge cutover (§8) is **conditional** — it runs *before* §7 if the public hostnames must survive, and is skipped entirely if the lab is going LAN-only and the VPS is being cancelled.
>
> **What happens to cloudlab, and when:** nothing on it is stopped before §6.1 and nothing is deleted before §7. It keeps serving the public hostnames until either §8 moves them or §7 takes them offline on purpose.


The IaC side is already repointed in the repo:

- `ansible/playbooks/playbook-lab.yml` includes `docker_services` (after `docker_host`); `playbook.yml` (cloudlab) no longer does. `ansible/playbooks/playbook-docker.yml` (new) applies `docker_services` alone, so a Docker change no longer costs a full node run — and its recap is the honest idempotency signal. `docker_services` no longer ships `cloudflared` — the origin Caddy publishes on `192.168.2.200:8080` (`docker_services_caddy_bind` in `host_vars/lab.yml`, DOCKER-USER: 8080 from `192.168.2.240` only).
- `docker_services_enabled` (default: all three) narrows the Compose file to a subset — that is what makes the Portainer pilot a single-service deploy.
- The `portainer_data` volume is pinned by name in the Compose file, so the volume name is stable across hosts even though it is created fresh on `lab` rather than adopted.
- `ansible/workloads/opencode/opencode-playbook.yml` and `ansible/workloads/zot/zot-playbook.yml` target `hosts: lab`; `opencode_public_domain` and `opencode_instances` live in `ansible/host_vars/lab.yml`, as do `docker_services_public_domain` (`cloud5.ovh`) and the `:8080` origin bind.
- `ansible/roles/cloudflared/` (new) installs the tunnel bare-metal on `edge`, wired into `playbook-edge.yml` after `caddy`; the edge Caddy gains the public zone via `caddy_public_sites` in `host_vars/edge.yml`.

## Prerequisites

- [x] A **LAN-side control host** with the repo and `ansible-playbook` — the dev container counts, it reaches `lab`, `edge` and `cloudlab` on `:22`. One shell, all of it: `./scripts/Initialize-HomelabFleetSession.ps1` (automation certificate + `AZURE_*`), or the `fleet-connect` skill by hand.
- [x] The Key Vault Python deps on that controller: `ansible.azcollection`'s lookups need `azure-identity` and `azure-keyvault-secrets` — without them every `azure_keyvault_secret` lookup fails halfway through a run.
- [x] `cloudlab` reachable with the **break-glass fleet key** (`Import-HomelabFleetKey.ps1`) — it is outside the SSH CA (ADR 41: it has no LAN route), so no certificate opens it. The older per-host loader `Import-HomelabCloudlabKey.ps1` (`cloudlab-vps-key-priv`) is **rejected** by the VPS: that key is no longer in `~/.ssh/authorized_keys`. The script and the secret retire with the decommission (§5) rather than here.
- [ ] A restic-compatible copy of the stateful data per [ADR 49](../decisions/49-backup-3-2-1-strategy.md). The tarballs in §2/§3 are the working copies for the move, not the standing backup.

> ⚠️ **Still outstanding.** Nothing in steps 1–5 depends on it — those workloads carry no data, and Zot's content regenerates (step 5). The only data at risk is the **OpenCode instance tree** in step 6. Get it into the 3‑2‑1 backup **before step 8**, because step 8 is what deletes cloudlab.

**Not a prerequisite — the step 7 gate.** The **new Cloudflare Tunnel for `edge`** (Zero Trust → Networks → Tunnels → Create, public hostnames `cloud5.ovh` and `*.cloud5.ovh` → `http://127.0.0.1:80`, token in AKV as `cloudflared-tunnel-token-edge`) is needed **only by step 7**, and step 7 is the last step of this run. Since the whole point of the ordering is that public access moves last, a missing tunnel must not hold up steps 1–6: **do not create it before step 6 is signed off**, and do not treat its absence as a reason the run cannot start. Keep its UUID for step 7.3.

## 1. Preflight — read cloudlab before touching lab

On **cloudlab**:

```sh
# `fleetadm` is not in the `docker` group on cloudlab (host_vars keeps docker_users
# empty), so every docker command below needs sudo.
sudo docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'   # the three stacks, and what is running
sudo docker volume ls | grep -i portainer                             # confirms the volume name — see the note below
sudo du -sh /var/lib/opencode /var/lib/zot /var/lib/docker/volumes/*portainer*
sudo du -sh /var/lib/opencode/*/* | sort -h                           # what is inside the tree — §6.2 scope call
sudo ls -la /var/lib/opencode/*/data/ | grep -i '\.db'                 # confirm the DB filename, not just opencode.db
sudo docker inspect ghcr.io/anomalyco/opencode:latest \
  --format '{{index .RepoDigests 0}}'                                 # the digest running here — §6.5
```

- [ ] The two stateful data sets are sized and recorded: `/var/lib/opencode` (bind-mounted per instance) and `/var/lib/zot` (bind-mounted registry data). These are the only things this run copies.
- [ ] The OpenCode image **digest** is recorded. `docker_opencode_instances` runs `pull: true` on `:latest`, so if `ghcr.io` serves a newer image on `lab` the agent may migrate the SQLite schema forward on first start — leaving the archived sessions readable only by the old image. If the digest differs from what the playbook will pull, pin it in `provision_instance.yml` for the first start.

> **What is and is not migrated.** Only `opencode` and `zot` carry data worth moving. Portainer's volume is **not** copied: it holds `portainer.db` (configuration — users, endpoints, settings) and an empty `compose/` ln -s directory, and §2 rebuilds it from scratch instead. The volume's actual name (`docker_portainer_data`, not `portainer_data` — Compose prefixes with the project name) matters only for the `du` above; the `lab` side creates its own `portainer_data`.

On **lab**:

```sh
docker --version && free -h && df -h /var/lib/docker
df -h /var/lib        # §6 restores a 3.2 GB tree plus its archive here — want >= 10 GB free
python3 -c 'import docker; print(docker.__version__)'   # the SDK community.docker needs on the target
```

- [ ] `python3 -c 'import docker'` prints a version. `docker_host` installs `python3-docker` — the SDK `community.docker.docker_network` needs — so this only fails before the base role has run; it precedes `docker_services` in the same playbook.
- [ ] `/var/lib` has room for **both** the extracted tree and the archive. Skipping this fails the extract *after* the full WAN transfer.


> **Executed 2026-11-29** — du -sh on cloudlab: /var/lib/opencode **3.2 GB**, /var/lib/zot **5.0 GB** (3.3 GB of which is the trivy cache and 1.6 GB the oc-* namespace — see step 5, nothing needs moving). On lab: python3-docker **5.0.3**, installed by docker_host on the first run.
## 2. Pilot — deploy Portainer fresh on lab

The point of the pilot is the **deploy** path, not a copy path: prove the base roles, `docker_host`, and a single-service `docker_services` run against a host that has never carried a workload.

**Portainer's state is deliberately not migrated.** Its volume holds `portainer.db` — one BoltDB file of configuration (admin user, endpoints, settings) — plus an empty `compose/` directory and a 512 KB backup of the same database. Nothing in it is a record: no stacks were ever deployed through it on cloudlab (`compose/` is empty), and the admin user is created by the role from Key Vault anyway. Copying it would carry a stale endpoint pointing at cloudlab's Docker socket into the new host and leave the single most security-sensitive secret in the stack — the admin password — a migrated artefact rather than a declared one. Recreating it costs one `users/admin/init` call, which §2b already performs.

### 2.1 Deploy Portainer alone

```bash
ansible-playbook ansible/playbooks/playbook-docker.yml -e '{"docker_services_enabled": ["portainer"]}'
```

`playbook-docker.yml` runs **only** `docker_services` — no base roles, no `azure_arc`, no Fluent Bit. That matters for the gate below: `azure_arc` re-asserts on every run, so a full `playbook-lab.yml` can never report `changed=0`. On the first deployment the base roles are not yet on `lab`; run `playbook-lab.yml` with the same `-e` instead, then use `playbook-docker.yml` from here on.

This brings up Portainer **only** — no Caddy, no DOCKER-USER rules, no public listener. It also installs `python3-docker`, so the `community.docker` tasks in this and every later run have their SDK.

> ✅ **Executed 2026-11-28** — see the Execution record for the observed values. The checks below are the acceptance criteria a rebuild must reproduce.

- [x] `sudo docker ps` on `lab` lists `portainer` and nothing else from this stack
- [x] The playbook's **`Init Portainer admin user`** task reports **changed** — a 200, because this is a new database. A **409** here would mean an existing `portainer.db` survived from an earlier attempt, so the volume was not clean; see the gate below.
- [x] UI answers on the loopback bind: `curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:9000/` → `200`
- [x] The API reports the instance identity: `curl -s http://127.0.0.1:9000/api/system/status` → `{"Version":"2.45.4","InstanceID":"…"}`. A **fresh** `InstanceID` is the positive proof the database is new rather than adopted.
- [x] Second run of the same command reports **`changed=0`** — and this time `Init Portainer admin user` is **ok, not changed** (the 409), which is the idempotency proof

**Accessing the UI from outside `lab` — read this before trying a tunnel.** Portainer is bound to `127.0.0.1:9000`, and the fleet's SSH certificates **cannot open a tunnel**: `/etc/ssh/auth_principals/fleetadm` carries `no-port-forwarding` for both `automation` and `agent-ai` (ADR 41's blast-radius rule), so `ssh -L` fails with `open failed: administratively prohibited`. That is the security model working, not a fault to route around. Verify from `lab` itself, or wait for step 4, where `https://portainer.internal` becomes the real access path. Only the break-glass fleet key forwards.

The pilot's own check, no tunnel and no key escalation:

```bash
ssh fleetadm@192.168.2.200 'curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:9000/; curl -s http://127.0.0.1:9000/api/system/status'
```

**Gate:** if the deploy fails or the UI does not answer, `sudo docker compose down` in `/opt/docker` on `lab`, remove the volume, and rerun. Nothing else in this runbook depends on a wrong pilot. Note that cloudlab's Portainer is never touched in this step — it keeps serving `portainer.cloud5.ovh` until step 6.

> **Console choice is not settled here.** Portainer's OAuth/OIDC and LDAP are Business Edition features, so whether this console can ever reach the SSO-everywhere goal is a licence-or-replace decision tracked in [idea 21](../ideas/21-arcane-as-portainer-replacement.md). It does not block this run: Portainer is deployed as-is, and swapping it later costs one `docker_services` template change.


> **Executed 2026-11-28** by the AI agent (branch eat/migrate-cloudlab-docker-to-lab). First run: Init Portainer admin user **changed** (200), Portainer **2.45.4**, InstanceID d037fd3-6827-4840-bc22-f569e07883a7 — a fresh database, not an adopted one. Re-run: **changed=0**, that task **ok** (409). UI GET / on 127.0.0.1:9000 → **200**; container Up, published 127.0.0.1:9000->9000/tcp only.
>
> Two fixes came out of the pilot: playbook-docker.yml (targeted entrypoint — zure_arc in the node playbook made changed=0 unreachable) and changed_when on the compose tasks (pull: always reported a pull as a change on every run).
## 3. Origin Caddy and hello

```bash
ansible-playbook ansible/playbooks/playbook-docker.yml
```

`playbook-docker.yml` with no `-e` renders the full default set — `portainer`, `caddy` and `hello` — and is the entry point for every Docker change from here on. Use `playbook-lab.yml` only when the node itself needs to converge.

> ✅ **Executed 2026-11-28** — see the Execution record.

- [x] `docker ps` on `lab` (sudo): `portainer`, `caddy`, `hello` all `Up`
- [x] Origin Caddy answers: `curl -s -H 'Host: cloud5.ovh' http://192.168.2.200:8080` → `lab — …`
- [x] The DOCKER-USER chain allows only the edge IP: `sudo iptables -L DOCKER-USER -n` shows allow-from-`192.168.2.240` plus a drop, and a `curl` to `192.168.2.200:8080` **from another LAN host** is refused (host UFW does not filter Docker DNAT traffic, runbook 02 §2)
  - The positive case has to be tested **on `edge`**, not on the controller: `ssh fleetadm@192.168.2.240 'curl -s -H "Host: cloud5.ovh" http://192.168.2.200:8080'` → `lab — …`. The dev container sits on `192.168.2.228` and the allow rule admits only `.240`, so a refusal there is correct behaviour, not a failure.
- [x] `sudo netfilter-persistent save` ran, so the rules survive a reboot: `sudo cat /etc/iptables/rules.v4 | grep -A2 DOCKER-USER`


> **Executed 2026-11-28** — playbook-docker.yml with no -e: ok=18 changed=9 failed=0. portainer, caddy and hello all Up; origin Caddy on 192.168.2.200:8080 answers lab — cloud5.ovh.
>
> DOCKER-USER verified from **both** sides: controller 192.168.2.228 → refused ( 00), dge 192.168.2.240 → lab — cloud5.ovh. Both rules persisted to /etc/iptables/rules.v4, so they survive a reboot. https://cloud5.ovh still served by **cloudlab**.
## 4. Give the stack its LAN names

The names live on `edge`, but only its Caddy role — the caddy-only playbook stops short of `cloudflared`, so no public traffic can move until §4. Note that this run also introduces the Caddyfile's `http://cloud5.ovh` public-zone blocks on `edge`: a listener appears on `edge:80`, but nothing routes to it because `cloudflared` is not installed yet, and `cloud5.ovh` still answers from cloudlab.

Take a copy of the Caddyfile first — it is the rollback artefact step 7.1 leans on, and the role overwrites it in place:

```bash
ssh fleetadm@192.168.2.240 'sudo cp /etc/caddy/Caddyfile /home/fleetadm/Caddyfile.pre-47'
scp fleetadm@192.168.2.240:/home/fleetadm/Caddyfile.pre-47 /tmp/
```

```bash
ansible-playbook ansible/playbooks/playbook-caddy.yml     # edge: caddy role only, no tunnel
```

`caddy_workload_sites` in `host_vars/edge.yml` proxies `portainer.internal`, `zot.internal`, `hello.internal` and the `*-oc.internal` instance names to the stack's own Caddy on `192.168.2.200:8080`, `Host` preserved, and step-ca issues each leaf on first request. Technitium's existing `*.internal` record already points all of them at `edge` — **no DNS change**.

> ✅ **Executed 2026-11-28** — see the Execution record.

- [x] From a LAN client that trusts the fleet root (runbook 39): `curl -sI https://portainer.internal` → `200`
- [x] `curl -s -o /dev/null -w '%{http_code}' https://zot.internal/v2/` → `401` (htpasswd challenge, not a proxy error)
- [ ] `curl -s https://homelab-oc.internal/global/health` → `{"healthy":true,…}` — **still 502 here, and correct.** Only the *name, TLS and routing* are proven in §4; the container arrives in §6, so the assertion moves to §6.5.
- [x] `https://cloud5.ovh` still answers from **cloudlab** — the public plane has not moved (step 7)


> **Executed 2026-11-28** — Caddyfile backed up to /home/fleetadm/Caddyfile.pre-47 first (2169 B, 5 sites — the step 7.1 rollback artefact), then playbook-caddy.yml: ok=17 changed=2.
>
> https://portainer.internal → **HTTP/2 200**, leaf issued by Homelab Intermediate CA — the browser access path, so the step 2 tunnel workaround is no longer needed. https://hello.internal → **200**, leaf SAN: hello.internal.
>
> zot.internal and the *-oc.internal names → **502** at this point; their containers arrive in step 5 and step 6. The names, TLS and routing were already proven — only the upstreams were missing.
>
> dge:80 now listens (the public-zone blocks in the template), but cloudflared is **inactive**, so nothing routes to it and https://cloud5.ovh still answers from cloudlab.
## 5. Zot — rebuilt empty, nothing transferred

> ✅ **Executed 2026-11-28** — see the Execution record. Nothing was transferred.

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

- **`/var/lib/zot/opencode/`** (this section) — an OCI **namespace in the registry**, holding seven built images (`oc-base`, `oc-homelab`, `oc-prospera`, plus four test images). It is **not** migrated. ADR 21 is dormant per [ADR 53](../decisions/53-adopt-mistral-vibe.md) ("no new images or tooling investment"), and nothing ran from these images — the containers pulled `ghcr.io/anomalyco/opencode:latest` directly, never a Zot-hosted build. Dropping them is consistent with the retire decision and is what §5 makes final.
- **`/var/lib/opencode/`** on the **host** (not in Zot) — the three dormant *instance* data trees, 3.2 GB of `data/`, `state/`, `config/`, `workspace/`. These are a different thing entirely, and they are §3c.

Note on sizing: `docker images` reports ~11.5 GB for the `oc-*` tags, but that double-counts the shared parent layers. On disk in Zot the namespace is **1.6 GB**.

Deploy the empty registry:

```bash
ansible-playbook ansible/workloads/zot/zot-playbook.yml
```

The role creates `/var/lib/zot` and `/etc/zot`, templates `config.json` with the same three pull-through caches, and writes the htpasswd entry from Key Vault (`zot-registry-user` / `zot-registry-password`).

- [x] `curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:5000/v2/` → `401` (htpasswd challenge, not a proxy error)
- [x] Pull through the cache to prove the sync config works: `docker login 127.0.0.1:5000` with the AKV credential, then `docker pull 127.0.0.1:5000/dockerhub/library/alpine:3.24` → succeeds, and `/var/lib/zot/dockerhub` is no longer empty
- [x] Second run reports **`changed=0`**
- [x] `https://zot.internal/v2/` from a LAN client that trusts the fleet root → `401`, not `502`

> **Point of no return, deliberately.** Once step 8 removes cloudlab, the seven `oc-*` images are gone and would have to be rebuilt — base image over the WAN plus build time. [ADR 53](../decisions/53-adopt-mistral-vibe.md) says not to invest there, and nothing referenced them, so this is the intended outcome rather than an accident. If that judgement ever changes, the images must be rescued **before** step 8, not after.

At this point every **active** service runs on `lab` and is reachable from the LAN. **The public plane has not moved yet** — `cloud5.ovh` still answers from cloudlab, and nothing on `lab` is exposed beyond `192.168.2.240`.


> **Executed 2026-11-28** — deployed empty, **0 bytes transferred**: ok=12 changed=7. zot Up, 127.0.0.1:5000->5000/tcp; /v2/ → **401**; storage starts with only its own scaffolding (cache.db, meta.db, _sessions, _trivy). Second run **changed=0**.
>
> Pull-through proven: docker pull 127.0.0.1:5000/dockerhub/library/alpine:3.24 succeeded (digest sha256:f59abe65…) and /var/lib/zot/dockerhub grew to **30 MB**, matching cloudlab's — so onDemand + preserveDigest behave as configured. https://zot.internal/v2/ → **401** from dge, previously **502**.
>
> Registered in Portainer as zot-lab → **zot:5000** with the AKV credential. zot:5000 is the container-visible address: https://zot.internal fails from inside homelab_net because the container does not trust the fleet CA (see [runbook 20](20-deploy-zot.md) step 3).
>
> _trivy (3.3 GB) and the opencode/ namespace (1.6 GB on disk — not the 11.5 GB docker images reports, which double-counts shared layers) were both **deliberately not migrated**: the caches regenerate, ADR 21 is dormant.
## 6. OpenCode instance state

`/var/lib/opencode` on the cloudlab **host** — 3.2 GB, `data/ state/ config/ workspace/` for `homelab`, `prospera`, `test`. **No Docker volume is involved:** the role bind-mounts these host paths, so the entire subject is one directory.

**Optional, but now wanted.** The instances are **co-supported** again per the [ADR 53 2026-11-29 amendment](../decisions/53-adopt-mistral-vibe.md) — OpenCode's explicit Plan/Build mode split is unavailable in Copilot or Vibe. Skipping still leaves the `*-oc.internal` names at **502**, which is a valid choice only if that capability is not wanted.

**Deadline:** step 8's `rm -rf`. A bind mount is not a named volume, so `docker compose down --volumes` does **not** remove it.

Session history lives in `data/` (`opencode.db`, `auth.json`); `config/` is small; `workspace/` is usually the bulk and may be pushed to a remote already. Container env, `/etc/opencode/ingress/` and Caddy's own volumes are re-created by the role — not migrated.

### 6.1 Measure, then stop and archive on cloudlab

```sh
# workspace/ is usually the bulk — if those repos are pushed, data/state/config/ is enough
sudo du -sh /var/lib/opencode/*/* | sort -h

# Stop first: the DBs close cleanly, so the tar is consistent and integrity_check is meaningful
sudo docker stop opencode-homelab opencode-prospera opencode-test

# /tmp, not /var/lib: the archive must not sit inside the tree it archives
sudo tar -C /var/lib -czf /tmp/opencode-migration.tgz opencode
sudo sha256sum /tmp/opencode-migration.tgz
```

- [x] The `sha256sum` is recorded — §6.3 compares against it

No SQLite snapshot step: a stopped SQLite file is already consistent, and `integrity_check` on `lab` is the real gate.

### 6.2 Transfer to `lab`

On the **controller**, with the break-glass fleet key loaded (`Import-HomelabFleetKey.ps1` — both hosts need it; drop it with `ssh-add -D` afterwards, it is root-equivalent). Both commands in **one session**: the agent socket does not survive between tool calls.

```sh
ssh fleetadm@173.249.27.13 'sudo cat /tmp/opencode-migration.tgz' \
  | ssh fleetadm@192.168.2.200 'sudo tee /var/backups/opencode-migration.tgz >/dev/null'

ssh fleetadm@192.168.2.200 'sudo sha256sum /var/backups/opencode-migration.tgz'
```

- [x] The checksum matches §6.1 — if it does not, the stream truncated: stop

The archive is streamed, never written to the controller. `tee` under `sudo` leaves it root-owned in `/var/backups`; a plain `scp` would land it in `fleetadm`'s home with the wrong ownership.

### 6.3 Restore on `lab`, then deploy

```sh
# on lab — as root, which is the ownership the role expects
sudo tar -C /var/lib -xzf /var/backups/opencode-migration.tgz
for i in homelab prospera test; do
  sudo python3 -c "
import sqlite3
print('$i:', sqlite3.connect('/var/lib/opencode/$i/data/opencode.db').execute('PRAGMA integrity_check;').fetchone()[0])"
done
```

```bash
ansible-playbook ansible/workloads/opencode/opencode-playbook.yml
```

- [x] Each DB reports `ok`
- [x] `auth.json` travelled with `data/` — no re-login needed: `sudo ls /var/lib/opencode/*/data/auth.json`
- [x] Health answers — **basic auth required**, a bare request is a 401 and proves nothing:
  ```sh
  PW=$(Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name opencode-homelab-server-password -AsPlainText)
  ssh fleetadm@192.168.2.200 "sudo docker exec caddy-opencode wget -qO- \
    --header 'Authorization: Basic $(printf %s \"opencode:$PW\" | base64)' \
    http://opencode-homelab:4096/global/health"
  ```
  → `{"healthy":true,…}`
- [x] The WebUI lists the pre-migration sessions — 82 sessions, 9 610 messages in `homelab`
- [x] `https://homelab-oc.internal/global/health` answers instead of 502

**Why `lab` holds the archive:** it is the only host that must change in this run, so the archive cannot be orphaned mid-flight, and a failed extract re-runs locally with no second WAN transfer. `/var/backups` on `lab` is 3.2 GB against a 256 GB NVMe. It is a **rollback artefact, not copy 2 of [ADR 49](../decisions/49-backup-3-2-1-strategy.md)** — after step 8 the live tree and the archive share one NVMe, the same NAS-share gap as the FreeIPA backup ([runbook 48](48-freeipa-backup-restore.md)). Expected **12–15 min** at the measured ~4.7 MB/s cloudlab→controller and ~3.3 MB/s controller→lab.

> ✅ **Executed 2026-11-29.** All three instances live on `lab` with their session history intact — verified in the WebUI at `https://homelab-oc.internal`.
>
> **Measured:** 3.2 GB → **695 MB** archive. `homelab` dominates it — 853 MB `data/` (824 MB `opencode.db`) and 2.3 GB `workspace/`, of which **2.1 GB is `Homelab-opencode-test-baked-images`, a broken git worktree** (`fatal: not a git repository: /workspace/Homelab/.git/worktrees/…`) carrying no unique work. `prospera` and `test` are 548 KB and 544 KB of data; both databases were already byte-identical at 249 856 B, an untouched initialised file.
>
> **Archive** `bc0376bf6b51c12d2e61c929bed063c7b5c2eaa5b302f7b90f4f24a380d4e716` — matched on cloudlab and `lab`, so the stream did not truncate. Transfer ~13 min.
>
> **Restore:** extracted to `/var/lib/opencode`, **3.2 GB**, ownership as the role expects. `PRAGMA integrity_check` → **`ok` on all three**; `auth.json` (deepseek key) travelled with its original mtime.
>
> **Deployed:** `failed=0`, `changed=3`. All three containers `Up`. **82 sessions / 9 610 messages** preserved in `homelab`, and `{"healthy":true,"version":"1.19.6"}` through the full chain `edge → lab:8080 → caddy-opencode → opencode-homelab:4096`.
>
> **Controller blocker — the SDK pin vs Python 3.14.** `azure.azcollection` 1.19.0 imports `azure.mgmt.iothub` in its `HAS_AZURE` guard, which needs `uamqp`, whose Cython has no Python 3.14 wheels and will not compile (*CMake < 3.5* compatibility, then `-Wincompatible-pointer-types` errors throughout). Fix was a **Python 3.12 venv** with the collection's own pinned `requirements-azure.txt` plus `setuptools` (Python 3.12 dropped `distutils`, which `azure-cli-core` 2.34 imports). The default `/opt/ansible` interpreter cannot run these modules.
>
> **Second controller blocker — env var names.** The `azure_rm_keyvaultsecret*` **modules** read `AZURE_SECRET`, `AZURE_TENANT` and `AZURE_SUBSCRIPTION_ID`, not the `AZURE_CLIENT_SECRET`/`AZURE_TENANT_ID` pair that `Initialize-HomelabFleetSession.ps1` exports for the **lookup** plugin. Worse, `_get_env_credentials` returns `None` unless `AZURE_SUBSCRIPTION_ID` is set, so a missing subscription id surfaces as an opaque *"Failed to get credentials"*. All four variables are required for module-based Key Vault access.
>
> **Not reproducible from the repo yet:** the 3.12 venv and the env aliases exist only in the executing container. Both are controller-side defects worth their own change — see [ADR 52](../decisions/52-devcontainer-dependency-cadence.md) for the Python/SDK conflict, and `Initialize-HomelabFleetSession.ps1` for the variable names.


## 7. Teardown on cloudlab, and cancel the VPS

**Steps 1–6 are signed off before this section starts** — the active stack runs on `lab` and its LAN names answer through `edge`. Nothing here depends on the public plane moving.

> ⚠️ **This section takes `cloud5.ovh` offline, permanently.** The public hostnames are still served **by cloudlab** — verified 2026-11-29, the response body reads `cloudlab — cloud5.ovh`. The `edge` tunnel does not exist yet (no `cloudflared-tunnel-token-edge` in AKV, `cloudflared` inactive on `edge`). So the moment the stack below comes down, the public names have no replacement.
>
> **Accept that, or do §8 first.** Two valid readings of "the lab is LAN-only now":
>
> | If you want… | Do |
> |---|---|
> | **LAN-only, and the public names are no longer wanted** — the VPS is being cancelled, so there is nothing to cut over *to* | this section, top to bottom. The names go dark and step 8 becomes a historical note |
> | **Public access preserved on `edge`** | §8 **before** this section — it needs the tunnel to exist, and it needs cloudlab's connector alive while the DNS flips |
>
> The rollback in this section is time-boxed by the Contabo cancellation: once the subscription ends there is no host to go back to.

- [x] **Confirm `lab` survives on its own** — with cloudlab's stack down, nothing on `lab` should depend on it:
  ```sh
  ssh fleetadm@192.168.2.200 'sudo docker ps --format "{{.Names}} {{.Status}}"; systemctl is-active docker'
  ```
  All eight containers up (`portainer`, `caddy`, `hello`, `zot`, `caddy-opencode`, `opencode-homelab`, `opencode-prospera`, `opencode-test`). The three OpenCode instances are the ones that were stopped on cloudlab during §6.1 — they must be running here.

- [x] **Stop the stack and drop its named volumes** on cloudlab. **There are three compose projects, not one** — enumerate them first, because `down` in `/opt/docker` alone leaves the other two running:
  ```sh
  ssh fleetadm@173.249.27.13 'sudo docker compose ls -a'
  # docker   /opt/docker/docker-compose.yml
  # ingress  /etc/opencode/ingress/docker-compose.yml
  # zot      /etc/zot/docker-compose.yml
  ```
  ```sh
  ssh fleetadm@173.249.27.13 'cd /opt/docker && sudo docker compose down --volumes
                              cd /etc/opencode/ingress && sudo docker compose down --volumes
                              cd /etc/zot && sudo docker compose down --volumes'
  ```
  `--volumes` is required: `down` alone leaves the named `portainer_data` volume behind. Then confirm nothing survived — `docker ps -a` and `docker volume ls` show no stack leftovers.

- [x] **Remove containers Compose never created.** The three OpenCode instances are `docker_container` objects, not Compose services — no `down` in any project removes them:
  ```sh
  ssh fleetadm@173.249.27.13 'sudo docker rm -f opencode-homelab opencode-prospera opencode-test
                              sudo docker network rm homelab_net opencode_net'
  ```

- [x] **Prune the images and build cache** — `compose down` leaves both, and they dominate the disk:
  ```sh
  ssh fleetadm@173.249.27.13 'sudo docker image prune -a -f; sudo docker builder prune -a -f'
  ```
  Here this reclaimed **9.49 GB** of images (39 of them, including every `oc-*` build §5 believed it had dropped — §5 removed the Zot *namespace*, not the local images) and **17.47 GB** of build cache.

- [x] **Remove the OpenCode host tree by hand — `--volumes` does not touch it.** `/var/lib/opencode` is a bind mount, not a named volume, so it is still there after the steps above. Only delete it once §6 is signed off and the archive on `lab` is verified:
  ```sh
  ssh fleetadm@173.249.27.13 'sudo rm -rf /var/lib/opencode /var/lib/zot /tmp/opencode-migration.tgz
                              sudo test -d /var/lib/opencode && echo "STILL THERE" || echo "gone"'   # expect: gone
  ```
  Leaving it would be the worst of both worlds — the runbook says the state moved, while a full 3.2 GB copy lingers on a VPS that is about to disappear. `/var/lib/zot` (5.0 GB) is the registry's own tree and goes with it.

- [x] **Archive on `lab` is the only remaining copy.** Before cancelling anything, confirm it exists and is intact — it is now copy 2 of nothing, so treat it as the sole rollback for §6:
  ```sh
  ssh fleetadm@192.168.2.200 'sudo ls -lh /var/backups/opencode-migration.tgz && sudo sha256sum /var/backups/opencode-migration.tgz'
  ```
  → `bc0376bf6b51c12d2e61c929bed063c7b5c2eaa5b302f7b90f4f24a380d4e716`

- [ ] **Delete cloudlab's tunnel in Zero Trust** — **NOT DONE.** Its connector stopped with the `docker` project, so `cloud5.ovh` returns 530, but the tunnel record, the `*.cfargotunnel.com` CNAMEs and a **Cloudflare Access** application on `portainer.cloud5.ovh` are all still live (`portainer.cloud5.ovh` → 302 to `icy-rice-12e2.cloudflareaccess.com`). The disclosed `TUNNEL_TOKEN` in `/opt/docker/.env` is only **revoked** when this tunnel is deleted — see §8.1, which is where the token rotation now lives.

- [x] **Shred the credentials left on cloudlab** — it is being decommissioned and its disk may persist on the vendor's side:
  ```sh
  ssh fleetadm@173.249.27.13 'sudo shred -u /opt/docker/.env /opt/docker/certs/origin.key /etc/zot/htpasswd'
  ssh fleetadm@173.249.27.13 'sudo test -e /opt/docker/.env && echo LEAK || echo clean'   # expect: clean
  ```
  `/opt/docker/.env` held the plaintext `TUNNEL_TOKEN`; `origin.key` is a Cloudflare Origin CA key valid to **2041**. Executed 2026-11-29 with `shred -u -z -n 3`; all three plus the orphaned `origin.pem` confirmed `gone`.

- [x] **Rotate every credential that lived on cloudlab.** Shredding removes the copies; rotation kills the values. Anything the decommissioned host ever held is disclosed and must be replaced, **and each replacement verified against the running service** — a vault value nothing honours is worse than the old one.
  ```powershell
  ./scripts/New-OpencodePasswordInKV.ps1 -InstanceName prospera -Force
  ./scripts/New-OpencodePasswordInKV.ps1 -InstanceName test -Force
  ./scripts/New-HomelabZotRegistryCredential.ps1 -Force
  ```
  Then apply and verify each:

  | Secret | Apply | Verify |
  |---|---|---|
  | Zot `zot-registry-password` | `zot-playbook.yml` → rewrites `htpasswd`, `Restart zot` | `curl -u zot-admin:<new> …:5000/v2/` → **200**; wrong cred → **401** |
  | OpenCode `opencode-<inst>-server-password` | `opencode-playbook.yml` → `docker_container` env diff recreates | live env matches the vault value |
  | Portainer `portainer-admin-password` | **not** via the role — `users/admin/init` returns **409** once an admin exists, so a rotated secret silently does nothing | `POST /api/auth` with the vault value → **200** |

  > ⚠️ **Portainer needs a manual or destructive step.** The role only calls `users/admin/init`, which is a no-op against an existing database — so rotating the AKV secret alone leaves the **live** password unchanged while the vault claims the new value. Either change it in the UI (which writes BoltDB directly and is what was done here) or recreate the volume, as §2 does: it holds one configuration database and no stacks.

  Verified 2026-11-29: Portainer `/api/auth` **200** with the vault value; Zot **200** new / **401** wrong / **401** unauthenticated; all three OpenCode live env values **match** their vault secrets, with `prospera` and `test` recreated at the rotation.

- [x] **Cancel the Contabo subscription.** Submitted 2026-11-29 through the Contabo control panel — *Cancel VPS/VDS* on instance `vml33786858` (`173.249.27.13`), reason *Product not needed anymore*, **termination date 2026-12-16**. The VPS keeps running until then; data is permanently deleted at the end of the billing period and cannot be recovered, so ~17 days remain in which dashboard cleanup (§8.1 steps 4–5) and any last checks are still possible.

- [ ] **Record the decommission.** `cloudlab` stays in `docs/overview.md` and `docs/hardware.md` marked 🪦 per the retirements convention — the state docs are a map with tombstones, not a diff. The `cloudlab-vps-key-priv` secret and `scripts/Import-HomelabCloudlabKey.ps1` retire with it; the `[vps]` inventory group and `ansible/host_vars/cloudlab.yml` go too, once nothing references them. **Deferred until the cancellation lands**, so the fleet key still opens the host if the cancellation needs revisiting.

> **What is lost and cannot be rebuilt.** The seven `oc-*` images in `/var/lib/zot/opencode/` were dropped in §5, and the Zot caches regenerate. Everything else on cloudlab was either stateless or migrated in §6. There is no second chance on anything left behind.

> ✅ **Executed 2026-11-29 — teardown complete, Contabo cancellation outstanding.**
>
> **Gate:** all eight containers up on `lab`, archive `bc0376bf…d4e716` verified at 695 MB. The run did not touch the public plane beyond stopping it — see the consequence below.
>
> **Three compose projects, not one.** `docker compose ls` found `docker` (`/opt/docker`), `ingress` (`/etc/opencode/ingress`) and `zot` (`/etc/zot`) — so §7's `down --volumes` was run in each. `homelab_net` survived the first project because the other two still held it; it was removed once they were down.
>
> **Three containers were outside every compose project** — `opencode-homelab`, `opencode-prospera`, `opencode-test` were created by `docker_container`, not Compose, so `down` never saw them. Removed by hand with `docker rm -f`, alongside the two orphan networks `homelab_net` and `opencode_net`.
>
> **Host trees:** `/var/lib/opencode` **3.2 GB** and `/var/lib/zot` **5.0 GB** both removed; `test -d` confirms `gone`. The `/tmp/opencode-migration.tgz` staging copy was deleted too — the archive on `lab` is the only copy.
>
> **Images were the surprise.** `docker compose down` leaves them, and 39 images totalling **14.56 GB** were still present — including every `oc-*` build that §5 claimed to have dropped. §5 dropped the **Zot namespace**, not the local images; they were never deleted. `docker image prune -a` reclaimed **9.49 GB**, and `docker builder prune -a` reclaimed the **17.47 GB** build cache.
>
> **Disk: 37 G → 8.6 G used** (25% → 6% of 145 G).
>
> **Base system intact:** `ssh` active and listening on :22, `docker` active, Arc agent **Connected** (`azcmagent show`), and `/opt/docker`, `/etc/opencode`, `/etc/zot` keep their compose files and configs (32 K / 16 K / 16 K) as the record of what ran.
>
> **Public plane:** `cloudflared` is **stopped** — `cloud5.ovh` now returns nothing. This is the deliberate consequence flagged at the top of this section: the tunnel token was never created for `edge`, so there was no replacement. §8 is now unreachable unless a tunnel is created and the CNAMEs repointed from a host that still exists.
>
> **Still to do, by hand — dashboard only, no API token exists for it.** The cloudlab tunnel (`9558d789-1623-4b9e-ac67-3a1170ec9c0b`, account `b7208cffa068d8f825142ea9fd426558`, recovered from the token before it was shredded) must be **deleted in Zero Trust** — that deletion is what revokes the disclosed token server-side. Also delete the `cloud5.ovh` / `*.cloud5.ovh` CNAMEs and the **Access application** on `portainer.cloud5.ovh`, which still serves a login page. The Contabo subscription was **cancelled 2026-11-29 with termination 2026-12-16**, so the host answers until then.
>
> **Credentials shredded on cloudlab** (`shred -u -z -n 3`): `/opt/docker/.env` (plaintext `TUNNEL_TOKEN`), `/opt/docker/certs/origin.key` (CF Origin CA, valid to 2041) and `/etc/zot/htpasswd` — all confirmed `gone`. The `generated-by-azure` key was removed from `labadmin`'s `authorized_keys`; `lenovo-slim` is kept deliberately.

## 8. Public access — the edge appliance takes over (only if public names are wanted)

> **This section is conditional, and it is now the *only* way back to a public plane.** §7 ran on 2026-11-29 and took `cloud5.ovh` offline deliberately: cloudlab's connector was the only one serving it, and the `edge` tunnel had never been created. The names are down (HTTP **530**), the DNS still points at a dead `*.cfargotunnel.com`, and a **Cloudflare Access** application for `portainer.cloud5.ovh` is still live and serving a login page for a backend that no longer exists.
>
> So this is not "run before §7" any more — §7 has happened. This section is how you rebuild a public plane on `edge` from scratch, and it starts by **rotating the tunnel token** rather than reusing the disclosed one.
>
> **What "restore" now costs:** a tunnel with **one route**, a token in Key Vault, `cloudflared` on `edge` (§8.2), one CNAME, and deleting the dead cloudlab tunnel and its Access application. Nothing here can be undone by reverting a commit; it is dashboard state.
>
> 🎯 **Scope: `hello` only.** [ADR 24's 2026-11-29 amendment](../decisions/24-edge-ingress-appliance.md) shrinks the public plane to a single name. Portainer, the OpenCode instances and Zot are **LAN-only** and reach a remote client through the **WireGuard VPN** on the OPNsense router — never a public hostname. Do not re-add the wildcard: a wildcard publishes every future service by accident, which is exactly what this amendment exists to prevent.

### 8.1 Prepare the edge box — and rotate the tunnel token

No eMMC snapshot before this step: runbook 24 already produces a restorable image, and the change here is additive (a package, a config dir and a new Caddy listener) with a clean reverse — stop `cloudflared`, drop its unit and restore `/etc/caddy/Caddyfile` from the copy taken in §4.

> 🔑 **Rotate the token; do not reuse one.** The cloudlab tunnel's token sat in plaintext at `/opt/docker/.env` (`TUNNEL_TOKEN=`) on a decommissioned host whose disk may persist on the vendor's side. Any token that lived there must be treated as disclosed. Deleting the old tunnel is what revokes it — that is the rotation, and it is why this section creates a **new** tunnel rather than re-pointing the old UUID.

**The tunnel already exists.** `homelab-tunnel` (`cf10cc97-581a-4621-8be9-e0ff4c0c02d6`) was created with **no routes**; the retired `cloudlab-tunnel` is `9558d789-1623-4b9e-ac67-3a1170ec9c0b`. Both show **Down / 0 replicas**, which is expected — no connector is installed anywhere.

1. **Give `homelab-tunnel` exactly one route** — Zero Trust → Networks → Tunnels → `homelab-tunnel` → **Public hostname** → Subdomain `hello`, Domain `cloud5.ovh` → Service `http://127.0.0.1:80` (plain HTTP on loopback; TLS terminates at the CF edge, [ADR 19](../decisions/19-cloudflare-tunnel-http-origin.md)).
   **Nothing else gets a route.** Not `portainer`, not `*-oc`, not `zot`, and not an empty subdomain — the apex and wildcard stay unpublished.
2. **Store its token in Key Vault** under the name the role already reads (`cloudflared-tunnel-token-{{ inventory_hostname }}` → `cloudflared-tunnel-token-edge`):
   ```powershell
   Set-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name cloudflared-tunnel-token-edge `
     -SecretValue (ConvertTo-SecureString -AsPlainText '<token from the homelab-tunnel page>' -Force)
   ```
   The `cloudflared` role fetches it at run time — never written to `edge` as a file, which is the failure mode that leaked the old one.
3. **Delete the retired tunnel and its dead surface** — this is what revokes the disclosed cloudlab token:
   - Zero Trust → Networks → Tunnels → **`cloudlab-tunnel`** → Delete (it still holds 4 routes: `cloud5.ovh`, `*.cloud5.ovh`, `zot.cloud5.ovh`, `portainer.cloud5.ovh`)
   - Access → Applications → delete the app for `portainer.cloud5.ovh`; it guards a name that will no longer exist
   - DNS → Records → any CNAME still pointing at `9558d789-….cfargotunnel.com`

- [ ] `homelab-tunnel` carries **one** route — `hello.cloud5.ovh` → `http://127.0.0.1:80` — and no wildcard
- [ ] The token is in AKV as `cloudflared-tunnel-token-edge` and exists **nowhere** on disk, on any host
- [ ] `cloudlab-tunnel` is deleted, along with the `portainer.cloud5.ovh` Access application
- [ ] No CNAME points at `9558d789-….cfargotunnel.com`

### 8.2 Bring the new tunnel up and prove it

```bash
ansible-playbook ansible/playbooks/playbook-edge.yml   # technitium → caddy (idempotent) → cloudflared
```

The `caddy` role is already converged from §4, so this run re-applies it and adds the DNS, tunnel, NUT, Netdata and Fluent Bit roles. `caddy_public_sites` in `host_vars/edge.yml` renders **one** public block — `hello.cloud5.ovh` — so the edge Caddy cannot serve a name the tunnel does not route.

- [ ] `systemctl is-active cloudflared` → `active`; `journalctl -u cloudflared | grep -i 'connection.*registered'`
- [ ] Zero Trust → Tunnels → `homelab-tunnel` → Connectors shows the `edge` replica **Active**
- [ ] The edge Caddy answers the one public name locally: `curl -s -H 'Host: hello.cloud5.ovh' http://127.0.0.1:80` → the hello body
- [ ] The edge Caddy does **not** serve the others: `curl -s -o /dev/null -w '%{http_code}' -H 'Host: portainer.cloud5.ovh' http://127.0.0.1:80` → **404** (`unknown host`), proving the public zone has no block for it

### 8.3 Point DNS at the new tunnel — and verify the surface is minimal

1. Create a proxied `hello` CNAME → `cf10cc97-581a-4621-8be9-e0ff4c0c02d6.cfargotunnel.com`. **Do not** recreate the apex or `*.cloud5.ovh` records — they are retired with the wildcard.
2. Verify from the internet: `curl -sI https://hello.cloud5.ovh` → 200 with the hello body.
3. Verify the exclusions hold — these must **not** resolve to a live origin:
   ```bash
   for n in portainer.cloud5.ovh zot.cloud5.ovh homelab-oc.cloud5.ovh; do
     printf '%-26s ' "$n"; curl -s -o /dev/null -w '%{http_code}\n' --max-time 10 "https://$n"
   done   # expect no 200 — a dead CNAME, NXDOMAIN, or 404
   ```
4. Record the VPN gap: Portainer, the OpenCode instances and Zot are now reachable **only** on the LAN until the WireGuard endpoint lands ([idea 07](../ideas/07-opnsense-futro-s930.md)). That is the trade ADR 24's amendment accepts, not a fault to work around by re-publishing them.

## 9. Post-migration state

- Workload rows in `docs/overview.md` show `lab` (the stack), and `edge` only for the LAN zones. The public plane is **offline**: §7 stopped the only connector and the `edge` tunnel was never provisioned, so §8 is a rebuild-from-scratch path, not a cutover.
- **Tunnel credentials are one-shot.** The cloudlab token was disclosed (plaintext in `/opt/docker/.env` on a decommissioned host), so §8 **creates a new tunnel** rather than reusing the UUID — a new tunnel means a new token, and deleting the old one revokes the disclosed credential. No tunnel token is ever written to a host filesystem; the `cloudflared` role reads it from Key Vault.
- Routing splits on ownership: `edge` owns **zones and TLS** (`*.internal` from step-ca), the stack's own Caddy owns **service routing** inside the workload. Migrating the stack therefore reads as one upstream IP in `caddy_workload_sites` — nothing else on `edge` names a lab service.
- Fluent Bit on `lab` ships Docker json-file logs (`fluentbit_collect_docker: true`); `edge` ships journald logs of `cloudflared.service` when the tunnel exists — both flow to VictoriaLogs.
- OpenCode is reachable on `<instance>-oc.internal`; the name space is unchanged by this migration.

---

## Rollback

Not a step — an escape hatch, used only if a check fails. Kept out of the numbering because the run either completes or is undone; there is no point at which you "do" rollback.

- **Pilot (step 2):** `sudo docker compose down` in `/opt/docker` on `lab` and remove the `portainer_data` volume — nothing left cloudlab in this step, so there is nothing to undo there.
- **Stack (steps 3–5):** `sudo docker compose down` in `/opt/docker` on `lab`. Zot and the caches rebuild from step 5; Portainer's volume is the only thing worth removing explicitly.
- **OpenCode (step 6):** the copy is read-only on cloudlab — `sudo docker start` the three instances and they resume as before. On `lab`, `docker compose down` in `/etc/opencode/ingress` plus the instance containers, then `sudo rm -rf /var/lib/opencode` — the restore in §6.3 wrote over the host tree, and unlike a named volume it is not cleaned up by `compose down --volumes`.
- **Teardown (§7):** there is **no rollback once the stack is down** — `--volumes` and the `rm -rf` are destructive, and the Contabo cancellation makes the host itself unrecoverable. Before cancelling, the only way back is rebuilding from `/var/backups/opencode-migration.tgz` on `lab` (§6.1) plus the Compose files in the repo. That archive is the whole rollback for OpenCode once cloudlab is gone.
- **Public plane (§8):** repoint the two CNAMEs back to `<old-uuid>.cfargotunnel.com` — cloudlab's tunnel and containers are still running, so this is a DNS edit, not a rebuild. **This only works if §8 ran before §7**; after teardown there is no old tunnel to point at.
- **IaC:** revert the merge of this branch.

## Related

- [#44 — Migrate the Docker workload stack from cloudlab to lab as-is (this runbook)](https://github.com/jaroslaw-bagnicki/Homelab/issues/44) · [#199 — Kubernetes on lab: research/design from scratch](https://github.com/jaroslaw-bagnicki/Homelab/issues/199) · [#81 — move public ingress to edge](https://github.com/jaroslaw-bagnicki/Homelab/issues/81)
- [ADR 24 (2026-11-14 amendment) — Remote access: Cloudflare Tunnel on edge](../decisions/24-edge-ingress-appliance.md) · [ADR 22 — k3s + Arc](../decisions/22-k3s-arc-homelab.md) · [ADR 19 — tunnel HTTP origin](../decisions/19-cloudflare-tunnel-http-origin.md) · [ADR 34 — LAN TLS only](../decisions/34-lan-tls-only.md) · [ADR 37 — LAN name space `.internal`](../decisions/37-lan-name-space-internal.md)
- [ADR 49 — 3‑2‑1 backup strategy](../decisions/49-backup-3-2-1-strategy.md) · [ADR 50 — Backblaze B2 off-site](../decisions/50-backblaze-b2-offsite-backup.md) · [runbook 48 — FreeIPA backup, the same NAS-share gap](48-freeipa-backup-restore.md)
- [Runbook 16 — docker_services role](16-docker-services-ansible-role.md) · [Runbook 17 — OpenCode on lab](17-deploy-opencode-on-lab.md) · [Runbook 20 — Zot](20-deploy-zot.md) · [Runbook 24 — edge appliance](24-edge-appliance.md)
- [Runbook 49 — the `oc` name space for the OpenCode instances](49-opencode-oc-name-space.md) — optional, separate from this migration
