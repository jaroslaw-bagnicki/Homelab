# bitwarden (Bitwarden Lite password manager)

Deploys **official Bitwarden Lite** ([ADR 58](../../../docs/decisions/58-bitwarden-lite-password-manager.md),
implementation decisions in [ADR 59](../../../docs/decisions/59-bitwarden-lite-implementation.md)) as a
single container on the `pwdman` guest (LXC 217 on `pve2`, `192.168.2.217`) — local SQLite,
`bitwarden.internal` via the `edge` Caddy with a step-ca leaf, edge-only origin. Milestone 1 of
[#254](https://github.com/jaroslaw-bagnicki/Homelab/issues/254); operational steps in
[runbook 60](../../../docs/runbooks/60-deploy-bitwarden.md).

## Files

- `bitwarden-playbook.yml` — standalone entrypoint (`hosts: pwdman`, role `bitwarden_stack`).
- `bitwarden_stack/defaults/main.yml` — all tunables: image + pinned tag, domain, SQLite, port,
  memory limit, Key Vault secret names, edge allow-from address.
- `bitwarden_stack/tasks/main.yml` — AKV lookup on the controller, directories, self-signed
  guest certificate (once), root-only `settings.env`, Compose file, Compose deploy via `docker_compose_v2`.
- `bitwarden_stack/templates/settings.env.j2` — upstream Lite variables (verified against
  `bitwarden/self-host` `bitwarden-lite/settings.env`); secrets injected at deploy time.
- `bitwarden_stack/templates/docker-compose.yml.j2` — single service, no secrets.
- `bitwarden_stack/handlers/main.yml` — restart via the Docker CLI path (no Python SDK).

## Parameters

| Var | Default | Notes |
|---|---|---|
| `bitwarden_image` / `bitwarden_tag` | `ghcr.io/bitwarden/lite` / `2026.11.0` | Pinned; verify against the current self-host release at execution time. |
| `bitwarden_domain` | `bitwarden.internal` | `BW_DOMAIN`; revisit in M2 if the public name differs. |
| `bitwarden_db_provider` | `sqlite` | Local SQLite — backup = consistent copy of the data dir. |
| `bitwarden_port_https` | `8443` | TLS listener; plaintext 8080 never published (ADR 34). |
| `bitwarden_memory` | `512m` | Guest sized 1 vCPU / 1 GiB (operator decision 2026-12-26). |
| `bitwarden_keyvault_name` | `homelab-bysxdb-kv` | Installation ID/key secret names below. |

## Notes

- **Secrets**: `scripts/New-HomelabBitwardenInstallationSecrets.ps1` stores the installation
  ID/key (from https://bitwarden.com/host/) in Key Vault; the role fetches them at deploy time
  via the `azure.azcollection.azure_keyvault_secret` lookup — never committed, never printed.
- **Base guest**: applied by `ansible/playbooks/playbook-pwdman.yml`
  (`common` → `ca_trust` → `security` → `docker_host` → `fluentbit`) — this workload assumes a
  Docker-capable Debian host.
- **Edge-only origin**: host setup, not workload scope (operator decision 2026-12-26) —
  Docker DNAT bypasses in-LXC UFW (runbook 33 §5), so `playbook-pwdman.yml` `post_tasks`
  restrict the published 8443 to the edge in the `DOCKER-USER` chain, persisted at boot by
  the `pwdman-docker-user.service` oneshot unit (runbook 02 §2 single-Caddy strategy;
  ADR 34 exception-table pattern, same as `docker_services` for the lab origin). Values in
  `host_vars/pwdman.yml`.
- **M1 scope**: LAN-only, synthetic data; registration stays at the upstream default until M2
  (hardening) sets `globalSettings__disableUserRegistration=true` + `adminSettings__admins`.
  `BW_ENABLE_ADMIN` stays enabled per upstream guidance.

---

[← Workloads index](../../../docs/workloads.md) · [Runbook 60](../../../docs/runbooks/60-deploy-bitwarden.md)
