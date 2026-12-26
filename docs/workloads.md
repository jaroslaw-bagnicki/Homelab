# Workloads

Each workload in this repository is a self-contained recipe, runnable independently via `ansible-playbook ansible/workloads/<workload>/<workload>-playbook.yml`.

## Convention rules

- Workload recipe lives at `ansible/workloads/<workload>/<workload>-playbook.yml` next to its roles and ansible-side README.
- Standalone playbook entrypoint declared in the workload folder.
- Workloads do not import each other.
- Workloads do not declare shared `pre_tasks` in other workloads. The base `playbook.yml` may declare `pre_tasks` for shared resources (e.g. the `opencode_net` Docker network) that multiple workloads depend on — this is a base-setup concern, not a workload concern.
- Expose **HTTPS only** — plaintext HTTP is prohibited on the LAN ([ADR 34](decisions/34-lan-tls-only.md)); a plaintext listener needs an entry in that ADR's exception table.
- Adding a new workload:
  1. Create the workload folder under `ansible/workloads/<workload>/`.
  2. Add the playbook entrypoint (`<workload>-playbook.yml`), role recipes, and an ansible-side README inside it.
  3. Add a row to the "Index" table below.
  4. Add a row to `docs/overview.md` "What's Next", and a `CHANGELOG.md` entry on completion — the completing PR removes the row.
  5. Optionally: a runbook at `docs/runbooks/NN-deploy-<workload>.md`.

## Index

| Workload | Path | Purpose | Docs |
|---|---|---|---|
| Bitwarden Lite 🚧 | `ansible/workloads/bitwarden/bitwarden-playbook.yml` | Human password manager — official Bitwarden Lite (ADR 58, implementation ADR 59) on the `pwdman` guest (LXC 217 on `pve2`, `.217`), single container + local SQLite, secrets from AKV, `bitwarden.internal` via `edge` Caddy + step-ca leaf, edge-only origin (DOCKER-USER). ✅ **M1 executed 2026-12-26** (§1–§7, checklist complete); M2–M4 pending ([#254](https://github.com/jaroslaw-bagnicki/Homelab/issues/254)). | [Workload README](../ansible/workloads/bitwarden/README.md) · [Deploy — Runbook 60](runbooks/60-deploy-bitwarden.md) · [ADR 58](decisions/58-bitwarden-lite-password-manager.md) · [ADR 59](decisions/59-bitwarden-lite-implementation.md) |
| Authentik 🚧 | `ansible/workloads/authentik/authentik-playbook.yml` | Fleet IdP — Authentik on the `auth` guest (LXC 250 on `pve2`, `.250` freed by runbook 52), Compose server+worker+PostgreSQL (no Redis), **Authentik-local users** (ADR 44 amended 2026-12-19), secrets from AKV, `auth.internal` via `edge` Caddy + step-ca leaf, blueprints in Git. 🚧 **Authored 2026-12-20, execution pending** ([#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226)). | [Workload README](../ansible/workloads/authentik/README.md) · [Deploy — Runbook 54](runbooks/54-deploy-authentik.md) · [ADR 44](decisions/44-authentik-identity-provider.md) |
| OpenCode | `ansible/workloads/opencode/opencode-playbook.yml` | Per-project OpenCode server instances on `lab`'s dedicated `opencode_net` (migrated from cloudlab as-is — [runbook 47](runbooks/47-migrate-cloudlab-docker-to-lab.md)). ♻️ **Co-supported 2026-11-29** (was dormant per [ADR 53](decisions/53-adopt-mistral-vibe.md)) — no new instances. | [Workload README](../ansible/workloads/opencode/README.md) · [Deploy — Runbook 17](runbooks/17-deploy-opencode-on-lab.md) · [Provision — Runbook 18](runbooks/18-provision-opencode-instance.md) |
| Zot | `ansible/workloads/zot/zot-playbook.yml` | Self-hosted Zot OCI container registry on `lab`'s `homelab_net` (migrated from cloudlab as-is — [runbook 47](runbooks/47-migrate-cloudlab-docker-to-lab.md)) — htpasswd auth from AKV, on-demand pull-through cache for GHCR/mcr/Docker Hub, public at `zot.<domain>` via Cloudflare Tunnel + Caddy. | [Workload README](../ansible/workloads/zot/README.md) · [Deploy — Runbook 20](runbooks/20-deploy-zot.md) |
| VictoriaLogs | `ansible/workloads/victorialogs/victorialogs-playbook.yml` | Tier B log store — VictoriaLogs on the `vtstack` guest (LXC 214 on `pve1`), HTTPS + basic auth from AKV, 30-day retention, LAN-only. | [Workload README](../ansible/workloads/victorialogs/README.md) · [Deploy — Runbook 33](runbooks/33-deploy-victorialogs.md) |
| Private CA (`step-ca`) | `ansible/workloads/step-ca/step-ca-playbook.yml` | Fleet private CA — `step-ca` as a native systemd service on the `ca` guest (LXC 215 on `pve1`), TPM-bound intermediate and SSH CA keys, ACME issuance for LAN services and SSH host certificates. | [Workload README](../ansible/workloads/step-ca/README.md) · [Deploy — Runbook 35](runbooks/35-deploy-step-ca.md) · [Init/re-sign — Runbook 36](runbooks/36-private-ca-init.md) · [SSH certificates — Runbook 40](runbooks/40-deploy-ssh-certificates.md) |
| FreeIPA 🪦 | `ansible/workloads/freeipa/` 🪦 **removed 2026-12-20** (was `freeipa-server-playbook.yml` + `freeipa-client-playbook.yml`) | 🪦 **Retired 2026-12-20** — withdrawn per [ADR 55](decisions/55-withdraw-freeipa-domain.md), torn down per [runbook 52](runbooks/52-retire-freeipa-domain.md) (VM 250 + LXC 217 destroyed; DNS, Key Vault, uTrust and CA artifacts retired). History: Linux domain — FreeIPA server on the AlmaLinux 9 `ipa` VM (VMID 250 on `pve2`), realm `LAB.INTERNAL`, integrated DNS off, external-ca under the fleet root, dogtag for IPA's own service certificates; M3 operator user with password + uTrust TOTP + disposable pilot client | [ADR 55](decisions/55-withdraw-freeipa-domain.md) · [Runbook 52 — teardown](runbooks/52-retire-freeipa-domain.md) · [Deploy — Runbook 41](runbooks/41-deploy-freeipa-server.md) · [M3 operator — Runbook 51](runbooks/51-freeipa-operator-account.md) · [M3 pilot — Runbook 49](runbooks/49-freeipa-pilot-client.md) · [ADR 43](decisions/43-freeipa-domain-realm.md) |
