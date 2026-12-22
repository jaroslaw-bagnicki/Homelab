# Authentik + step-ca — OIDC application and CA-side wiring (stage 4, #166)

> ⚠ **Provenance.** §1 moved verbatim from runbook 54 §8 (via the short-lived runbook 55)
> on 2026-12-20; execution records reference the original numbering. §2 is the CA-side
> wiring that was always stage 4 scope — authored 2026-12-20, **NOT executed**, every
> step ⏸ operator confirmation, all flags ⚠ verify against the live CLI/CA at execution.
> Decisions: [ADR 44](../decisions/44-authentik-identity-provider.md) ·
> [ADR 41](../decisions/41-ssh-certificates-step-ca.md). Tracked in
> [#166](https://github.com/jaroslaw-bagnicki/Homelab/issues/166).
>
> ⚠ **Status: §1 done 2026-12-20 (gate proven both directions); §2 pending.**
> Execution order: runbook 55 (Proxmox SSO) done 2026-12-22; runbook 56 (Technitium
> SSO) authored 2026-12-22, NOT executed; this runbook's §2 stays ⏸ operator confirmation.

## 1. OIDC application for `step-ca` — done 2026-12-20 (gate proven both directions)

1. Create an **OAuth2/OIDC provider + application** in Authentik, bound to the
   **`homelab-ssh` group** — non-members cannot complete the flow. The gate lives here
   because self-hosted `step-ca` applies policy only at authority level and has no
   per-provisioner policy.
2. Redirect URI: the `step-ca` OIDC provisioner's callback (see
   `ansible/workloads/step-ca/step_ca/tasks/ssh_ca_provisioners.yml` and #166) — record
   the exact URL here at execution.
3. Publish to Key Vault for the `step_ca` role (#166): discovery URL, client ID, client
   secret — **confirm the exact secret names against the `step_ca` role defaults at
   execution** before writing them (proposed: `authentik-stepca-discovery-url`,
   `authentik-stepca-client-id`, `authentik-stepca-client-secret`).
4. Agree the claim used as the SSH principal (`preferred_username` vs `email`) and
   confirm it matches the `authority.policy.ssh` rule — a mismatch is a silent denial.
5. Declare the provider/application as a blueprint in `blueprints/` (validated at
   execution), so the app is reproducible from Git.

> **Execution note — 2026-12-20 (pre-§1 policy audit, read-only):** the live CA authority
> policy allows user principals **only** `automation` + `agent-ai` and user emails **only**
> `@internal` — but the operator's address is `@bagnicki.net`. An OIDC-issued human
> certificate would be **silently denied** unless stage 4 additively extends the policy
> (human principal + email domain) or maps the SSH principal to `preferred_username` and
> keeps email out of the certificate principals. Machine accounts (`automation`,
> `agent-ai`) are unaffected either way — their JWK provisioner path never touches
> Authentik.

**Verify:** a user **outside** `homelab-ssh` is
**refused** the OIDC flow (no token `step-ca` will accept); a member completes it.

> **Execution record — 2026-12-20 (§1 applied; refusal and member gates proven)** ·
> operator-confirmed ("go with step 8"), API-driven with the runbook 54 §4 bootstrap token (values
> never printed):
>
> - **Blueprint `01-stepca-oidc.yml` authored with the importer's canonical tags** —
>   `!Find [model, [field, value]]` for managed defaults and `!KeyOf <entry id>` for
>   cross-entry references, verified against the image's own
>   `/blueprints/testing/oidc-conformance.yaml`. Raw UUID/name string references are
>   rejected ("Expected pk value, received str") — the first draft's pinned-pk approach
>   failed validate/import on exactly that. Validated via
>   `POST /api/v3/managed/blueprints/validate/` (all 4 entries, no drift), then imported
>   via `/import/`.
> - **Objects created:** expression policy `stepca-homelab-ssh-members`
>   (`return request.user.groups.filter(name="homelab-ssh").exists()` — the 2026.11
>   relation, per the image's default profile scope mapping; no group-policy model exists
>   after the RBAC rewrite), OAuth2 provider `step-ca` (confidential, `authorization_code`
>   only, **strict redirect `http://127.0.0.1:10000`** — fixed loopback URI because the
>   step CLI binds a random port by default; stage 4 sets the provisioner
>   `listenAddress` to match, openid/profile/email scope mappings, claims in id_token),
>   application `step-ca` (slug `step-ca`), policy binding order 0 `failure_result: false`.
> - **Client secret auto-generated at import** (128 chars), read once via the API and
>   stored in Key Vault — `authentik-stepca-client-secret`, `authentik-stepca-client-id`
>   (`step-ca`), `authentik-stepca-discovery-url` — all `Enabled`, values never printed.
>   Discovery endpoint answers 200 (issuer `https://auth.internal/application/o/step-ca/`).
> - **Refusal gate PROVEN:** drove the flow end-to-end via curl as `akadmin` (non-member,
>   password-only — MFA stage skipped, no device) → the authorize endpoint returned
>   **"Permission denied … Policy binding 'Binding from step-ca SSH certificates #0 to
>   Policy stepca-homelab-ssh-members' returned result 'False'"**; no code issued.
> - **Member gate PROVEN (operator browser test):** `jarek` completed the flow in the
>   browser and landed on `http://127.0.0.1:10000/?code=…&state=gatetest` (connection
>   refused, as expected — nothing listens yet). The single-use code was then exchanged
>   server-side at the token endpoint (HTTP 200, Bearer, 1 h) — the signed `id_token`
>   claims are the authoritative proof: `preferred_username: jarek`,
>   `email: jarek@bagnicki.net`, `groups: ['authentik Admins', 'homelab-ssh']`,
>   `aud: step-ca`. (The browser reused the existing session, so `last_login` did not
>   change — the signed claims, not the login timestamp, prove the member path.) The
>   agreed SSH-principal claim `preferred_username` is present and correct for stage 4.
> - **Stage 3 exit gate PASSED both directions:** non-member refused (no code), member
>   completes (code → token → claims).

## 2. Wire the CA side + host mapping (stage 4 remainder)  ⏸ needs confirmation per step

> **Design basis — settled with the operator 2026-12-22.** The certificate principal
> stays the Authentik identity (`jarek`, claim `preferred_username`); **no `jarek` Unix
> account is created** — OS login stays local
> ([ADR 55](../decisions/55-withdraw-freeipa-domain.md)) and each host maps the
> principal to the **`fleetadm`** account via `AuthorizedPrincipalsFile`
> ([ADR 41](../decisions/41-ssh-certificates-step-ca.md)): login is
> `ssh fleetadm@<host>`, never `ssh jarek@<host>`. The human principal line carries the
> **same sshd restrictions as the machine lines**
> (`no-port-forwarding,no-agent-forwarding,no-X11-forwarding`) — ADR 41 Consequences
> re-impose the fleet key's caps on the `AuthorizedPrincipalsFile` lines "before the
> first user certificate is accepted"; exempting the human line would require an ADR 41
> amendment. Step 5 (host mapping) was added the same day — without it, steps 2–4
> issue a certificate no host accepts.

The Authentik side (§1) is done; step-ca itself still has **no OIDC provisioner** —
`step ca provisioner list` on 2026-12-20 showed only `acme`, `admin@internal`,
`hosts@internal`, `sshpop`, `agent-ai@internal`, `automation@internal`. Until this
section runs, `step ssh login --provisioner oidc …` fails CLI-side with
"invalid value … for flag '--provisioner'".

1. **Fetch the §1 Key Vault values** (Az PowerShell, never print):
   `authentik-stepca-client-id`, `authentik-stepca-client-secret`,
   `authentik-stepca-discovery-url`.
2. **Add the OIDC provisioner on `ca`** (192.168.2.215) via the admin API pattern of
   runbook 40 — ⚠ exact `step ca provisioner add` flags against
   `step ca provisioner add --help` on the live CLI at execution:
   type OIDC, issuer = the discovery URL, client id/secret from step 1,
   **`listenAddress 127.0.0.1:10000`** — must match §1's strict redirect URI
   `http://127.0.0.1:10000` (the step CLI binds a random port by default); the SSH
   certificate template maps `preferred_username` → principal `jarek` (⚠ verify the
   template flags against the live CLI).
3. **Extend the authority policy additively** — the pre-§1 audit (2026-12-20) found user
   principals allowed only `automation` + `agent-ai` and user emails only `@internal`;
   an OIDC-issued human certificate would be **silently denied**. Allow the human
   principal `jarek` (claim `preferred_username`, agreed in §1); the email-domain
   question (`@bagnicki.net`) is resolved at execution against the live `ca.json` and
   what the certificate template actually places in the principals — ⚠ exact policy
   JSON shape at execution; machine accounts (`automation`, `agent-ai`) must stay
   untouched.
4. **Restart step-ca** — the running authority keeps the provisioner template it loaded
   at start (runbook 40 finding), so provisioner/policy changes need a restart;
   then `step ca provisioner list` must show the new OIDC provisioner and
   `step ca health` → ok.
5. **Map the human principal to `fleetadm` on the hosts** (added 2026-12-22). One-line
   change: add `jarek` to `security_ssh_authorized_principals.fleetadm` in
   `ansible/roles/security/defaults/main.yml` — the template already stamps the ADR 41
   restriction options on every line. `ansible-lint ansible/roles/security/` before
   commit; fleet rollout via the node playbooks **after CR** (deploy-after-CR rule —
   an unreviewed change is never deployed).
6. **End-to-end test from the operator workstation** (root cert fetched per the
   fingerprint-pinned `step ca root` flow):
   `step ssh login --provisioner <name> --ca-url https://ca.internal:9000 --root ./root_ca.crt`
   → browser opens `auth.internal` → log in as `jarek` + MFA → code returns to the CLI
   → token presented to step-ca → short-lived SSH certificate for principal `jarek`
   lands in the ssh-agent → **`ssh fleetadm@<host>` works** (certificate principal
   `jarek` accepted for the `fleetadm` account via the step-5 mapping; no `jarek` Unix
   account exists). A non-`homelab-ssh` user must be refused (the §1 gate).

**Verify:** member obtains a certificate whose principal is `jarek` and logs in as
`fleetadm`; non-member is refused; machine provisioners (`automation`, `agent-ai`)
still issue as before.

## Verification Checklist

- [x] §1 gate proven 2026-12-20 — akadmin (non-member) denied, no code issued; jarek
      (member) received a code, exchanged server-side for an id_token with
      `preferred_username: jarek` + `homelab-ssh` group claim (executed as runbook 54 §8)
- [ ] §2 OIDC provisioner present on `ca`; authority policy extended; restart done
- [ ] §2 host mapping: `jarek` in `security_ssh_authorized_principals.fleetadm`,
      rolled out fleet-wide after CR
- [ ] §2 end-to-end: `step ssh login` → MFA → certificate for principal `jarek` →
      `ssh fleetadm@<host>` works; non-member refused; machine provisioners unaffected

## Follow-ups

- **MFA enforcement** — see [runbook 54](54-deploy-authentik.md) Follow-ups: deferred
  until this runbook's §2 makes the certificate gate real; must never block `akadmin`.
- **PR close-out** — record the execution in #166 and close it when §2 passes.

## References

- [Runbook 54](54-deploy-authentik.md) — the Authentik init (§1–§7) · [runbook 40](40-deploy-ssh-certificates.md) — provisioner/admin-API pattern
- [ADR 44](../decisions/44-authentik-identity-provider.md) · [ADR 41](../decisions/41-ssh-certificates-step-ca.md) · [Plan 01](../plans/01-identity-and-access-stack.md) stage 4
- [Issue #166](https://github.com/jaroslaw-bagnicki/Homelab/issues/166) · [#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226)
