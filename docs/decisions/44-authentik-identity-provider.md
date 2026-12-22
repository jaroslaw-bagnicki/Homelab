# Authentik as the Fleet Identity Provider — an LXC on `pve2`, Local Users (amended 2026-12-19), Management Planes on Break-Glass

**Date:** 2026-10-27
**Status:** Accepted
**Amended:** 2026-11-07 — the guest moves from `pve1` to `pve2`, following the domain ([ADR 43](43-freeipa-domain-realm.md) amendment). See the amendment note below.
**Corrected:** 2026-11-28 — decision #6 was wrong when written and is corrected in place; the blanket SSO
exemption is replaced by a break-glass condition. No separate ADR: the decision never should have said
this, so the log corrects it rather than layering a successor over a false original.
**Amended:** 2026-12-19 — the user source becomes **Authentik-local users**: FreeIPA is withdrawn as the
lab's domain ([ADR 55](55-withdraw-freeipa-domain.md)). See the amendment note below.
**Amended:** 2026-12-20 — milestone 3 implementation artifacts authored ([runbook 54](../runbooks/54-deploy-authentik.md),
[#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226)): the guest takes the freed LXC 250 / `.250`
slot on `pve2`, and the backup pair's target is **interim restic → Backblaze B2** (ADR 49/50) until the
TrueNAS target exists. See the amendment note below.
**Amended:** 2026-12-22 — the human admin planes share one gate group **`homelab-admins`** (was per-app
`proxmox-admins` / `technitium-admins`): one-operator fleet, per-app groups bought nothing.
`homelab-ssh` stays separate (SSH certificate minting). See the amendment note below.

> ⚠ **Read the amendment first.** The user source is **Authentik-local users** — decisions #4 and #11
> below still describe the withdrawn FreeIPA-source design and are **historical**. The amendment note at
> the end of this file is the authoritative text.

---

## Context

Authentication in the lab is per service and mostly absent: Netdata has no login at all, VictoriaLogs has
basic auth, Proxmox uses a local PAM realm, OMV its own users. MFA exists nowhere, and no one can answer
"who logged in from where" across the fleet.

Two ADRs already place Authentik in the stack without deciding how it runs: [ADR 41](41-ssh-certificates-step-ca.md)
names it the human identity source for SSH certificates, and [ADR 43](43-freeipa-domain-realm.md) makes it
the people-facing front door over FreeIPA. What neither settles is placement, reachability, what it may
gate, and how its state is recovered. [Research 42](../research/42-authentik-hosting.md) works that half
through, and [idea 11](../ideas/11-authentik-idp.md) carries the product comparison.

## Decision

**Adopt Authentik as the fleet's identity provider — a guest on `pve2`, reached at `auth.internal` over a
`step-ca` leaf, with FreeIPA as its only user source and every service, management planes included, a
candidate for SSO behind a rehearsed break-glass path.**

1. **Host `pve2`**, as an unprivileged LXC running the Compose stack (server, worker and PostgreSQL inside
   the guest). It sits beside the domain ([ADR 43](43-freeipa-domain-realm.md)) — the identity tier shares
   one node and one lifecycle, so a login never crosses two hypervisors. It stays deliberately **outside
   the k3s cluster** ([ADR 22](22-k3s-arc-homelab.md)) that will consume it: the cluster authenticates
   *against* the IdP, and the IdP must not ride the migration that reshapes the platform. `edge` has 2 GB
   and cannot carry it ([ADR 24](24-edge-ingress-appliance.md)); a small VM on `pve2` is the documented
   fallback if Docker-in-LXC proves unstable. **Amended 2026-11-07:** the original placement was `pve1`,
   with the memory cost accepted against the second node once it existed — it does
   ([ADR 47](47-second-proxmox-node-cluster-qdevice.md)), and `pve1`'s headroom is committed to the Home
   Assistant guests, which cannot move. Container limits remain a requirement; the node relieves the
   pressure, not the need for limits.
2. **Server + worker + PostgreSQL.** Redis is not part of the stack — 2025.10 removed it — and the release
   is pinned to a current tag, not the older Compose shape recorded in the research thread.
3. **`auth.internal`, proxied by the `edge` Caddy ([ADR 40](40-internal-dns-proxy-edge.md)) with a
   short-lived `step-ca` leaf ([ADR 38](38-private-ca-hierarchy-and-custody.md)).** Caddy's `tls internal`
   is rejected — it would add a second root to every client. WebAuthn/passkeys need exactly this shape:
   HTTPS on a stable FQDN.
4. ⚠ *Historical — superseded by the 2026-12-19 amendment (the source is Authentik-local users); kept for the record.* **FreeIPA over LDAPS is the only user source** ([ADR 43](43-freeipa-domain-realm.md)). No local accounts
   beyond the bootstrap `akadmin`. People are directory objects; Authentik authenticates them and holds
   their MFA enrolment. **Workload identities are directory objects too** — `svc-` users in the
   `workloads` group, synced the same way ([ADR 45](45-workload-identity.md), [ADR 43](43-freeipa-domain-realm.md)
   item 10). Authentik-local service accounts are not created.
5. **Two integration patterns, never both for one service.** `forward_auth` to the proxy outpost for
   services with no login of their own; plain proxying for services that speak OIDC and redirect
   themselves. Stacking `forward_auth` in front of an app that already authenticates buys a double login.
6. **Management planes join SSO behind a rehearsed break-glass path, not by exemption.** Proxmox UI, Caddy
   admin, Portainer and SSH each need a login that does not depend on the IdP, documented before gating,
   with its local credential kept break-glass in Key Vault. A plane that cannot provide one stays local
   or is replaced.
7. **State is recovered as a pair.** The PostgreSQL dump and `AUTHENTIK_SECRET_KEY` are backed up and
   restored **together** to the NAS target ([ADR 29](29-nas-backup-target-beetle-m3-omv.md)) — MFA secrets
   and encrypted fields are unreadable without the key. The restore is rehearsed before the first service
   is gated.
8. **Audit and application logs leave as JSON on stdout** through the existing Fluent Bit
   ([ADR 36](36-log-collector-fluentbit.md)) into VictoriaLogs ([ADR 35](35-log-store-victorialogs.md)).
   No second collector.
9. **The embedded proxy outpost is the shape that runs.** The `edge` → `pve2` hop is TLS
   ([ADR 34](34-lan-tls-only.md)); if the outpost's HTTPS listener proves unusable, an external proxy
   outpost on `edge` is the fallback and earns an ADR 34 exception row — never a plaintext path.
10. **Scope: LAN-only.** Nothing is published to the WAN, no cloud IdP is federated (an Entra ID guest
    pattern is a B2B feature this lab has no use for), and no local-account tree grows in parallel with
    the directory.
11. ⚠ *Historical — superseded by the 2026-12-19 amendment (PostgreSQL is the primary identity store); kept for the record.* **PostgreSQL is a configuration store, not a second identity database.** The directory remains the
    only source of identities ([ADR 43](43-freeipa-domain-realm.md)); the database holds flows, stages,
    policies, providers, outposts and a **projection** of the synced users. Configuration is declared as
    **blueprints in Git** rather than clicked in the UI, so the guest can be rebuilt from the repository.
    The database is backed up for what blueprints cannot regenerate — provider signing keys, human MFA
    enrolment and consents — together with `AUTHENTIK_SECRET_KEY` (item 7).

## Consequences

- One login, one MFA prompt and one audit stream for every service behind it — the gap idea 11 opened
  with is closed for the services that are gated, not for the fleet by decree.
- **The IdP becomes an availability dependency for every gated service.** That is what item 6 and the
  break-glass path bound: existing sessions and existing SSH certificates survive an outage, and new
  logins do not. The domain and the IdP share one node, so a `pve2` failure costs **both** kinds of new
  login at once — and these two guests are the first candidates for ZFS replication once a matching pool
  exists ([ADR 47](47-second-proxmox-node-cluster-qdevice.md)).
- **`pve2` inherits a stack that must not be starved.** Container resource limits are part of the decision,
  not tuning — every login in the lab queues behind it. The node carries the domain and the IdP on 8 GB
  beside nothing else, which is what makes the placement work; `pve1` keeps the CA, the log store and the
  Home Assistant guests.
- **The k3s migration loses a passenger but gains a dependency.** Authentik no longer moves with `lab`; in
  exchange the cluster's identity comes from a guest on `pve2`, so that node's availability now gates
  cluster logins as well as LAN ones.
- **The worker mounts a Docker socket** to manage local outposts — root-equivalent **inside that guest**.
  The socket is the LXC's own and is never mounted from the host or shared across hosts.
- [ADR 41](41-ssh-certificates-step-ca.md)'s OIDC provisioner and [ADR 43](43-freeipa-domain-realm.md)'s
  LDAPS bind now have a concrete target, and claim/group gating lives in the Authentik UI — which is what
  makes `step-ca`'s lack of per-provisioner policy acceptable.
- Two secrets to protect instead of one (database password and `AUTHENTIK_SECRET_KEY`), both in Key Vault
  until the secret-store workstream changes that.
- **The database cannot be removed by making FreeIPA the identity source.** Blueprints make the
  configuration reproducible and the guest rebuildable, but human MFA enrolment and the provider signing
  keys exist only there — so Postgres stays a small, single-tenant, restored-as-a-pair component, and a
  "db-less Authentik" is not a design option.
- **Carried as implementation gates, unverified upstream:** the Proxmox OIDC realm on the running version,
  the outpost's HTTPS listener, and the current spelling and scope of `AUTHENTIK_INSECURE`.

### Alternatives Considered

- **Docker on `lab`** — the earlier leaning: 16 GB of headroom and the always-on Compose stacks already
  there. Rejected because `lab` is the node in motion (Docker today, k3s next) and the IdP would ride the
  migration that reshapes the platform it protects; headroom does not buy a stable lifecycle.
- **A VM on `pve2` instead of an LXC** — heavier: an extra kernel and a fixed RAM reservation. Kept as the
  fallback if Docker-in-LXC misbehaves, not as the default.
- **Inside the k3s cluster** — rejected: the IdP must not be reconciled by the platform whose access it
  governs, and a cluster re-arrangement would remove every login needed to fix it
  ([research 42 §6](../research/42-authentik-hosting.md) calls this self-dependency the risk that matters).
- **Waiting for the second Proxmox node before deploying** — rejected: it would gate SSO, and behind it the
  human certificate path, on cluster build-out. The guest is small, and it can be replicated once the pool
  exists.
- **Authelia** — lighter, and enough if forward auth were the only need, but OIDC-first with no directory
  for Proxmox/OMV, file-driven, and no admin UI.
- **Keycloak** — the full enterprise surface, a JVM and an operational model out of proportion to five
  nodes.
- **Caddy `tls internal`** — rejected: a second root to distribute, contrary to the single-anchor model of
  [ADR 38](38-private-ca-hierarchy-and-custody.md).
- **A second log shipper (Vector)** — rejected: Fluent Bit already runs on every node.
- **Federating a cloud IdP (Entra ID, GitHub)** — out of scope, the same stance as
  [ADR 41](41-ssh-certificates-step-ca.md): no cloud IdP in the lab's login path.
- **Waiting for k3s before deploying** — rejected: it would gate SSO, and behind it the human
  certificate path, on the largest item in the backlog.

### Amendment — 2026-11-07

**The guest moves from `pve1` to `pve2`, following the domain.** [ADR 43](43-freeipa-domain-realm.md) moved
the FreeIPA server to `pve2` because `pve1`'s memory cannot carry it beside the Home Assistant guests,
which are pinned there by the Zigbee coordinator. The IdP follows for the reason item 1 already gave — the
identity tier shares one lifecycle — and because splitting the domain and its IdP across two hypervisors
would add a failure mode without adding redundancy: every login needs both, so two nodes is two ways to
lose the same login.

What changes: the host (`pve2`), the guest block (`25x`, [ADR 31](31-static-address-scheme.md)), and the
`edge` → IdP hop. What does not: `auth.internal`, the `step-ca` leaf, FreeIPA over LDAPS as the only user
source, the break-glass rule for management planes (decision #6), the backup pair and the LAN-only scope.

### Amendment — 2026-12-19 — the user source is Authentik-local

[ADR 55](55-withdraw-freeipa-domain.md) withdraws FreeIPA as the lab's domain, which removes this ADR's
only user source. What changes:

- **Decision #4** — "FreeIPA over LDAPS is the only user source" becomes **Authentik-local users are the
  only source**. People are local Authentik objects and Authentik holds their MFA enrolment; the
  bootstrap `akadmin` remains the break-glass account. No LDAPS bind, no directory sync, no `workloads`
  group projection.
- **Decision #10** — "no local-account tree grows in parallel with the directory" is inverted: the local
  tree **is** the identity store now. The LAN-only scope and the no-cloud-IdP stance are unchanged.
- **Decision #11** — PostgreSQL is no longer a projection of synced users but the **primary identity
  store** for people and `svc-<workload>` service accounts ([ADR 45](45-workload-identity.md) amendment);
  the backup pair (item 7) and the blueprints-in-Git rule are unchanged and now carry the identities
  themselves.
- **Placement** — the guest stays on `pve2` as an unprivileged LXC; the "identity tier shares one
  lifecycle with the domain" rationale lapses with the domain, and the node carries the IdP alone.
- **Consequences** naming "the domain and the IdP share one node" are historical; the availability
  dependency on the IdP and item 6's break-glass bound are unchanged.

What does not change: `auth.internal` over a `step-ca` leaf, the two integration patterns, management
planes behind a rehearsed break-glass path, the backup pair, LAN-only scope.

### Amendment — 2026-12-20 — milestone 3 implementation shape

[Runbook 54](../runbooks/54-deploy-authentik.md) and [issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226)
implement milestone 3 with this ADR's decisions unchanged (LXC on `pve2`, `auth.internal`, embedded outpost,
local users per the 2026-12-19 amendment, management planes behind a rehearsed break-glass path). Two
parameters are pinned now:

- **Guest slot** — LXC 250 `auth`, `192.168.2.250`: the slot freed by
  [runbook 52](../runbooks/52-retire-freeipa-domain.md) (VM 250 destroyed), inside the `25x` block
  ([ADR 31](31-static-address-scheme.md)).
- **Backup target (item 7)** — interim **restic → Backblaze B2** ([ADR 49](49-backup-3-2-1-strategy.md) /
  [ADR 50](50-backblaze-b2-offsite-backup.md)) because the NAS target is in flux (OMV retired; the
  TrueNAS cutover is undecided — [idea 17](../ideas/17-truenas-vs-omv-nas-os.md)). The pair
  (PostgreSQL dump + `AUTHENTIK_SECRET_KEY`) is re-pointed to the TrueNAS target when it exists; the
  restore rehearsal and rebuild gate are unchanged.

What does not change: host `pve2`, `auth.internal` over a `step-ca` leaf, local users as the only
source, the two integration patterns, LAN-only scope, the backup pair restored together.

### Amendment — 2026-12-22 — single admin gate group

Operator decision during runbook 56 execution: the human admin planes (Proxmox UI,
Technitium console, future consoles) share one Authentik group **`homelab-admins`**
(blueprint 00) instead of per-app groups. Rationale: single-operator fleet — the
least-privilege benefit of per-app groups only materializes with a second human user.
`homelab-ssh` remains separate: it gates SSH certificate minting, a different
capability class. Consequence: anyone added to `homelab-admins` later gains every
admin plane at once; re-introduce per-app groups if a scoped human ever appears.
Legacy groups/policies (`proxmox-admins`, `technitium-admins` and their policies)
are emptied but kept as tombstones pending deletion confirmation.

## References

- [Idea 11 — Authentik as the lab identity provider](../ideas/11-authentik-idp.md) · [research 42 — Authentik hosting](../research/42-authentik-hosting.md)
- [ADR 41 — SSH certificates](41-ssh-certificates-step-ca.md) · [ADR 43 — FreeIPA domain](43-freeipa-domain-realm.md) · [ADR 42 — PKI topology](42-pki-topology-sibling-cas.md) · [ADR 45 — workload identity](45-workload-identity.md)
- [ADR 38 — private CA](38-private-ca-hierarchy-and-custody.md) · [ADR 40 — DNS and proxy on `edge`](40-internal-dns-proxy-edge.md) · [ADR 34 — LAN TLS only](34-lan-tls-only.md) · [ADR 36 — Fluent Bit](36-log-collector-fluentbit.md) · [ADR 35 — VictoriaLogs](35-log-store-victorialogs.md) · [ADR 29 — NAS backup target](29-nas-backup-target-beetle-m3-omv.md) · [ADR 22 — k3s](22-k3s-arc-homelab.md)
- Implementation: [#165](https://github.com/jaroslaw-bagnicki/Homelab/issues/165) · [plan 01](../plans/01-identity-and-access-stack.md) · [idea 15 — second Proxmox node](../ideas/15-second-proxmox-node.md)
