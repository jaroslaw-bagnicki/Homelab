# Ansible

Configuration management for the Homelab Ubuntu hosts — the `cloudlab` Contabo VPS and the physical `lab` M910q server. Ansible handles **pre-Arc** host provisioning (OS hardening, base tools, Docker, Arc agent install), while Azure Arc + Bicep handle **post-Arc** cloud management (monitoring, extensions, policies).

> **Control node per host.** `cloudlab` is managed from this dev container (see the `fleet-connect` skill); `lab`, `pve1`, `pve2`, `edge`, `nas`, and `vtstack` live on the home LAN and are only reachable from a workstation on `192.168.2.0/24` — run their playbooks there (runbooks 24/25/28/32/33/42).

## Quickstart

```powershell
# Full VPS setup (from scratch)
ansible-playbook ansible/playbooks/playbook.yml

# Arc enrolment only (if host is already hardened)
ansible-playbook ansible/playbooks/playbook-arc.yml

# Lab M910q base provision (from a LAN workstation, runbook 25)
ansible-playbook ansible/playbooks/playbook-lab.yml

# Edge Wyse 3040 base provision (from a LAN workstation, runbook 24)
ansible-playbook ansible/playbooks/playbook-edge.yml

# pve1 Wyse 5070 Proxmox host base provision (from a LAN workstation, runbook 28)
ansible-playbook ansible/playbooks/playbook-pve1.yml

# pve2 OptiPlex 7050 Proxmox host base provision (from a LAN workstation, runbook 42)
ansible-playbook ansible/playbooks/playbook-pve2.yml

# nas Beetle M-III OMV NAS base provision (from a LAN workstation, runbook 32)
ansible-playbook ansible/playbooks/playbook-nas.yml

# Netdata only — all four LAN nodes (targeted re-apply, runbook 31)
ansible-playbook ansible/playbooks/playbook-netdata.yml

# vtstack Victoria stack guest base provision (from a LAN workstation, runbook 33)
ansible-playbook ansible/playbooks/playbook-logs.yml

# router OPNsense onboarding over its REST API (from a LAN workstation, runbook 45 §13)
ansible-playbook ansible/playbooks/playbook-router.yml

# ca private CA guest base provision (from a LAN workstation, runbook 35)
ansible-playbook ansible/playbooks/playbook-ca.yml

# ipa FreeIPA server VM base provision (from a LAN workstation, runbook 41)
ansible-playbook ansible/playbooks/playbook-ipa.yml

# OpenCode per-project workload (decoupled recipe) — ♻️ co-supported per ADR 53
ansible-playbook ansible/workloads/opencode/opencode-playbook.yml

# step-ca private CA workload (decoupled recipe, runbook 35)
ansible-playbook ansible/workloads/step-ca/step-ca-playbook.yml

# FreeIPA server workload (decoupled recipe, runbook 41)
ansible-playbook ansible/workloads/freeipa/freeipa-server-playbook.yml
```

## Structure

| Path | Purpose |
|---|---|
| `inventory.ini` | Target hosts (`cloudlab` → `173.249.27.13`, `lab` → `192.168.2.200`) |
| `ansible.cfg` | Inventory path, role path, SSH options |
| `requirements.yml` | Required Ansible Galaxy collections (`ansible.posix`, `community.docker`, `community.general`, `azure.azcollection`) |
| `playbooks/playbook.yml` | Base provision: common → security → ca_trust → azure_arc → docker_host (`docker_services` moved to `playbook-lab.yml` — runbook 47; `cloudlab` keeps the fleet key and SSH CA is disabled) |
| `playbooks/playbook-arc.yml` | Arc enrolment only (for already-configured hosts) |
| `playbooks/playbook-lab.yml` | M910q base provision: common → ca_trust → security → docker_host → docker_services → azure_arc → nut_client → netdata → fluentbit (`docker_services` runs here since the cloudlab → lab migration — runbook 47) |
| `playbooks/playbook-edge.yml` | Wyse 3040 edge base provision: common → ca_trust → security → corosync_qnetd → edge_host → technitium → caddy → cloudflared → nut_client → netdata → fluentbit (bare-metal, no Docker/Arc — ADR 24; `cloudflared` = public tunnel, ADR 24 (2026-11-14 amendment)) |
| `playbooks/playbook-technitium.yml` | Targeted: the `technitium` role only — DNS server and host resolver (runbook 37) |
| `playbooks/playbook-caddy.yml` | Targeted: the `caddy` role only — LAN reverse proxy and ACME (runbook 37) |
| `playbooks/playbook-ca-trust.yml` | Targeted: the `ca_trust` role only — fleet CA root and SSH CA public keys, `ca` excluded (runbooks 39/40) |
| `playbooks/playbook-security.yml` | Targeted: `ca_trust` + `security` only — SSH certificate trust and host hardening across the whole fleet in one play, so `forks` parallelises it; `router` and `ipa` excluded (runbook 40) |
| `playbooks/playbook-netdata.yml` | Targeted: the `netdata` role only — parent + children on all five LAN nodes (runbook 31) |
| `playbooks/playbook-pve1.yml` | Wyse 5070 Proxmox host base provision: common → ca_trust → security → proxmox_cluster → nut_server → nut_client → netdata → fluentbit (UFW LAN allow for SSH + NUT 3493 + Proxmox UI 8006 + Netdata dashboard 19999 / streaming 19996, both TLS-only) |
| `playbooks/playbook-pve2.yml` | OptiPlex 7050 Proxmox host base provision: common → ca_trust → security → proxmox_cluster → nut_client → netdata → fluentbit (UFW LAN allow for SSH + Proxmox UI 8006; Netdata child streaming to `pve1`) |
| `playbooks/playbook-nas.yml` | Beetle M-III OMV NAS base provision: common → ca_trust → security → nut_client → netdata → fluentbit (UFW LAN allow for SSH + OMV web `443`, `80` denied per ADR 34; Netdata child streaming to `pve1`) |
| `playbooks/playbook-logs.yml` | Victoria stack guest (`vtstack`, LXC 214) base provision: common → ca_trust → security → docker_host → fluentbit (Docker from the official repo, Debian) |
| `playbooks/playbook-router.yml` | OPNsense router (`router`) onboarding **over its REST API** (`oxlorg.opnsense`): install the `os-netdata` plugin + configure the syslog-ng → VictoriaLogs destination — a FreeBSD per-OS exception, no `common`/`security`/`netdata`/`fluentbit` (runbook 45 §13) |
| `playbooks/playbook-ca.yml` | Private CA guest (`ca`, LXC 215) base provision: common → security → fluentbit (Debian LXC on `pve1`, no Docker; rerun after the CA starts so the host certificate and SSH CA trust are applied) |
| `playbooks/playbook-ipa.yml` | FreeIPA server VM (`ipa`, VM 250) base provision: ipa_host — RHEL-family hostname/FQDN, chrony, firewalld, fleet key, fleet resolver (runbook 41) |
| `workloads/` | Self-contained workload recipes — playbook entrypoint, role recipes, ansible-side README, all co-located per workload |
| `workloads/opencode/` | OpenCode per-project server workload — ♻️ co-supported per [ADR 53](../docs/decisions/53-adopt-mistral-vibe.md) (see [README](workloads/opencode/README.md)) |
| `workloads/step-ca/` | Private CA — `step-ca` native service on the `ca` guest, TPM-bound intermediate and SSH CA keys (see [README](workloads/step-ca/README.md)) |
| `workloads/freeipa/` | FreeIPA server — external-ca install, `admin`, M1 verification (see [README](workloads/freeipa/README.md)) |
| `roles/` | Base shared roles — see the [roles index](roles/README.md) |

## Workloads

Each workload in `ansible/workloads/<workload>/` is a self-contained recipe that can run independently of the base playbook (after base setup has been applied). See [`docs/workloads.md`](../docs/workloads.md) for the index and convention rules.

Currently: [OpenCode](workloads/opencode/README.md) — per-project OpenCode server instances on `lab` (♻️ co-supported, ADR 53); [VictoriaLogs](workloads/victorialogs/README.md) — the Tier B log store on the `vtstack` guest; [step-ca](workloads/step-ca/README.md) — the private CA on the `ca` guest; [FreeIPA](workloads/freeipa/README.md) — the Linux domain on the `ipa` VM.

## Roles

Base shared roles live in [`roles/`](roles/README.md). The [roles index](roles/README.md) lists every role with what it does and which playbooks apply it; each role's own README covers its purpose, file layout and parameters.

## Playbooks

| Playbook | Roles | When to use |
|---|---|---|
| `playbook.yml` | common → security → ca_trust → azure_arc → docker_host | First-time VPS provision after initial SSH hardening; `cloudlab` keeps the fleet key and SSH CA is disabled; the Docker workload stack moved to `lab` (runbook 47) — see [runbook 10](../docs/runbooks/10-vps-playground.md) |
| `playbook-arc.yml` | azure_arc | Adding Arc to an already-configured host |
| `playbook-lab.yml` | common → ca_trust → security → docker_host → docker_services → azure_arc → nut_client → netdata → fluentbit | M910q base provision after the 24.04 reinstall (see [runbook 25](../docs/runbooks/25-m910q-os-refresh.md)); hosts the Docker workload stack migrated from cloudlab (runbook 47) |
| `playbook-edge.yml` | common → ca_trust → security → corosync_qnetd → edge_host → technitium → caddy → cloudflared → nut_client → netdata → fluentbit | Wyse 3040 edge base provision + public tunnel (see [runbook 24](../docs/runbooks/24-edge-appliance.md), [ADR 24 (2026-11-14 amendment)](../docs/decisions/24-edge-ingress-appliance.md)) |
| `playbook-technitium.yml` | technitium | Re-apply only the DNS server and host resolver on `edge` (see [runbook 37](../docs/runbooks/37-deploy-internal-access-stack.md)) |
| `playbook-caddy.yml` | caddy | Re-apply only the reverse proxy and its sites on `edge` (see [runbook 37](../docs/runbooks/37-deploy-internal-access-stack.md)) |
| `playbook-netdata.yml` | netdata | Re-apply only Netdata on `pve1`, `pve2`, `lab`, `nas`, `edge` (see [runbook 31](../docs/runbooks/31-deploy-netdata.md)) |
| `playbook-security.yml` | ca_trust → security | Re-apply only the SSH certificate trust and host hardening across the fleet — one play, so `forks` parallelises it (see [runbook 40](../docs/runbooks/40-deploy-ssh-certificates.md)) |
| `playbook-pve1.yml` | common → ca_trust → security → proxmox_cluster → nut_server → nut_client → netdata → fluentbit | Wyse 5070 Proxmox host base provision + NUT server + Netdata Parent (see [runbook 28](../docs/runbooks/28-pve1-proxmox-node.md) / [runbook 29](../docs/runbooks/29-nut-ups-shutdown.md) / [runbook 31](../docs/runbooks/31-deploy-netdata.md)) |
| `playbook-pve2.yml` | common → ca_trust → security → proxmox_cluster → nut_client → netdata → fluentbit | OptiPlex 7050 Proxmox host base provision — Netdata child, NUT secondary (see [runbook 42](../docs/runbooks/42-pve2-proxmox-node.md)) |
| `playbook-nas.yml` | common → ca_trust → security → nut_client → netdata → fluentbit | Beetle M-III OMV NAS base provision + Netdata child (see [runbook 32](../docs/runbooks/32-beetle-m3-omv-setup.md)) |
| `playbook-logs.yml` | common → ca_trust → security → docker_host → fluentbit | Victoria stack guest (`vtstack`, LXC 214) base provision — Debian 13 LXC on `pve1` (see [runbook 33](../docs/runbooks/33-deploy-victorialogs.md)) |
| `playbook-router.yml` | opnsense (REST API — `connection: local`, `gather_facts: false`) | OPNsense router onboarding — `os-netdata` plugin + syslog-ng destination (see [runbook 45](../docs/runbooks/45-deploy-opnsense.md) §13); a FreeBSD per-OS exception |
| `playbook-ca.yml` | common → security → fluentbit | Private CA guest (`ca`, LXC 215) base provision — Debian 13 LXC on `pve1`; rerun after the CA starts for the host certificate (see [runbook 35](../docs/runbooks/35-deploy-step-ca.md) / [runbook 40](../docs/runbooks/40-deploy-ssh-certificates.md)) |
| `playbook-ipa.yml` | ipa_host | FreeIPA server VM (`ipa`, VM 250) base provision — RHEL-family hostname/FQDN, chrony, firewalld, fleet key, fleet resolver (see [runbook 41](../docs/runbooks/41-deploy-freeipa-server.md)) |
| `workloads/opencode/opencode-playbook.yml` | docker_opencode_ingress → docker_opencode_instances | Deploy the OpenCode per-project server workload on `lab` (♻️ co-supported, ADR 53 — see [runbook 17](../docs/runbooks/17-deploy-opencode-on-lab.md)) |
| `workloads/step-ca/step-ca-playbook.yml` | step_ca | Deploy the private CA (`step-ca`) with a TPM-bound intermediate and SSH CA (see [runbook 35](../docs/runbooks/35-deploy-step-ca.md) / [runbook 36](../docs/runbooks/36-private-ca-init.md) / [runbook 40](../docs/runbooks/40-deploy-ssh-certificates.md)) |
| `workloads/freeipa/freeipa-server-playbook.yml` | freeipa_server | Install the FreeIPA server with an external CA (see [runbook 41](../docs/runbooks/41-deploy-freeipa-server.md)) |

## Inventory

```ini
[vps]
cloudlab ansible_host=173.249.27.13 ansible_user=fleetadm

[physical]
lab ansible_host=192.168.2.200 ansible_user=fleetadm
pve1 ansible_host=192.168.2.201 ansible_user=fleetadm
pve2 ansible_host=192.168.2.202 ansible_user=fleetadm
edge ansible_host=192.168.2.240 ansible_user=fleetadm
nas ansible_host=192.168.2.209 ansible_user=fleetadm

[proxmox_guests]
vtstack ansible_host=192.168.2.214 ansible_user=fleetadm
ca ansible_host=192.168.2.215 ansible_user=fleetadm
ipa ansible_host=192.168.2.250 ansible_user=fleetadm

[network]
# OPNsense router — managed over its REST API (connection: local), never SSH.
router ansible_host=192.168.2.1
```

All hosts use the generic **`fleetadm`** operator account (key-only SSH, no password). The hostnames must resolve on the control machine — add `cloudlab`, `lab`, `pve1`, `pve2`, `edge`, `nas`, `vtstack`, `ca`, and `ipa` to the hosts file (or the equivalent). `lab`, `pve1`, `pve2`, `edge`, `nas`, `vtstack`, `ca`, and `ipa` live on the home LAN and are only reachable from a workstation on `192.168.2.0/24` — run their playbooks there (runbook 25 / runbook 24 / runbook 28 / runbook 32 / runbook 33 / runbook 35 / runbook 41 / runbook 42).

> **`router` is the exception.** It is a **FreeBSD/OPNsense** appliance, managed over its **REST API** — `playbook-router.yml` uses `connection: local` and the `oxlorg.opnsense` collection with an API key/secret from Key Vault, so there is **no `fleetadm`, no SSH, no sudo** and the Linux roles do not apply ([ADR 10](../docs/decisions/10-ansible-host-config.md) supplement · [runbook 45](../docs/runbooks/45-deploy-opnsense.md) §13).

### Agent account pattern (`fleetadm`)

`fleetadm` is a dedicated, non-interactive fleet administration account, not a human login:

- **Key-only login** — SSH public key, no password. The **fleet key** (`fleetadm@homelab`, ADR 28) is the break-glass credential: the breaking-glass account installs it into `fleetadm` at bootstrap (runbooks 24/25), and the `common` role re-arms it on every host (restrictive `key_options`: no port/agent forwarding, no X11); its private key lives in `homelab-bysxdb-kv/fleetadm-key-priv` and is imported on demand for 1 h by `scripts/Import-HomelabFleetKey.ps1`. Daily automation and AI tooling authenticate with a short-lived `automation` / `agent-ai` **certificate** from step-ca instead — `profile.ps1` loads no identity at all, so an Ansible run fails closed until one is loaded ([ADR 41](../docs/decisions/41-ssh-certificates-step-ca.md)).
- **`NOPASSWD` sudo** (or a scoped sudoers rule) — required for Ansible `become: true`.
- **`docker_users: []` on both hosts** — deliberately *not* in the `docker` group. The `docker` group is passwordless root-equivalent via the daemon socket, and Ansible reaches Docker through `become` anyway; a compromised agent key must not also grant instant root. Interactive `docker` commands on a host are run via `sudo`.

---

**References:**
- [Research 13: Ansible Adoption](../docs/research/13-ansible-adoption.md)
- [ADR 10: Ansible Host Config](../docs/decisions/10-ansible-host-config.md)
- [Runbook 10: VPS Playground](../docs/runbooks/10-vps-playground.md)
- [docs/workloads.md — Workload recipes index](../docs/workloads.md)
