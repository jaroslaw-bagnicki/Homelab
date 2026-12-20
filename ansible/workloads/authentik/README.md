# Authentik workload — ansible-side facts

Deploys the fleet identity provider on the `auth` guest (**LXC 250, `192.168.2.250` on
`pve2`**) per [issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) and
[ADR 44](../../../docs/decisions/44-authentik-identity-provider.md) (amended 2026-12-19:
**Authentik-local users** are the only source). Operational steps:
[runbook 54](../../../docs/runbooks/54-deploy-authentik.md).

## Shape

- **Compose stack** in `/opt/authentik`: `postgresql` (bridge-internal, not published),
  `server` (ports `127.0.0.1:9000` + `9443`), `worker` (mounts the guest's own Docker
  socket — root-equivalent **inside this guest only**, ADR 44 consequence). No Redis
  (removed upstream in 2025.10).
- **Networking decision** — bridge networking with `9000` published on **127.0.0.1 only**
  (plaintext HTTP never reaches the LAN, ADR 34) and `9443` published for the LAN. The
  `9443` publish goes through Docker's DNAT path, which **bypasses in-LXC UFW**
  (runbook 33 §5 finding) — acceptable because the listener is TLS; see
  `host_vars/auth.yml` for the host-networking follow-up if edge-only restriction of
  9443 is ever wanted. The `edge` Caddy proxies `auth.internal` → `https://192.168.2.250:9443`
  (`caddy_sites` entry, `tls_skip_verify` — Authentik serves its own certificate).
- **Secrets** — fetched from Azure Key Vault `homelab-bysxdb-kv` at deploy time via the
  `azure.azcollection.azure_keyvault_secret` lookup (controller needs `AZURE_CLIENT_ID`,
  `AZURE_CLIENT_SECRET`, `AZURE_TENANT_ID` + the `azure-identity`/`azure-keyvault-secrets`
  Python packages, runbook 33 prerequisites pattern). Names: `authentik-secret-key`,
  `authentik-postgres-password`, `authentik-bootstrap-token`. They land only in the
  root-only `authentik.env` (mode `0600`); the Compose file carries no secret.
- **Blueprints** — `blueprints/` holds the configuration-as-code (ADR 44 item 11); the
  UI is for exploring, the repository is the source. Mounted at `/blueprints/custom`
  (subpath — mounting over the whole `/blueprints` shadows the image's system
  blueprints and crash-loops the server). **Auto-discovery does not pick the subpath
  up** (observed 2026-12-20 on 2026.11.1): apply explicitly via
  `POST /api/v3/managed/blueprints/validate/` then `/import/` (multipart `file` field,
  bootstrap token or admin session) — runbook 54 §7.

## Idempotency nuance (measured pattern from runbook 33)

`pull: always` re-checks the pinned tag on every run, so the deploy task reports
`changed` even when nothing drifted — literal `changed=0` is not expected. Image bumps
are deliberate: edit the tag in `defaults/main.yml`, re-run with `--diff`.

## Verify at execution (pinned-release drift)

- Image tags in `defaults/main.yml` (`authentik_tag`, `authentik_postgres_tag`) against
  the current Authentik release notes. **2026-12-20: bumped to `2026.11.1`** (2025.10.1
  was out of security support since 2026-02-24); the bump also added
  `AUTHENTIK_WEB__BASE_URL` (required since 2026.11) and dropped the `/geoip` mount
  (the image now bundles DB-IP databases — an empty host dir would shadow them).
  `AUTHENTIK_LISTEN__TRUSTED_PROXY_CIDRS` is deliberately **not** set: the default list
  already covers the edge (`192.168.0.0/16`); narrowing to edge-only is a hardening
  follow-up to verify against the source IP the container sees through Docker DNAT.
- Env flag names in `templates/authentik.env.j2` (`AUTHENTIK_DISABLE_UPDATE_CHECK`,
  `AUTHENTIK_ERROR_REPORTING__ENABLED`, `AUTHENTIK_BOOTSTRAP_TOKEN`,
  `AUTHENTIK_WEB__BASE_URL`) against the pinned release's documentation.
- Health endpoints used in runbook 54 §5 (`/-/health/live/`, `/-/health/ready/`).

## Run

```powershell
# base guest first, then the workload (from a LAN workstation, after CR):
ansible-playbook ansible/playbooks/playbook-auth.yml --diff
ansible-playbook ansible/workloads/authentik/authentik-playbook.yml --diff
```
