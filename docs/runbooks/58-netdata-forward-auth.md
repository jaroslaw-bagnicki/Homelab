# Netdata behind Authentik forward-auth (embedded outpost)

> ⚠ **Provenance.** Section moved from runbook 54 §9 (via the short-lived runbook 55) on
> 2026-12-20. **Authored, NOT executed** — every step ⏸ operator confirmation.
> Decision: [ADR 44](../decisions/44-authentik-identity-provider.md).
> Execution order: runbook 55 (SSO) first per operator direction 2026-12-20;
> this runbook vs runbook 57 — operator decides.

## 1. Netdata behind `forward_auth`  ⏸ needs confirmation

1. **Netdata first** — it has no login today. Add `forward_auth` to the
   `netdata.internal` Caddy site pointing at the embedded outpost
   (`https://192.168.2.250:9443/outpost.goauthentik.io/auth/caddy` — ⚠ verify the exact
   Caddy snippet against the pinned release's docs at execution), with the authentik
   response headers copied. **Confirm with the operator before gating.**

**Verify:** unauthenticated request to `netdata.internal` redirects to Authentik;
after login (jarek + MFA) Netdata answers; the break-glass path still works with
Authentik stopped.

## Verification Checklist

- [ ] Netdata behind forward auth; break-glass path tested with Authentik stopped

## References

- [Runbook 54](54-deploy-authentik.md) — the Authentik init · [runbook 37](37-deploy-internal-access-stack.md) — edge Caddy sites
- [ADR 44](../decisions/44-authentik-identity-provider.md) · [Issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226)
