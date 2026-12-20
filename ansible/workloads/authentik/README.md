# Authentik workload — ansible-side facts

Deploys the fleet identity provider on the `auth` guest (**LXC 250, `192.168.2.250` on
`pve2`**) per [issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) and
[ADR 44](../../../docs/decisions/44-authentik-identity-provider.md) (amended 2026-12-19:
**Authentik-local users** are the only source). Operational steps:
[runbook 53](../../../docs/runbooks/53-deploy-authentik.md).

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
  UI is for exploring, the repository is the source. Applied at deploy/execution time;
  validate each file against the pinned release (runbook 53 §7).

## Idempotency nuance (measured pattern from runbook 33)

`pull: always` re-checks the pinned tag on every run, so the deploy task reports
`changed` even when nothing drifted — literal `changed=0` is not expected. Image bumps
are deliberate: edit the tag in `defaults/main.yml`, re-run with `--diff`.

## Verify at execution (pinned-release drift)

- Image tags in `defaults/main.yml` (`authentik_tag`, `authentik_postgres_tag`) against
  the current Authentik release notes.
- Env flag names in `templates/authentik.env.j2` (`AUTHENTIK_DISABLE_UPDATE_CHECK`,
  `AUTHENTIK_ERROR_REPORTING__ENABLED`, `AUTHENTIK_BOOTSTRAP_TOKEN`) against the pinned
  release's documentation.
- Health endpoints used in runbook 53 §5 (`/-/health/live/`, `/-/health/ready/`).

## Run

```powershell
# base guest first, then the workload (from a LAN workstation, after CR):
ansible-playbook ansible/playbooks/playbook-auth.yml --diff
ansible-playbook ansible/workloads/authentik/authentik-playbook.yml --diff
```
