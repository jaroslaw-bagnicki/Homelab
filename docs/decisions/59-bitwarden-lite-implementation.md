# Bitwarden Lite Implementation — Host, Database, Access, Exposure and Backup Decisions

**Date:** 2026-12-26
**Status:** Accepted
**Amended:** 2026-12-26 — guest hostname `bitwarden` → `pwdman` (ADR 33 role naming, operator decision)
**Tracked in:** [#254](https://github.com/jaroslaw-bagnicki/Homelab/issues/254)

---

## Context

[ADR 58](58-bitwarden-lite-password-manager.md) settled the product — official Bitwarden, Lite
edition, never Vaultwarden — and deliberately left host, database, hostname, licensing, exposure
and backup ownership open as implementation decisions. This ADR records those decisions for
milestone M1 of #254 (runbook 60, `ansible/workloads/bitwarden/`). Analysis:
[research 61](../research/61-bitwarden-self-hosted-password-vault.md).

## Decision

1. **Host** — unprivileged LXC 217 `pwdman` (`192.168.2.217`) on `pve2`, Debian 13 + Docker
   from the `docker_host` role; 1 vCPU / 1 GiB / 8 GiB (operator sizing decision 2026-12-26;
   Lite documents ≥ 200 MB RAM / 1 GB storage).
2. **Database** — local SQLite (`vault.db` under `/etc/bitwarden`, host side
   `/opt/bitwarden/data`). Backup ownership stays simple: the whole state is one directory.
3. **Standard fleet pattern** — base provisioning via `playbook-pwdman.yml`
   (`common` → `ca_trust` → `security` → `docker_host` → `fluentbit`); the workload as a
   self-contained recipe in `ansible/workloads/bitwarden/` (`bitwarden_stack` role), stack in
   `/opt/bitwarden/`, deployed via `docker_compose_v2`.
4. **LAN access (M1)** — `https://bitwarden.internal` via the `edge` Caddy with a short-lived
   step-ca leaf; the guest serves HTTPS on `:8443` with a self-signed certificate and the origin
   is restricted to the edge in the `DOCKER-USER` chain (single-Caddy strategy, runbook 02 §2;
   [ADR 34](34-lan-tls-only.md)). No public exposure in M1.
5. **Exposure (M2, amends ADR 58 point 6)** — public access via the existing Cloudflare Tunnel
   with the authentication trust boundary explicitly accepted by the operator; `/admin` stays
   LAN-only; whole-vault Cloudflare Access remains rejected. See the ADR 58 amendment.
6. **Security gates (M2)** — `globalSettings__disableUserRegistration=true`,
   `adminSettings__admins` named admins, `BW_ENABLE_ADMIN` stays enabled per upstream guidance;
   MFA = recovery code + WebAuthn/FIDO2; short session/token lifetimes plus a captured-token
   replay test (Lite has no device/IP/user-agent token binding) gating production credentials.
7. **Secrets** — installation ID/key from bitwarden.com/host stored in AKV `homelab-bysxdb-kv`
   (`scripts/New-HomelabBitwardenInstallationSecrets.ps1`), fetched at deploy time and rendered
   to a root-only `settings.env` — never committed, never printed.
8. **Backup (M3)** — application-consistent copy of `/etc/bitwarden` to `nas` + encrypted
   off-site B2 ([ADR 49](49-backup-3-2-1-strategy.md) / [ADR 50](50-backblaze-b2-offsite-backup.md)),
   then an isolated restore drill with synthetic data. Verify the upstream `BACKUP_DB` /
   `BACKUP_INTERVAL` Lite variables against the pinned image — they postdate research 61.
9. **Private migration stays out of scope** (ADR 58 item 7).

## Consequences

- The vault runs on the standard LXC+Docker pattern — no per-workload reinvention; `pve2`'s
  8 GiB budget carries `auth` (3 GiB) + `pwdman` (1 GiB).
- SQLite means no external database server to maintain, patch or back up; restore is a
  directory copy plus a container start.
- The origin is reachable only via the edge Caddy — M2's `/admin` ACL is enforceable.
- Cloudflare becomes a trusted handler of authentication material (master-password hash,
  session tokens) from M2 on; vault contents remain client-side encrypted throughout.
- Bitwarden cloud dependencies are explicit: installation ID/key retrieval, license retrieval,
  and any organization billing sync.
- Execution is gated: runbook 60 runs only after CR, step-by-step with operator confirmation;
  execution records land in a separate PR per operator policy.

### Alternatives Considered

- **External PostgreSQL** — rejected: a whole database server to install, patch and back up for
  a single-person vault; SQLite keeps backup/restore ownership in one directory.
- **VM instead of LXC** — rejected: far heavier than Lite's documented footprint; LXCs are the
  fleet norm for always-on services.
- **Docker on `lab`** — rejected: `lab` is mid Docker→k3s migration (held in #199) and already
  carries Portainer, Zot, OpenCode.
- **VPN-first remote access (ADR 58's original point 6)** — superseded by the operator's
  explicit acceptance of Cloudflare Tunnel, recorded in the ADR 58 amendment; the mandated
  security tests remain as gates.
- **step-ca leaf on the guest instead of self-signed** — deferred: possible future improvement;
  M1 follows the `auth.internal` precedent (self-signed guest cert + skip-verify hop).

## References

- [ADR 58 — official Bitwarden Lite decision](58-bitwarden-lite-password-manager.md) (amended 2026-12-26)
- [Research 61 — self-hosted Bitwarden password vault](../research/61-bitwarden-self-hosted-password-vault.md)
- [Issue #254 — Self-host Bitwarden password manager](https://github.com/jaroslaw-bagnicki/Homelab/issues/254)
- [Runbook 60 — deploy Bitwarden Lite](../runbooks/60-deploy-bitwarden.md)
- [ADR 34 — LAN TLS-only](34-lan-tls-only.md) · [ADR 49](49-backup-3-2-1-strategy.md) · [ADR 50](50-backblaze-b2-offsite-backup.md)
