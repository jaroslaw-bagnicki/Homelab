# Authentik + Technitium DNS — SSO for the admin console (dns.internal)

> ⚠ **Status: §1 done 2026-12-22; §2–§4 NOT executed** — every step ⏸ operator
> confirmation, all flags ⚠ verify against the live console/API at execution.
> Scope: the Technitium **admin console** only (`https://dns.internal` on `edge`,
> runbook 37) — the DNS service itself (port 53) is not behind SSO. Local admin
> login stays as the break-glass path. Decisions:
> [ADR 44](../decisions/44-authentik-identity-provider.md) ·
> [ADR 40](../decisions/40-internal-dns-proxy-edge.md). Tracked in
> [#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) (milestone
> placement is the operator's call).

## 1. Detection (read-only) ✅ done 2026-12-22

1. **Version** — Technitium SSO requires **15.2 or later** (vendor docs ⚠ confirm
   against technitium.com at execution). Check the console (Settings) or the API;
   if older, upgrade first via `technitium_upgrade: true` (role defaults — bump
   the pinned `technitium_portable_sha256` deliberately).
2. **Console reachable** — `https://dns.internal` answers the login page; on
   `edge`, `curl -s http://127.0.0.1:5380/api/status` shows `"ssoEnabled":false`
   (verified 2026-12-22).
3. **Break-glass rehearsed BEFORE enabling SSO** (the runbook 55 §2 principle) —
   local admin login (AKV `technitium-admin-password`) works at
   `https://dns.internal`.
4. **Authentik bootstrap token** available (runbook 54 §4 pattern; stage to a
   tmpfs file, mode 600, shred after use).

> **Execution record — 2026-12-22 (§1 detection, read-only)** · all four checks
> passed, no changes made:
>
> - **Version 15.6.1** (≥ 15.2 required — no upgrade needed), read from the admin
>   login response (`info.version`) via `https://dns.internal/api/user/login`.
> - **Console reachable**: login page HTTP 200 through the `edge` Caddy;
>   `/api/status` → `{"ssoEnabled":false,"server":"edge.internal","status":"ok"}`.
> - **Break-glass proven at API level**: local admin login with the AKV
>   `technitium-admin-password` succeeded (`isSsoUser:false`, token issued but never
>   printed); the browser rehearsal happens at §3 step 1 (operator logs in as
>   local admin before SSO is enabled).
> - **Bootstrap token**: `authentik-bootstrap-token` present + Enabled in
>   `homelab-bysxdb-kv` (metadata only, value never read).
> - Secret hygiene: admin password staged to tmpfs (mode 600) and shredded after
>   use; only non-secret fields were selected from API responses.

## 2. Authentik side — blueprint `03-technitium-oidc.yml` ⏸

1. **Validate + import** the blueprint via the bootstrap-token API (multipart
   `-F file=@...`, the runbook 55 §1 pattern): provider `technitium`
   (confidential, `authorization_code`, strict redirect
   `https://dns.internal/sso/callback`), application slug `technitium`, group
   `technitium-admins` + expression policy + binding (the `02-proxmox-oidc.yml`
   pattern).
2. **Add `jarek` to `technitium-admins`** (API or UI).
3. **Client secret custody** — auto-generated at import; read once via the API
   and hand straight to the operator for the console paste (§3) — **not in Git,
   not in AKV** (mirrors the Proxmox decision 2026-12-22; operator confirms at
   execution). Never print it; redact whole lines, never pattern-match values.
4. ⚠ **Claim design (verified live 2026-12-22):** Technitium's consumed
   group-claim name is **not documented** and community reports conflict
   (Pocket-ID guide: `groups`; Kanidm + Authentik integrations: `roles`).
   Authentik emits both — the **profile** mapping carries `groups`, the managed
   **Application Entitlements** mapping carries `entitlements` + `roles` — and
   the blueprint attaches both, so the Group Map remote name matches either
   claim. Set the Technitium scope field to `openid profile email entitlements`
   (the `entitlements` scope activates the roles mapping); if the console
   rejects an unknown scope, drop it and confirm at the §4 gate which claim
   Technitium actually consumed.
5. **Create the application entitlement** via the API (⚠ exact payload against
   the live schema at `/api/v3/core/application_entitlements/` — attrs unverified
   at authoring time): name `technitium-admins`, application = the `technitium`
   app, bound to the `technitium-admins` group. Until the attrs are verified,
   this stays an execution-time API step; the blueprint declaration follows.

## 3. Technitium console side (operator browser) ⏸

1. Log in as **local admin** (break-glass), open **Administration → SSO
   Providers**.
2. Fill in (⚠ exact field labels against the live console):
   - **Authority**: `https://auth.internal`
   - **Metadata Address**: `https://auth.internal/application/o/technitium/.well-known/openid-configuration`
   - **Client ID**: `technitium`
   - **Client Secret**: paste from §2
   - **Scopes**: `openid profile email entitlements` (see §2 step 4)
   - **Allow Signup**: enabled · **Allow Signup Only for Mapped Users**: enabled
3. **Group Map**: remote `technitium-admins` → local `Administrators` — the
   remote name matches either claim (`groups` via profile, `roles`/`entitlements`
   via the entitlements mapping; see §2 step 4).
4. **Save** — Technitium restarts its web service to apply the OIDC middleware.
   ⚠ Verify whether the restart also bounces port 53 (`edge` is the sole fleet
   resolver): watch `dig @127.0.0.1 edge.internal` during the save and plan the
   window accordingly.

## 4. Gate ⏸

1. Login page shows a **"Login with SSO"** button; `api/status` shows
   `"ssoEnabled":true`.
2. **Member path**: log out → "Login with SSO" → Authentik → `jarek` + MFA →
   lands in the console as **Administrator** (auto-provisioned on first SSO
   login).
3. **Non-member path**: `akadmin` (not in `technitium-admins`) is refused — at
   the IdP by the named binding, and at Technitium by the group map.
4. **Break-glass**: local admin login still works with SSO enabled.
5. ⚠ **Verify which claim Technitium consumed** (its claim name is undocumented):
   inspect the token claims at the authorize/token step — if the member lands as
   Administrators, the matching claim is proven; if login is rejected with
   mapped-user-only signup, a claim mismatch is the first suspect (adjust the
   Group Map remote name or the scope field accordingly).

## Verification Checklist

- [x] §1 detection done 2026-12-22 — version 15.6.1 ≥ 15.2, console reachable, break-glass proven (API level; browser rehearsal at §3 step 1)
- [ ] §2 blueprint imported, `jarek` in `technitium-admins`, secret handed over on-the-fly
- [ ] §3 SSO configured, group map applied, web-service restart survived
- [ ] §4 member login lands as Administrator, non-member refused, local admin break-glass works

## Follow-ups

- **Least privilege** — a future `technitium-dns-admins` group mapped to local
  `DNS Administrators` instead of full `Administrators`.
- **MFA enforcement gap** — runbook 54 Follow-ups (never block `akadmin`).
- **Upgrades** — `technitium_upgrade: true` with a deliberate sha256 bump.

## References

- [Runbook 37](37-deploy-internal-access-stack.md) — `dns.internal` console publishing · [runbook 55](55-authentik-proxmox.md) — the Proxmox SSO pattern this mirrors · [runbook 54](54-deploy-authentik.md) — bootstrap token
- [ADR 44](../decisions/44-authentik-identity-provider.md) · [ADR 40](../decisions/40-internal-dns-proxy-edge.md) · [Plan 01](../plans/01-identity-and-access-stack.md)
- [#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) · vendor SSO docs (technitium.com) + the pocket-id.org Technitium client guide (field semantics)
