# Withdraw FreeIPA as the Lab's Domain — Authentik with Local Users as the Identity Tier

**Date:** 2026-12-19  
**Status:** Accepted  
**Supersedes:** [ADR 43](43-freeipa-domain-realm.md)  
**Amended:** 2026-12-20 — the Kerberized-SMB follow-up (decision #4 and the open follow-up in Consequences)
is resolved by [ADR 56](56-mit-kdc-kerberized-smb.md): a bare MIT KDC adopted for passwordless SMB.
This ADR's withdrawal stands unchanged.
**Amended:** 2026-12-20 — decision #6's retention of the `ansible/workloads/freeipa/` code is
superseded: the operator directed its removal during the runbook 52 execution (PR #224). Runbooks,
research and kit docs remain as retired history with banners.

---

## Context

[ADR 43](43-freeipa-domain-realm.md) adopted FreeIPA as the lab's Linux domain (realm `LAB.INTERNAL`,
server VM 250 `ipa` on `pve2`) to answer the one question nothing else answered: *"this person may log
in on these hosts, with these sudo rights"* — OS-level accounts, HBAC, central `sudo`, host objects.
M1 (server, [runbook 41](../runbooks/41-deploy-freeipa-server.md)) and M2 (backup + rehearsed restore,
[runbook 48](../runbooks/48-freeipa-backup-restore.md)) completed; M3 (operator account + pilot client,
runbooks 51 + 49) was built but **never passed its gate** — execution paused 2026-12-16 with the Web UI
login rejected while the uTrust token's OTP mode was unresolved.

Three facts settled the reversal:

- **Nothing consumes the domain.** No client ever enrolled, and Authentik — whose only planned user
  source was FreeIPA over LDAPS ([ADR 44](44-authentik-identity-provider.md)) — was never deployed. The
  domain is a running guest holding one operator account, with no dependents.
- **The problem it solved is smaller than the machinery.** The lab has one human operator. Per-service
  local authentication plus the [ADR 28](28-fleet-admin-account-and-key.md) fleet account already covers
  OS login, and human SSH is covered by `step-ca` certificates with Authentik as the identity source
  ([ADR 41](41-ssh-certificates-step-ca.md)) — a path that never depended on FreeIPA. Kerberos, HBAC and
  central `sudo` would guard a fleet that does not exist.
- **The cost is real.** A 3 GB VM on `pve2`, a signed subordinate CA under the fleet root, DNS records,
  firewall openings, a backup job and a Key Vault secret set — all for a login path that never worked.

The decision is **reversed, not amended**: the domain is withdrawn and rolled back
([runbook 52](../runbooks/52-retire-freeipa-domain.md)). The M1–M3 work stays in the repository as
history — runbooks 41/48/49/51, the research thread and the merged PR #211 record what was built and
what it taught (notably the uTrust OTP-mode diagnostic,
[research 54](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md)).

## Decision

**Withdraw FreeIPA as the lab's domain. The identity tier is Authentik with local users; OS login stays
per-service local.**

1. **ADR 43 is superseded.** Realm `LAB.INTERNAL` and the `ipa.internal` server are retired; the
   rollback is [runbook 52](../runbooks/52-retire-freeipa-domain.md).
2. **Authentik remains the fleet IdP, with local users as its only source** — [ADR 44](44-authentik-identity-provider.md)
   is amended accordingly: no directory, no LDAPS bind, no synced projection. People and
   `svc-<workload>` service accounts are Authentik-local objects; MFA enrolment lives in Authentik.
3. **OS-level login is not centralised.** Each host keeps its local accounts plus the ADR 28 fleet
   account, and `sudo` stays local. Human SSH uses `step-ca` certificates ([ADR 41](41-ssh-certificates-step-ca.md)),
   unchanged. **HBAC and central `sudo` are not adopted** — the gap ADR 43 opened is accepted as out of
   scope for a one-operator lab. Revisit trigger: a second human user who needs OS login.
4. **Kerberos is deferred, not denied** — [ADR 45](45-workload-identity.md) is amended: workload
   identities become Authentik-local service accounts (OIDC `client_credentials`) for HTTP, and its
   keytab row is withdrawn *with FreeIPA*. **Follow-up (2026-12-20):** passwordless SMB for machines
   and workloads is a stated requirement — SMB speaks no OIDC, so Kerberos is its only passwordless
   mechanism. MIT KDC + LLDAP backend vs Samba AD DC vs narrowed FreeIPA is under evaluation in a
   follow-up ADR; the keytab question (machine and workload tickets) is deferred to it.
5. **`step-ca` becomes the only online subordinate CA** under the offline fleet root —
   [ADR 42](42-pki-topology-sibling-cas.md) is amended; the Dogtag CA the root signed is retired with
   the guest, its serial recorded by runbook 52.
6. **The work is preserved as history.** Runbooks 41/48/49/51, the `ansible/workloads/freeipa/` code and
   the research thread stay in the repository, marked retired — the map keeps its tombstones. Issue
   #164 is closed by the rollback runbook.

   > **Amendment 2026-12-20:** the `ansible/workloads/freeipa/` code (with its `freeipa_server` role),
   > the `ipa_host`/`ipa_client` roles, host vars, inventory entries, playbooks and the password script
   > were **removed** on the operator's direction during the runbook 52 execution (PR #224) — this
   > supersedes the retention clause above for the ansible code. Runbooks 41/48/49/51, the research
   > thread and the ca-signing-kit IPA docs stay as retired history with banners.

## Consequences

- **`pve2` sheds its only guest** and returns to headroom; `.250` and (if it was created) `.217` return
  to the free pool ([ADR 31](31-static-address-scheme.md)).
- **The identity stack gets simpler to reason about**: one IdP guest (Authentik, when deployed) instead
  of a domain + IdP pair that shared one lifecycle and one node.
- **Break-glass is unchanged** — the fleet key and local admins never depended on the domain.
- **Authentik's deployment (#165) loses its FreeIPA dependency** but now carries the identity store
  itself: its PostgreSQL backup pair (ADR 44 item 7) becomes the backup of people and MFA enrolment,
  not just configuration.
- **A live credential was scrubbed.** Runbook 51 recorded the OTP seed hex for reprogramming the uTrust
  slot; the line is redacted in this PR, and the rollback ([runbook 52](../runbooks/52-retire-freeipa-domain.md)
  §7) clears the slot and destroys the LDAP copy. The hex remains in git history — **permanently
  compromised**: clearing the live copies revokes the credential, but the disclosed value must never be
  reused, so the teardown should not be deferred.
- **Open follow-up — Kerberized SMB** (raised 2026-12-20): passwordless SMB access for machines and
  workloads requires Kerberos (SMB has no OIDC). The evaluation — MIT KDC + LLDAP backend vs Samba AD DC
  vs FreeIPA narrowed to KDC+LDAP — happens in a follow-up ADR. This ADR's withdrawal of FreeIPA stands
  regardless: any future KDC is built fresh, not revived from VM 250.

### Alternatives Considered

- **Keep the domain running until Authentik needs it** — rejected: a running directory with an unproven
  login path and no consumers is pure attack surface and backup burden.
- **Replace FreeIPA with a lighter directory (LLDAP, Authelia)** — rejected: it repeats the overkill
  pattern; the lab has one operator and no second human asking for OS login. *(Partially reopened
  2026-12-20 — LLDAP may return as the KDC **backend** in the Kerberized-SMB evaluation, a different
  question than replacing the IdP.)*
- **Amend ADR 43 in place instead of superseding** — rejected: the reversal changes the decision's core
  (adopt → withdraw), not a parameter. The log records reversals as supersession, and ADR 43 stays
  readable as the analysis that was overturned.

## References

- [ADR 43 — FreeIPA as the lab's domain](43-freeipa-domain-realm.md) (superseded) · [ADR 44 — Authentik IdP](44-authentik-identity-provider.md) · [ADR 45 — workload identity](45-workload-identity.md) · [ADR 42 — PKI topology](42-pki-topology-sibling-cas.md) · [ADR 41 — SSH certificates](41-ssh-certificates-step-ca.md) · [ADR 28 — fleet admin account](28-fleet-admin-account-and-key.md)
- [Runbook 52 — retire the FreeIPA domain](../runbooks/52-retire-freeipa-domain.md) · [runbook 51 — M3 operator account](../runbooks/51-freeipa-operator-account.md) · [research 54 — uTrust diagnostic](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md)
- Implementation: [#164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164)
