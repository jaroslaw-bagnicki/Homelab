# Blueprints — Authentik configuration as code (ADR 44 item 11)

Providers, applications, flows and groups are declared here, in Git — the UI is for
exploring, the repository is the source. The role copies this directory to
`/opt/authentik/blueprints/` on the guest (mounted into the server container at
`/blueprints/custom` — NOT over the whole `/blueprints`, which would shadow the image's
`system/bootstrap.yaml` and crash-loop the stack; runbook 54 §5 finding).

**Applying** happens at execution time (runbook 54 §7–§8), against the pinned release —
validate every file then; blueprint schema drifts between releases. Initial content:

- `00-groups.yml` — the authorization groups. `homelab-ssh` membership gates the
  step-ca OIDC application (M5): the gate lives in Authentik because step-ca has no
  per-provisioner policy. `homelab-admins` (added 2026-12-22) is the shared gate
  group for the human admin planes (Proxmox, Technitium, future consoles).
- `01-stepca-oidc.yml` — the step-ca OIDC provider + application (group-gated, M5).
- `02-proxmox-oidc.yml` — the ProxmoxVE OIDC provider + application (runbook 55,
  #226 M4): single strict redirect URI `https://proxmox.internal`; login gated by the
  shared `homelab-admins` group, blueprint 00 (expression policy + binding, step-ca
  pattern; the group is not synced into Proxmox) — roles live in Proxmox ACLs
  (`jarek@authentik` → Administrator).
- `03-technitium-oidc.yml` — the Technitium DNS console OIDC provider + application (runbook 56,
  #226): strict redirect `https://dns.internal/sso/callback`; login gated by the
  shared `homelab-admins` group, blueprint 00 (expression policy + binding); both
  group claims are emitted — `groups` via the profile mapping and
  `roles`/`entitlements` via the managed Application Entitlements mapping
  (retained compatibility-only; the live gate 2026-12-22 proved Technitium
  consumes `groups`, runbook 56 §4); no Application Entitlement object is
  required — runbook 56 §2 step 5 was cancelled; the
  Technitium group map assigns `homelab-admins` → local `Administrators`.
- `04-vault-oidc.yml` — the HashiCorp Vault OIDC provider + application (ADR 61 / #268,
  runbook 61 §7): strict redirects `https://vault.internal/ui/vault/auth/oidc/oidc/callback`
  (UI) + `http://localhost:8250/oidc/callback` (CLI); login gated by the shared
  `homelab-admins` group (expression policy + binding, the 02/03 pattern); client secret
  auto-generated at import and written straight into Vault's oidc config (no AKV, ADR 61).

Authored 2026-12-20 with the milestone-3 artifacts (#226); user/provider/application
blueprints are authored at M3, M4 and M5 execution and validated there; 03 authored
2026-12-22 ahead of its runbook 56 execution.
