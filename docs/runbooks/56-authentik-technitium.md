# Authentik + Technitium DNS — SSO for the admin console (dns.internal)

> ✅ **Status: executed §1–§4 2026-12-22 — gate passed both directions** (member lands as
> Administrator via the `groups` claim, non-member refused at the IdP, local admin
> break-glass works). §2 step 5 entitlement cancelled as not needed (see §4 record).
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

## 2. Authentik side — blueprint `03-technitium-oidc.yml` ✅ steps 1–4 done 2026-12-22; step 5 cancelled

1. **Validate + import** the blueprint via the bootstrap-token API (multipart
   `-F file=@...`, the runbook 55 §1 pattern): provider `technitium`
   (confidential, `authorization_code`, strict redirect
   `https://dns.internal/sso/callback`), application slug `technitium`, gate via the
   shared `homelab-admins` group (blueprint 00) + expression policy + binding (the
   `02-proxmox-oidc.yml` pattern; consolidated 2026-12-22).
2. **Add `jarek` to `homelab-admins`** (API or UI).
3. **Client secret custody** — auto-generated at import; read once via the API at
   §3 execution and POSTed straight into Technitium's `sso/set` in the same
   session — **not in Git, not in AKV, never printed, never persisted**
   (mirrors the Proxmox decision 2026-12-22; API-driven hand-off per operator
   decision 2026-12-22). Redact whole lines, never pattern-match values.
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
   at authoring time): name `homelab-admins`, application = the `technitium`
   app, bound to the `homelab-admins` group. Until the attrs are verified,
   this stays an execution-time API step; the blueprint declaration follows.
   → **Cancelled 2026-12-22**: the §4 gate proved Technitium consumes the `groups`
   claim (mapping worked while `roles` was empty) — no entitlement or custom mapping
   needed (live schema finding: no user/group binding fields on ApplicationEntitlement).

> **Execution record — 2026-12-22 (§2 steps 1–4)** · operator-confirmed go:
>
> - **Blueprint validated + imported**: validate `success=true` (10 info logs, zero
>   errors/warnings), import `success=true, imported=true`. All responses passed
>   through a jq filter stripping `client_secret`/`clientSecret` before display.
> - **Objects created**: OAuth2 provider pk 14 (`technitium`, client_id
>   `technitium`), application pk `9685f8bd-3653-4e5b-9fd1-d43865fd7e97` (slug
>   `technitium`, name "Technitium DNS"), group pk
>   `40a7e9b6-d090-4fb0-86a6-d497d501f7fc` (`technitium-admins`), expression policy
>   pk `9d318834-f259-4f7c-85af-e0cf0aac9f9d` (`technitium-admins-members`), policy
>   binding (created by the import).
> - **jarek added to `technitium-admins`**: user pk 5 via `PATCH` with
>   `{"users": [5]}` — finding: the `members` field is not writable, `users` is;
>   verified `users_obj: ["jarek"]`.
> - **Client secret NOT read in §2** — per the §3 API-driven amendment it is
>   read at §3 execution and POSTed straight into Technitium `sso/set` in the
>   same session (never printed, never persisted).
> - **Step 5 (application entitlement) — finding, decision pending**: the live
>   schema shows `ApplicationEntitlement` = {`pbm_uuid`, `name`, `app`, `app_name`,
>   `app_slug`, `attributes`} with **no user/group binding fields**, and neither
>   the User nor Group schema carries entitlement fields; the binding mechanism
>   is unclear (`pbm_uuid` hints at policy-binding linkage). Creation deferred
>   pending operator decision — the §4 gate test empirically decides whether the
>   `roles` claim is needed at all (the `groups` claim via the profile mapping is
>   already emitted; the attached entitlements mapping currently emits
>   `roles: []`, harmless).
> - **Step 5 disposition**: deferred per operator decision 2026-12-22 (option a), then
>   **cancelled as not needed** — the §4 gate proved Technitium consumes the `groups`
>   claim (the mapping worked while `roles` was empty).

## 3. Technitium side — API-driven ✅ done 2026-12-22

Amended 2026-12-22 during execution (operator decision): the SSO config is
fully API-settable — `GET /api/admin/sso/get` verified live on 15.6.1 returning
the full schema (`ssoEnabled`, `ssoAuthority`, `ssoClientId`, `ssoClientSecret`,
`ssoMetadataAddress`, `ssoScopes`, `ssoAllowSignup`,
`ssoAllowSignupOnlyForMappedUsers`, `ssoGroupMap`); the write call is what the
console itself uses. The browser is needed only for the §4 gate tests and the
break-glass rehearsal.

1. **Browser break-glass rehearsal (operator)** — log in as local admin at
   `https://dns.internal` with the AKV `technitium-admin-password` before
   enabling SSO (the §1 API-level proof is already recorded).
2. **API login as local admin** (agent side) — credential staged to tmpfs
   mode 600, shredded after; session token never printed.
3. **Read the client secret once from Authentik** (provider `technitium`) and
   **POST it straight into Technitium** in the same session —
   `POST /api/admin/sso/set` (form-encoded; format verified against the Technitium
   source: WebServiceAuthApi.cs + auth.js + common.js `serializeTableData`):
   - `ssoEnabled=true` · `ssoAuthority=https://auth.internal/application/o/technitium/` (the issuer, from the discovery doc — the base URL would fail issuer validation)
   - `ssoMetadataAddress=https://auth.internal/application/o/technitium/.well-known/openid-configuration`
   - `ssoClientId=technitium` · `ssoClientSecret=<read from Authentik, never printed>`
   - `ssoScopes=openid|profile|email|entitlements` (pipe-separated table format, like the group map)
   - `ssoAllowSignup=true` · `ssoAllowSignupOnlyForMappedUsers=true`
   - `ssoGroupMap=homelab-admins|Administrators` (pipe-separated; verified via round-trip)
4. **Verify the round-trip** — `GET /api/admin/sso/get` echoes the config
   (⚠ never print `ssoClientSecret`); `/api/status` → `"ssoEnabled":true`.
5. **Restart watch** — the set restarts the web service to apply the OIDC
   middleware. ⚠ Verify whether port 53 also bounces (`edge` is the sole
   fleet resolver): watch `dig @192.168.2.240 edge.internal` from any fleet
   node during the set.

> **Execution record — 2026-12-22 (§3, API-driven)** · operator-confirmed go:
>
> - **Payload format verified against the Technitium source** (WebServiceAuthApi.cs,
>   auth.js, common.js `serializeTableData`): POST form-encoded to
>   `/api/admin/sso/set`; `ssoScopes` and `ssoGroupMap` are pipe-separated table
>   data; the GET masks `ssoClientSecret` as `************`.
> - **Issuer correction applied**: `ssoAuthority` = the full issuer
>   `https://auth.internal/application/o/technitium/` (from the discovery doc) —
>   the drafted base URL would have failed issuer validation.
> - **Set executed**: secret read once from Authentik provider pk 14 (len 128,
>   never printed) and POSTed in the same session; response `status: ok` echoing
>   the full config — `ssoEnabled:true`, scopes `[openid, profile, email,
>   entitlements]`, group map `technitium-admins → Administrators`.
> - **Round-trip verified**: `GET /api/admin/sso/get` echoes the config;
>   `/api/status` → `"ssoEnabled":true`; the login page now renders the
>   Single Sign-On option.
> - **DNS watch**: 45 × 1 s queries to `192.168.2.240:53` spanning the set and
>   restart — **0 failures**; the web-service restart did not bounce port 53.
> - Secret hygiene: admin password, admin session token, bootstrap token and the
>   watch log all shredded after; the client secret existed only in shell
>   variables within the single session.

> **Execution record — 2026-12-22 (admin-group consolidation, operator decision)** ·
> single `homelab-admins` group for the human admin planes (one-operator fleet):
>
> - **Blueprint 00 updated + imported**: group `homelab-admins` pk
>   `5cb6b7a1-45fb-4bed-9f6b-42cb5451bb08` created; jarek (pk 5) added.
> - **Both gate policies re-pointed**: `proxmox-admins-members` (pk 9c8dffaa…) and
>   `technitium-admins-members` (pk 9d318834…) expressions now check
>   `homelab-admins` — bindings untouched (REST PATCH on bindings returns HTTP 500
>   in this Authentik version; identifiers kept stable instead).
> - **Old groups emptied** (deleted at close-out 2026-12-22, see Follow-ups):
>   `proxmox-admins`, `technitium-admins` had no members.
> - **Technitium group map updated** via `sso/set`: `homelab-admins → Administrators`
>   (full config re-POSTed, secret read once again, never printed).
> - **Loose end resolved 2026-12-22**: the shared `homelab-admins-members` policy
>   from an earlier blueprint-00 draft was unreferenced and has been deleted at
>   close-out, together with the legacy groups (see Follow-ups).
> - **Proxmox SSO re-verified post-consolidation** (operator browser, 2026-12-22):
>   logout → SSO login still works with the re-pointed `proxmox-admins-members`
>   expression. The non-member refusal on Proxmox was not re-tested after the
>   consolidation (proven pre-consolidation; optional re-check).

## 4. Gate ✅ done 2026-12-22 (operator browser)

1. Login page shows a **"Login with SSO"** button; `api/status` shows
   `"ssoEnabled":true`.
2. **Member path**: log out → "Login with SSO" → Authentik → `jarek` + MFA →
   lands in the console as **Administrator** (auto-provisioned on first SSO
   login).
3. **Non-member path**: `akadmin` (not in `homelab-admins`) is refused at the
   IdP by the named binding (executed 2026-12-22 — the IdP denial stops the
   flow before Technitium sees a login, so the Technitium-side group-map
   refusal is not exercised by this test).
4. **Break-glass**: local admin login still works with SSO enabled.
5. ⚠ **Verify which claim Technitium consumed** (its claim name is undocumented):
   inspect the token claims at the authorize/token step — if the member lands as
   Administrators, the matching claim is proven; if login is rejected with
   mapped-user-only signup, a claim mismatch is the first suspect (adjust the
   Group Map remote name or the scope field accordingly).

> **Execution record — 2026-12-22 (§4 gate, operator browser)** · all gate items passed:
>
> - **Member path PROVEN**: SSO login as `jarek` + MFA landed in the console as
>   **Administrator** — profile shows Type `Remote/SSO`, 2FA `SSO Managed`,
>   Member Of `Administrators` (screenshot evidence). Username claim used by
>   Technitium: the email (`jarek@example.com`, sanitized).
> - **Claim question ANSWERED (§4 step 5)**: the mapping worked while the `roles`
>   claim was empty (no entitlements exist) — Technitium consumes the **`groups`**
>   claim (profile scope mapping), matching the Pocket-ID guide. The entitlement/
>   roles path is **not needed**; §2 step 5 is cancelled, not just deferred.
> - **Non-member path PROVEN**: `akadmin` SSO login refused at the IdP — Authentik
>   "Permission denied", naming the binding: 'Binding from Technitium DNS #0 to
>   Policy technitium-admins-members' returned 'False' (screenshot evidence; the
>   legacy policy name is the stable identifier, its expression now checks
>   `homelab-admins`).
> - **Break-glass PROVEN**: local `admin` login works with SSO enabled — profile
>   shows Type `Local`, Member Of `Administrators` (screenshot evidence).
> - **SSO button**: login page renders the Single Sign-On option; `/api/status`
>   → `"ssoEnabled":true` (verified at §3).

## Verification Checklist

- [x] §1 detection done 2026-12-22 — version 15.6.1 ≥ 15.2, console reachable, break-glass proven (API level; browser rehearsal at §3 step 1)
- [x] §2 blueprint imported 2026-12-22, `jarek` in `homelab-admins` (consolidated gate; legacy `technitium-admins` emptied), secret hand-off executed on-the-fly at §3 (step 5 entitlement cancelled — not needed, see §4 record)
- [x] §3 SSO configured via API 2026-12-22, group map applied, restart survived (DNS watch: 0 failures)
- [x] §4 gate passed 2026-12-22 — jarek lands as Administrator (`groups` claim proven), akadmin refused at the IdP (named binding), local admin break-glass works

## Follow-ups

- **Least privilege** — a future `technitium-dns-admins` group mapped to local
  `DNS Administrators` instead of full `Administrators`.
- **MFA enforcement gap** — runbook 54 Follow-ups (never block `akadmin`).
- **Upgrades** — `technitium_upgrade: true` with a deliberate sha256 bump.
- **Legacy object cleanup** — ✅ done 2026-12-22 (operator confirm): deleted the
  emptied `proxmox-admins` / `technitium-admins` groups and the orphaned shared
  policy `homelab-admins-members` (pk `8590dd52…`) via the API (HTTP 204 each).
  Verified before deletion: 0 members, no expression/binding/blueprint reference.
  The live gate policies `proxmox-admins-members` / `technitium-admins-members`
  were deliberately kept — stable identifiers bound to the apps; post-delete
  check confirmed both bindings and expressions intact.

## References

- [Runbook 37](37-deploy-internal-access-stack.md) — `dns.internal` console publishing · [runbook 55](55-authentik-proxmox.md) — the Proxmox SSO pattern this mirrors · [runbook 54](54-deploy-authentik.md) — bootstrap token
- [ADR 44](../decisions/44-authentik-identity-provider.md) · [ADR 40](../decisions/40-internal-dns-proxy-edge.md) · [Plan 01](../plans/01-identity-and-access-stack.md)
- [#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) · vendor SSO docs (technitium.com) + the pocket-id.org Technitium client guide (field semantics)
