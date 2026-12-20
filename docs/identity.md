# Identity & Auth Model

Who is who in the Homelab, and how each principal proves it — the conceptual model on one page.
Implementation detail lives in the ADRs and runbooks; this page deliberately stays at the model level.  
**The ADRs are the authority**: where this page and an ADR disagree, the ADR wins and this page is corrected.
[Research](research/README.md) holds the analysis, [runbooks](runbooks/README.md) the operations,
[plan 01](plans/01-identity-and-access-stack.md) the rollout order.

> This page replaces the FreeIPA-era draft (PR #214, closed unmerged). FreeIPA was withdrawn 2026-12-19
> ([ADR 55](decisions/55-withdraw-freeipa-domain.md), rollback in
> [runbook 52](runbooks/52-retire-freeipa-domain.md)); everything below describes the post-withdrawal model.

## The model at a glance

One offline trust anchor, **no directory**, and three authorities — each owning the protocols the others
cannot speak:

```
                     ┌─ Authentik ────────────── people · web / HTTP
offline root CA ─────┼─ step-ca ──────────────── humans, hosts, agents · SSH + TLS
(air-gapped)         └─ MIT KDC (Proposed) ───── machines, workloads · SMB file access
```

Nothing syncs between the three: a person is an Authentik object, a machine or workload is a KDC principal,
and each authority is reached only through the protocol it owns. Compromise of one says nothing about the
others — that separation is the point.

## The authorities

| Authority | Who it identifies | What it answers | Protocols it owns | Decision |
|---|---|---|---|---|
| **Authentik** | People, and `svc-` workload accounts for HTTP | "May this person use this web service?" — SSO, MFA, group gating | HTTP: OIDC, forward auth | [ADR 44](decisions/44-authentik-identity-provider.md) |
| **step-ca** | Humans, hosts, AI agents | "Does this key belong to this person, host or agent?" — short-lived certificates | SSH (user + host), TLS, mTLS for services | [ADR 38](decisions/38-private-ca-hierarchy-and-custody.md) · [ADR 41](decisions/41-ssh-certificates-step-ca.md) · [ADR 42](decisions/42-pki-topology-sibling-cas.md) |
| **MIT KDC** (Proposed) | Machines and workloads | "May this machine or workload mount this share?" — tickets from keytabs | SMB / NFS file access | [ADR 56](decisions/56-mit-kdc-kerberized-smb.md) |

Platform-native identity stays with its platform and is not part of this model's authorities: Entra service
principals for Azure ([ADR 16](decisions/16-agent-identity-pattern.md)), k3s service-account tokens inside
the cluster ([ADR 22](decisions/22-k3s-arc-homelab.md)).

## Who proves what, how

| Principal | Reaches | Proves it with | Authority |
|---|---|---|---|
| Human | LAN web apps | SSO login + MFA | Authentik |
| Human | SSH to a host | Short-lived user certificate (identity from Authentik) | step-ca |
| Host | SSH host identity, TLS services | Host certificate, TLS leaf | step-ca |
| Host / workload | SMB shares | Kerberos ticket from a keytab | MIT KDC (Proposed) |
| AI agent | SSH, Azure APIs | Shared agent certificate; platform credential | step-ca, Entra |
| Workload | HTTP lab services | OIDC client-credentials token | Authentik |
| Anyone | Break-glass, disaster recovery | Fleet key + local admin accounts | [ADR 28](decisions/28-fleet-admin-account-and-key.md) — never dependent on any authority |

One workload may hold several credentials — **one per protocol it speaks, each issued by a different
authority** — and revoking it means disabling it in every authority that issued one. When a human is
present, the human's own identity is used, never the workload's.

## Invariants — the rules the model exists to hold

- **One mechanism per protocol** — no service accepts two mechanisms for the same access
  ([ADR 45](decisions/45-workload-identity.md)).
- **No credential at rest** — nothing ships in git, images or volumes; credentials are fetched at start from
  the secret store (the [ADR 16](decisions/16-agent-identity-pattern.md) pattern).
- **No directory, no sync** — [ADR 55](decisions/55-withdraw-freeipa-domain.md) withdrew the directory; each
  authority is its own registry for its own subject.
- **Break-glass never depends on an authority** — every management plane keeps a documented login that works
  when the IdP, the CA or the KDC is down (ADR 44 item 6, ADR 28).
- **Protocol-boundary discipline** — a workload never holds two credentials for the same purpose; different
  purposes on one workload are fine.

## Where it runs

| Authority / service | Node | Decision |
|---|---|---|
| Offline root CA | air-gapped signing kit | [ADR 38](decisions/38-private-ca-hierarchy-and-custody.md) |
| step-ca | `pve1` | ADR 38 · [runbook 35](runbooks/35-deploy-step-ca.md) |
| Authentik | `pve2` (planned) | [ADR 44](decisions/44-authentik-identity-provider.md) |
| MIT KDC | `pve2` (planned, Proposed) | [ADR 56](decisions/56-mit-kdc-kerberized-smb.md) |
| DNS + reverse proxy for the `.internal` name space | `edge` | [ADR 37](decisions/37-lan-name-space-internal.md) · [ADR 40](decisions/40-internal-dns-proxy-edge.md) |
| 🪦 FreeIPA domain | withdrawn 2026-12-19 | [ADR 55](decisions/55-withdraw-freeipa-domain.md) · [runbook 52](runbooks/52-retire-freeipa-domain.md) |

## Document map

- **Decisions (authority):** [ADR 16](decisions/16-agent-identity-pattern.md) ·
  [ADR 28](decisions/28-fleet-admin-account-and-key.md) ·
  [ADR 38](decisions/38-private-ca-hierarchy-and-custody.md) ·
  [ADR 41](decisions/41-ssh-certificates-step-ca.md) ·
  [ADR 42](decisions/42-pki-topology-sibling-cas.md) ·
  [ADR 44](decisions/44-authentik-identity-provider.md) ·
  [ADR 45](decisions/45-workload-identity.md) ·
  [ADR 55](decisions/55-withdraw-freeipa-domain.md) ·
  [ADR 56](decisions/56-mit-kdc-kerberized-smb.md)
- **Analysis:** [research 46](research/46-identity-and-access-stack.md) (umbrella) ·
  [41](research/41-machine-identity-kerberos.md) · [42](research/42-authentik-hosting.md) ·
  [43](research/43-ssh-certificates-step-ca.md) · [44](research/44-omv-identity-integration.md) ·
  [48](research/48-pki-topology-step-ca-freeipa.md) ·
  [59](research/59-entra-id-freeipa-authentik-federation.md) ·
  [22](research/22-infisical-for-homelab-secret-management.md)
- **Rollout:** [plan 01](plans/01-identity-and-access-stack.md) — stages 0–6 with exit gates
- **Operations:** [runbook 35](runbooks/35-deploy-step-ca.md) · [36](runbooks/36-private-ca-init.md) ·
  [39](runbooks/39-trust-private-ca.md) · [40](runbooks/40-deploy-ssh-certificates.md) ·
  [52](runbooks/52-retire-freeipa-domain.md)
- **Not yet decided:** self-hosted secret store ([idea 14](ideas/14-self-hosted-secret-store.md)) ·
  PIV-token root custody ([issue #193](https://github.com/jaroslaw-bagnicki/Homelab/issues/193)) ·
  Entra B2B guest ([research 59](research/59-entra-id-freeipa-authentik-federation.md)) ·
  TrueNAS cutover ([idea 17](ideas/17-truenas-vs-omv-nas-os.md))
