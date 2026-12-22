# Authentik + step-ca — OIDC application and CA-side wiring (milestone 4, #166)

> ⚠ **Provenance.** §1 moved verbatim from runbook 54 §8 (via the short-lived runbook 55)
> on 2026-12-20; execution records reference the original numbering. §2–§5 are the
> CA-side wiring + host mapping that was always milestone 4 scope (#226 M5) — authored
> 2026-12-20 as §2, restructured 2026-12-22; §2–§5 all executed 2026-12-22 (§5 gate
> passed), all flags ⚠ verify against the live CLI/CA at execution.
> Decisions: [ADR 44](../decisions/44-authentik-identity-provider.md) ·
> [ADR 41](../decisions/41-ssh-certificates-step-ca.md). Tracked in
> [#166](https://github.com/jaroslaw-bagnicki/Homelab/issues/166).
>
> ⚠ **Status: §1 done 2026-12-20; §2–§5 all done 2026-12-22 — §5 gate PASSED**
> (OIDC login as `jarek` → certificate principal `jarek` → `ssh fleetadm@<host>`
> verified on lab + pve1) (restructured 2026-12-22 into detection / CA side / host
> mapping / gate, mirroring runbooks 55–56).
> Post-gate 2026-12-22: provisioner renamed `oidc` → `authentik` (operator request) —
> daily command: `step ssh login --provisioner authentik`.
> Execution order: runbook 55 (Proxmox SSO) done 2026-12-22; runbook 56 (Technitium
> SSO) executed 2026-12-22 (PR #238); this runbook's remaining steps stay ⏸ operator
> confirmation.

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
> certificate would be **silently denied** unless milestone 4 additively extends the policy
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
>   step CLI binds a random port by default; milestone 4 sets the provisioner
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
>   agreed SSH-principal claim `preferred_username` is present and correct for milestone 4.
> - **Milestone 3 exit gate PASSED both directions:** non-member refused (no code), member
>   completes (code → token → claims).
> - **2026-12-22 — display name simplified (operator request):** application renamed
>   `step-ca SSH certificates` → **`SSH certificates`** via API PATCH (bootstrap token
>   staged on tmpfs, shredded after; values never printed). Slug `step-ca`, issuer URL
>   and client ID unchanged — no client impact; blueprint `01-stepca-oidc.yml` updated
>   to match.
> - **2026-12-22 — §5 gate fixes (token claims, live + blueprint, no drift left):**
>   the first real `step ssh login` was refused by the CA twice, both diagnosed from
>   the CA log: (1) `email is not verified` — Authentik's **stock scope-email mapping
>   hardcodes `email_verified: False`** (confirmed in the image's own
>   `/blueprints/system/providers-oauth2.yaml`) and step-ca requires a verified email;
>   (2) `oidc token missing preferred_username claim` — the step CLI requests only
>   `openid email` scopes, so the stock *profile* mapping (which carries
>   `preferred_username`) is never triggered. Fixed via API: custom scope mapping
>   **`stepca-verified-email`** (scope `email`) returning `email`,
>   `email_verified: True` and `preferred_username` (from `request.user.username`),
>   swapped into the provider's `property_mappings` in place of the stock email
>   mapping (client ID/secret/redirect untouched). Blueprint `01-stepca-oidc.yml`
>   updated in the same change — the repo matches live. Note: `email_verified: True`
>   is an administrative assertion — valid here because accounts are admin-created
>   (no self-service signup, no email verification flow exists in this stack).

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
> amendment. §4 (host mapping) was added the same day — without it, §3 issues a
> certificate no host accepts.

## 2. Detection (read-only) ✅ done 2026-12-22

The Authentik side (§1) is done; step-ca itself still has **no OIDC provisioner** —
`step ca provisioner list` on 2026-12-20 showed only `acme`, `admin@internal`,
`hosts@internal`, `sshpop`, `agent-ai@internal`, `automation@internal`. Until the
CA-side sections run, `step ssh login --provisioner oidc …` fails CLI-side with
"invalid value … for flag '--provisioner'".

1. **Key Vault values present** — fetch the §1 secrets via Az PowerShell, never
   print: `authentik-stepca-client-id`, `authentik-stepca-client-secret`,
   `authentik-stepca-discovery-url`; confirm presence only.
2. **Live provisioner list** — `step ca provisioner list` on `ca` (192.168.2.215)
   still shows no OIDC provisioner; `step ca health` → ok.
3. **Live authority policy audit** — read `authority.policy.ssh` from the live
   `ca.json`; confirm the pre-§1 audit (2026-12-20) still holds: user principals only
   `automation` + `agent-ai`, user emails only `@internal`.
4. **Live CLI flags** — `step ca provisioner add --help` on the live CLI; record the
   exact OIDC flags (type, issuer, client id/secret, `listenAddress`, SSH template
   flags) before any change.
5. **Fleet reachability** — SSH to `ca` works with the fleet certificate
   (fleet-connect preflight); the runbook 40 admin-API pattern needs the admin
   credential staged, never printed.

> **Execution record — 2026-12-22 (§2 detection, read-only)** · operator go ("resume
> runbook 57 execution"); run from the dev container with the `agent-ai` certificate
> (key ID `agent-vibe`, pinned socket `/tmp/agent-ai.sock`) — all five checks passed,
> no changes made:
>
> - **KV values present** — `authentik-stepca-client-id` (7 chars), `-client-secret`
>   (128), `-discovery-url` (76), all `Enabled` in `homelab-bysxdb-kv`; values never
>   printed (lengths match the §1 record).
> - **Live provisioner list** — `acme`, `admin@internal`, `hosts@internal`, `sshpop`,
>   `agent-ai@internal`, `automation@internal`; **no OIDC provisioner** (unchanged
>   since the 2026-12-20 audit); `step ca health` → ok.
> - **Live authority policy** — `authority.policy.ssh.user.allow`: emails
>   `["@internal"]`, principals `["automation", "agent-ai"]` — the pre-§1 audit still
>   holds; §3 step 3 must additively allow principal `jarek` (email-domain question
>   resolved there against the template). Host allow-lists unchanged.
> - **Live CLI flags** — Smallstep CLI/0.31.1 on `ca`; OIDC add flags confirmed:
>   `--type OIDC --client-id --client-secret --configuration-endpoint
>   --listen-address --ssh --ssh-template/--ssh-template-data`; admin auth via
>   `--admin-provisioner admin@internal --admin-password-file`
>   (`/etc/step-ca/secrets/password`, present).
> - **Fleet reachability** — SSH `fleetadm@192.168.2.215` works with the agent-ai
>   certificate; admin credential file present on `ca`.

## 3. CA side — OIDC provisioner, policy, restart ✅ done 2026-12-22 (steps 1–6)

1. **Add the OIDC provisioner** on `ca` via the admin API pattern of runbook 40 —
   type OIDC, issuer = the discovery URL, client id/secret from §2 step 1,
   **`listenAddress 127.0.0.1:10000`** — must match §1's strict redirect URI
   `http://127.0.0.1:10000` (the step CLI binds a random port by default).
   Reproducible definition (rebuild from Git alone; secrets from Key Vault, never in
   Git): `authentik-stepca-client-id`, `authentik-stepca-client-secret`,
   `authentik-stepca-discovery-url` in `homelab-bysxdb-kv`, staged to tmpfs (0600),
   then on `ca` as root:
   ```sh
   step ca provisioner add authentik --type OIDC --ssh --listen-address 127.0.0.1:10000 \
     --client-id "$CLIENT_ID" --client-secret "$CLIENT_SECRET" \
     --configuration-endpoint "$DISCOVERY_URL" \
     --admin-provisioner admin --admin-password-file /etc/step-ca/secrets/password \
     --ca-url https://ca.internal:9000 --root /etc/step-ca/certs/root_ca.crt
   ```
   **Role-managed since 2026-12-22** — the `step_ca` role constructs this provisioner
   directly in the ca.json merge (`ssh_ca.yml`, like the `admin`/`sshpop` entries;
   `step_ca_oidc_provisioner` in `defaults/main.yml`): KV lookups for the three secrets,
   template data inlined from `files/ssh/oidc.tpl`, listenAddress — so
   `step-ca-playbook.yml` alone recreates the human path on a fresh CA, drift in any
   field corrects on the next run via the existing config-changed restart, and the
   client secret never appears in a process argv. A missing secret fails the run
   loudly. The command above remains the manual fallback (names post-§6) and mirrors
   the live-proven flag set.
2. **SSH certificate template** — maps `preferred_username` → principal `jarek`
   (claim agreed in §1; flags verified against the live CLI 2026-12-22). Source of
   truth in Git: `ansible/workloads/step-ca/step_ca/files/ssh/oidc.tpl`; applied live
   on `ca` as root:
   ```sh
   step ca provisioner update authentik --ssh-template /path/to/oidc.tpl \
     --admin-provisioner admin --admin-password-file /etc/step-ca/secrets/password \
     --ca-url https://ca.internal:9000 --root /etc/step-ca/certs/root_ca.crt
   ```
3. **Extend the authority policy additively** — allow the human principal `jarek`;
   the email-domain question (`@bagnicki.net`) is resolved against the live `ca.json`
   and what the template actually places in the principals — ⚠ exact policy JSON
   shape at execution; machine accounts (`automation`, `agent-ai`) must stay
   untouched. Without this an OIDC-issued human certificate is **silently denied**.
4. **Restart step-ca** — the running authority keeps the provisioner template it
   loaded at start (runbook 40 finding), so provisioner/policy changes need a
   restart.
5. **Verify the CA side** — `step ca provisioner list` shows the new OIDC
   provisioner; `step ca health` → ok.
6. **Disable SSH signing on `admin@internal`** (added 2026-12-22, CR remark 1 on
   PR #239 — plan 01 milestone 4 already pins `enableSSHCA: false`): the human-held admin
   JWK must not be an alternate path to mint SSH user certificates. Role-controlled
   (`ssh_ca.yml` admin claims now `enableSSHCA: false`) + live
   `step ca provisioner update admin@internal --ssh=false`; admin-API auth is
   token-based and independent of `enableSSHCA`, but re-verify admin calls after.
   **Negative test before the §5 gate:** an SSH user-cert signing attempt via
   `admin@internal` is refused; break-glass SSH remains the fleet key (ADR 28).

> **Execution record — 2026-12-22 (§3 step 1 of 5)** · operator-confirmed go. First
> attempt failed at the CA's validation fetch of the discovery URL — `ca` lacked the
> fleet root in its system trust store (`playbook-ca.yml` omits the `ca_trust` role;
> deviation found and fixed with operator confirmation): root installed at
> `/usr/local/share/ca-certificates/homelab-root-ca.crt` (fingerprint matches the
> role's pinned `ca_trust_root_sha256`), `update-ca-certificates`, system trust now
> answers the discovery endpoint 200; `ca_trust` added to `playbook-ca.yml` in this PR
> so rebuilds are reproducible. *(Superseded same day — see the outbound-trust record
> below: that playbook addition was reverted; the final mechanism is the step_ca
> role's local-root-copy task into ca's system store.)* Retry succeeded: `oidc` (OIDC) provisioner persisted
> in `ca.json` — `listenAddress 127.0.0.1:10000`, configurationEndpoint = the §1
> discovery URL, clientID/clientSecret set, `enableSSHCA: true`. Client id/secret
> staged to tmpfs (`/run/step-ca-oidc`, 0600 root) and shredded on both sides after
> use; never printed. The live `provisioner list` does not show `oidc` yet — expected
> pre-restart (runbook 40 finding); the restart is §3 step 4.
>
> **Execution record — 2026-12-22 (§3 step 2 of 5)** · operator-confirmed go (option A:
> username-only principals). Template authored per the fleet convention
> (`ansible/workloads/step-ca/step_ca/files/ssh/*.tpl`) and applied via
> `step ca provisioner update oidc --ssh-template <tmpfs file>` (admin API, admin
> credential staged, never printed); persisted in `ca.json` (`options.ssh.template`,
> 425 chars). Syntax verified against smallstep docs (`.Token.<claim>`, sprig `list`)
> and the live CLI 0.31.1 flags. Template (committed at
> `ansible/workloads/step-ca/step_ca/files/ssh/oidc.tpl`, byte-identical to what is
> persisted in ca.json):
>
>     {
>     {{ if ne .Type "user" }}{{ fail "oidc signs user certificates only" }}{{ end }}
>     {{ if not .Token.preferred_username }}{{ fail "oidc token missing preferred_username claim" }}{{ end }}
>       "type": {{ toJson .Type }},
>       "keyId": {{ toJson .Token.preferred_username }},
>       "principals": {{ toJson (list .Token.preferred_username) }},
>       "extensions": {{ toJson .Extensions }},
>       "criticalOptions": {{ toJson .CriticalOptions }}
>     }
>
> Principals = [preferred_username] only (email kept out of the certificate);
> keyId = preferred_username for audit. Docs note: without a custom template the OIDC
> default derives principals from the email claim — the template is what keeps option
> A true. Like step 1, the running authority loads it at the §3 step 4 restart.
>
> **Execution record — 2026-12-22 (§3 step 3 of 5)** · operator-confirmed go (all
> substeps). Additive change only: `authority.policy.ssh.user.allow.principal` is now
> `["automation", "agent-ai", "jarek"]` — email allow-list unchanged (`["@internal"]`,
> option A keeps email out of certificates), host policy untouched. Mechanism
> deviation: the `step ca policy authority ssh user allow principal` admin-API path
> rejected password-file admin auth in this non-tty session (both flag orderings fell
> back to interactive login), so the change was made as a backed-up `ca.json` edit
> instead (backup: `/etc/step-ca/config/ca.json.bak-20261222-step3`, 0600 root,
> contains the OIDC clientSecret — shred after the §5 gate passes); original 1-space
> indent preserved, JSON validated, `step ca health` ok. Like steps 1–2, enforcement
> starts at the §3 step 4 restart.
>
> **Execution record — 2026-12-22 (§3 steps 4–5 of 5)** · operator-confirmed go.
> `systemctl restart step-ca` on `ca` (brief API interruption, healthy after ~4 s);
> `step ca health` → ok; live `provisioner list` now shows `oidc` (OIDC) alongside the
> six existing provisioners; service active. Machine path re-proven post-restart:
> fresh `agent-ai` certificate issued via the JWK provisioner and SSH to `ca`
> accepted it. §3 complete — the OIDC provisioner, username-only template, and
> `jarek` policy extension are all live.
>
> **Execution record — 2026-12-22 (outbound trust rework, CR remark 3 — resolved)** ·
> the first `oidc` add attempt exposed that `ca` could not validate `auth.internal`'s
> TLS chain. Root cause: `playbook-ca.yml` omitted `ca_trust`, so the fleet root was
> never in `ca`'s system store — but `host_vars/ca.yml`, `playbook-ca-trust.yml` and
> `playbook-security.yml` document that exclusion as a deliberate invariant, so the
> first fix (adding `ca_trust` to the playbook + a manual system-store install) was
> **reverted**: playbook addition reverted with a guard comment, manual install
> removed (`update-ca-certificates`), system store verified empty. A process-scoped
> alternative (`Environment=SSL_CERT_FILE=/etc/step-ca/certs/root_ca.crt` in the
> step-ca unit) was then tried live: the env var was confirmed present in the server
> process (`/proc/<pid>/environ`) yet the OIDC validation fetch still failed — the
> step CLI honors `SSL_CERT_FILE` (additive, verified with clean-store tests), the
> step-ca **server does not**. Unit reverted (backup: `/root/step-ca.service.bak-20261222`;
> the running process keeps the inert env var until its next restart). **Resolved same
> day (operator decision):** the documented invariants were amended together
> (`host_vars/ca.yml`, `playbook-ca-trust.yml`, `playbook-security.yml`, ca_trust README)
> and the `step_ca` role gained a local-copy task that installs the byte-identical local
> root into ca's system store (no KV lookup, no drift; `ca` still never receives
> `ca_trust`). Live: root installed, step-ca restarted, discovery fetch verified OK
> (system-default HTTP 200 + admin-API update rc=0), health ok, list shows `oidc`.
> The human login path is unblocked; the §5 gate can run once §4 rolls out.
>
> **Execution record — 2026-12-22 (§3 step 6 of 6)** · operator go ("complete the
> task"). Live on `ca` as root with `STEPPATH=/etc/step-ca` (the role's convention —
> without it the CLI under sudo looks in `/root/.step` and fails to load config):
> `step ca provisioner update admin@internal --ssh=false --ca-url https://ca.internal:9000
> --root /etc/step-ca/certs/root_ca.crt --admin-provisioner admin@internal
> --admin-password-file /etc/step-ca/secrets/password` → persisted, then
> `systemctl restart step-ca`; health ok. Live `provisioner list` now shows
> `admin@internal` claims `enableSSHCA: false` (machine provisioners unchanged,
> `oidc` still `true`). **Negative test PASSED:** an SSH user-cert sign attempt for
> principal `jarek` via `admin@internal` was refused — CA log:
> `jwk.AuthorizeSSHSign; sshCA is disabled for jwk provisioner 'admin@internal'`
> (HTTP 401). **Admin API re-verified:** an idempotent re-run of the same
> admin-authed update returned rc=0 — token-based admin auth is independent of
> `enableSSHCA`, as designed. Break-glass SSH remains the fleet key (ADR 28).
> Caveat recorded: `step ca provisioner list` prints the OIDC clientSecret in its
> JSON output — do not pipe it into logs; rotation offered to the operator.
>
> **Execution record — 2026-12-22 (PR #239 CR round 3, 4 remarks)** · operator-confirmed
> resolutions applied: (1) handler-ordering bug in the `step_ca` role fixed — handlers
> reordered so `Rebuild the system CA certificate store` runs before `Restart step-ca`,
> and the local-root-copy task now notifies both; (2) `playbook-ca.yml` guard comment
> rewritten to describe the shipped local-root-copy mechanism (it described the
> rejected SSL_CERT_FILE approach); (3) §3 step 1 record's stale `ca_trust`-added
> sentence marked superseded inline; (4) §3 step 2 record now points at the committed
> `files/ssh/oidc.tpl`. **Live verification**: root copy deleted from ca's system
> store, `step-ca-playbook.yml --diff` re-run — log shows handler order
> `Rebuild the system CA certificate store` → `Restart step-ca`, recap `failed=0`;
> root re-installed, health ok, list shows `authentik` (OIDC), and a no-op admin-API
> update on the `authentik` provisioner returned rc=0 — the server fetched OIDC
> discovery with its freshly rebuilt cert pool (the exact fresh-run failure mode the
> remark flagged). ansible-lint: 0 failures (production profile).

## 4. Host mapping — principal `jarek` → `fleetadm`  ✅ done 2026-12-22 (steps 1–3; nas pending — host unreachable)

Without this section, §3 issues a certificate **no host accepts**.

1. **One-line defaults change** — add `jarek` to
   `security_ssh_authorized_principals.fleetadm` in
   `ansible/roles/security/defaults/main.yml`; the template already stamps the ADR 41
   restriction options on every line.
2. **Lint before commit** — `ansible-lint ansible/roles/security/`.
3. **Rollout after CR** — fleet-wide via the node playbooks (deploy-after-CR rule:
   an unreviewed change is never deployed); verify
   `/etc/ssh/auth_principals/fleetadm` on each node lists `jarek`.

> **Execution record — 2026-12-22 (§4 steps 1–2 of 3)** · operator-confirmed go
> (branch work). `jarek` added to `security_ssh_authorized_principals.fleetadm` in
> `ansible/roles/security/defaults/main.yml` (comment cites runbook 57 §3 / ADR 41);
> `ansible-lint ansible/roles/security/` passed (0 failures, production profile).
> Step 3 (fleet rollout via the node playbooks) stays gated on the PR #239 review per
> the deploy-after-CR rule — an unreviewed change is never deployed.
>
> **Execution record — 2026-12-22 (§4 step 3 of 3)** · operator go ("complete the
> task" — deploy-after-CR waived by the operator). Fleet rollout via
> `ansible-playbook ansible/playbooks/playbook-security.yml --diff` (Azure controller
> credentials sourced from Key Vault in-shell, never printed; `nas` excluded — host
> unreachable, connection timeout; it gets the mapping on its next run). First
> attempt was killed by the 300 s shell cap mid-play; the detached re-run
> (`--forks 10`) converged clean: all 7 reachable hosts `ok`, `changed=0`,
> `failed=0`. **Verified directly on every host:** `/etc/ssh/auth_principals/fleetadm`
> lists `automation`, `agent-ai` and **`jarek`**, each line carrying the ADR 41
> restrictions (`no-port-forwarding,no-agent-forwarding,no-X11-forwarding`) —
> lab, pve1, pve2, edge, vtstack, ca, auth.

## 5. Gate — operator workstation + browser  ✅ done 2026-12-22 (PASSED)

1. **Root cert + CA defaults (one-time)** — `step ca bootstrap --ca-url https://ca.internal:9000
   --fingerprint 0283b26bc20ce76423fe23775e4d61989f1d51f0415c6d751d12c233b6742ce0`
   on the operator machine: downloads the root fingerprint-pinned, stores it in
   `~/.step/certs/root_ca.crt` and writes `~/.step/config/defaults.json`, so no
   `--ca-url`/`--root` flags are ever needed again. The fingerprint is hardcoded
   deliberately — the fleet root is long-lived (valid 2026-10-11 → 2036-10-08, ~10 y),
   so the value is stable; it is the same root pinned as `ca_trust_root_sha256` in
   `ansible/roles/ca_trust/defaults/main.yml` (openssl colon format there — the CLI
   wants lowercase hex without colons).
2. **Member path** —
   `step ssh login --provisioner authentik`
   → browser opens `auth.internal` → log in as `jarek` + MFA → code returns to the
   CLI → token presented to step-ca → short-lived SSH certificate for principal
   `jarek` lands in the ssh-agent.
3. **Login works** — `ssh fleetadm@<host>` succeeds (certificate principal `jarek`
   accepted for the `fleetadm` account via the §4 mapping; no `jarek` Unix account
   exists).
4. **Non-member path** — a user outside `homelab-ssh` is refused (the §1 gate).
5. **Machine provisioners unaffected** — `automation` and `agent-ai` still issue as
   before.

**Verify:** member obtains a certificate whose principal is `jarek` and logs in as
`fleetadm`; non-member is refused; machine provisioners (`automation`, `agent-ai`)
still issue as before.

> **Execution record — 2026-12-22 (§5 gate PASSED)** · operator browser login as
> `jarek` via the CLI-printed authorize URL (dev container: no browser inside, URL
> handed over; loopback callback `127.0.0.1:10000` reached the CLI through VS Code
> port forwarding). Two token-claim refusals were diagnosed from the CA log and fixed
> live + in the blueprint same-day (see §1 record: `email_verified` custom scope
> mapping, `preferred_username` on the email scope). CA issued the SSH certificate
> at 16:52:17Z — log shows the cert blob with key ID and principal `jarek`.
> **Login verified from the container** using the agent socket holding *only* that
> certificate: `ssh fleetadm@192.168.2.200` → `lab`/`fleetadm` (rc=0) and
> `ssh fleetadm@192.168.2.201` → `pve1`/`fleetadm` (rc=0). Non-member refusal proven
> in §1 (akadmin denied at the authorize endpoint, no code issued). Machine
> provisioners unaffected — the `agent-ai` JWK path was in continuous use all day
> (every admin/ansible operation above ran over it). Caveat, honestly recorded: the
> browser reused the existing Authentik session, so an MFA prompt was not separately
> proven in this run — MFA enforcement remains the deferred follow-up below.
> Housekeeping done post-gate: `ca.json.bak-20261222-step3` shredded and
> `/root/step-ca.service.bak-20261222` removed on `ca`.
> Environment notes for repro: the step CLI *requires* `--root` (no system-store
> fallback) — solved on the operator machine with `step ca bootstrap` (defaults in
> `~/.step/config/defaults.json`, so plain `step ssh login --provisioner authentik`
> works); the root fingerprint must be passed lowercase without colons.
>
> **Execution record — 2026-12-22 (post-gate provisioner rename)** · operator go:
> `step ca provisioner update oidc --name authentik` via admin API on `ca` + restart;
> health ok, live list shows `authentik` (OIDC) alongside the six other provisioners;
> CLI verified accepting `--provisioner authentik` (`✔ Provisioner: authentik (OIDC)
> [client: step-ca]`). Authentik side (application/provider `step-ca`, client ID,
> redirect URI) untouched — only the CA-side label changed. Historical records above
> refer to the original name `oidc`; the template file `files/ssh/oidc.tpl` and its
> fail-message strings still say `oidc` (cosmetic, left for CR-thread stability).
> Daily command is now `step ssh login --provisioner authentik`.

## 6. Provisioner rename — drop the `@internal` suffix ✅ done 2026-12-22

Operator request 2026-12-22: the suffix never had a naming job — certificate principals were
always suffix-free, and the `@internal` **email allow-list** in the authority policy is a separate
rule (unchanged). Rename map: `admin@internal`→`admin`, `hosts@internal`→`hosts`,
`automation@internal`→`automation`, `agent-ai@internal`→`agent-ai`. `acme`, `sshpop` and `authentik`
are already suffix-free.

**Mechanism (corrected by execution):** `step ca provisioner update <old> --name <new>` works for
OIDC (proven post-§5: `oidc`→`authentik`) but **fails for JWK provisioners** on CLI 0.31.1 — they
are keyed `name:fingerprint` in the authority cache, so the rename errors with
`provisioner <new>:<kid> not found` and persists nothing. The fleet rename therefore edited the
`name` field directly in `ca.json` with the CA **stopped** (text-level substitution, everything
else byte-identical), then restarted. Key material, claims, options and templates are untouched,
so client private keys keep working; only the `--provisioner` name string changes. Existing
certificates are unaffected (they carry principals, not provisioner names).

1. **Back up and preflight** — on `ca` as root (`STEPPATH=/etc/step-ca`): copy `ca.json` to a
   root-only backup; `step ca health` → ok.
2. **Rename with the CA stopped** — `systemctl stop step-ca`, then edit `ca.json`: change each
   provisioner's `name` field (all four pairs above), validate the JSON, and verify the key
   material is identical to the backup (everything except the name fields).
3. **Start and verify** — `systemctl start step-ca`, `step ca health` → ok, names suffix-free;
   admin-API auth now uses `--admin-provisioner admin`.
4. **Run the playbooks** — `step-ca-playbook.yml` (first pass applies the template fail-string
   updates + OIDC entry re-serialization; re-run must be a no-op) and `playbook-security.yml`
   (host-cert path now uses `hosts`).
5. **Verify both paths** — machine: `scripts/Get-HomelabSshAgentCert.ps1` issues and
   `ssh fleetadm@<host>` works; human: `step ssh login --provisioner authentik` still issues for
   `jarek`. Shred the `ca.json` backup once the gate passes.

**Ordering note:** the rename ran before the PR merge (operator directive) — until the merge,
`main`'s playbook must not run against the renamed CA (its old names would read as missing).
Post-merge the repo and the CA agree.

> **Execution record — 2026-12-22 (§6 applied)** · operator-directed ("apply changes"):
> backup `ca.json.bak-20261222-rename` (0600 root) taken; the first `--name` attempt on
> `hosts@internal` failed cleanly (authority-cache error, nothing persisted — ca.json verified
> unchanged afterwards); the ca.json edit renamed all four provisioners with key material
> verified byte-identical to the backup; restart → health ok, names `acme`, `admin`, `hosts`,
> `sshpop`, `agent-ai`, `authentik`, `automation`. Admin-API auth with the new `admin` name
> proven (idempotent update rc=0). Branch playbook: first pass changed=5 (template fail-strings
> + OIDC re-serialization + restarts), which exposed a **rewrite-restart loop** — the merge wrote
> raw durations (`5m`) while step-ca persists normalized (`5m0s`), and the write compared bytes
> while the CA re-persists in its own format. Fixed in the same branch (normalized duration
> strings + order-insensitive canonical write guard); subsequent runs changed=1 then
> **changed=0**. Machine path proven: fresh certificate issued through the renamed `agent-ai`
> (key ID `agent-rename-test`, 8 h validity). Human path: `authentik` OIDC entry verified intact
> (clientID, discovery endpoint, listenAddress, updated template data) — the browser login test
> remains with the operator; the backup is shredded after that confirms.

## Verification Checklist

- [x] §1 gate proven 2026-12-20 — akadmin (non-member) denied, no code issued; jarek
      (member) received a code, exchanged server-side for an id_token with
      `preferred_username: jarek` + `homelab-ssh` group claim (executed as runbook 54 §8)
- [x] §2 detection 2026-12-22: KV values present; live provisioner list (no OIDC yet),
      policy audit confirmed, CLI 0.31.1 flags recorded
- [x] §3 steps 1–5 done 2026-12-22 — `authentik` provisioner (renamed from `oidc`
      post-gate) + template + policy live after
      restart; list shows OIDC, health ok, machine provisioners re-proven
- [x] §3 step 6 done 2026-12-22 — `admin@internal` `enableSSHCA: false` live +
      role-controlled; negative test refused (`sshCA is disabled for jwk provisioner
      'admin@internal'`, HTTP 401); admin API re-verified
- [x] §4 host mapping done 2026-12-22 — `jarek` in
      `security_ssh_authorized_principals.fleetadm` rolled out fleet-wide via
      playbook-security.yml; verified on lab, pve1, pve2, edge, vtstack, ca, auth
      (nas unreachable — pending its next run)
- [x] §5 gate PASSED 2026-12-22 — OIDC login as `jarek` → certificate principal
      `jarek` (CA log 16:52:17Z) → `ssh fleetadm@lab` + `ssh fleetadm@pve1` verified
      rc=0 with the agent holding only that cert; non-member refusal proven in §1;
      machine provisioners unaffected
- [x] §6 rename executed 2026-12-22 — suffix-free names live (ca.json edit with CA stopped,
      key material verified identical to backup); admin auth + machine issuance through the
      renamed `agent-ai` proven; playbook no-op (changed=0) after the rewrite-loop fix;
      human browser login + backup shred pending operator

## Follow-ups

- **MFA enforcement** — see [runbook 54](54-deploy-authentik.md) Follow-ups: deferred
  until this runbook's §5 gate passes; must never block `akadmin`.
- **PR close-out** — §5 gate passed 2026-12-22; record the execution in #166 and
  close it (operator action, with the PR #239 merge).

## References

- [Runbook 54](54-deploy-authentik.md) — the Authentik init (§1–§7) · [runbook 40](40-deploy-ssh-certificates.md) — provisioner/admin-API pattern
- [ADR 44](../decisions/44-authentik-identity-provider.md) · [ADR 41](../decisions/41-ssh-certificates-step-ca.md) · [Plan 01](../plans/01-identity-and-access-stack.md) milestone 4
- [Issue #166](https://github.com/jaroslaw-bagnicki/Homelab/issues/166) · [#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226)
