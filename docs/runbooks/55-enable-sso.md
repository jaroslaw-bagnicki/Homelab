# Enable SSO — Proxmox UI first, then further services

> Consumers of the Authentik IdP built in [runbook 54](54-deploy-authentik.md)
> (§1–§7, executed 2026-12-20). **First service: the Proxmox UI** (operator direction
> 2026-12-20) — this runbook **executes first**; runbooks 56 (step-ca) and 57 (Netdata)
> follow in an order the operator decides. Decision:
> [ADR 44](../decisions/44-authentik-identity-provider.md) — management planes join SSO
> only behind a rehearsed break-glass path (item 6 as corrected 2026-11-28).
>
> ⚠ **Status: authored 2026-12-20, NOT executed.** Every step ⏸ operator confirmation;
> all Proxmox/Grafana-specific values ⚠ verify against the live versions at execution.

## Why

The management planes still authenticate locally — Proxmox uses its own PAM realms, and
nobody can answer *"who logged in from where"* across the fleet. SSO through Authentik
adds MFA (the uTrust FIDO2 token) and a central audit trail. The Proxmox UI goes first
because it is the plane that matters most; each further plane is its own confirmation.

## 1. Proxmox UI (the `pve1`/`pve2` cluster)  ⏸ needs confirmation per step

1. **Decide the canonical UI URL first.** ⚠ The Technitium `*.internal` wildcard points
   at `edge`, so `pve1.internal` does **not** reach Proxmox — use the node IPs
   (`https://192.168.2.201:8006`, `https://192.168.2.202:8006`) or create explicit
   Technitium records. The Authentik redirect URIs must match the URL(s) operators
   actually use; Authentik providers accept **multiple** redirect URIs — register both
   nodes (pve1's hostname is still `pve`, the rename never ran — runbook 42 finding).
2. **Authentik side:** new OAuth2/OIDC provider + application `proxmox` (confidential,
   `authorization_code`; redirect URIs = the canonical UI URL(s) including the OIDC
   callback path Proxmox uses — ⚠ confirm the exact callback against the live PVE 9.x
   at execution; scopes openid/profile/email, claims in id_token). Declare it as a
   blueprint in `ansible/workloads/authentik/blueprints/` (ADR 44 item 11) and publish
   the client credentials to Key Vault (⚠ confirm names at execution; proposed
   `authentik-proxmox-client-id` / `authentik-proxmox-client-secret`).
3. **Proxmox side:** add an OIDC realm (cluster-wide `/etc/pve` configuration) pointing
   at the Authentik issuer with those client credentials — ⚠ exact `pveum realm add`
   flags against the live 9.x at execution. Map Authentik groups to Proxmox roles
   (operator → administrator; ⚠ decide the group→role mapping at execution).
4. **Break-glass FIRST (ADR 44 item 6):** verify `root@pam` login works on **both**
   nodes and document it *before* enabling the realm for logins; only then gate.
5. **Test:** incognito → the UI redirects to Authentik; log in as `jarek` + MFA → land
   back in Proxmox with the mapped role; `root@pam` still works with Authentik stopped.

## 2. Grafana (native OIDC)  ⏸ needs confirmation

Second service, same provider pattern — native OIDC, **no** `forward_auth` stacked in
front of an app that authenticates itself (ADR 44 item 5). ⚠ verify Grafana's
generic-oauth settings against the live version at execution; break-glass admin first.

## 3. Further management planes (Caddy admin, Portainer, …)  ⏸ per plane

Each plane joins SSO only behind its own rehearsed break-glass path (ADR 44 item 6):
document the IdP-independent login first, test it, then gate — each is its own
operator confirmation.

## Verification Checklist

- [ ] §1 Proxmox UI: OIDC realm live on both nodes; jarek + MFA lands in the UI with the mapped role; `root@pam` break-glass verified with Authentik stopped
- [ ] §2 Grafana native OIDC works; break-glass admin verified
- [ ] §3 each further plane gated only after its own break-glass rehearsal

## Follow-ups

- **MFA enforcement gap** — inherited from runbook 54: MFA is not yet mandatory for
  group members (`not_configured_action: skip`); SSO logins inherit that until the
  scoped policy lands (must never block `akadmin`).
- **WebAuthn trust** — the fleet root must be trusted on the operator workstation AND
  phone (runbook 39) before passkey logins work everywhere.

## References

- [Runbook 54](54-deploy-authentik.md) — the Authentik init · [runbook 42](42-pve2-proxmox-node.md) · [runbook 43](43-proxmox-cluster-qdevice.md) — the cluster
- [ADR 44](../decisions/44-authentik-identity-provider.md) · [Plan 01](../plans/01-identity-and-access-stack.md) · [Issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226)
