# Homelab at a Glance

High-level view of the current homelab: nodes and workloads. For the full per-node  
hardware detail see [Hardware Inventory](hardware.md); for change history see  
[CHANGELOG](../CHANGELOG.md); for step-by-step setup see the [Runbooks](runbooks/README.md).

**Status legend**: ✅ running · 🔨 in progress · 📋 planned · 🧠 idea · 💤 standby (retained, powered off) · 🪦 retired

## Nodes

| Node | Role | Hardware / OS | Hostname | IP | Status |
|---|---|---|---|---|---|
| **Lab** | main workload host (Docker → k3s) | Lenovo M910q Tiny · Ubuntu 24.04 LTS · Azure Arc | `lab` | `192.168.2.200` | 🔨 |
| **OMV NAS** | emergency NAS — powered-off cold standby (OMV retained as the fallback) | HP ProLiant ML110 G5 · OMV 8.3 | `omv` | `192.168.2.210` → re-address to `20x` before next boot ([ADR 31](decisions/31-static-address-scheme.md)) | 💤 |
| **Beetle NAS** | backup target (successor to ML110) | Wincor Beetle M-III · OMV 8.5 | `nas` | `192.168.2.209` | 🔨 |
| **Edge Ingress** | LAN DNS + reverse proxy + cluster QDevice arbitrator (public ingress held) | Dell Wyse 3040 · Debian 13 minimal | `edge` | `192.168.2.240` | ✅ |
| **Proxmox VE** | virtualisation host — smart-home + always-on services | Dell Wyse 5070 · Proxmox VE 9.2.26 | `pve1` | `192.168.2.201` · guests `.210`–`.212`, `.214`–`.215` | ✅ |
| **Proxmox VE (second node)** | second virtualisation host — `homelab` cluster member with the `edge` QDevice | Dell OptiPlex 7050 MFF · Proxmox VE 9.2.26 | `pve2` | `192.168.2.202` · guests `.250`–`.254` | ✅ |
| **LLM server** | local LLM inference | Minisforum X1 Lite | — | TBD | 🧠 |
| **Cloudlab VPS** | 🪦 former Docker workload host — stack migrated to `lab`, host torn down 2026-11-29 ([runbook 47](runbooks/47-migrate-cloudlab-docker-to-lab.md)); **decommission planned, no new workloads** | Contabo VPS 10 · Ubuntu 24.04 | `cloudlab` | `173.249.27.13` | 🪦 |

### Guests on the `pve1` node

| Guest | Workload | Hostname | Address | Status |
|---|---|---|---|---|
| VM 210 | Home Assistant OS | — | `.210` | 📋 |
| LXC 211 | Mosquitto | — | `.211` | 📋 |
| LXC 212 | Zigbee2MQTT | — | `.212` | 📋 |
| LXC 213 | NUT server — retired, moved host-native to `pve1` | `nut` | `.213` | 🪦 |
| LXC 214 | VictoriaLogs log store | `vtstack` | `.214` | ✅ |
| LXC 215 | Private CA (`step-ca`) | `ca` | `.215` | ✅ |

### Guests on the `pve2` node

| Guest | Workload | Hostname | Address | Status |
|---|---|---|---|---|
| VM 250 | FreeIPA Linux domain (AlmaLinux 9) — the lab's first VM | `ipa` | `.250` | ✅ |

The NUT server now runs **host-native on `pve1`** ([ADR 39](decisions/39-nut-host-native.md)); LXC 213 is retired and `.213` is free. **VM 250 `ipa` is the lab's first VM** — `pve1` has only ever run containers, and its `/etc/pve/qemu-server/` was empty before this work. It sits on `pve2` because `pve1`'s memory is committed to the Home Assistant guests, which the Zigbee coordinator pins there ([ADR 43](decisions/43-freeipa-domain-realm.md) amendment). `pve2`'s guest block is `25x` (`.250–.254`). `pve1` and `pve2` form the two-node **`homelab`** cluster with a QDevice on `edge` ([ADR 47](decisions/47-second-proxmox-node-cluster-qdevice.md)).

Addresses follow the static scheme ([ADR 31](decisions/31-static-address-scheme.md)); node hostnames name the host role ([ADR 33](decisions/33-fleet-node-hostnames.md)); the workload platform is migrating to k3s ([ADR 22](decisions/22-k3s-arc-homelab.md)).

## Workloads

Current state — what's running or in progress. Planned work is under [What's Next](#whats-next).

| Workload | Runs on | Purpose | Refs | Status |
|---|---|---|---|---|
| **Portainer CE** | `lab` | Docker GUI | [runbook 16](runbooks/16-docker-services-ansible-role.md) | ✅ |
| **Caddy** | `edge` (public + `*.internal` zones) · `lab` (Docker origin) | one Caddy on `edge` with two zones (ADR 24 (2026-11-14 amendment)); lab origin reached on `:8080` | [ADR 20](decisions/20-caddy-single-routing-layer.md) · [ADR 24 (2026-11-14 amendment)](decisions/24-edge-ingress-appliance.md) · [runbook 16](runbooks/16-docker-services-ansible-role.md) | ✅ |
| **cloudflared** | 🪦 `cloudlab` (stopped 2026-11-29) · `edge` (role ready, tunnel never created) | Cloudflare Tunnel public HTTPS (bare-metal service) — the cloudlab connector was the only one serving `cloud5.ovh`, and it stopped with the §7 teardown. **`cloud5.ovh` is offline**; the `edge` tunnel was never created (`cloudflared-tunnel-token-edge` absent from AKV). [Runbook 47](runbooks/47-migrate-cloudlab-docker-to-lab.md) §8 is the path back if a public plane is wanted again | [ADR 24 (2026-11-14 amendment)](decisions/24-edge-ingress-appliance.md) · [ADR 19](decisions/19-cloudflare-tunnel-http-origin.md) | 🪦 |
| **OpenCode instances** (`homelab`, `prospera`, `test`) | `lab` | per-project agentic dev servers — ♻️ co-supported again per the [ADR 53 2026-11-29 amendment](decisions/53-adopt-mistral-vibe.md) (Plan/Build mode split); no new instances until [idea 22](ideas/22-validate-opencode-plan-build.md) validates the boundary. Migrated off `cloudlab` 2026-11-29 with session history intact | [ADR 17](decisions/17-adopt-opencode.md) · [runbook 17](runbooks/17-deploy-opencode-on-lab.md) · [runbook 47](runbooks/47-migrate-cloudlab-docker-to-lab.md) | ✅ |
| **Zot** | `lab` | self-hosted OCI registry + pull-through cache | [runbook 20](runbooks/20-deploy-zot.md) | ✅ |
| **OpenMediaVault** | `omv` | network shares (SMB) + backup target — retained powered off as the emergency NAS ([idea 17](ideas/17-truenas-vs-omv-nas-os.md)) | [ADR 23](decisions/23-nas-on-ml110.md) | 💤 |
| **Netdata Parent** | `pve1` | Tier B central monitoring pane | [ADR 27](decisions/27-monitoring-strategy.md) · [runbook 31](runbooks/31-deploy-netdata.md) | ✅ |
| **UPS + NUT** | `pve1` (host-native NUT server) + `pve2`/`lab`/`edge`/`nas` clients | shared-rail power protection | [ADR 39](decisions/39-nut-host-native.md) · [runbook 29](runbooks/29-nut-ups-shutdown.md) · [runbook 30](runbooks/30-deploy-nut-clients.md) | ✅ |
| **VictoriaLogs** | `pve1` (LXC 214 `vtstack`) | Tier B log store | [ADR 35](decisions/35-log-store-victorialogs.md) · [runbook 33](runbooks/33-deploy-victorialogs.md) | ✅ |
| **Private CA** (`step-ca`) | `pve1` (LXC 215 `ca`) | fleet trust anchor — ACME issuance, intermediate sealed in the `pve1` TPM | [ADR 38](decisions/38-private-ca-hierarchy-and-custody.md) · [runbook 35](runbooks/35-deploy-step-ca.md) | ✅ |
| **FreeIPA** | `pve2` (VM 250 `ipa` — M1 complete, M2 next) | Linux domain — Kerberos, LDAP, HBAC, central `sudo`; Dogtag issues only IPA's own certificates | [ADR 43](decisions/43-freeipa-domain-realm.md) · [runbook 41](runbooks/41-deploy-freeipa-server.md) | 🔨 |
| **Fluent Bit** | every LAN node (`pve1`, `pve2`, `edge`, `lab`, `nas`, `vtstack`) | Tier B log collector — ships journald + Docker logs to VictoriaLogs | [ADR 36](decisions/36-log-collector-fluentbit.md) · [runbook 34](runbooks/34-deploy-fluentbit.md) | ✅ |
| **Internal access stack** (Technitium DNS + Caddy) | `edge` | authoritative `internal.` DNS + LAN reverse proxy with short-lived `step-ca` leaves | [ADR 40](decisions/40-internal-dns-proxy-edge.md) · [runbook 37](runbooks/37-deploy-internal-access-stack.md) | ✅ |
| **Corosync QDevice** (`corosync-qnetd`) | `edge` | third vote for the two-node `homelab` cluster — TCP 5403 from `pve1`/`pve2` only | [ADR 47](decisions/47-second-proxmox-node-cluster-qdevice.md) · [runbook 43](runbooks/43-proxmox-cluster-qdevice.md) | ✅ |

## Observability

Two tiers, split by plane rather than by tool ([ADR 27](decisions/27-monitoring-strategy.md)) — Azure  
watches the **management plane**, the LAN watches the **real-time plane**. Where each signal is seen:

| Signal | Where you see it | Refs | Status |
|---|---|---|---|
| **Node metrics** | Netdata — centralized monitoring and alerting for every LAN node; 3-tier retention up to 1y | [ADR 27](decisions/27-monitoring-strategy.md) · [runbook 31](runbooks/31-deploy-netdata.md) | ✅ |
| **Cloud telemetry** | Azure Monitor — the Arc-enrolled nodes' metrics and inventory, beside the rest of Azure | [ADR 09](decisions/09-azure-monitor-via-arc.md) | ✅ |
| **Power state** | UPS charge, voltage, load and on-battery events charted in Netdata (`Remote Devices → UPS`) | [ADR 30](decisions/30-ups-nut-graceful-shutdown.md) · [runbook 31](runbooks/31-deploy-netdata.md) | ✅ |
| **Disk health** | Drive health and long self-test results for the NAS arrays, per drive | [research 32](research/32-wincor-beetle-m3-hardware-diagnostic.md) | ✅ |
| **Per-device energy** | Power draw per wall plug, charted in Grafana | [#73](https://github.com/jaroslaw-bagnicki/Homelab/issues/73) · [ADR 26](decisions/26-zigbee-energy-monitoring.md) | 📋 |
| **Logs** | VictoriaLogs — the fleet's logs searchable in one place on the `pve1` node, 30d retention | [#84](https://github.com/jaroslaw-bagnicki/Homelab/issues/84) · [ADR 36](decisions/36-log-collector-fluentbit.md) · [runbook 34](runbooks/34-deploy-fluentbit.md) · [runbook 33](runbooks/33-deploy-victorialogs.md) | ✅ |

**Why two tiers**: Arc sees only the nodes enrolled in it, and the Edge appliance and `pve1` are never
enrolled — so the management plane (policy, compliance, portal, heartbeat) can never show the whole  
fleet. Real-time metrics come from Netdata on **every** LAN node instead.

## What's Next

Planned and in-progress work only, listed in execution order. The backlog lives in  
[Issues](https://github.com/jaroslaw-bagnicki/Homelab/issues) and is pulled in here  
once it is ready to start — a row leaves the table with the PR that completes it.

**Effort**: ⭐ one session · ⭐⭐ a few sessions · ⭐⭐⭐ multi-week or hardware-gated

### In progress

| Item | Effort | Next step | Refs |
|---|---|---|---|
| **Docker workload migration cloudlab → `lab`** | ⭐⭐ | **Complete except the cancellation** — the whole stack (Portainer, origin Caddy, hello, Zot, three OpenCode instances with 82 sessions / 9 610 messages) runs on `lab` and answers at `*.internal`. `cloudlab` is torn down: no containers, volumes, images or host trees (37 G → 8.6 G). **`cloud5.ovh` is offline** — the cloudlab connector was the only one serving it. Next: **cancel the Contabo subscription** (manual, control panel), then tombstone `cloudlab` in the state docs and retire its key, inventory entry and `host_vars` | [#44](https://github.com/jaroslaw-bagnicki/Homelab/issues/44) · [ADR 24 (2026-11-14 amendment)](decisions/24-edge-ingress-appliance.md) · [ADR 22](decisions/22-k3s-arc-homelab.md) · [runbook 47](runbooks/47-migrate-cloudlab-docker-to-lab.md) |
| **Beetle NAS** | ⭐⭐⭐ | **Phase 1 done** — OMV 8.5 on `nas`, `md0` RAID1 clean + reboot-verified (a failed member was replaced 2026-10-17, [runbook 38](runbooks/38-nas-disk-replacement.md)), fleet-enrolled with the Netdata child and NUT secondary; next: create the share and move the backup target — the ML110 is **kept powered off as the OMV emergency NAS** instead of being retired, so `.210` stays reserved ([idea 17](ideas/17-truenas-vs-omv-nas-os.md)); Memtest86+ and the RTC coin cell stay deferred — [research 32](research/32-wincor-beetle-m3-hardware-diagnostic.md)) | [#98](https://github.com/jaroslaw-bagnicki/Homelab/issues/98) · [ADR 29](decisions/29-nas-backup-target-beetle-m3-omv.md) · [runbook 32](runbooks/32-beetle-m3-omv-setup.md) |
| **Home Assistant VM + LXCs** | ⭐⭐⭐ | VM 210 (HA OS) + LXC 211/212 (Mosquitto, Zigbee2MQTT) on the `pve1` node (the base from runbook 28), then point HA's NUT integration at `192.168.2.201` for UPS status + power-loss notifications | [#68](https://github.com/jaroslaw-bagnicki/Homelab/issues/68) · [#85](https://github.com/jaroslaw-bagnicki/Homelab/issues/85) · [ADR 25](decisions/25-home-assistant-thin-client.md) · [#122](https://github.com/jaroslaw-bagnicki/Homelab/issues/122) |
| **OPNsense router (Futro S930)** | ⭐⭐ | **ADR + runbook landed** — install OPNsense 26.7 (ZFS) on the 24 GB mSATA, build on a temporary LAN, then cut over the homelab LAN to `192.168.2.1/24` and onboard it over the REST API; next: run [runbook 45](runbooks/45-deploy-opnsense.md) §0–§12, then §13 | [#96](https://github.com/jaroslaw-bagnicki/Homelab/issues/96) · [ADR 48](decisions/48-lan-router-futro-s930.md) · [idea 07](ideas/07-opnsense-futro-s930.md) |


### Planned

| Item | Effort | Next step | Refs |
|---|---|---|---|
| **Guest storage `local-lvm` → `zfspool` on pve1/pve2** | ⭐⭐ | Pick pve2's pool shape ([research 52](research/52-optiplex7050-hardware-diagnostic.md)), create a same-ID `zfspool` on both nodes, `move-disk`/`move-volume` the guests, then enable `pvesr` replication — prerequisite for HA ([ADR 47](decisions/47-second-proxmox-node-cluster-qdevice.md)); NFS-instead-of-`local` file content rides with #187 | [#191](https://github.com/jaroslaw-bagnicki/Homelab/issues/191) · [ADR 47](decisions/47-second-proxmox-node-cluster-qdevice.md) · [runbook 43](runbooks/43-proxmox-cluster-qdevice.md) |
| **Power monitoring (Zigbee/Z2M)** | ⭐⭐ | Zigbee energy plugs → Prometheus, bootstrapped standalone on the M910q (ADR 26 — independent of Home Assistant) — sequenced **before** k3s | [#73](https://github.com/jaroslaw-bagnicki/Homelab/issues/73) · [ADR 26](decisions/26-zigbee-energy-monitoring.md) |
| **YUMI multiboot USB standard** | ⭐ | Author the YUMI ADR (number on landing) + manage-YUMI runbook; de-conflate the Ventoy references | [#107](https://github.com/jaroslaw-bagnicki/Homelab/issues/107) · [research 12](research/12-first-boot-setup.md) |
| **Private CA — proxy TLS issuance** | ⭐⭐ | **Running** — `step-ca` on LXC 215 `ca` serves ACME with a TPM-sealed intermediate, signed offline by a 10-year root ([35 deploy](runbooks/35-deploy-step-ca.md), [36 init/re-sign](runbooks/36-private-ca-init.md)); Caddy on `edge` issues 24 h leaves for `netdata.internal`, `dns.internal`, `logs.internal` and `proxmox.internal` ([runbook 37](runbooks/37-deploy-internal-access-stack.md)); root distributed to all six fleet nodes (`ca_trust`, 2026-10-17; `ca` excluded) and the LAN workstation trusts it ([runbook 39](runbooks/39-trust-private-ca.md)) — phones still to install; DNS is enforced fleet-wide by the `common` role and the served leaves are watched from `edge` ([runbook 37 §5](runbooks/37-deploy-internal-access-stack.md)); next: confirm Caddy's unattended renewal holds every leaf inside the 6 h alert threshold over several days | [#126](https://github.com/jaroslaw-bagnicki/Homelab/issues/126) · [#151](https://github.com/jaroslaw-bagnicki/Homelab/issues/151) · [ADR 38](decisions/38-private-ca-hierarchy-and-custody.md) |
| **External code review alternatives** | ⭐ | **POC next** — Kodus (Kody) in k3s on `lab` with `mistral-large-4` BYOK per research 55 (`cloudlab` takes no new workloads — decommission planned), measure per-PR cost from Studio usage and A/B the findings against Copilot CR; Copilot auto-review stays off during the POC | [#190](https://github.com/jaroslaw-bagnicki/Homelab/issues/190) · [idea 18](ideas/18-copilot-cr-cost-alternatives.md) · [research 54](research/54-external-code-review-delegation.md) · [research 55](research/55-kodus-poc-design.md) |


### Held

| Item | Waiting on | Refs |
|---|---|---|
| **cloudlab decommission record** | remote access decided — Cloudflare Tunnel on `edge` ([ADR 24 (2026-11-14 amendment)](decisions/24-edge-ingress-appliance.md)), so the VPS's public plane retires with [runbook 47](runbooks/47-migrate-cloudlab-docker-to-lab.md); remaining: record the VPS's post-ingress role and decommission it | [#65](https://github.com/jaroslaw-bagnicki/Homelab/issues/65) · [#81](https://github.com/jaroslaw-bagnicki/Homelab/issues/81) · [ADR 13](decisions/13-cloudlab-staging.md) · [ADR 24](decisions/24-edge-ingress-appliance.md) |
| **k3s migration** | re-planned from scratch as research/design in #199 — ADR 22 stays the accepted direction; not started until the cloudlab → `lab` Docker migration (#44, [runbook 47](runbooks/47-migrate-cloudlab-docker-to-lab.md)) settles — gates the Longhorn backup target and #48 | [#199](https://github.com/jaroslaw-bagnicki/Homelab/issues/199) · [ADR 22](decisions/22-k3s-arc-homelab.md) |
| **Beetle on battery — modified-sine re-test** | replacement UPS unit — OMV now runs on the Beetle ([#98](https://github.com/jaroslaw-bagnicki/Homelab/issues/98)) and its `nut_client` secondary is live (runbook 32 §8), so the active-PFC supply can finally be tested on a real load | [#117](https://github.com/jaroslaw-bagnicki/Homelab/issues/117) · [runbook 29](runbooks/29-nut-ups-shutdown.md) §7 · [report](reports/260919-nut-shutdown-drill.md) |

## Not Scheduled

Parked work with no start date. An item moves to [What's Next](#whats-next) when it is  
ready to start.

| Item | Parked because | Refs |
|---|---|---|
| **Restic backup** (redo) | dormant since June; 3‑2‑1 adopted ([ADR 49](decisions/49-backup-3-2-1-strategy.md)), off-site target now **Backblaze B2** ([ADR 50](decisions/50-backblaze-b2-offsite-backup.md), supersedes ADR 02's Azure Blob), shape in [idea 20](ideas/20-backup-3-2-1-strategy.md) | [#13](https://github.com/jaroslaw-bagnicki/Homelab/issues/13) · [ADR 02](decisions/02-backup-strategy-restic-blob.md) · [ADR 49](decisions/49-backup-3-2-1-strategy.md) · [ADR 50](decisions/50-backblaze-b2-offsite-backup.md) · [runbook 07](runbooks/07-restic-backup.md) |
| **FreeIPA backup off `pve2`'s root disk** | waiting on the NAS share — VM 250's `vzdump` runs to `pve2`'s `local` directory at `keep-daily=7` as an **expiry-bound bridge**: copies 2 and 3 do not exist, so the domain is **not 3‑2‑1 compliant** meanwhile. Ends when the OMV → TrueNAS share exists, the job's storage is repointed and ADR 49's window returns ([runbook 48](runbooks/48-freeipa-backup-restore.md), *When the NAS exists*) | [#164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) · [ADR 49](decisions/49-backup-3-2-1-strategy.md) · [ADR 50](decisions/50-backblaze-b2-offsite-backup.md) |
| **SQL Server Developer Edition** | never started | [#3](https://github.com/jaroslaw-bagnicki/Homelab/issues/3) · [runbook 09](runbooks/09-mssql-dev.md) |
| **Gitea** | never started | [#4](https://github.com/jaroslaw-bagnicki/Homelab/issues/4) |
| **Hermes Agent** | most complex — deliberately last | — |
| **Ollama + Bielik** (Phase 2) | needs the LLM server hardware first | — |

## Topology

```  
ISP fiber router (192.168.1.0/24)
        │  
Tenda Nova mesh — 192.168.2.0/24, gateway 192.168.2.1 (single broadcast domain)
        │
        └── TL-SG108E switch (192.168.2.230)
                 ├── Lab M910q        — 192.168.2.200
                 ├── Proxmox VE       — 192.168.2.201 (pve1)
                 ├── Proxmox VE       — 192.168.2.202 (pve2)
                 ├── OMV NAS          — 192.168.2.210
                 ├── Beetle NAS       — 192.168.2.209
                 ├── Edge Ingress     — 192.168.2.240
                 └── work laptop dock — DHCP (corporate)  
```

**Power**: both strips sit behind the shared-rail **Green Cell UPSLM600** — USB on the `pve1` node,
which runs the NUT server **host-native**, with `upsmon` on `pve1`/`pve2`/`lab`/`edge`/`nas`  
([ADR 39](decisions/39-nut-host-native.md)).

Cloudlab VPS (Contabo) sits outside the LAN and was stripped to its base on 2026-11-29 — its Docker workload stack moved to `lab`, and its Cloudflare Tunnel connector stopped with it, so **`cloud5.ovh` is offline** and the `edge` public zone was never created (its tunnel was never provisioned). Contabo cancellation outstanding ([runbook 47](runbooks/47-migrate-cloudlab-docker-to-lab.md) §7).

## Project Structure

| Folder | Purpose |
|---|---|
| [`ansible/`](../ansible/README.md) | Host provisioning — playbooks, roles (common, security, azure_arc, docker_host, docker_services, workloads), inventory |
| [`bicep/`](../bicep/README.md) | Cloud-side IaC — Log Analytics, DCR, AMA extensions, Key Vault |
| [`scripts/`](../scripts/) | Standalone PowerShell utilities (SSH key management, Arc client secrets, OpenCode backup) |

Ansible runs first on the bare host (OS config, Docker, Arc agent). Bicep deploys cloud resources after Arc enrolment. The decision log is the source of truth for design rationale. Runbooks capture implementation steps. Research docs capture exploratory context that predates settled decisions. Ideas capture possibilities before a decision is made.

---

See [Hardware Inventory](hardware.md) for per-node specs, drives, and network appliances.
