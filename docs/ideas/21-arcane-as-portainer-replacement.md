# Idea 21 — Arcane as a Portainer Replacement

> Portainer CE runs the lab's Docker console from [runbook 47](../runbooks/47-migrate-cloudlab-docker-to-lab.md) §2.
> [ADR 44](../decisions/44-authentik-identity-provider.md) decision #6 (corrected 2026-11-28) admits management
> planes to SSO behind a break-glass path — but Portainer's OAuth/OIDC and LDAP connections are **Business
> Edition** capabilities, so CE cannot federate to Authentik at all. That makes this console a licence-or-replace
> question, and this idea holds the replace half of it.

**Status**: 🧠 **Idea** — nothing started; Portainer stays as deployed (operator decision, 2026-11-28)
**Date**: 2026-11-28
**Sources**: vendor pages read 2026-11-28 — [Arcane](https://getarcane.app/) · [Arcane SSO docs](https://getarcane.app/docs/access/sso) ·
[Dockhand](https://dockhand.pro/) · [Komodo](https://komo.do/docs/setup/advanced) · [Portainer pricing](https://www.portainer.io/pricing)
**Related**: [ADR 44](../decisions/44-authentik-identity-provider.md) decision #6 · [runbook 47](../runbooks/47-migrate-cloudlab-docker-to-lab.md) §2b ·
[ADR 16](../decisions/16-agent-identity-pattern.md) · [idea 11](11-authentik-idp.md)

---

## Context

The standing goal is SSO on every LAN service. Portainer is the one console that cannot reach it on the free
tier: OAuth, LDAP and Active Directory all sit behind a Business Edition licence. The options are to buy BE
(free for up to 3 nodes, but a key to register and renew) or to swap the console.

Portainer's role here is narrow — a GUI over one Docker host. Nothing in the lab depends on its API, its
stacks or its state: the volume holds one BoltDB file of configuration and an empty `compose/` directory, and
no stacks were ever deployed through it ([runbook 47](../runbooks/47-migrate-cloudlab-docker-to-lab.md) §1).

## Candidates (verified 2026-11-28)

| Tool | Licence | Free OIDC | Free RBAC / group→role | Break-glass when the IdP is down |
|---|---|---|---|---|
| **Arcane 3.2** | BSD-3-Clause | ✅ `ARCANE_OIDC_*` | ✅ groups + claim→role mappings | ✅ `/login/backup` never redirects |
| **Dockhand 1.0.60** | BSL 1.1 → Apache 2.0 | ✅ (vendor: "not on sso.tax") | ❌ Enterprise only | ✅ local accounts stay in Free |
| **Komodo 2.3** | GPL-3.0 | ✅ `KOMODO_OIDC_*` | partial | ✅ local auth optional |
| Portainer CE | proprietary | ❌ BE only | ❌ BE only | ✅ initial admin only |

Dockhand loses on RBAC (the one thing worth having alongside SSO). Komodo is a deploy platform rather than a
container GUI — a bigger tool than the job. **Arcane is the candidate**: free OIDC *and* free RBAC, BSD-3, and it
names Authentik in its own SSO docs.

## The one open question

**Does Portainer CE actually grey out OAuth, or is it merely undocumented?** The docs are edition-agnostic on
the authentication pages, so the claim rests on the pricing page and the BE product page. This is a one-minute
check on the live CE 2.45.0 instance (Settings → Authentication): if OAuth is offered, the whole question
collapses and the answer is "configure it, keep Portainer".

## If it is paywalled

1. Stand Arcane up beside Portainer on `lab`, no cutover — one container, one volume, its own data.
2. Wire Authentik OIDC + a group→role mapping, and prove `/login/backup` works with Authentik stopped.
3. Only then swap `docker_services`' compose template, drop the `portainer-admin-password` KV secret in favour
   of OIDC client credentials, and update [ADR 16](../decisions/16-agent-identity-pattern.md)'s references.

The deployment pattern is already there — `docker_services_enabled` runs a subset, so a side-by-side trial needs
no change to the role.

## Alternative: stay and pay

Business Edition is free for **up to 3 nodes**, which covers this lab's single Docker host. The cost is not money
but a licence key to register and renew, and a proprietary console where a BSD-3 one would do. Worth weighing
against the effort of a swap, not dismissed outright.
