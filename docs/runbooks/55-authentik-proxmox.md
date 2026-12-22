# Authentik + Proxmox UI — OIDC realm and role mapping (#226 M4)

> Consumer of the Authentik IdP built in [runbook 54](54-deploy-authentik.md)
> (§1–§7, executed 2026-12-20). **Scope: the Proxmox UI only** — further planes get
> their own runbooks (step-ca [56](56-authentik-stepca.md), Netdata
> [57](57-netdata-forward-auth.md); Grafana not deployed yet). Decisions live in
> [ADR 44](../decisions/44-authentik-identity-provider.md) and
> [issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) — this runbook
> only executes.
>
> **Status: §1 done 2026-12-22; §2 in progress** (snapshot + break-glass alignment
> done, browser verification pending — execution record below); §3–§4 await operator
> confirmation, one step at a time (PR #235, branch `docs/runbook-55-execution`).
> Proxmox values verified against the live PVE 9.3.1 on 2026-12-22.

## Why

Proxmox still authenticates locally (PAM realms) and nobody can answer *"who logged in
from where"* across the fleet. SSO through Authentik adds MFA (the uTrust FIDO2 token)
and a central audit trail. The Proxmox UI goes first — it is the plane that matters most.

## 1. Authentik side — blueprint `02-proxmox-oidc.yml` ✅ done 2026-12-22

Declared in `ansible/workloads/authentik/blueprints/02-proxmox-oidc.yml`: OAuth2
provider + application `proxmox` — confidential client, `authorization_code`, single
strict redirect URI `https://proxmox.internal` (PVE builds `redirect_uri` from
`location.origin`, so the canonical UI URL is the only entry needed), openid/profile/email
claims in the id_token. Login is gated here: only members of the blueprint-declared
`proxmox-admins` group may complete the OIDC flow (expression policy + binding in the
blueprint, same pattern as the step-ca app). Roles still come from Proxmox ACLs (§3).
The client secret is not in Git and not in AKV — authentik auto-generates it at
import; it is read once and passed straight to §3.

Execution (runbook 54 §7 pattern — bootstrap token from KV staged briefly, shredded
after; values never printed). **Run §1 and §3 in one session**: the client secret
exists only in memory between them — never printed, never persisted (recovery is
read-back from the Authentik API or the M7 PostgreSQL-dump restore):

1. Validate + import via the API (`POST /api/v3/managed/blueprints/validate/`, then `/import/`).
2. Add `jarek` to the `proxmox-admins` group via API PATCH (membership is execution-time
   state, like runbook 54 §7).
3. Read the auto-generated client secret once via the API and hold it for §3 — never
   printed, never written anywhere. The client_id is the literal `proxmox`.
4. Verify discovery: `https://auth.internal/application/o/proxmox/.well-known/openid-configuration` → 200.

> **Execution record — 2026-12-22 (§1)** · operator-confirmed ("go with runbook
> execution"), API-driven with the §4 bootstrap token (staged on tmpfs
> `/dev/shm/ak-token` mode 600, shredded after §1; values never printed):
>
> - **Detection (read-only):** bootstrap token still valid post-init; no `proxmox`
>   provider/app/group existed; discovery 404 pre-import; jarek = pk 5 (groups:
>   authentik Admins + homelab-ssh). API contract taken from the live schema
>   (2026.11.1): validate/import take **multipart/form-data** file upload
>   (`-F file=@…`), response `{imported, logs, success}`.
> - **Validate:** `success: true, imported: false` — true dry-run; the `model_created`
>   log lines are simulated events, **nothing persisted** (provider/app/group lists
>   unchanged afterwards, 0 proxmox events in the audit log).
> - **Import:** `success: true, imported: true`, no errors/warnings. Created: group
>   `proxmox-admins` (pk 881ab381…), expression policy `proxmox-admins-members`
>   (pk 9c8dffaa…), OAuth2 provider `proxmox` (pk 9 — client_id `proxmox`,
>   confidential, authorization_code, single strict redirect URI
>   `https://proxmox.internal`, claims in id_token — all verified via GET), application
>   `proxmox` "Proxmox VE UI" (pk 69f5a34b…), policy binding order 0, enabled,
>   failure_result=false (pk 2dc04d54…).
> - **Group membership:** jarek (pk 5) PATCHed into `proxmox-admins` — verified via GET:
>   now in authentik Admins + homelab-ssh + proxmox-admins.
> - **Client secret:** read once via API (provider pk 9), staged on tmpfs
>   `/dev/shm/proxmox-secret` mode 600 for §3 — **never printed, never persisted**, no
>   AKV copy; shred after §3.
> - **Discovery:** `…/application/o/proxmox/.well-known/openid-configuration` → **200**
>   post-import (404 pre-import).
> - **Environment notes:** `root_ca.crt` was missing from the workspace — fleet root
>   restaged from KV `ca-root-cert` to `/dev/shm/fleet-root.crt`; SSH agent certificate
>   (agent-vibe) verified still valid for the §2/§3 host steps.
>
> **Next:** §2 (break-glass rehearsal + config snapshot) awaits operator confirmation.

## 2. Break-glass FIRST + config snapshot ⏸ (operator browser)

1. Rehearse `root@pam` on **both** nodes *directly* — `https://192.168.2.201:8006` (pve1)
   and `https://192.168.2.202:8006` (pve2), realm `pam` — and document it *before*
   anything is gated — ADR 44 item 6. Do **not** rehearse via `https://proxmox.internal`:
   the edge Caddy uses `lb_policy first` (runbook 37), so proxied attempts normally
   reach only pve1 and would not prove pve2's node-local PAM path. (PAM is local auth,
   so the node IPs are fine here and do not affect the OIDC redirect URI.)
2. Config snapshot on `pve1` (rollback point; the §3 changes are additive and reversible
   with the `pveum … delete` commands below):

   ```bash
   ssh pve1 'sudo cp -a /etc/pve /root/pve-config-backup-$(date +%F)'
   ```

   ⚠ `/etc/pve` contains secrets (`priv/authkey.key`, CA keys) — root-only, never commit.

Break-glass credential custody: the shared root password for **both** nodes lives in
KV as **`proxmox-root-password`** (aligned on both nodes 2026-12-22 — execution record
below). pve1's previous root password is invalid since then.

> **Execution record — 2026-12-22 (§2, in progress)** · operator-confirmed:
>
> - **Config snapshot:** `/etc/pve` copied to `/root/pve-config-backup-2026-12-22` on
>   pve1; dir tightened to 0700 root, `priv/authkey.key` kept 0600 inside.
> - **Break-glass finding:** browser rehearsal passed on pve1 but **failed on pve2** —
>   root passwords differ per node (set at each install: pve1 2026-09-06, pve2
>   2026-11-07; pve2 auth log confirmed the failed attempt at 12:29). No root
>   password existed in KV.
> - **Resolution (operator choice):** new shared break-glass password generated on the
>   controller (CSPRNG, never printed), stored in KV as **`proxmox-root-password`**,
>   set on **both** nodes via `chpasswd` over stdin — verified `passwd -S root` →
>   `P 2026-12-22` on both. tmpfs staging files shredded. **pve1's old root password
>   is invalid since then** — the KV value is the only working credential on both nodes.
> - **Pending:** operator browser verification of `root@pam` on both nodes with the
>   new KV password → then §2 is done and §3 may proceed.

## 3. Proxmox side — realm + user + ACL ⏸ (run on `pve1`; cluster-wide `/etc/pve`)

```bash
# realm (client_id is the literal `proxmox`; client-key = the secret read in §1,
# passed in the same session — never printed, never persisted)
sudo pveum realm add authentik --type openid \
  --issuer-url https://auth.internal/application/o/proxmox/ \
  --client-id proxmox \
  --client-key <secret from §1> \
  --username-claim preferred_username \
  --scopes "openid email profile" \
  --autocreate 1 \
  --default 1

# user + role (pre-created so the first login lands with rights;
# autocreate provisions future allowed users automatically)
sudo pveum user add jarek@authentik --email jarek@bagnicki.net
sudo pveum acl modify / -user jarek@authentik -role Administrator
```

- `--username-claim preferred_username`: the PVE default is `sub` (an opaque id) — without
  this flag the Proxmox user would not be `jarek`.
- `--scopes` explicit: the property default is `email profile`; `openid` is required for
  the id_token.
- `--autocreate 1`: first sign-in auto-provisions the Proxmox account; who may log in at
  all is gated in Authentik (the `proxmox-admins` group, §1) — the group is NOT synced
  into Proxmox, it only gates the flow at the IdP.
- `--default 1`: the login window pre-selects the `authentik` realm; `root@pam` stays
  reachable via the realm dropdown (break-glass intact).
- Rights still come from ACLs: pre-created for `jarek@authentik`; a future allowed user
  gets an account automatically but needs an ACL when they should get rights.
- Writes land in `/etc/pve/domains.cfg` + `/etc/pve/user.cfg`, synced cluster-wide by pmxcfs.
- Rollback: `pveum acl delete / -user jarek@authentik`,
  `pveum user delete jarek@authentik`, `pveum realm delete authentik`.

## 4. Test gate ⏸ (operator browser)

1. Incognito → `https://proxmox.internal` → login window pre-selects realm `authentik`
   (default) → redirect to Authentik → log in as `jarek` + uTrust MFA → land back in
   Proxmox with the **Administrator** role.
2. `root@pam` still works **with Authentik stopped** — verify directly on both nodes
   (`:8006` each, realm `pam`), not only via the proxied URL.
3. Optional negative test: `akadmin` (not in `proxmox-admins`) via the OIDC realm →
   Authentik refuses with "Permission denied", no code issued — Proxmox never sees the
   login and no account is provisioned.

## Verification Checklist

- [ ] §1 blueprint imported; `jarek` in `proxmox-admins`; client secret read once and handed to §3 (nothing persisted); discovery 200
- [ ] §2 `root@pam` rehearsed directly on both nodes (`:8006` each) BEFORE gating; config snapshot taken
- [ ] §3 realm `authentik` live cluster-wide (autocreate + default); `jarek@authentik` exists with the Administrator ACL
- [ ] §4 jarek + MFA lands in the UI with Administrator; `root@pam` works with Authentik stopped

## Follow-ups

- Future AI-agent account (`agent@authentik`, scoped role + its own login gate —
  `proxmox-admins` implies Administrator) — design when requested.
- MFA enforcement gap (inherited from runbook 54): `not_configured_action: skip` until a
  scoped policy lands — must never block `akadmin`.
- WebAuthn trust: the fleet root must be trusted on the operator workstation AND phone
  (runbook 39).
- Grafana: not deployed (ADR 46 proposed); own runbook + break-glass rehearsal when it exists.

## References

- [Runbook 54](54-deploy-authentik.md) — the Authentik init · [runbook 37](37-deploy-internal-access-stack.md) — `proxmox.internal` on the edge Caddy · [runbook 42](42-pve2-proxmox-node.md) · [runbook 43](43-proxmox-cluster-qdevice.md) — the cluster
- [ADR 44](../decisions/44-authentik-identity-provider.md) · [Plan 01](../plans/01-identity-and-access-stack.md) · [Issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226)
