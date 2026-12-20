# Authentik consumers — step-ca OIDC, protected services, backup

> ⚠ **Provenance.** Sections moved verbatim from [runbook 54](54-deploy-authentik.md)
> §8–§10 on 2026-12-20, when runbook 54 was scoped to Authentik init only (§1–§7).
> Execution records reference the original numbering (old §8 = §1 here, old §9 = §2,
> old §10 = §3). Decisions: [ADR 44](../decisions/44-authentik-identity-provider.md) ·
> [ADR 41](../decisions/41-ssh-certificates-step-ca.md). Tracked in
> [#166](https://github.com/jaroslaw-bagnicki/Homelab/issues/166) (stage 4) ·
> [#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226).
>
> ⚠ **Status: §1 done 2026-12-20 (gate proven both directions); §2–§3 pending.**
> Live execution runs step-by-step with operator confirmation.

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

> **Execution record — 2026-12-20 (§1 applied; refusal gate proven, member test pending)** ·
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

## 2. First protected services  ⏸ needs confirmation per service

1. **Netdata first** — it has no login today. Add `forward_auth` to the
   `netdata.internal` Caddy site pointing at the embedded outpost
   (`https://192.168.2.250:9443/outpost.goauthentik.io/auth/caddy` — ⚠ verify the exact
   Caddy snippet against the pinned release's docs at execution), with the authentik
   response headers copied. **Confirm with the operator before gating** — this is the
   first live SSO boundary.
2. **Grafana second** — native OIDC against the same provider (no forward auth stacked
   in front of an app that authenticates itself — ADR 44 item 5).
3. **Management planes** (Proxmox UI, Caddy admin, Portainer) join SSO **only behind a
   rehearsed break-glass path** (ADR 44 item 6 as corrected 2026-11-28): document the
   IdP-independent login first, test it, then gate — each plane is its own confirmation.

**Verify per service:** unauthenticated request to the service URL redirects to
Authentik; after login the service answers; the break-glass path still works with
Authentik stopped.

## 3. Backup pair, restore rehearsal, rebuild gate  ⏸ needs confirmation

The pair is **PostgreSQL dump + `AUTHENTIK_SECRET_KEY`** — MFA secrets and encrypted fields
are unreadable without the key (ADR 44 item 7). Interim target: **restic → Backblaze B2**
(ADR 49/50) until the TrueNAS target exists (ADR 44 amendment 2026-12-20); re-point when it
does. The repository follows ADR 50's shape — `s3:s3.eu-central-003.backblazeb2.com/homelab-restic`
over B2's S3-compatible endpoint (⚠ confirm the exact bucket, region and the Key Vault names of
the S3 credentials and the restic repo key at execution; runbook 07's Azure Blob path is
superseded by ADR 50).

**Backup — from a LAN workstation with restic installed and the B2 S3 credentials in the
environment (`AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` from Key Vault, never printed):**

```sh
export RESTIC_REPOSITORY="s3:s3.eu-central-003.backblazeb2.com/homelab-restic/authentik"
export RESTIC_PASSWORD=<restic repo key from Key Vault>   # ADR 50
restic init                                                # first use only

# 1. dump on the guest, streamed to the controller (no intermediate on the guest)
ssh fleetadm@192.168.2.250 'sudo docker compose -f /opt/authentik/docker-compose.yml exec -T postgresql \
  pg_dump -U authentik authentik' > /secure/tmp/authentik-pg.sql

# 2. place the secret key beside the dump in a root-only temp file (never printed)
umask 077
pwsh -NoProfile -Command "Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name authentik-secret-key -AsPlainText | Set-Content /secure/tmp/authentik-secret-key.txt"

# 3. back up the pair, apply retention, then shred the local copies
restic backup /secure/tmp/authentik-pg.sql /secure/tmp/authentik-secret-key.txt \
  --tag authentik --tag identity-pair
restic forget --tag authentik --keep-daily 7 --keep-weekly 4 --prune
shred -u /secure/tmp/authentik-pg.sql /secure/tmp/authentik-secret-key.txt
restic snapshots --tag authentik
```

**Restore rehearsal — the gate:**

```sh
restic restore latest --tag authentik --target /secure/tmp/authentik-restore
ls -l /secure/tmp/authentik-restore          # → authentik-pg.sql + authentik-secret-key.txt

# rebuild gate: stand a throwaway stack from the repo + the restored pair
# (fresh guest or container, /opt/authentik from git, env from the restored secret,
#  postgres seeded with the restored dump), then prove a login works — ADR 44 item 11.
# Record the RTO, then shred the restored secrets:
shred -u /secure/tmp/authentik-restore/authentik-secret-key.txt /secure/tmp/authentik-restore/authentik-pg.sql
```

Re-point the repository to the TrueNAS target when it exists (ADR 44 amendment 2026-12-20).

## Verification Checklist

- [x] §1 gate proven 2026-12-20 — akadmin (non-member) denied, no code issued; jarek
      (member) received a code, exchanged server-side for an id_token with
      `preferred_username: jarek` + `homelab-ssh` group claim (executed as runbook 54 §8)
- [ ] §2 Netdata behind forward auth; break-glass path tested with Authentik stopped
- [ ] §3 backup pair restored in a rehearsal; rebuild gate proven; RTO recorded

## Follow-ups

- **Stage 4 remainder (#166)** — wire the CA side: OIDC provisioner on step-ca
  (`listenAddress 127.0.0.1:10000`, matching §1's strict redirect) plus the authority
  policy extension for the human principal (`jarek`) and email domain (`@bagnicki.net`)
  — the pre-§1 audit found both currently denied. Not yet authored.
- **Backup re-point** — move the pair from interim B2 to the TrueNAS target when the
  cutover (idea 17 → superseding ADR 29) lands (ADR 44 amendment 2026-12-20).
- **MFA enforcement** — see [runbook 54](54-deploy-authentik.md) Follow-ups: deferred
  until §1 makes the certificate gate real; must never block `akadmin`.

## References

- [Runbook 54](54-deploy-authentik.md) — the Authentik init this content was split from (§1–§7)
- [ADR 44](../decisions/44-authentik-identity-provider.md) · [ADR 41](../decisions/41-ssh-certificates-step-ca.md) · [ADR 49](../decisions/49-backup-3-2-1-strategy.md) · [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) · [runbook 07](07-restic-backup.md)
- [Issue #166](https://github.com/jaroslaw-bagnicki/Homelab/issues/166) (stage 4) · [#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) · [Plan 01](../plans/01-identity-and-access-stack.md)
