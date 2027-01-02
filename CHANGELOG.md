# Changelog

Notable changes to the Homelab repo, newest first. This log supersedes the  
"What's Done" table that used to live in the root `README.md`. Entries carry a  
`(type)` prefix describing what the change delivers — `feat`, `fix`, `docs`, `chore`, `refactor`.

**One line per entry, one entry per workstream.** State what changed and link one artefact — the
rationale, measurements and configuration detail live in the linked ADR, runbook or report. Headline  
plus at most one clause, under ~200 characters: if it will not fit on one line, it is not a changelog  
entry. Notable changes only: no instruction-file tweaks, typo/link fixes, cross-reference or rename  
corrections, or changelog bookkeeping.  
Entries sit under `## YYYY‑MM` headings — non-breaking hyphen, newest month and newest entry first.

## 2027‑01

- **(feat)** Runbook 63 §1–§3 executed — `control` (LXC 219) provisioned, `automation` re-keyed to it, `control.internal` registered — [runbook 63](docs/runbooks/63-deploy-control-plane.md)
- **(docs)** Agent skill `ansible-deploy` — post-cutover Ansible deployment workflow from `control` (session ritual, break-glass, drift) — [skill](.agents/skills/ansible-deploy/SKILL.md)
- **(feat)** Fleet disk health — smartd + Netdata SMART charts/alarms via the common + netdata roles on bare-metal hosts — [common role](ansible/roles/common/README.md)
- **(docs)** ADR 63 — common control plane LXC `control` on pve2 (219/.219) co-hosting Ansible + Komodo; single `automation` provisioner re-keyed to it — [ADR 63](docs/decisions/63-common-control-plane-node.md)

## 2026‑12

- **(docs)** TrueNAS SCALE on the Beetle supersedes OMV; ML110 kept as standby — [ADR 62](docs/decisions/62-truenas-scale-on-beetle.md) · [runbook 62](docs/runbooks/62-truenas-scale-install.md)
- **(feat)** Runbook 61 executed — Vault live as the fleet secret store: OIDC operator login gate proven, off-site backups with rehearsed restore — [runbook 61](docs/runbooks/61-deploy-vault.md)
- **(docs)** Add on-demand LLM power-controller idea — WoL start, guarded shutdown and a prominent S3 fast-resume evaluation track — [idea 25](docs/ideas/25-llm-power-controller.md)
- **(chore)** Decommission the ML110 G5 emergency NAS — fallback role withdrawn; its Goodram OS disk reused as the Z440 LLM node boot disk — [research 67](docs/research/67-z440-hardware-diagnostic.md)
- **(docs)** HP Z440 LLM node arrived — Phase 0 hardware diagnostic opened (issue #274); 225 W GPU power envelope vs the 250 W P100 flagged; card pending — [research 67](docs/research/67-z440-hardware-diagnostic.md)
- **(feat)** Plan 02 M1 executed — off-site B2 foundation live, restic gate proven, Azure Blob POC migrated + decommissioned — [runbook 58](docs/runbooks/58-b2-offsite-foundation.md)
- **(docs)** Adopt HashiCorp Vault as the fleet secret store replacing Azure Key Vault for automation secrets — [ADR 61](docs/decisions/61-hashicorp-vault-secret-store.md)
- **(feat)** Read-only Plan agent for Vibe sessions — write tools disabled, shell gated behind approval; best-effort boundary (sandbox bypass known) — [.vibe/agents/plan.toml](.vibe/agents/plan.toml)
- **(docs)** Email research — outbound relay options + self-hosted mail server assessed; operator input: Brevo POC selected, Gmail excluded — [research 63](docs/research/63-email-relay-and-mail-server.md)
- **(feat)** Runbook 60 executed — Bitwarden Lite M1 live on `pwdman` (LXC 217), `bitwarden.internal` via edge Caddy + step-ca leaf, LAN-only — [runbook 60](docs/runbooks/60-deploy-bitwarden.md)
- **(docs)** Deployment authority split adopted — Ansible owns host state, a control plane owns container workloads — [ADR 60](docs/decisions/60-ansible-hosts-control-plane-workloads.md)
- **(docs)** Adopt official Bitwarden Lite as the self-hosted Keeper alternative; official backend only, Vaultwarden rejected — [ADR 58](docs/decisions/58-bitwarden-lite-password-manager.md)
- **(refactor)** CA rebuild recreates the human OIDC path from Git + Key Vault; provisioner names pruned of the `@internal` suffix — [runbook 57](docs/runbooks/57-authentik-stepca.md)
- **(feat)** Human SSH certificates via Authentik SSO (M5) — `jarek` certs mapped to `fleetadm` fleet-wide; admin JWK barred from SSH signing — [runbook 57](docs/runbooks/57-authentik-stepca.md)
- **(docs)** Plan 02 sequences the 3-2-1 backup rollout — off-site B2 first, the TrueNAS local leg after cutover, automation last — [plan 02](docs/plans/02-backup-3-2-1-rollout.md)
- **(feat)** Runbook 56 executed — Technitium console SSO live via Authentik OIDC, gate proven both directions; admin planes under one `homelab-admins` group — [runbook 56](docs/runbooks/56-authentik-technitium.md)
- **(feat)** Proxmox UI behind Authentik SSO (M4) — operator login with uTrust MFA, non-members refused at the IdP, `root@pam` break-glass rehearsed on both nodes — [runbook 55](docs/runbooks/55-authentik-proxmox.md)
- **(feat)** Authentik stage 3 executed §1–§8 (2026-12-20): 2026.11.1 healthy on LXC 250 `auth`, `auth.internal` live, WebAuthn MFA + akadmin break-glass verified, step-ca OIDC gate proven both directions; runbook 54 scoped to init (§1–§7) with consumers split into runbooks 55–59 — [runbook 54](docs/runbooks/54-deploy-authentik.md)
- **(chore)** Retire the destroyed cloudlab VPS — config + teardown runbook — [runbook 47](docs/runbooks/47-migrate-cloudlab-docker-to-lab.md) · [runbook 53](docs/runbooks/53-retire-fleet-node.md)
- **(feat)** Fleet-wide OS patching via `common` — per-class reboots, VictoriaLogs posture; glob-matched origins so Debian patches too — [ADR 57](docs/decisions/57-os-patching-policy.md)
- **(fix)** Pin the Azure Arc Microsoft repo to its keyring — apt cache updates failed on lab after Microsoft's signing-key rotation — [azure_arc role](ansible/roles/azure_arc/tasks/main.yml)
- **(docs)** Adopt a bare MIT KDC for passwordless SMB (ADR 55's Kerberized-SMB follow-up) and rewrite the identity model page — [ADR 56](docs/decisions/56-mit-kdc-kerberized-smb.md) · [identity.md](docs/identity.md)
- **(docs)** Withdraw FreeIPA as the lab's domain — M1–M3 torn down per runbook 52 (guests, DNS, secrets, uTrust, CA retired); Authentik with local users is the identity tier — [ADR 55](docs/decisions/55-withdraw-freeipa-domain.md) · [runbook 52](docs/runbooks/52-retire-freeipa-domain.md)

## 2026‑11

- **(feat)** Serve the OpenCode instances on `<instance>.oc.internal` alongside the `-oc` names, as its own run rather than a migration step — [runbook 50](docs/runbooks/50-opencode-oc-name-space.md)
- **(docs)** Reinstate OpenCode as a co-supported agent — its explicit Plan/Build split is the one capability Copilot and Vibe lack — [ADR 53 amendment](docs/decisions/53-adopt-mistral-vibe.md)
- **(docs)** Rescope ADR 43 for FreeIPA M3 and author runbooks 51 + 49 — local operator `jarek@lab.internal` with password + uTrust FIDO2 TOTP, then the disposable pilot client (Entra external-IdP leg withdrawn 2026-11-30) — [ADR 43](docs/decisions/43-freeipa-domain-realm.md) · [runbook 51](docs/runbooks/51-freeipa-operator-account.md) · [runbook 49](docs/runbooks/49-freeipa-pilot-client.md)
- **(docs)** Capture the Entra ID ↔ FreeIPA ↔ Authentik thread — guest B2B federation, LDAPS as the only user source, and where it collides with ADR 44 — [research 59](docs/research/59-entra-id-freeipa-authentik-federation.md)
- **(feat)** Back up the FreeIPA guest with Proxmox `vzdump` and prove the restore — VM 250 recovered to a throwaway copy with the same CA serial — [runbook 48](docs/runbooks/48-freeipa-backup-restore.md)
- **(docs)** Correct ADR 44 — management planes join SSO behind a rehearsed break-glass path instead of staying permanently exempt — [ADR 44](docs/decisions/44-authentik-identity-provider.md)
- **(fix)** Resolve the CA root at renewal run time so a moved path can't break host-certificate renewal — [runbook 40](docs/runbooks/40-deploy-ssh-certificates.md)
- **(feat)** Stand up the FreeIPA server on `pve2` — the lab's Linux domain, realm `LAB.INTERNAL` under the fleet root — [runbook 41](docs/runbooks/41-deploy-freeipa-server.md)
- **(docs)** Adopt Mistral Vibe as the agent — one engine across the VS Code extension, web sandbox, CLI and desktop — [ADR 53](docs/decisions/53-adopt-mistral-vibe.md)
- **(chore)** Modernize the devcontainer — Ubuntu 26.04 base, locked features, Ansible 2.22 venv — and set the weekly Dependabot / quarterly pin-review cadence — [runbook 12](docs/runbooks/12-codespaces-devcontainer.md) · [ADR 52](docs/decisions/52-devcontainer-dependency-cadence.md)
- **(docs)** Provision VMs from a cloud image plus cloud-init, never a hand-clicked installer — [ADR 54](docs/decisions/54-vm-provisioning-cloud-image.md)
- **(docs)** Shrink the public plane to `hello` only — Portainer, OpenCode and Zot become LAN-only and reach remote clients over the WireGuard VPN instead — [ADR 24 amendment](docs/decisions/24-edge-ingress-appliance.md)
- **(feat)** Move the Docker stack cloudlab → `lab` and cancel the VPS — the whole stack runs on `lab`, and the public plane is a single `hello.cloud5.ovh` name on the `edge` tunnel — [runbook 47](docs/runbooks/47-migrate-cloudlab-docker-to-lab.md)
- **(fix)** Renew SSH host certificates again — `step ssh renew` rejected `-f` before its positional paths, so no certificate ever renewed — [runbook 40](docs/runbooks/40-deploy-ssh-certificates.md)
- **(docs)** Adopt the two-model split on one Pro account — DS4.1 stays daily via Mistral, ML4 via Vibe — [ADR 51](docs/decisions/51-ai-model-split-deepseek-mistral.md)
- **(docs)** Adopt the 3‑2‑1 backup rule with Backblaze B2 as the off-site target, superseding ADR 02's Azure Blob — [ADR 49](docs/decisions/49-backup-3-2-1-strategy.md)
- **(fix)** Sign the FreeIPA CA for 1 year and make the signing kit's air-gap advisory — the IronKey stays root custody — [runbook 41](docs/runbooks/41-deploy-freeipa-server.md)
- **(docs)** Adopt OPNsense on the Futro S930 as the LAN router, routing-first — [ADR 48](docs/decisions/48-lan-router-futro-s930.md)
- **(feat)** Stand up `pve2` as the second Proxmox node — `pve` → `pve1`, the NAS moved to `.209`, the two-node `homelab` cluster with an `edge` QDevice, and `proxmox.internal` failover — [runbook 42](docs/runbooks/42-pve2-proxmox-node.md) · [runbook 43](docs/runbooks/43-proxmox-cluster-qdevice.md)
- **(docs)** Audit the OptiPlex 7050 MFF for `pve2` — 65 W i5-7500, a sound but small 128 GB SSD, MEBx unreachable, a discrete Nuvoton TPM — [research 52](docs/research/52-optiplex7050-hardware-diagnostic.md)
- **(fix)** Serve the fleet resolver from the hosts and alert when a `.internal` leaf nears expiry — [ADR 40](docs/decisions/40-internal-dns-proxy-edge.md)
- **(feat)** Load SSH identities explicitly — empty agent by default, loaders for `automation`, `agent-ai` and break-glass, one preflight that establishes the session — [ADR 41](docs/decisions/41-ssh-certificates-step-ca.md)

## 2026‑10

- **(docs)** Propose the `monitor` observability host — collocate VictoriaLogs, Netdata Parent and Grafana in one LXC; Parent first, 4 GiB / 32 GiB now — [ADR 46](docs/decisions/46-grafana-logs-ui-victorialogs.md)
- **(feat)** SSH certificates — TPM SSH CA, host certs on LAN nodes, `automation` and shared `agent-ai`; `cloudlab` stays on the fleet key — [runbook 40](docs/runbooks/40-deploy-ssh-certificates.md)
- **(docs)** Decide workload identity — mechanism per protocol, one `svc-` directory identity per workload, keytabs only for non-HTTP consumers — [ADR 45](docs/decisions/45-workload-identity.md)
- **(docs)** Decide Authentik as the fleet identity provider — an LXC on `pve`, FreeIPA as its user source, management planes never behind SSO — [ADR 44](docs/decisions/44-authentik-identity-provider.md)
- **(docs)** Decide the PKI topology — one offline root, `step-ca` and FreeIPA's CA as siblings, never a chain — [ADR 42](docs/decisions/42-pki-topology-sibling-cas.md)
- **(docs)** Weigh a second Proxmox node — `pve` → `pve1`, HA needs a QDevice, storage is ZFS replication, OptiPlex 7040 leading — [idea 15](docs/ideas/15-second-proxmox-node.md)
- **(docs)** Decide FreeIPA as the lab's domain — realm `LAB.INTERNAL`, Technitium keeps DNS, `step-ca` keeps TLS and SSH — [ADR 43](docs/decisions/43-freeipa-domain-realm.md)
- **(docs)** Scope a self-hosted secret store to replace Azure Key Vault — ten-plus consumers, Vault/OpenBao vs Infisical, TPM unseal — [idea 14](docs/ideas/14-self-hosted-secret-store.md)
- **(docs)** Scope an ARM travel workstation with a Linux desktop — per-model Linux support; a supplement to the Lenovo, not a replacement — [idea 12](docs/ideas/12-travel-workstation-arm-linux.md)
- **(docs)** Adopt SSH certificates from the private CA — Authentik for humans, per-agent identities, key demoted to break-glass — [ADR 41](docs/decisions/41-ssh-certificates-step-ca.md)
- **(docs)** Answer whether OMV can do Kerberos SMB and OIDC — Samba yes, OMV's user model and missing OIDC provider decide it — [research 44](docs/research/44-omv-identity-integration.md)
- **(docs)** Extend idea 11 with Authentik hosting — Caddy forward-auth, local-only deployment and `lab` as the leading host candidate — [research 42](docs/research/42-authentik-hosting.md)
- **(docs)** Capture the Kerberos and machine-identity research — keytabs, FreeIPA vs `step-ca`, Proxmox→OMV backup paths — [research 41](docs/research/41-machine-identity-kerberos.md)
- **(feat)** Enable per-core CPU C-state residency charts in Netdata across the fleet — [runbook 31](docs/runbooks/31-deploy-netdata.md)
- **(feat)** Distribute the private CA root across the fleet (`ca_trust`, all six nodes) and document the personal-device trust procedure — [runbook 39](docs/runbooks/39-trust-private-ca.md)
- **(fix)** Replace the failed `md0` mirror disk on the Beetle NAS (`WDEPBVR3` → `WL10C3NG`), restoring `[2/2] [UU]` — [runbook 38](docs/runbooks/38-nas-disk-replacement.md)
- **(feat)** Serve `.internal` from the `edge` node — Technitium DNS + Caddy with short-lived `step-ca` leaves — [runbook 37](docs/runbooks/37-deploy-internal-access-stack.md)
- **(docs)** Add idea 11 — Authentik as the lab identity provider — [idea 11](docs/ideas/11-authentik-idp.md)
- **(feat)** Move the NUT server host-native on `pve` under Ansible, retiring LXC 213, and widen the NUT fail-safe window to 120 s — [ADR 39](docs/decisions/39-nut-host-native.md) · [runbook 29](docs/runbooks/29-nut-ups-shutdown.md)
- **(feat)** Private CA — offline signing kit, root and TPM-sealed intermediate issued, `step-ca` serving ACME on the `ca` guest — [runbook 35](docs/runbooks/35-deploy-step-ca.md)

## 2026‑09

- **(docs)** Adopt `.internal` as the LAN name space, retiring DNSMasq and `.home` — [ADR 37](docs/decisions/37-lan-name-space-internal.md)
- **(feat)** Fluent Bit collector — every LAN node ships its journald (and Docker) logs into VictoriaLogs, flushing every 5 s — [ADR 36](docs/decisions/36-log-collector-fluentbit.md) · [runbook 34](docs/runbooks/34-deploy-fluentbit.md)
- **(feat)** Adopt VictoriaLogs as the log store in an LXC on `pve` — now also a TLS syslog listener for the OPNsense router — [ADR 35](docs/decisions/35-log-store-victorialogs.md) · [runbook 33](docs/runbooks/33-deploy-victorialogs.md)
- **(feat)** Netdata retention is now per-tier — the Parent keeps raw 1s for 14 d (tier-0 5 GiB), 1m for 30 d and 1h for 365 d (≈9 GiB cap) — [ADR 27](docs/decisions/27-monitoring-strategy.md)
- **(feat)** UPS telemetry in Netdata — the Parent charts battery, load and voltage from the NUT server and raises on-battery events as local alarms — [runbook 31](docs/runbooks/31-deploy-netdata.md)
- **(docs)** Add ADR 34 — LAN services are TLS-only, no plaintext HTTP — [ADR 34](docs/decisions/34-lan-tls-only.md)
- **(feat)** Beetle M-III NAS Phase 1 — OMV 8.5 on `nas`, `md0` RAID1 reboot-verified, fleet-enrolled with the Netdata child + NUT secondary — [runbook 32](docs/runbooks/32-beetle-m3-omv-setup.md)
- **(feat)** Netdata Tier B — `netdata` role (parent/child), Parent host-native on `pve` behind an **HTTPS-only dashboard** with TLS-only streaming — [runbook 31](docs/runbooks/31-deploy-netdata.md)
- **(docs)** Rename the Wyse 5070 node `ha` → `pve` — hostnames name the host role, not a guest — [ADR 33](docs/decisions/33-fleet-node-hostnames.md)
- **(docs)** Add ADR 32 — no hosted CI — [ADR 32](docs/decisions/32-no-hosted-ci.md)
- **(docs)** Add the `quality-assessment` prompt and the first repo assessment — [report](docs/reports/260913-quality-assessment.md)
- **(feat)** UPS graceful shutdown via **NUT** — LXC 213 server, `nut_client` clients, and a real-outage drill (**52 min 53 s** to `LB`) — [report](docs/reports/260919-nut-shutdown-drill.md)
- **(docs)** Re-cut the static address scheme — `20x` servers, `21x` guests, **VMID = last octet** — [ADR 31](docs/decisions/31-static-address-scheme.md)
- **(docs)** Wincor Beetle M-III is the NAS successor on OMV, superseding the ML110 — [ADR 29](docs/decisions/29-nas-backup-target-beetle-m3-omv.md)
- **(docs)** Make `overview.md` "What's Next" a state-grouped board with a `Not Scheduled` parking lot — [overview](docs/overview.md)
- **(docs)** Add idea 09 — shared-rail UPS with NUT-driven shutdown — [idea 09](docs/ideas/09-ups-nut-home-assistant.md)
- **(feat)** Proxmox VE host (Wyse 5070) — **9.2.2** installed and base provisioned — [runbook 28](docs/runbooks/28-pve1-proxmox-node.md)
- **(feat)** Fleet SSH access restricted to the LAN, with devcontainer key autoload — [runbook 24](docs/runbooks/24-edge-appliance.md)

## 2026‑08

- **(feat)** Edge ingress appliance (Wyse 3040) — Debian install, `edge_host` role and backup/restore runbook — [ADR 24](docs/decisions/24-edge-ingress-appliance.md) · [runbook 24](docs/runbooks/24-edge-appliance.md)
- **(docs)** LTE/5G WAN failover — idea + mobile-offer research — [idea 08](docs/ideas/08-lte-wan-failover.md) · [research 30](docs/research/30-mobile-internet-failover-offers.md)
- **(docs)** NAS backup-target variants — EliteDesk 800 G1 and Wincor Beetle M-III ideas — [idea 01b](docs/ideas/01b-nas-backup-target-elitedesk.md) · [idea 01c](docs/ideas/01c-nas-backup-target-wincor-beetle.md)
- **(docs)** Add idea 07 — OPNsense router on a Fujitsu Futro S930 — [idea 07](docs/ideas/07-opnsense-futro-s930.md)
- **(docs)** Wyse 5070 hardware diagnostic — J4105, 8 GB DDR4, 128 GB M.2 SATA, no NVMe — [research 29](docs/research/29-wyse5070-hardware-diagnostic.md)
- **(feat)** Fleet-wide SSH automation key (`fleetadm@homelab`, Key Vault-backed) — [ADR 28](docs/decisions/28-fleet-admin-account-and-key.md)
- **(feat)** ML110 NAS — OMV install with mdadm RAID1 and the SMB backup share — [ADR 23](docs/decisions/23-nas-on-ml110.md) · [runbook 23](docs/runbooks/23-ml110-omv-setup.md)
- **(feat)** M910q OS refresh — Ubuntu 24.04 reinstall, Ansible base provision and Arc enrolment — [runbook 25](docs/runbooks/25-m910q-os-refresh.md)
- **(docs)** Add ADR 27 — two-tier monitoring: Azure Monitor via Arc + a local Netdata tier — [ADR 27](docs/decisions/27-monitoring-strategy.md)
- **(docs)** Zigbee energy monitoring via Zigbee2MQTT → Prometheus — [ADR 26](docs/decisions/26-zigbee-energy-monitoring.md)
- **(docs)** Add `overview.md` (state + roadmap) and `hardware.md` (per-node inventory) — [overview](docs/overview.md) · [hardware](docs/hardware.md)
- **(docs)** Home Assistant on a dedicated thin-client node (Proxmox VM) — [ADR 25](docs/decisions/25-home-assistant-thin-client.md)
- **(docs)** Homelab network topology & design — flat-vs-VLAN analysis and static IP scheme — [research 24](docs/research/24-network-topology-design.md)
- **(feat)** TL-SG108E switch setup — wiring, QoS and IGMP snooping — [runbook 21](docs/runbooks/21-tl-sg108e-switch.md)
- **(feat)** Build per-project OpenCode images and push them to Zot — [ADR 21](docs/decisions/21-opencode-instance-images.md)
- **(feat)** Adopt Zot as self-hosted OCI registry with pull-through cache — [runbook 20](docs/runbooks/20-deploy-zot.md)
- **(feat)** Configure MCP servers per OpenCode instance (GitHub PAT, Azure) — [runbook 18](docs/runbooks/18-provision-opencode-instance.md)
- **(docs)** Add ideas: DevPod DevContainers for OpenCode and a NAS backup target — [ideas](docs/ideas/README.md)
- **(chore)** Drop the `(type)` prefix from issue and PR titles — labels convey the type
- **(docs)** Adopt "research settles, ADR owns" co-authoring pattern — research/idea docs defer decision authority to the ADR

## 2026‑07

- **(feat)** Provision `homelab-oc` Azure service principal for OpenCode instances — AKV-sourced `AZURE_*` env vars — [runbook 19](docs/runbooks/19-azure-sp-for-opencode.md) · [#40](https://github.com/jaroslaw-bagnicki/Homelab/issues/40) · [#46](https://github.com/jaroslaw-bagnicki/Homelab/issues/46)
- **(docs)** Add ADR 22 — migrate Homelab workloads to Kubernetes (k3s + Azure Arc) — [ADR 22](docs/decisions/22-k3s-arc-homelab.md)
- **(docs)** Add ADR 21 — per-project OpenCode container images — [ADR 21](docs/decisions/21-opencode-instance-images.md)
- **(docs)** Provisioning runbook for new OpenCode instances — inventory, AKV secret, deploy, model providers — [runbook 18](docs/runbooks/18-provision-opencode-instance.md) · [#37](https://github.com/jaroslaw-bagnicki/Homelab/issues/37) · [#42](https://github.com/jaroslaw-bagnicki/Homelab/issues/42)
- **(feat)** Init server-hosted OpenCode instances on Cloudlab — `docker_opencode_ingress` + `docker_opencode_instances` roles, wildcard `*-oc.<domain>` routing — [runbook 17](docs/runbooks/17-deploy-opencode-on-lab.md) · [#30](https://github.com/jaroslaw-bagnicki/Homelab/issues/30) · [#32](https://github.com/jaroslaw-bagnicki/Homelab/issues/32)
- **(docs)** Research: Infisical for Homelab secret management — [research 22](docs/research/22-infisical-for-homelab-secret-management.md)
- **(docs)** Research: OpenCode sandboxed homelab architecture — [research 21](docs/research/21-opencode-sandboxed-homelab-architecture.md)
- **(docs)** Research: OpenCode hosting — Codespaces vs Homelab vs Cloudlab — [research 20](docs/research/20-opencode-hosting-codespaces-vs-homelab.md)
- **(docs)** Add ADR 18 — host OpenCode server instances on Homelab — [ADR 18](docs/decisions/18-opencode-sandbox.md)
- **(feat)** Add `cloudflared` to `docker_services` — Cloudflare Tunnel as the only ingress, plain-HTTP origin behind Caddy — [runbook 16](docs/runbooks/16-docker-services-ansible-role.md)
- **(feat)** Expose Portainer via `portainer.cloud5.ovh` with injected admin password — [#29](https://github.com/jaroslaw-bagnicki/Homelab/issues/29)
- **(docs)** Document Cloudflare Access policy for admin services
- **(docs)** Document Codespaces secret + `containerEnv` for DeepSeek in the dev container

## 2026‑06

- **(docs)** Add ADR 17 — adopt OpenCode for agentic Homelab development — [ADR 17](docs/decisions/17-adopt-opencode.md)
- **(feat)** OpenCode session persistence + Azure Blob backup — survives Dev Container rebuilds and Codespace deletion — [runbook 15](docs/runbooks/15-opencode-session-persistence.md)
- **(feat)** GH Codespaces service principal for Homelab — enables Azure MCP — [runbook 14](docs/runbooks/14-gh-codespaces-sp-for-homelab.md) · [ADR 16](docs/decisions/16-agent-identity-pattern.md)
- **(docs)** Add ADR 15 — evaluate GitHub Copilot Desktop for agentic development (deferred) — [ADR 15](docs/decisions/15-copilot-desktop-agentic.md)
- **(docs)** Add ADR 14 — adopt GitHub Codespaces for occasional remote work — [ADR 14](docs/decisions/14-codespaces-adoption.md)
- **(feat)** Add `docker_services` Ansible role — deploys Portainer, Caddy, and Hello World on Cloudlab via `docker_compose_v2` — [runbook 16](docs/runbooks/16-docker-services-ansible-role.md) · [#14](https://github.com/jaroslaw-bagnicki/Homelab/issues/14)
- **(docs)** Add ADR 13 — use Contabo Cloud VPS 10 as staging environment — [ADR 13](docs/decisions/13-cloudlab-staging.md)
- **(docs)** Add ADR 12 — lightweight ADR log in MADR format — [ADR 12](docs/decisions/12-establish-adr-log.md)
- **(docs)** Add ADR 11 — GitHub Issues for ticketing — [ADR 11](docs/decisions/11-ticketing-github-issues.md)
- **(docs)** Add ADR 10 — Ansible for host configuration management — [ADR 10](docs/decisions/10-ansible-host-config.md)
- **(docs)** Add ADR 09 — Azure Monitor via Arc — [ADR 09](docs/decisions/09-azure-monitor-via-arc.md)
- **(feat)** Contabo Cloud VPS 10 as Ansible dev/test sandbox — SSH hardening, UFW, fail2ban, Docker — [runbook 10](docs/runbooks/10-vps-playground.md)
- **(feat)** Azure Monitor metrics and log collection on Arc-connected servers — [runbook 06a](docs/runbooks/06a-azure-monitor.md)
- **(docs)** Research: GitHub Codespaces & Dev Containers setup — [research 16](docs/research/16-github-codespaces-devcontainers.md)
- **(docs)** Research: Docker Compose replication options after rebuild — [research 18](docs/research/18-docker-compose-replication.md)

## 2026‑05

- **(feat)** Base setup — Ubuntu 24.04, static IP, SSH, LVM, mDNS, hardening — [runbook 01](docs/runbooks/01-init.md)
- **(feat)** Docker Engine + Portainer CE — [runbook 02](docs/runbooks/02-docker.md)
- **(feat)** Local DNS via DNSMasq — `*.home` wildcard resolution — [runbook 03](docs/runbooks/03-dns.md)
- **(feat)** Caddy reverse proxy with auto-TLS — [runbook 04](docs/runbooks/04-caddy.md)
- **(feat)** Cloudflare Tunnel for remote HTTPS access — [runbook 05](docs/runbooks/05-cloudflare-tunnel.md)
- **(feat)** Azure Arc hybrid server enrollment — cert-based auth — [runbook 06](docs/runbooks/06-azure-arc.md)
- **(feat)** Container registries in Portainer (GHCR) — [runbook 02a](docs/runbooks/02a-ghcr-portainer.md)
- **(feat)** Hello World demo behind Caddy + Cloudflare — [runbook 04a](docs/runbooks/04a-hello-world.md)
- **(docs)** Add ADRs 01–08 — hardware, OS, backup, hybrid cloud, reverse proxy, local DNS, remote access, Azure Monitor — [decision log](docs/decisions/README.md)
- **(docs)** Research 01–18 — hardware, OS, container stack, networking, VPS selection, backup, Copilot Desktop — [research index](docs/research/README.md)
