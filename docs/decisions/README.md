# Architecture Decision Log

[← Back to Home](../README.md)

---

Significant architectural and technology choices recorded in  
[MADR](https://adr.github.io/madr/) format.

**Status values:** Proposed · Accepted · Implemented · Deferred · Superseded · Deprecated

---

| # | Date | ADR | Status |
|---|------|-----|--------|
| 63 | 2027-01-01 | [Common Control Plane Node — Ansible and Komodo Co-located on One Management Guest](63-common-control-plane-node.md) | Accepted (amended 2027-01-01: LXC instead of VM) |
| 62 | 2026-12-31 | [TrueNAS SCALE on the Beetle — OMV Superseded, ML110 Retained as Standby](62-truenas-scale-on-beetle.md) | Accepted (amended 2026-12-31) |
| 61 | 2026-12-27 | [HashiCorp Vault as the Fleet Secret Store — Azure Key Vault Replacement](61-hashicorp-vault-secret-store.md) | Accepted |
| 60 | 2026-12-26 | [Deployment Authority Split — Ansible Owns Host State, a Control Plane Owns Container Workloads](60-ansible-hosts-control-plane-workloads.md) | Accepted |
| 59 | 2026-12-26 | [Bitwarden Lite Implementation — Host, Database, Access, Exposure and Backup Decisions](59-bitwarden-lite-implementation.md) | Accepted |
| 58 | 2026-12-26 | [Self-Hosted Password Manager — Official Bitwarden Lite as the Keeper Alternative](58-bitwarden-lite-password-manager.md) | Accepted (amended 2026-12-26) |
| 57 | 2026-12-13 | [OS Patching Policy — Unattended-Upgrades Fleet-Wide, Reboots Enabled, Posture Visible](57-os-patching-policy.md) | Accepted (amended 2026-12-20) |
| 56 | 2026-12-20 | [Adopt a Bare MIT KDC for Passwordless SMB — Kerberized File Access Without a Domain](56-mit-kdc-kerberized-smb.md) | Proposed |
| 55 | 2026-12-19 | [Withdraw FreeIPA as the Lab's Domain — Authentik with Local Users as the Identity Tier](55-withdraw-freeipa-domain.md) | Accepted |
| 54 | 2026-11-08 | [VM Provisioning — Cloud Image + Cloud-Init, Never a Hand-Clicked Installer](54-vm-provisioning-cloud-image.md) | Accepted |
| 53 | 2026-11-21 | [Adopt Mistral Vibe as the Homelab's AI Agent](53-adopt-mistral-vibe.md) | Accepted |
| 52 | 2026-11-15 | [DevContainer Dependency Cadence — Weekly Dependabot for Features, Quarterly Review of Base and Pins](52-devcontainer-dependency-cadence.md) | Proposed |
| 51 | 2026-11-14 | [AI Model Split — DeepSeek V4.1 Flash Daily via Mistral, Large 4 for Heavy Tasks](51-ai-model-split-deepseek-mistral.md) | Accepted |
| 50 | 2026-11-11 | [Backblaze B2 as the Off-Site Cloud Backup Target (the "1 off-site" of 3‑2‑1)](50-backblaze-b2-offsite-backup.md) | Accepted |
| 49 | 2026-11-11 | [Backup Strategy — the 3‑2‑1 Rule for the Homelab](49-backup-3-2-1-strategy.md) | Accepted |
| 48 | 2026-10-09 | [LAN Router — OPNsense on the Futro S930, Routing-First](48-lan-router-futro-s930.md) | Accepted |
| 47 | 2026-11-06 | [Second Proxmox VE Node — pve2, a Two-Node Cluster and an Edge QDevice](47-second-proxmox-node-cluster-qdevice.md) | Accepted |
| 46 | 2026-10-31 | [Observability Host — VictoriaLogs, Netdata Parent and Grafana in One LXC](46-grafana-logs-ui-victorialogs.md) | Proposed |
| 45 | 2026-10-27 | [Workload Identity — One Mechanism per Protocol, Workloads as Directory Users](45-workload-identity.md) | Accepted (amended 2026-12-19) |
| 44 | 2026-10-27 | [Authentik as the Fleet Identity Provider — an LXC on `pve2`, Local Users (amended 2026-12-19), Management Planes on Break-Glass](44-authentik-identity-provider.md) | Accepted (corrected 2026-11-28, amended 2026-12-19) |
| 43 | 2026-10-25 | [FreeIPA as the Lab's Domain — `lab.internal`, Technitium Keeps DNS](43-freeipa-domain-realm.md) | Superseded by [ADR 55](55-withdraw-freeipa-domain.md) |
| 42 | 2026-10-25 | [PKI Topology — One Offline Root, Sibling Subordinate CAs](42-pki-topology-sibling-cas.md) | Accepted (amended 2026-12-19) |
| 41 | 2026-10-18 | [SSH Access — step-ca Certificates, Authentik Identity, Shared AI-Agent Identity](41-ssh-certificates-step-ca.md) | Accepted |
| 40 | 2026-10-17 | [Internal DNS and Reverse Proxy — Technitium + Caddy on the Edge Node](40-internal-dns-proxy-edge.md) | Accepted |
| 39 | 2026-10-11 | [NUT Server Host-Native on the pve1 Node](39-nut-host-native.md) | Accepted |
| 38 | 2026-10-04 | [Private CA — 10-Year Offline Root, TPM-Bound Intermediate, Short-Lived Leaves](38-private-ca-hierarchy-and-custody.md) | Accepted |
| 37 | 2026-09-29 | [LAN Name Space Is `.internal` — DNSMasq and `.home` Retired](37-lan-name-space-internal.md) | Accepted |
| 36 | 2026-09-27 | [Log Collector — Fluent Bit, Fleet-Wide, into VictoriaLogs](36-log-collector-fluentbit.md) | Accepted |
| 35 | 2026-09-27 | [Log Store — VictoriaLogs in an LXC on the pve1 Node](35-log-store-victorialogs.md) | Accepted |
| 34 | 2026-09-20 | [LAN Services Are TLS-Only — No Plaintext HTTP](34-lan-tls-only.md) | Accepted |
| 33 | 2026-09-19 | [Fleet Node Hostnames Name the Host Role](33-fleet-node-hostnames.md) | Accepted |
| 32 | 2026-09-16 | [No Hosted CI — Verification Stays Local](32-no-hosted-ci.md) | Accepted |
| 31 | 2026-09-13 | [Static Address Scheme — Server and Guest Blocks](31-static-address-scheme.md) | Accepted (amended 2026-12-31) |
| 30 | 2026-09-12 | [UPS Graceful Shutdown — NUT on the pve1 Node](30-ups-nut-graceful-shutdown.md) | Superseded by [ADR 39](39-nut-host-native.md) |
| 29 | 2026‑09‑12 | [NAS Backup Target — Wincor Beetle M-III (OpenMediaVault)](29-nas-backup-target-beetle-m3-omv.md) | Superseded by [ADR 62](62-truenas-scale-on-beetle.md) |
| 28 | 2026‑08‑30 | [Dedicated Fleet-Wide SSH Admin Account & Key](28-fleet-admin-account-and-key.md) | Accepted |
| 27 | 2026‑08‑15 | [Homelab Monitoring & Observability Strategy — Two-Tier Model (Azure Monitor via Arc + Local Monitoring Stack)](27-monitoring-strategy.md) | Accepted |
| 26 | 2026‑08‑15 | [Zigbee Energy Monitoring — Z2M → Prometheus, Independent of Home Assistant](26-zigbee-energy-monitoring.md) | Accepted |
| 25 | 2026‑08‑14 | [Home Assistant on a Dedicated Thin-Client Node (Wyse 5070 + Proxmox VE)](25-home-assistant-thin-client.md) | Proposed |
| 24 | 2026‑08‑09 | [Edge Ingress on a Dedicated Thin-Client Appliance](24-edge-ingress-appliance.md) | Accepted |
| 23 | 2026‑08‑08 | [NAS on the HP ProLiant ML110 (OpenMediaVault)](23-nas-on-ml110.md) | Superseded by [ADR 29](29-nas-backup-target-beetle-m3-omv.md) |
| 22 | 2026‑07‑26 | [Migrate Homelab Workloads to Kubernetes (k3s + Azure Arc)](22-k3s-arc-homelab.md) | Accepted |
| 21 | 2026‑07‑16 | [Per-Project OpenCode Container Images](21-opencode-instance-images.md) | Accepted — reinstated 2026-11-29 |
| 20 | 2026‑07‑05 | [Caddy as Single Routing Layer on Cloudlab](20-caddy-single-routing-layer.md) | Accepted |
| 19 | 2026‑07‑05 | [Cloudflare Tunnel HTTP origin with Caddy reverse proxy on Cloudlab](19-cloudflare-tunnel-http-origin.md) | Accepted |
| 18 | 2026‑07‑11 | [Host OpenCode Server Instances on Homelab](18-opencode-sandbox.md) | Accepted — reinstated 2026-11-29 |
| 17 | 2026‑06‑28 | [Adopt OpenCode for Agentic Homelab Development](17-adopt-opencode.md) | Superseded by ADR 53 |
| 16 | 2026‑06‑28 | [Non-Interactive Agent Workload Identity Pattern](16-agent-identity-pattern.md) | Implemented |
| 15 | 2026‑06‑25 | [Evaluate GitHub Copilot Desktop for Agentic Development](15-copilot-desktop-agentic.md) | Deferred |
| 14 | 2026‑06‑18 | [Adopt GitHub Codespaces for Occasional Remote Work](14-codespaces-adoption.md) | Implemented |
| 13 | 2026‑06‑16 | [Use Contabo Cloud VPS 10 as Staging Environment for Homelab](13-cloudlab-staging.md) | Implemented (retired 2026-12-16) |
| 12 | 2026‑06‑16 | [Establish Lightweight ADR Log in MADR Format](12-establish-adr-log.md) | Implemented |
| 11 | 2026‑06‑13 | [Ticketing System — GitHub Issues](11-ticketing-github-issues.md) | Implemented |
| 10 | 2026‑06‑13 | [Ansible for Host Configuration Management](10-ansible-host-config.md) | Implemented |
| 9 | 2026‑06‑02 | [Azure Monitor via Arc for Homelab Monitoring](09-azure-monitor-via-arc.md) | Implemented (partial) |
| 8 | 2026‑05‑30 | [Remote Access — Cloudflare Tunnel for Inbound HTTPS](08-remote-access-cloudflare-tunnel.md) | Superseded by [ADR 19](19-cloudflare-tunnel-http-origin.md) |
| 7 | 2026‑05‑29 | [Reverse Proxy — Caddy with Auto-TLS and Configuration-as-Code](07-reverse-proxy-caddy.md) | Implemented |
| 6 | 2026‑05‑29 | [Local DNS Resolution — DNSMasq with Wildcard `.home` Domains](06-local-dns-dnsmasq.md) | Superseded by [ADR 37](37-lan-name-space-internal.md) |
| 5 | 2026‑05‑24 | [OS Decision — Ubuntu Server 24.04 LTS](05-os-decision-ubuntu-server.md) | Implemented |
| 4 | 2026‑05‑24 | [Hybrid Cloud Strategy — Physical Homelab + Minimal Azure](04-hybrid-cloud-azure-arc.md) | Implemented |
| 3 | 2026‑05‑24 | [Container Strategy — Docker Compose First, k3s Migration Path](03-container-strategy.md) | Superseded by [ADR 22](22-k3s-arc-homelab.md) |
| 2 | 2026‑05‑24 | [Backup Strategy — Restic to Local SATA + Azure Blob](02-backup-strategy-restic-blob.md) | Partially superseded by [ADR 50](50-backblaze-b2-offsite-backup.md) |
| 1 | 2026‑05‑20 | [Hardware Selection — Lenovo ThinkCentre M910q Tiny](01-hardware-selection-m910q.md) | Implemented |

