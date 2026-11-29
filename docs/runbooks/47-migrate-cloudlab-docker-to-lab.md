# Migrate the Docker Workload Stack from cloudlab to lab — stateless workloads first, public access last

> The cloudlab → `lab` Docker host move ([#44](https://github.com/jaroslaw-bagnicki/Homelab/issues/44)): Portainer, origin Caddy, hello and Zot redeploy on `lab` from their Compose files and the same AKV secrets, the OpenCode instance data is copied if wanted, and the public Cloudflare Tunnel moves to `edge`.
>
> **The steps run in order; Rollback does not.** Rollback is an unnumbered section at the end: the run either completes or is undone, so there is no point at which you "do" it. Use it only if a check fails.
>
> **Two ordering rules govern the run:**
>
> 1. **Portainer is the pilot.** It is the smallest workload on the host and the only one with no state worth carrying — its volume holds one BoltDB file of configuration and an empty `compose/` directory — so it is redeployed from scratch rather than cloned. That makes it a pure test of the deploy path: the base roles, `docker_host`, and a single-service `docker_services` subset on a host that has never run a workload. Nothing else starts on `lab` until step 2's checks pass.
> 2. **Public access comes last.** `lab` runs the whole stack on the LAN first (steps 2–6), and only then does the edge appliance take over the public plane (step 7). Until then `cloud5.ovh` keeps answering from cloudlab, so every intermediate state is a working state rather than an outage.
>
> **What happens to cloudlab, and when:** nothing on it is stopped before step 6 and nothing is deleted before step 8. It keeps serving the public hostnames until step 7, and its data stays the rollback source right through the cutover. The only intended public gap is the few seconds of the dashboard edit in step 7.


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

- **`/var/lib/zot/opencode/`** (this section) — an OCI **namespace in the registry**, holding seven built images (`oc-base`, `oc-homelab`, `oc-prospera`, plus four test images). It is **not** migrated. ADR 21 is dormant per [ADR 53](../decisions/53-retire-opencode-use-mistral-vibe.md) ("no new images or tooling investment"), and nothing ran from these images — the containers pulled `ghcr.io/anomalyco/opencode:latest` directly, never a Zot-hosted build. Dropping them is consistent with the retire decision and is what §5 makes final.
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

> **Point of no return, deliberately.** Once step 8 removes cloudlab, the seven `oc-*` images are gone and would have to be rebuilt — base image over the WAN plus build time. [ADR 53](../decisions/53-retire-opencode-use-mistral-vibe.md) says not to invest there, and nothing referenced them, so this is the intended outcome rather than an accident. If that judgement ever changes, the images must be rescued **before** step 8, not after.

At this point every **active** service runs on `lab` and is reachable from the LAN. **The public plane has not moved yet** — `cloud5.ovh` still answers from cloudlab, and nothing on `lab` is exposed beyond `192.168.2.240`.


> **Executed 2026-11-28** — deployed empty, **0 bytes transferred**: ok=12 changed=7. zot Up, 127.0.0.1:5000->5000/tcp; /v2/ → **401**; storage starts with only its own scaffolding (cache.db, meta.db, _sessions, _trivy). Second run **changed=0**.
>
> Pull-through proven: docker pull 127.0.0.1:5000/dockerhub/library/alpine:3.24 succeeded (digest sha256:f59abe65…) and /var/lib/zot/dockerhub grew to **30 MB**, matching cloudlab's — so onDemand + preserveDigest behave as configured. https://zot.internal/v2/ → **401** from dge, previously **502**.
>
> Registered in Portainer as zot-lab → **zot:5000** with the AKV credential. zot:5000 is the container-visible address: https://zot.internal fails from inside homelab_net because the container does not trust the fleet CA (see [runbook 20](20-deploy-zot.md) step 3).
>
> _trivy (3.3 GB) and the opencode/ namespace (1.6 GB on disk — not the 11.5 GB docker images reports, which double-counts shared layers) were both **deliberately not migrated**: the caches regenerate, ADR 21 is dormant.
## 6. OpenCode instance state

**What it is.** `/var/lib/opencode` on the cloudlab **host** — 3.2 GB across `data/`, `state/`, `config/`, `workspace/` for the `homelab`, `prospera` and `test` instances. This is **not** the `/var/lib/zot/opencode/` image namespace that step 5 drops; that is a registry namespace, this is the instances' own data.

**There are no Docker volumes in it.** OpenCode keeps no named volume — `provision_instance.yml` bind-mounts host directories:

```yaml
- "{{ opencode_instances_dir }}/{{ instance.name }}/data:/root/.local/share/opencode:rw"
- ".../state:/root/.local/state/opencode:rw"
- ".../config:/root/.config/opencode:rw"
- ".../workspace:/workspace:rw"
```

So `docker volume ls` has nothing of OpenCode's in it, and nothing is copied out of `/var/lib/docker`. The subject of this step is **one host path**:

| Path | What it is | In scope? |
|---|---|---|
| `data/` | session history (`opencode.db`) + `auth.json` provider keys | ✅ the only irreplaceable part |
| `config/` | agent configuration | ✅ tiny |
| `workspace/` | project working copies | ⚠️ probably the bulk of the 3.2 GB — see below |
| `state/` | runtime state | ✅ small |
| container env (passwords, SP, GH PAT) | Azure Key Vault | ➖ re-fetched by the role |
| `/etc/opencode/ingress/` | Ansible template | ➖ re-rendered by the role |
| `caddy_opencode_data` / `_config` | Caddy's own named volumes | ➖ Caddy internals, not instance data |

**Why it is optional.** The instances are dormant per [ADR 53](../decisions/53-retire-opencode-use-mistral-vibe.md): nothing uses them, no public hostname depends on them, and no effort is going into the agent. Migrating them preserves session history and nothing else, so skip this step if that history is not wanted. If skipped, the `*-oc.internal` names stay **502** on `edge` — expected, not a fault.

**Deadline: before step 8.** Step 8's `docker compose down --volumes` removes the containers and any **named** volumes — but it does **not** touch `/var/lib/opencode`, because a bind mount is a plain host path that Docker never owned. The tree survives teardown until it is deleted explicitly, which step 8 now does. So the real deadline is step 8's `rm -rf`, and this step has to have completed before that runs.

**The shape of the move:** stop → archive → stream → restore → deploy. The containers are quiesced first so the SQLite databases are closed, and `PRAGMA integrity_check` on `lab` is the gate — **no separate SQLite snapshot is taken.** Stop-then-tar is already consistent, SQLite is crash-safe by design, and a `sqlite3`-module backup would leave a stray `backup-consistent.db` inside the live `data/` bind mount.

### 6.1 Where the archive lives

`lab:/var/backups/opencode/opencode-pre-migration-<date>.tgz`, written by **one hop** — cloudlab cannot push, so the stream passes through the controller without ever landing on its disk:

```
cloudlab ──tar cz──▶ (controller, streamed) ──▶ lab:/var/backups/opencode/*.tgz ──extract──▶ lab:/var/lib/opencode
```

`lab` is the only host that must change in this run, so the archive cannot be orphaned mid-flight; it is where the restored tree lives, so a failed extract re-runs from the local copy with no second WAN transfer; and 3.2 GB is nothing against its 256 GB NVMe.

Rejected: the **controller's `/tmp`** (ephemeral — a dev container rebuild wipes it, and it must never land in the git repo under `/workspaces`), **cloudlab alone** (that is the host step 8 deletes), **Azure Blob `homelabcloud5/opencode-backups`** (the storage account was never deployed — #13 is dormant — and [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) supersedes Azure Blob with Backblaze B2), and the **Beetle NAS `md0`** (the right long-term home per [ADR 49](../decisions/49-backup-3-2-1-strategy.md), but the share is Phase 2 and blocked and [ADR 34](../decisions/34-lan-tls-only.md) requires `krb5p` or SMB encryption — not a detour to bolt on mid-migration).

> **This archive is a migration rollback artefact, not copy 2 of [ADR 49](../decisions/49-backup-3-2-1-strategy.md).** During the run there are three copies (cloudlab live, `lab` live, `lab` archive), which covers the window. After step 8 deletes cloudlab, the live tree and its archive share **one NVMe — one failure domain**. That gap is the same outstanding NAS-share blocker already documented for the FreeIPA backup in [runbook 48](48-freeipa-backup-restore.md), and ADR 53 makes this data dormant, so accepting it for a few weeks is proportionate — but it is not 3-2-1, and the runbook should not read as though it were.

> **Why bind mounts rather than Docker named volumes.** A named volume would be auto-included by [runbook 07](07-restic-backup.md)'s `restic backup /var/lib/docker/volumes …`, which reads like a simpler backup story. It is not: **nothing in that script quiesces the container**, so a file-level scan of a live SQLite database (`data/opencode.db`) and a live `state/` tree can capture a torn page — the snapshot looks successful and restores corrupt. Bind mounts carry the same hazard, but they are plain paths: they can be copied with the containers stopped, as above, and later snapshotted consistently with `restic backup --stdin-from-command tar` (which restic wraps in a quiesce window) without moving the data. The fix for Restic is a quiesce step, not a storage driver — and it applies to every stateful workload on `lab`, not just this one. [ADR 18](../decisions/18-opencode-sandbox.md) says "named volumes" in its consequences section; the shipped role has always used bind mounts, and this is the reason to keep doing so.

### 6.2 Decide the scope, then run

**Measure first** — `workspace/` may dominate the payload, and if those project repos are pushed to a remote, copying them buys nothing:

```sh
du -sh /var/lib/opencode/*/* | sort -h    # on cloudlab
```

Copy the whole tree unless `workspace/` dominates; the session history is what this step exists for.

### 6.3 Stop and archive, on cloudlab

```sh
# Stop before tarring: the DBs are closed, so the archive is consistent and
# integrity_check on `lab` has something meaningful to verify.
sudo docker stop opencode-homelab opencode-prospera opencode-test

sudo install -d -m 0700 /var/backups/opencode
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
sudo tar -C /var/lib -czf "/var/backups/opencode/opencode-$STAMP.tgz" opencode
sudo sha256sum "/var/backups/opencode/opencode-$STAMP.tgz"
```

### 6.4 Stream to `lab` — one hop, archive kept

On the **controller**, with the break-glass fleet key loaded (`Import-HomelabFleetKey.ps1` — both hosts need it; drop it with `ssh-add -D` when the copy is done, it is root-equivalent). Both commands run **in one session**, because the agent socket does not survive between tool calls.

**Stream the archive §6.3 already made** — do not re-run `tar` here. Re-tarring would repeat the whole read-and-compress pass and, worse, produce a *different* file: gzip embeds a timestamp, so its checksum would never match §6.3's and the check below would be meaningless. `STAMP` is the value printed by §6.3.

```sh
STAMP=<the value §6.3 printed>

ssh fleetadm@173.249.27.13 "sudo cat /var/backups/opencode/opencode-$STAMP.tgz" \
  | ssh fleetadm@192.168.2.200 "sudo install -d -m 0700 /var/backups/opencode \
      && sudo tee /var/backups/opencode/opencode-$STAMP.tgz >/dev/null"

ssh fleetadm@192.168.2.200 "sudo sha256sum /var/backups/opencode/opencode-$STAMP.tgz"
```

- [ ] The `sha256sum` recorded here matches the one computed on cloudlab in §6.3 — if it does not, stop: the stream truncated.

`tee` is deliberate: `scp > file` lands in `fleetadm`'s home (wrong ownership), and `tee` under `sudo` writes the archive as root without the payload ever touching the controller's disk. The same filename travels end to end, so the checksum compares like with like.

### 6.5 Restore on `lab`, then deploy

```sh
# on lab — extracted as root, which is the ownership the role expects
STAMP=<the value §6.3 printed>
sudo tar -C /var/lib -xzf /var/backups/opencode/opencode-$STAMP.tgz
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
- [ ] `auth.json` (provider keys) travelled with `data/` — no re-login needed: `sudo ls /var/lib/opencode/*/data/auth.json`
- [ ] **Health check — needs basic auth.** The role authenticates every health poll, so a bare request returns 401 and proves nothing. The password is `opencode-homelab-server-password` in `homelab-bysxdb-kv`:
  ```sh
  ssh fleetadm@192.168.2.200 'sudo docker exec caddy-opencode wget -qO- \
    --header "Authorization: Basic $(printf %s "opencode:<password>" | base64)" \
    http://opencode-homelab:4096/global/health'
  ```
  → `{"healthy":true,…}`
- [ ] The WebUI lists the pre-migration sessions
- [ ] `https://homelab-oc.internal/global/health` answers instead of 502 — the container routes through `edge` for the first time here

**Measured for planning:** 3.2 GB payload, ~4.7 MB/s cloudlab→controller and ~3.3 MB/s controller→lab, so roughly **12–15 min** streamed end-to-end. Same approach as the Zot estimate.

## 6a. Add the `oc` name space (LAN only)

Adds `<instance>.oc.internal` **alongside** the existing `<instance>-oc.internal`. It is purely additive — the `-oc` names keep working, so nothing in §6.5's acceptance criteria or step 7's public zone changes. **No ADR change:** [ADR 37](../decisions/37-lan-name-space-internal.md) settles the `.internal` name space and already plans services as `<service>.internal`, which is exactly this shape.

Three config changes, no template logic:

| Where | Change | Why |
|---|---|---|
| `ansible/roles/technitium/defaults/main.yml` | `- { name: "*.oc.internal", ip: "192.168.2.240" }` | Resolves every `*.oc.internal` name to `edge` |
| `ansible/host_vars/edge.yml` | `caddy_workload_sites`: add `homelab.oc.internal`, `prospera.oc.internal`, `test.oc.internal` | One **explicit** block per name |
| `ansible/roles/docker_services/templates/Caddyfile.j2` | one `@oc_oc` matcher + one `handle` branch | The origin routes `<inst>.oc.<zone>` to `opencode-<inst>:4096` |

**Why three explicit `edge` blocks and not a wildcard.** The `caddy` role's ACME issuer sets `disable_http_challenge` and configures **no DNS-01 solver**, so TLS-ALPN-01 is the only challenge available — and neither TLS-ALPN-01 nor HTTP-01 can validate a **wildcard**. A `*.oc.internal` site block would fail issuance outright. So the `edge` `caddy_workload_sites` entries are enumerated, exactly as the `-oc` names already are; the **DNS** wildcard still absorbs any future instance, so adding a fourth costs one line, not a solver.

**The origin hop captures the instance name from `Host`.** `docker_services_internal_domain` is `internal`, *not* `oc.internal`, so a suffix match is wrong — and a regex is used to pull out which instance was asked for:

```caddyfile
@oc_oc header_regexp ococ Host ^([a-z0-9-]+)\.oc\.{{ docker_services_internal_domain }}(:\d+)?$
handle @oc_oc {
    # No `http://` scheme: Caddy rejects a placeholder in an upstream that carries one.
    reverse_proxy opencode-{re.ococ.1}:4096 {
        header_up Host {http.request.host}
        header_up X-Forwarded-Proto https
        transport http {
            dial_timeout 5s
            response_header_timeout 30s
        }
    }
}
```

`header_regexp` populates `{re.<name>.<group>}` ([Caddy matcher docs](https://caddyserver.com/docs/caddyfile/matchers)), so `{re.ococ.1}` is the instance name. This bypasses `caddy-opencode` and targets `opencode-<inst>:4096` directly — no ingress template change, and the group is a container name, not a path, so path traversal is not a concern. Verified with `caddy validate` against Caddy 2.11.9: the schemeless form adapts, and `http://opencode-{re.ococ.1}:4096` fails with *"placeholders are not allowed when an upstream address contains a scheme"*.

**Run, in order** — DNS first, so names resolve before TLS is issued:

```bash
ansible-playbook ansible/playbooks/playbook-technitium.yml   # the *.oc.internal record
ansible-playbook ansible/playbooks/playbook-caddy.yml        # edge: three explicit oc blocks
ansible-playbook ansible/playbooks/playbook-docker.yml       # lab origin: the @oc_oc matcher
```

- [ ] `dig +short homelab.oc.internal` from a LAN host → `192.168.2.240`
- [ ] `curl -sI https://homelab.oc.internal` → `200`, leaf SAN `homelab.oc.internal` issued by the fleet CA (a wildcard site block here would fail issuance — this proves it did not)
- [ ] `curl -s https://homelab.oc.internal/global/health -u opencode:<password>` → `{"healthy":true,…}`
- [ ] `https://homelab-oc.internal/global/health` still answers — the new name space is additive, not a rename
- [ ] Re-run of `playbook-docker.yml` reports **`changed=0`**

> **Public names are deliberately out of scope.** `<instance>.oc.cloud5.ovh` is **two labels** below the apex, and Cloudflare Universal SSL covers only the apex plus *one* wildcard level — so a public `oc` subdomain needs **Total TLS** (Pro plan) or **Advanced Certificate Manager**. That is a paid dependency and a step 7 gate, and this run frozen public access until last. If the `oc` name space is ever wanted publicly, it is a zero-cost addition **after** step 7 (`*.oc` DNS + `*.<instance>.oc` Caddyfile blocks), not a migration blocker.

---

## 7. Public access — the edge appliance takes over (last)

> **Gate: steps 1–6 are signed off before this section starts.** The **active** stack runs on `lab`, its LAN names answer through `edge`, the workload playbooks report `changed=0`, and `https://cloud5.ovh` is still served by cloudlab. The deferred OpenCode state (final section) does not gate this. Until the gate is met this section does not begin — the tunnel is created here, not earlier, because the ordering rule is that public access moves last.

### 7.1 Prepare the edge box

No eMMC snapshot before this step: runbook 24 already produces a restorable image, and the change here is additive (a package, a config dir and a new Caddy listener) with a clean reverse — stop `cloudflared`, drop its unit and restore `/etc/caddy/Caddyfile` from the copy taken in §3a-bis.

- [ ] The `edge` tunnel exists in the Zero Trust dashboard, its public hostnames are set on **it** (`cloud5.ovh`, `*.cloud5.ovh` → `http://127.0.0.1:80`), and its token is in AKV as `cloudflared-tunnel-token-edge` (Prerequisites)

### 7.2 Bring the new tunnel up and prove it before any DNS change

The two tunnels are independent, so nothing here disturbs cloudlab: its connector keeps serving `cloud5.ovh` from the old tunnel while the new one is verified. That is the whole reason for building a dedicated tunnel instead of reusing the UUID — a shared tunnel would put both connectors behind one service target, and the half of the traffic that landed on `edge` would fail until the target changed.

```bash
ansible-playbook ansible/playbooks/playbook-edge.yml   # technitium → caddy (idempotent) → cloudflared
```

The `caddy` role is already converged from step 4, so this run re-applies it and adds the DNS, tunnel, NUT, Netdata and Fluent Bit roles.

- [ ] `systemctl is-active cloudflared` → `active`; `journalctl -u cloudflared | grep -i 'connection.*registered'`
- [ ] Zero Trust → Tunnels → the **`edge`** tunnel → Connectors shows `edge` **Active**
- [ ] The edge Caddy reaches the lab origin: `curl -s -H 'Host: cloud5.ovh' http://127.0.0.1:80` → `lab — …` — a real 200, not the 502 an empty origin would give, because §3 is already done

Prove the new tunnel end-to-end while production DNS still points at cloudlab: add a hostname to the **`edge`** tunnel (`edge-check.cloud5.ovh` → `http://127.0.0.1:80`) and a proxied `edge-check` CNAME to `<new-uuid>.cfargotunnel.com`, then

```bash
curl -sI https://edge-check.cloud5.ovh    # 200, body `lab — cloud5.ovh`
```

- [ ] The check hostname answers 200 through the new tunnel, and `https://cloud5.ovh` is still served by cloudlab

### 7.3 Cut the DNS over — and keep the old tunnel for rollback

1. Repoint `cloud5.ovh` and `*.cloud5.ovh` from `<old-uuid>.cfargotunnel.com` to `<new-uuid>.cfargotunnel.com` (the apex is a flattened CNAME, as it is today).
2. Delete the temporary `edge-check` record and its hostname on the new tunnel.
3. Verify from the internet: `curl -sI https://cloud5.ovh` → 200 (`lab — …` body), `https://portainer.cloud5.ovh`, `https://homelab-oc.cloud5.ovh/global/health` (basic auth), `https://zot.cloud5.ovh/v2/` → 401. The edge Caddy access log shows the proxied requests; the lab origin Caddy logs the `Host`-routed hops.

DNS propagation is the only gap, and cloudlab's tunnel stays up (with its containers) until step 8 — so rollback is a second DNS flip, not a rebuild.

## 8. Teardown on cloudlab

**Only after step 7.3 is verified**, not before: until then cloudlab's containers and volumes are the rollback target, and it is the copy that makes step 8 real rather than theoretical.

- [ ] `cd /opt/docker && sudo docker compose down --volumes` on cloudlab — `--volumes` is required: `down` alone leaves the named `portainer_data` volume behind. Then confirm nothing survived: `docker ps -a` and `docker volume ls` show no stack leftovers.
- [ ] **Remove the OpenCode host tree by hand — `--volumes` does not touch it.** `/var/lib/opencode` is a bind mount, not a named volume, so it is still there after the step above. Only delete it once §6.5 is signed off and the archive on `lab` has been verified:
  ```sh
  sudo rm -rf /var/lib/opencode
  sudo test -d /var/lib/opencode && echo 'STILL THERE' || echo 'gone'   # expect: gone
  ```
  Leaving it would be the worst of both worlds — the runbook says the state moved, while a full 3.2 GB copy lingers on a VPS that is being decommissioned.
- [ ] Once the public hostnames have answered from `edge` for a day and nothing needed flipping back: delete cloudlab's tunnel in Zero Trust and stop its `cloudflared` service — the old tunnel is dead weight and its leaked connector would keep trying
- [ ] cloudlab keeps its base (`playbook.yml`: common → security → ca_trust → azure_arc → docker_host) and Arc enrolment — **decommission of the VPS is a separate step** (ADR 13, #44). It serves no public traffic from here on. The `cloudlab-vps-key-priv` secret and its `scripts/Import-HomelabCloudlabKey.ps1` loader retire **with that decommission**, not here: until the VPS is gone, the fleet key is what opens it (§Prerequisites) and the loader is only dead weight, not a security gap.

## 9. Post-migration state

- Workload rows in `docs/overview.md` show `lab` (stack) and `edge` (tunnel + public Caddy zone); the lab origin hop is ADR 34's temporary exception (edge→lab :8080, edge-IP-only DOCKER-USER rule).
- Routing splits on ownership: `edge` owns **zones and TLS** (`*.internal` from step-ca, the public zone on loopback), the stack's own Caddy owns **service routing** inside the workload. Migrating the stack therefore reads as one upstream IP in `caddy_workload_sites` — nothing else on `edge` names a lab service.
- Fluent Bit on `lab` ships Docker json-file logs (`fluentbit_collect_docker: true`); `edge` ships journald logs of `cloudflared.service` — both flow to VictoriaLogs.
- OpenCode is reachable on `<instance>-oc.internal`; the name space is unchanged by this migration.

---

## Rollback

Not a step — an escape hatch, used only if a check fails. Kept out of the numbering because the run either completes or is undone; there is no point at which you "do" rollback.

- **Pilot (step 2):** `sudo docker compose down` in `/opt/docker` on `lab` and remove the `portainer_data` volume — nothing left cloudlab in this step, so there is nothing to undo there.
- **Stack (steps 3–5):** `sudo docker compose down` in `/opt/docker` on `lab`. Zot and the caches rebuild from step 5; Portainer's volume is the only thing worth removing explicitly.
- **OpenCode (step 6):** the copy is read-only on cloudlab — `sudo docker start` the three instances and they resume as before. On `lab`, `docker compose down` in `/etc/opencode/ingress` plus the instance containers, then `sudo rm -rf /var/lib/opencode` — the restore in §6.5 wrote over the host tree, and unlike a named volume it is not cleaned up by `compose down --volumes`.
- **Public plane (step 7):** repoint the two CNAMEs back to `<old-uuid>.cfargotunnel.com` — cloudlab's tunnel and containers are still running until step 8, so this is a DNS edit, not a rebuild. Only after step 8's tunnel deletion does rollback need the old tunnel recreated.
- **IaC:** revert the merge of this branch.

## Related

- [#44 — Migrate the Docker workload stack from cloudlab to lab as-is (this runbook)](https://github.com/jaroslaw-bagnicki/Homelab/issues/44) · [#199 — Kubernetes on lab: research/design from scratch](https://github.com/jaroslaw-bagnicki/Homelab/issues/199) · [#81 — move public ingress to edge](https://github.com/jaroslaw-bagnicki/Homelab/issues/81)
- [ADR 24 (2026-11-14 amendment) — Remote access: Cloudflare Tunnel on edge](../decisions/24-edge-ingress-appliance.md) · [ADR 22 — k3s + Arc](../decisions/22-k3s-arc-homelab.md) · [ADR 19 — tunnel HTTP origin](../decisions/19-cloudflare-tunnel-http-origin.md) · [ADR 34 — LAN TLS only](../decisions/34-lan-tls-only.md) · [ADR 37 — LAN name space `.internal`](../decisions/37-lan-name-space-internal.md)
- [ADR 49 — 3‑2‑1 backup strategy](../decisions/49-backup-3-2-1-strategy.md) · [ADR 50 — Backblaze B2 off-site](../decisions/50-backblaze-b2-offsite-backup.md) · [runbook 48 — FreeIPA backup, the same NAS-share gap](48-freeipa-backup-restore.md)
- [Runbook 16 — docker_services role](16-docker-services-ansible-role.md) · [Runbook 17 — OpenCode on lab](17-deploy-opencode-on-lab.md) · [Runbook 20 — Zot](20-deploy-zot.md) · [Runbook 24 — edge appliance](24-edge-appliance.md)
