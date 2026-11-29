# OpenCode Server Instances on lab

> ♻️ **Co-supported 2026-11-29** (dormant between 2026-11-21 and the reinstatement) — OpenCode is a co-supported agent per [ADR 53](../decisions/53-adopt-mistral-vibe.md)'s amendment. All three instances (`homelab`, `prospera`, `test`) now run on **`lab`**, reachable at `<instance>-oc.internal`; do not deploy new instances until [idea 22](../ideas/22-validate-opencode-2.md) settles the OpenCode 2.0 boundary.

> Runbook for the `ansible/workloads/opencode/` workload — per-project OpenCode server instances on `lab` (migrated from cloudlab as-is — [runbook 47](47-migrate-cloudlab-docker-to-lab.md)). Workload description, capabilities, services, host layout, secret handling, and idempotency live in [the workload README](../../ansible/workloads/opencode/README.md). This runbook covers the operational steps: prerequisites, secret provisioning, deploy invocation, verification, and CF Tunnel prerequisites.

> **Note:** `example.com` is a placeholder domain used in this runbook for documentation purposes. Replace with the actual domain when following these steps for a real deployment.

## Prerequisites

- [ ] Runbooks [1](01-init.md), [2](02-docker.md), [4](04-caddy.md), [5](05-cloudflare-tunnel.md), [10](10-vps-playground.md), [16](16-docker-services-ansible-role.md) completed.
- [ ] Ansible collections installed: `community.docker`, `community.general`, `azure.azcollection` (`ansible-galaxy collection install -r ansible/requirements.yml`).
- [ ] `homelab-bysxdb-kv` Key Vault accessible from the Ansible controller identity, with secrets for each instance (see workload README §Secrets).
- [ ] SSH access to `lab` via `ansible_user: fleetadm` from a LAN workstation on `192.168.2.0/24`.
- [ ] Cloudflare Tunnel `*.<domain>` → `http://127.0.0.1:80` on the **edge** connector configured (ADR 24 (2026-11-14 amendment); the `lab` Caddy is only the `192.168.2.200:8080` origin) — see [ADR 19](../decisions/19-cloudflare-tunnel-http-origin.md) and [runbook 47](47-migrate-cloudlab-docker-to-lab.md) §4.

## 1. Provision secrets

Before the first playbook run, provision the per-instance passwords in Key Vault:

```powershell
$vault = "homelab-bysxdb-kv"
function New-OpencodePassword { [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(16)).TrimEnd('=') }

Set-AzKeyVaultSecret -VaultName $vault -Name "opencode-homelab-server-password"  -SecretValue (ConvertTo-SecureString -AsPlainText (New-OpencodePassword) -Force) | Out-Null
Set-AzKeyVaultSecret -VaultName $vault -Name "opencode-prospera-server-password" -SecretValue (ConvertTo-SecureString -AsPlainText (New-OpencodePassword) -Force) | Out-Null
```

Naming convention: one secret per instance, named `opencode-<instance-name>-server-password` (matches the role's `opencode_password_secret_template`).

## 2. Deploy

The OpenCode workload is **decoupled** from the main playbook. Run two steps:

```bash
ansible-playbook ansible/playbooks/playbook-lab.yml                 # base setup (incl. docker_services)
ansible-playbook ansible/workloads/opencode/opencode-playbook.yml  # OpenCode workload
```

`opencode_net` is self-declared independently in two places:

1. `ansible/roles/docker_services/tasks/main.yml` — `docker_services_networks` loop, run by `playbook-lab.yml`.
2. `ansible/workloads/opencode/docker_opencode_ingress/tasks/main.yml` — `community.docker.docker_network` task.

Both declarations are idempotent. First writer wins; the second is a no-op. The network survives both playbook runs.

The OpenCode workload playbook itself has no pre_tasks and targets `hosts: lab`. The two co-located roles (`docker_opencode_ingress`, `docker_opencode_instances`) handle their own network and KV requirements.

The deploy workflow is `bash` shell commands on a LAN workstation with `ansible-playbook` installed. Running against `lab`, the two-step order produces an idempotent deployment: running the workload twice without changes reports `changed=0`.

## 3. Verification Checklist

- [ ] External network exists: `docker network ls` → `opencode_net`
- [ ] `caddy-opencode` is up: `docker ps --filter name=caddy-opencode` → status `Up`
- [ ] `caddy` has `opencode_net` attached: `docker inspect caddy | jq '.[0].NetworkSettings.Networks | keys'` → includes `opencode_net`
- [ ] Each instance is up: `docker ps --filter name=opencode-` → status `Up` for both `opencode-homelab` and `opencode-prospera`
- [ ] Local debug: `curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8090` → `404` (no subdomain via localhost)
- [ ] Internal reverse proxy: `docker exec caddy-opencode wget -qO- http://opencode-homelab:4096/global/health` → `{"healthy":true,...}`
- [ ] Internal reverse proxy: `docker exec caddy-opencode wget -qO- http://opencode-prospera:4096/global/health` → `{"healthy":true,...}`
- [ ] No host Docker socket mounted: `docker inspect opencode-homelab | jq '.[0].HostConfig.Binds'` → empty array
- [ ] Per-instance dirs owned by container user: `ls -ld /var/lib/opencode/instances/*/{data,state,config,workspace}` (should be writable for the container process)
- [ ] Via Cloudflare Tunnel: `curl -u opencode:$PASSWORD https://homelab-oc.example.com/global/health` → `{"healthy":true,...}`
- [ ] Via Cloudflare Tunnel: same check against `https://prospera-oc.example.com/global/health`

The `example.com` literal in this runbook is a placeholder; the `opencode_public_domain` Ansible var (in `host_vars/lab.yml`) controls the deployed domain. The `oc` suffix is hardcoded in the Caddyfile template.

## 4. Cloudflare Tunnel DNS prerequisites

The CF tunnel wildcard entry must cover `*.<domain>` (see [ADR 19](../decisions/19-cloudflare-tunnel-http-origin.md)) and point to `http://127.0.0.1:80` on the **edge** connector (ADR 24 (2026-11-14 amendment)) — the edge Caddy proxies to the lab origin `192.168.2.200:8080`, which routes `*-oc.<domain>` to `caddy-opencode`. Public hostname entries in the Cloudflare Zero Trust dashboard are not required when the tunnel uses a wildcard rule. If the existing tunnel entry is the apex only, add `*.<domain>` to route agent subdomains through the same tunnel.

---

## Next Steps

- **Provision a new instance** — see [runbook 18](18-provision-opencode-instance.md)
- **Backup strategy** for `/var/lib/opencode/instances/<name>/` — follow-up issue (single `restic` snapshot covers all four data dirs per instance)
- **Docker AI Sandboxes (`sbx`)** evaluation once KVM availability on Cloudlab is confirmed (per [Research 21](../research/21-opencode-sandboxed-homelab-architecture.md) open question #4)
- Add Cloudflare Access or Caddy basic-auth layered on top of OpenCode's built-in auth if multi-user access becomes a requirement

---

## Related

- [Workload README — OpenCode](../../ansible/workloads/opencode/README.md)
- [ADR 18 — Host OpenCode Server Instances on Homelab](../decisions/18-opencode-sandbox.md)
- [ADR 19 — Cloudflare Tunnel HTTP origin with Caddy reverse proxy](../decisions/19-cloudflare-tunnel-http-origin.md)
- [ADR 20 — Caddy as Single Routing Layer on Cloudlab](../decisions/20-caddy-single-routing-layer.md)
- [Research 21 — OpenCode Sandboxed Architecture on Homelab](../research/21-opencode-sandboxed-homelab-architecture.md)
- [Research 22 — Infisical vs Azure Key Vault](../research/22-infisical-for-homelab-secret-management.md)
- [Runbook 16 — Docker Services Ansible Role](16-docker-services-ansible-role.md)
- [Runbook 18 — Provision a New OpenCode Instance](18-provision-opencode-instance.md)
- [#30 — Implement server-hosted OpenCode instances on Cloudlab](https://github.com/jaroslaw-bagnicki/Homelab/issues/30)
