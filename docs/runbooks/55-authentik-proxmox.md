# Authentik + Proxmox UI — OIDC realm and role mapping (#226 M4)

> Consumer of the Authentik IdP built in [runbook 54](54-deploy-authentik.md)
> (§1–§7, executed 2026-12-20). **Scope: the Proxmox UI only** — further planes get
> their own runbooks (step-ca [56](56-authentik-stepca.md), Netdata
> [57](57-netdata-forward-auth.md); Grafana not deployed yet). Decisions live in
> [ADR 44](../decisions/44-authentik-identity-provider.md) and
> [issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) — this runbook
> only executes.
>
> **Status: execution in progress 2026-12-22** (PR #235, branch
> `docs/runbook-55-execution`). Every step ⏸ operator confirmation. Proxmox values
> verified against the live PVE 9.3.1 on 2026-12-22.

## Why

Proxmox still authenticates locally (PAM realms) and nobody can answer *"who logged in
from where"* across the fleet. SSO through Authentik adds MFA (the uTrust FIDO2 token)
and a central audit trail. The Proxmox UI goes first — it is the plane that matters most.

## 1. Authentik side — blueprint `02-proxmox-oidc.yml` ⏸

Declared in `ansible/workloads/authentik/blueprints/02-proxmox-oidc.yml`: OAuth2
provider + application `proxmox` — confidential client, `authorization_code`, single
strict redirect URI `https://proxmox.internal` (PVE builds `redirect_uri` from
`location.origin`, so the canonical UI URL is the only entry needed), openid/profile/email
claims in the id_token. No policy binding: with `autocreate` off (§3) Proxmox itself
refuses any user that does not exist. The client secret is not in Git and not in AKV —
authentik auto-generates it at import; it is read once and passed straight to §3.

Execution (runbook 54 §7/§8 pattern — bootstrap token from KV staged briefly, shredded
after; values never printed). **Run §1 and §3 in one session**: the client secret
exists only in memory between them — never printed, never persisted (recovery is
read-back from the Authentik API or the M7 PostgreSQL-dump restore):

1. Validate + import via the API (`POST /api/v3/managed/blueprints/validate/`, then `/import/`).
2. Read the auto-generated client secret once via the API and hold it for §3 — never
   printed, never written anywhere. The client_id is the literal `proxmox`.
3. Verify discovery: `https://auth.internal/application/o/proxmox/.well-known/openid-configuration` → 200.

## 2. Break-glass FIRST + config snapshot ⏸ (operator browser)

1. Rehearse `root@pam` on **both** nodes (`https://proxmox.internal`, realm `pam`) and
   document it *before* anything is gated — ADR 44 item 6.
2. Config snapshot on `pve1` (rollback point; the §3 changes are additive and reversible
   with the `pveum … delete` commands below):

   ```bash
   ssh pve1 'sudo cp -a /etc/pve /root/pve-config-backup-$(date +%F)'
   ```

   ⚠ `/etc/pve` contains secrets (`priv/authkey.key`, CA keys) — root-only, never commit.

## 3. Proxmox side — realm + user + ACL ⏸ (run on `pve1`; cluster-wide `/etc/pve`)

```bash
# realm (client_id is the literal `proxmox`; client-key = the secret read in §1,
# passed in the same session — never printed, never persisted)
sudo pveum realm add authentik --type openid \
  --issuer-url https://auth.internal/application/o/proxmox/ \
  --client-id proxmox \
  --client-key <secret from §1> \
  --username-claim preferred_username \
  --scopes "openid email profile"

# user + role (autocreate deliberately NOT set — default 0)
sudo pveum user add jarek@authentik --email jarek@bagnicki.net
sudo pveum acl modify / -user jarek@authentik -role Administrator
```

- `--username-claim preferred_username`: the PVE default is `sub` (an opaque id) — without
  this flag the Proxmox user would not be `jarek`.
- `--scopes` explicit: the property default is `email profile`; `openid` is required for
  the id_token.
- `autocreate` off + only `jarek@authentik` pre-created: any other Authentik user who
  completes the flow is refused by Proxmox ("user does not exist").
- Writes land in `/etc/pve/domains.cfg` + `/etc/pve/user.cfg`, synced cluster-wide by pmxcfs.
- Rollback: `pveum acl delete / -user jarek@authentik`,
  `pveum user delete jarek@authentik`, `pveum realm delete authentik`.

## 4. Test gate ⏸ (operator browser)

1. Incognito → `https://proxmox.internal` → login window offers realm `authentik` →
   redirect to Authentik → log in as `jarek` + uTrust MFA → land back in Proxmox with
   the **Administrator** role.
2. `root@pam` still works **with Authentik stopped**.
3. Optional negative test: `akadmin` via the OIDC realm → refused by Proxmox
   ("user does not exist") — no account is provisioned.

## Verification Checklist

- [ ] §1 blueprint imported; client secret read once and handed to §3 (nothing persisted); discovery 200
- [ ] §2 `root@pam` rehearsed on both nodes BEFORE gating; config snapshot taken
- [ ] §3 realm `authentik` live cluster-wide; `jarek@authentik` exists with the Administrator ACL
- [ ] §4 jarek + MFA lands in the UI with Administrator; `root@pam` works with Authentik stopped

## Follow-ups

- Future AI-agent account (`agent@authentik`, scoped role) — design the role when requested.
- MFA enforcement gap (inherited from runbook 54): `not_configured_action: skip` until a
  scoped policy lands — must never block `akadmin`.
- WebAuthn trust: the fleet root must be trusted on the operator workstation AND phone
  (runbook 39).
- Grafana: not deployed (ADR 46 proposed); own runbook + break-glass rehearsal when it exists.

## References

- [Runbook 54](54-deploy-authentik.md) — the Authentik init · [runbook 37](37-deploy-internal-access-stack.md) — `proxmox.internal` on the edge Caddy · [runbook 42](42-pve2-proxmox-node.md) · [runbook 43](43-proxmox-cluster-qdevice.md) — the cluster
- [ADR 44](../decisions/44-authentik-identity-provider.md) · [Plan 01](../plans/01-identity-and-access-stack.md) · [Issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226)
