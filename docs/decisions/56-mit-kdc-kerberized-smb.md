# Adopt a Bare MIT KDC for Passwordless SMB — Kerberized File Access Without a Domain

**Date:** 2026-12-20  
**Status:** Proposed  
**Resolves:** the Kerberized-SMB follow-up deferred by [ADR 55](55-withdraw-freeipa-domain.md) item 4 and
[ADR 45](45-workload-identity.md)'s 2026-12-19 amendment

---

## Context

[ADR 55](55-withdraw-freeipa-domain.md) withdrew FreeIPA as the lab's domain and deferred one question to a
follow-up ADR: passwordless SMB for machines and workloads is a stated requirement, and SMB speaks no OIDC —
Kerberos is its only passwordless mechanism. The evaluation set it named was *MIT KDC + LLDAP backend vs
Samba AD DC vs narrowed FreeIPA*.

Three findings from the 2026-12-20 evaluation settle the shape before the options are weighed:

- **LLDAP cannot be a KDC backend.** MIT Kerberos's LDAP backend requires the `krb5` schema on OpenLDAP (or
  389DS); LLDAP supports no custom schema extensions, so "MIT KDC + LLDAP backend" is not a buildable option
  ([MIT conf_ldap](https://web.mit.edu/kerberos/krb5-latest/doc/admin/conf_ldap.html)).
- **Authentik cannot be a KDC.** No Kerberos provider exists —
  [goauthentik/authentik#5990](https://github.com/goauthentik/authentik/issues/5990) is a stale hackathon
  draft (PR #6391, last commit 2023-08-13, maintainer redesigning, no date). Its Kerberos *source* (SPNEGO)
  only consumes tickets, and the LDAP outpost is read-only.
- **The NAS target is TrueNAS, not OMV** (operator direction 2026-12-20;
  [idea 17](../ideas/17-truenas-vs-omv-nas-os.md)). TrueNAS SCALE 24.10+ has a community-documented path for
  SMB against a non-AD MIT KDC — dedicated keytab + `kerberos method = dedicated keytab` + `realm` via
  auxiliary parameters — with one known limitation: the dedicated keytab is **not auto-refreshed**. Standalone
  Samba verifying MIT KDC tickets without an AD join is documented in
  [smb.conf(5)](https://www.samba.org/samba/docs/current/man-html/smb.conf.5.html). Both are upstream-documented,
  not yet proven on this fleet — the POC is the gate.

## Decision

**Adopt a bare MIT KDC (`krb5-kdc`) as the lab's only Kerberos authority, scoped to SMB file access for
machines and workloads — no directory, no domain join, no HBAC, no human principals. Authentik remains the
people/HTTP authority and `step-ca` the SSH/TLS authority; the KDC owns only the file protocols.**

1. **Realm `INTERNAL`** — the upper-cased `.internal` name space
   ([ADR 37](37-lan-name-space-internal.md)); built fresh, not revived from VM 250 (ADR 55). Technitium on
   `edge` carries the `_kerberos._udp`/`_kerberos._tcp` SRV records plus forward/reverse
   ([ADR 40](40-internal-dns-proxy-edge.md)); fleet time sync is enforced (5-minute skew tolerance).
2. **Placement: a small LXC on `pve2`** (`kdc.internal`, `25x` block per
   [ADR 31](31-static-address-scheme.md); `.250` frees with
   [runbook 52](../runbooks/52-retire-freeipa-domain.md)). ~15 MB RAM, beside the future Authentik guest —
   the identity tier keeps one node. A single KDC is an accepted availability risk: existing mounts survive an
   outage until ticket expiry, and local SMB credentials stay as break-glass.
3. **Principals are machines and workloads only** — one `host/<fqdn>` per machine, one `svc-<workload>` per
   workload, and `cifs/<nas-fqdn>` on the NAS. **No human principals**: people never `kinit`; Authentik stays
   the only people authority ([ADR 44](44-authentik-identity-provider.md)'s amendment stands).
4. **Keytab custody follows the ADR 16 pattern** ([ADR 16](16-agent-identity-pattern.md)): Key Vault, fetched
   at start, tmpfs injection — never in git, the image or a persistent volume
   ([ADR 45](45-workload-identity.md) item 5). Rotation is KVNO stacking plus a **managed runbook step**,
   because TrueNAS does not auto-refresh a dedicated keytab (open TrueNAS feature request).
5. **NAS integration is the POC gate.** Before any production share moves, a POC on TrueNAS must prove a
   `sec=krb5` mount with a KDC-issued ticket via the dedicated-keytab path. If the POC fails, the fallback is
   Samba AD DC (Alternatives) — never a revival of FreeIPA.
6. **Revocation covers both authorities.** Disabling a KDC principal stops ticket issuance immediately;
   deactivating the Authentik `svc-` account stops OIDC — a workload is fully revoked only when both are done
   (plan 01 milestone-5 gate). Names align (`svc-<workload>` in both) for audit correlation; the two identities
   stay cryptographically independent.
7. **No Authentik integration.** No SPNEGO source, no LDAP sync —
   [ADR 44](44-authentik-identity-provider.md)'s local-users rule stands. Revisit trigger: authentik#5990
   merges.
8. **Ansible:** the FreeIPA wind-down ([runbook 52](../runbooks/52-retire-freeipa-domain.md) §11) proceeds
   independently; a small purpose-built `kdc` role is authored at implementation
   ([research 41 §13](../research/41-machine-identity-kerberos.md) noted none exists).

## Consequences

- Passwordless SMB with the smallest possible KDC — no domain, no directory, no CA; ADR 55's withdrawal
  stands untouched.
- **The identity stack becomes a trio** — Authentik (people/HTTP), `step-ca` (SSH/TLS), MIT KDC (file
  protocols) — each owning protocols the others cannot speak; the protocol boundary is the discipline that
  keeps it honest (no workload holds two credentials for the same purpose).
- A third authority to operate: keytab rotation is manual (TrueNAS limitation), and revocation is a
  two-authority procedure.
- Single-KDC availability risk for *new* SMB mounts; existing tickets and break-glass local credentials
  bound it.
- [ADR 45](45-workload-identity.md)'s mechanism table completes for SMB only: the SMB portion of its row re-establishes with the MIT KDC as
  owner — NFS, GSSAPI LDAP and kernel-level file access stay withdrawn (amendment note added there).

### Alternatives Considered

- **MIT KDC + LLDAP backend** — not buildable: LLDAP cannot carry the `krb5` schema (Context).
- **MIT KDC + OpenLDAP backend** — rejected: hand-builds a mini-FreeIPA (schema, ACLs, directory ops) — the
  overkill pattern ADR 55 rejected.
- **Samba AD DC** — the supported TrueNAS path (AD join, automatic keytab refresh, Windows/macOS SSO) but
  re-introduces a domain controller for a one-operator lab; kept as the POC-failure fallback, not the default.
- **Narrowed FreeIPA** — rejected: ADR 55 stands; any future KDC is built fresh.
- **Authentik as KDC** — rejected: no such provider exists (#5990, stale); revisit trigger in decision #7.
- **No Kerberos at all** (Restic-mTLS/PBS riding `step-ca`,
  [research 41 §4](../research/41-machine-identity-kerberos.md)) — remains the answer if the POC shows
  backups are the only SMB consumer; rejected now because passwordless SMB for machines and workloads is a
  stated requirement.

## References

- [ADR 55 — withdraw FreeIPA](55-withdraw-freeipa-domain.md) · [ADR 45 — workload identity](45-workload-identity.md) · [ADR 44 — Authentik IdP](44-authentik-identity-provider.md) · [ADR 41 — SSH certificates](41-ssh-certificates-step-ca.md) · [ADR 16 — agent identity pattern](16-agent-identity-pattern.md)
- [ADR 37 — `.internal` name space](37-lan-name-space-internal.md) · [ADR 40 — DNS/proxy on `edge`](40-internal-dns-proxy-edge.md) · [ADR 31 — static addresses](31-static-address-scheme.md)
- [Research 41 — machine identity and Kerberos](../research/41-machine-identity-kerberos.md) · [research 44 — OMV identity integration](../research/44-omv-identity-integration.md) (OMV-era, out of scope as a target) · [idea 17 — TrueNAS vs OMV](../ideas/17-truenas-vs-omv-nas-os.md)
- [Plan 01](../plans/01-identity-and-access-stack.md) · [runbook 52 — retire FreeIPA](../runbooks/52-retire-freeipa-domain.md)
- Upstream: [MIT Kerberos LDAP backend](https://web.mit.edu/kerberos/krb5-latest/doc/admin/conf_ldap.html) · [smb.conf(5) — kerberos method](https://www.samba.org/samba/docs/current/man-html/smb.conf.5.html) · [authentik Kerberos source](https://docs.goauthentik.io/users-sources/sources/protocols/kerberos/) · [authentik#5990](https://github.com/goauthentik/authentik/issues/5990) · [TrueNAS community — SMB without AD](https://forums.truenas.com/t/scale-better-support-for-smb-without-active-directory/22365)
