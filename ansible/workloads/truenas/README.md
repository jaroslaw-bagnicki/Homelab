# TrueNAS workload — API convergence for `nas`

Self-contained recipe: `ansible-playbook ansible/workloads/truenas/truenas-playbook.yml`.
Companion procedure: [runbook 62](../../../docs/runbooks/62-truenas-scale-install.md) (§5).
Decision authority: [ADR 62](../../../docs/decisions/62-truenas-scale-on-beetle.md) (decision 5,
amended 2026-12-31).

## Design — single writer for DB-tracked state

TrueNAS keeps its configuration in the middleware DB and generates `/etc` from
it. Manual edits (UI or shell) to DB-tracked state drift silently until the next
middleware regeneration. This workload makes the **API the single writer** for
that state:

- Desired state is declared in `truenas/defaults/main.yml` (overridable via
  `host_vars/nas.yml`, created at re-enrollment if overrides are ever needed) —
  i.e. in Git, reviewable.
- The playbook converges it through the same API the UI uses
  (GET → merge desired keys over the live response → PUT only on drift), so
  fields the role does not manage are never clobbered.
- Re-run after any manual UI edit: drift appears as a PUT in the run. The
  `report.yml` tasks read the state back as visible evidence.

All tasks are delegated to the controller — configuration goes through the API,
never over SSH. `hosts: nas` gives inventory-enrollment semantics;
`gather_facts: false` means no SSH connection to the appliance is ever made.

## Running

```powershell
# Controller, from the repo root. nas must be enrolled under the dedicated
# [truenas] inventory group first (runbook 62 §5 step 1 — never [physical]).
$env:TRUENAS_API_KEY = "<from the secret store of record>"   # never committed
$env:TRUENAS_ADMIN_PASSWORD = "<only needed on first create>"
$env:TRUENAS_UPS_MONITOR_USER = "<upsmon monitor account — runbook 30>"
$env:TRUENAS_UPS_MONITOR_PASSWORD = "<from the secret store of record>"
ansible-playbook ansible/workloads/truenas/truenas-playbook.yml
```

Key lifecycle (runbook 62 §4/§5): the first run may use a temporary root-scoped
bootstrap key; the steady-state key belongs to `netadmin` (created by the first
run) — replace it and revoke the bootstrap key before M1 completes, so root
stays break-glass with no stored credential.

Secrets (`TRUENAS_API_KEY`, `TRUENAS_ADMIN_PASSWORD`, `TRUENAS_UPS_MONITOR_USER`,
`TRUENAS_UPS_MONITOR_PASSWORD`) are injected at run time from the secret store
of record — never committed. **Every API task is `no_log`** (PR #279 review
round 2): the bearer token must never appear in verbose output, so task detail
is censored by design — drift evidence is the changed status of the PUT tasks
plus the report debug output (whitelisted non-secret fields only).

## What is converged

| State | Task file | Notes |
|---|---|---|
| Transport + API key probe | `tasks/preflight.yml` | Fails loud on unreachable API / rejected key / missing REST |
| Hostname, domain, IPv4 gateway | `tasks/general.yml` | `network/configuration`, merge pattern |
| Timezone | `tasks/general.yml` | `system/general`, merge pattern |
| Admin user (create-if-missing, built-in administrators group assigned in the create path) | `tasks/users.yml` | Password only on create, `no_log`; existing users never modified; post-create verify fails loud if the 25.10.10 schema shapes differ |
| SSH service enabled at boot + started | `tasks/services.yml` | 25.10 schema: `service.update` `enable` (boot) + `POST /service/control` (running) — verified against api.truenas.com v25.10 |
| UPS secondary config + service | `tasks/services.yml` | `PUT /ups` merge; credentials `no_log`; same enable + control pattern for the service |
| Converged-state report | `tasks/report.yml` | Read-back evidence |

## Opt-in (verify payload shapes against the live `/api/docs` first)

| State | Flag | Why gated |
|---|---|---|
| Static interface IP | `truenas_manage_interface` | Applying it drops the API connection mid-run; payload shape (`aliases[]` vs `ipv4_addresses[]`) differs across releases |
| Nameservers | `truenas_manage_nameservers` | REST payload shape (flat `nameserver1..3` vs `nameservers[]`) must be confirmed on 25.10.10 |
| Additional admin groups (beyond the built-in administrators group) | `truenas_manage_admin_group` | Group member field shape (names vs ids) must be confirmed |
| UI certificate import + activation | `truenas_manage_ui_certificate` | 25.10 schema: `POST /certificate` with `create_type: CERTIFICATE_CREATE_IMPORTED` (internal CA removed in Goldeye); replacement is deliberate — content mismatch fails loud, never a silent swap; cert generation stays a controller openssl step (runbook 62 §2) |

Until a flag is enabled, the corresponding runbook 62 step stays the manual
procedure (§3 static IP, §4 admin user).

## Transport

- **Pinned 25.10.10: REST `/api/v2.0`** — still served but **deprecated**
  upstream (daily appliance alerts on REST use from 25.10.1). The preflight
  probes `GET /system/info` and fails loud if REST is not served or the key is
  rejected.
- **TLS verification:** `truenas_validate_certs` turns on automatically when
  `truenas_ca_bundle` is set (controller path to the CA PEM, wired as `ca_path`
  on every API task). It stays off **only** during the self-signed bootstrap
  (runbook 62 §2) — HTTPS then encrypts but does not authenticate; flip both
  once the UI serves a step-ca leaf (#278).
- **27.0 removes REST entirely** (WebSocket JSON-RPC 2.0 only, released
  2026-12-08). Before any upgrade past 25.10, this role needs a WebSocket
  transport (custom module or `community.general` WebSocket connection with
  `auth.login_with_api_key` + JSON-RPC method calls). Endpoint *method names*
  (`network.configuration.update`, `interface.update`, `service.update`,
  `ups.update`, `user.create`) carry over; the transport does not.
- Verify endpoint payload shapes against the appliance's own interactive docs
  at `https://<host>/api/docs` at first execution — the role fails loud on
  unexpected responses rather than guessing.

## Verification status (honest)

Authored 2026-12-31 on the `docs/add-truenas-install-runbook` branch.

- **`ansible-lint` passed** — 2026-12-31, in the repo dev container
  (`funny_goodall`): ansible-lint 26.11.1 / ansible-core 2.22.1,
  `ansible-lint ansible/workloads/truenas/truenas-playbook.yml
  ansible/workloads/truenas/truenas` → **0 failures, 0 warnings, 13 files,
  production profile** (repo `ansible.cfg` honored). First runs found
  `literal-compare` false-positives (the rule's regex reads the `true` prefix
  of `!= truenas_…` names — fixed with the `tn_` fact prefix and parenthesized
  comparison RHS), 1× jinja spacing, 1× line-length; all fixed, re-runs clean.
- **`ansible-playbook --syntax-check` passed** with a stub `nas` inventory.
- **Not yet executed against a live appliance** — the Beetle is still shut
  down on OMV; the first live run happens at M1 execution (runbook 62 §5).
  Payload field names that could not be verified from here remain flag-gated
  (above) or covered by the fail-loud preflight.
