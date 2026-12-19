# Ansible Roles

Base shared roles applied by the playbooks in [`../playbooks/`](../playbooks/). Each role is small, self-contained, and documented in its own README — purpose, file layout, and parameters.

Workloads are a separate concern: self-contained recipes run on demand (see [`../workloads/`](../workloads/) and [`docs/workloads.md`](../../docs/workloads.md)).

| Role | Purpose | Applied by | Docs |
|---|---|---|---|
| `common` | Hostname, `/etc/hosts`, UTC, NTP service selection, optional Avahi, fleet SSH key | all Debian/Ubuntu playbooks | [README](common/README.md) |
| `security` | UFW, fail2ban, sshd hardening, host certificates and SSHPOP renewal | all Debian/Ubuntu playbooks | [README](security/README.md) |
| `ipa_host` | RHEL-family base for the FreeIPA VM (AlmaLinux 9) — FQDN, `/etc/hosts`, resolver pin, chrony, firewalld LAN rules, fleet key | `playbook-ipa.yml` | [README](ipa_host/README.md) |
| `ipa_client` | FreeIPA client enrolment with a one-time password — FQDN assert, `ipa-client-install`, enrollment marker, sshd keyboard-interactive drop-in for OTP | `workloads/freeipa/freeipa-client-playbook.yml` | [README](ipa_client/README.md) |
| `ca_trust` | Fleet CA root and SSH CA public keys — Key Vault → system trust store and `/etc/ssh` | `playbook.yml`, `playbook-lab.yml`, `playbook-pve1.yml`, `playbook-pve2.yml`, `playbook-edge.yml`, `playbook-nas.yml`, `playbook-logs.yml`, `playbook-ca-trust.yml` | [README](ca_trust/README.md) |
| `proxmox_cluster` | `corosync-qdevice` + Corosync UDP link from the peer node | `playbook-pve1.yml`, `playbook-pve2.yml` | [README](proxmox_cluster/README.md) |
| `corosync_qnetd` | QDevice arbitrator on `edge` — TCP 5403 from the cluster nodes | `playbook-edge.yml` | [README](corosync_qnetd/README.md) |
| `azure_arc` | `azcmagent` install + Azure Arc enrolment | `playbook.yml`, `playbook-lab.yml` | [README](azure_arc/README.md) |
| `docker_host` | Docker Engine from the official repository (Debian/Ubuntu) + json-file log rotation | `playbook.yml`, `playbook-lab.yml`, `playbook-logs.yml` | [README](docker_host/README.md) |
| `docker_services` | Portainer, the origin Caddy, shared Docker networks | `playbook-lab.yml`, `playbook-docker.yml` | [README](docker_services/README.md) |
| `edge_host` | Edge appliance host hygiene — unattended upgrades, logrotate, volatile journald | `playbook-edge.yml` | [README](edge_host/README.md) |
| `technitium` | Technitium DNS Server — authoritative `.internal` zone, fleet resolver (ADR 40) | `playbook-edge.yml`, `playbook-technitium.yml` | [README](technitium/README.md) |
| `caddy` | Caddy reverse proxy — one Caddyfile with two zones: `*.internal` LAN sites (step-ca leaves) + `caddy_public_sites` public zone (ADR 24 (2026-11-14 amendment)) | `playbook-edge.yml`, `playbook-caddy.yml` | [README](caddy/README.md) |
| `cloudflared` | Cloudflare Tunnel public ingress — bare-metal systemd service on `edge`, token from Key Vault (ADR 24 (2026-11-14 amendment)) | `playbook-edge.yml` | [README](cloudflared/README.md) |
| `nut_client` | `nut-client` + `upsmon` fleet clients | `playbook-pve1.yml`, `playbook-pve2.yml`, `playbook-lab.yml`, `playbook-edge.yml` | [README](nut_client/README.md) |
| `nut_server` | NUT server (`upsd` + `nutdrv_qx`) host-native on `pve1` | `playbook-pve1.yml` | [README](nut_server/README.md) |
| `netdata` | Netdata agent — parent (stream aggregator) + child modes | `playbook-pve1.yml`, `playbook-pve2.yml`, `playbook-lab.yml`, `playbook-edge.yml`, `playbook-nas.yml`, `playbook-netdata.yml` | [README](netdata/README.md) |
| `fluentbit` | Fluent Bit log collector — journald + Docker logs into VictoriaLogs | `playbook-pve1.yml`, `playbook-pve2.yml`, `playbook-edge.yml`, `playbook-lab.yml`, `playbook-nas.yml`, `playbook-logs.yml` | [README](fluentbit/README.md) |
| `opnsense` | OPNsense router over its REST API (`oxlorg.opnsense`) — `os-netdata` plugin + syslog destination; the FreeBSD per-OS exception | `playbook-router.yml` | [README](opnsense/README.md) |

---

[← Ansible](../README.md)
