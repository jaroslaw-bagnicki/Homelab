# Authentik + Proxmox UI — OIDC realm and role mapping (#226 M4)

> Consumer of the Authentik IdP built in [runbook 54](54-deploy-authentik.md)
> (§1–§7, executed 2026-12-20). **Scope: the Proxmox UI only** (operator decision
> 2026-12-22) — further planes get their own runbooks when they exist (step-ca is
> [runbook 56](56-authentik-stepca.md), Netdata [runbook 57](57-netdata-forward-auth.md);
> Grafana is not deployed yet — [ADR 46](../decisions/46-grafana-logs-ui-victorialogs.md)
> still proposed). Decision: [ADR 44](../decisions/44-authentik-identity-provider.md) —
> management planes join SSO only behind a rehearsed break-glass path (item 6 as
> corrected 2026-11-28).
>
> **Status: execution in progress 2026-12-22** (branch `docs/runbook-55-execution`,
> issue #226 M4). Every step ⏸ operator confirmation. All Proxmox-specific values below
> were **verified against the live PVE 9.3.1 on 2026-12-22** (source-grounded, see §1).

## Why

The management planes still authenticate locally — Proxmox uses its own PAM realms, and
nobody can answer *"who logged in from where"* across the fleet. SSO through Authentik
adds MFA (the uTrust FIDO2 token) and a central audit trail. The Proxmox UI goes first
because it is the plane that matters most.

## 1. Settled design (operator decisions 2026-12-22, verified live on PVE 9.3.1)

| Decision | Value | Evidence |
|---|---|---|
| Canonical UI URL | `https://proxmox.internal` (edge Caddy → `pve1:8006` primary, `pve2` fallback, runbook 37) | answered 200 with the fleet root on 2026-12-22; node-IP origins deliberately NOT registered |
| OIDC redirect URI | `https://proxmox.internal` — single strict entry | PVE 9.3.1 builds `redirect_uri` from `location.origin` (`/usr/share/pve-manager/js/pvemanagerlib.js`: `const redirectURL = location.origin`) |
| Realm name | `authentik` (short IdP label — operator choice; an email-shaped realm `bagnicki.net` was considered and declined) | realm regex `[A-Za-z][A-Za-z0-9.\-_]+` verified live |
| Proxmox user | `jarek@authentik` | `--username-claim preferred_username` (PVE default is `sub` — must be set explicitly; claim value `jarek` per the runbook 54 §8 id_token) |
| Role mapping | simplest pattern for the one-operator fleet: **no group sync, `autocreate` off**, pre-create `jarek@authentik`, one ACL → **`Administrator`** (full permission — operator decision) | Proxmox has no claim→role mapping; roles come from ACLs (`pveum acl modify`) |
| Break-glass | `root@pam` stays the break-glass account, rehearsed on **both** nodes **before** gating (ADR 44 item 6) | PAM auth is local Linux auth — structurally independent of any OIDC realm |
| Future AI-agent account | follow-up only (`agent@authentik`, scoped role) — not built now | operator direction 2026-12-22 |
| IdP-side policy binding | **none** — with `autocreate` off and only `jarek@authentik` pre-created, any other Authentik user who completes the flow is refused by Proxmox ("user does not exist") | verified in `/usr/share/perl5/PVE/API2/OpenId.pm` (`check_user_enabled`) |

## 2. Authentik side — blueprint `02-proxmox-oidc.yml` ⏸

Declared in `ansible/workloads/authentik/blueprints/02-proxmox-oidc.yml` (ADR 44 item 11):
OAuth2 provider + application `proxmox` — confidential client, `authorization_code`,
single strict redirect URI `https://proxmox.internal`, openid/profile/email scope
mappings with claims in the id_token, signing key = the authentik self-signed
certificate. **No policy binding** (see §1). The client secret is deliberately not in
Git: authentik auto-generates one at import.

Execution (runbook 54 §7/§8 pattern — bootstrap token from KV staged briefly, shredded
after; values never printed):

1. Validate + import the blueprint via the API
   (`POST /api/v3/managed/blueprints/validate/`, then `/import/`).
2. Read the auto-generated client secret once via the API; store
   `authentik-proxmox-client-id` + `authentik-proxmox-client-secret` in
   `homelab-bysxdb-kv`.
3. Verify discovery: `https://auth.internal/application/o/proxmox/.well-known/openid-configuration` → 200.

## 3. Break-glass FIRST + config snapshot ⏸ (operator browser)

1. **Rehearse `root@pam` on both nodes** (`https://proxmox.internal`, realm `pam`)
   and document it *before* anything is gated — ADR 44 item 6.
2. **Config snapshot** (cheap rollback insurance, runbook 28 pattern — the changes in
   §4 are additive and reversible with three `pveum … delete` commands, and `root@pam`
   is structurally unaffected, so a full backup is not justified; the snapshot gives an
   exact diff/rollback point):

   ```bash
   ssh pve1 'sudo cp -a /etc/pve /root/pve-config-backup-$(date +%F)'
   ```

   ⚠ `/etc/pve` contains secrets (`priv/authkey.key`, CA keys) — root-only, never commit.

## 4. Proxmox side — realm + user + ACL ⏸ (run on `pve1`; cluster-wide `/etc/pve`)

```bash
# realm (client credentials from KV: authentik-proxmox-client-id / -secret)
sudo pveum realm add authentik --type openid \
  --issuer-url https://auth.internal/application/o/proxmox/ \
  --client-id <authentik-proxmox-client-id> \
  --client-key <authentik-proxmox-client-secret> \
  --username-claim preferred_username \
  --scopes "openid email profile"

# user + role (autocreate deliberately NOT set — default 0)
sudo pveum user add jarek@authentik --email jarek@bagnicki.net
sudo pveum acl modify / -user jarek@authentik -role Administrator
```

Notes verified against the live 9.3.1 source:

- `--scopes` is set explicitly: the property default is `email profile`; the `openid`
  scope is required for the id_token — explicit setting removes the ambiguity.
- Realm/user/ACL writes land in `/etc/pve/domains.cfg` + `/etc/pve/user.cfg`, synced
  cluster-wide by pmxcfs — one run on `pve1` covers both nodes.
- Rollback if needed: `pveum acl delete / -user jarek@authentik`,
  `pveum user delete jarek@authentik`, `pveum realm delete authentik`.

## 5. Test gate ⏸ (operator browser)

1. Incognito → `https://proxmox.internal` → login window offers realm `authentik` →
   redirect to Authentik → log in as `jarek` + uTrust MFA → land back in Proxmox
   with the **Administrator** role.
2. `root@pam` still works **with Authentik stopped** (PAM is local — the rehearsal
   proves it end-to-end).
3. Negative test (optional): `akadmin` via the OIDC realm → refused by Proxmox
   ("user does not exist") — no account is provisioned.

## Verification Checklist

- [ ] §2 Authentik: blueprint imported; client credentials in KV; discovery 200
- [ ] §3 `root@pam` break-glass rehearsed on both nodes BEFORE gating; config snapshot taken
- [ ] §4 realm `authentik` live cluster-wide; `jarek@authentik` exists with the Administrator ACL
- [ ] §5 jarek + MFA lands in the UI with Administrator; `root@pam` works with Authentik stopped

## Follow-ups

- **Future AI-agent account** — `agent@authentik` with a scoped role (operator direction
  2026-12-22); design the role when the account is requested.
- **MFA enforcement gap** — inherited from runbook 54: MFA is not yet mandatory
  (`not_configured_action: skip`); SSO logins inherit that until the scoped policy lands
  (must never block `akadmin`).
- **WebAuthn trust** — the fleet root must be trusted on the operator workstation AND
  phone (runbook 39) before passkey logins work everywhere.
- **Grafana** — not deployed (ADR 46 proposed); when it exists it gets its own runbook
  and its own break-glass rehearsal (native OIDC, no `forward_auth` — ADR 44 item 5).

## References

- [Runbook 54](54-deploy-authentik.md) — the Authentik init · [runbook 37](37-deploy-internal-access-stack.md) — `proxmox.internal` on the edge Caddy · [runbook 42](42-pve2-proxmox-node.md) · [runbook 43](43-proxmox-cluster-qdevice.md) — the cluster
- [ADR 44](../decisions/44-authentik-identity-provider.md) · [Plan 01](../plans/01-identity-and-access-stack.md) · [Issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226)
