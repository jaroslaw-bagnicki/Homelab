# Identity & Auth Model

Who is who in the Homelab, and how each principal proves it — the conceptual model on one page, organized by
principal. Implementation detail lives in the ADRs and runbooks; this page deliberately stays at the model
level.  
**The ADRs are the authority**: where this page and an ADR disagree, the ADR wins and this page is corrected.
[Research](research/README.md) holds the analysis, [runbooks](runbooks/README.md) the operations,
[plan 01](plans/01-identity-and-access-stack.md) the rollout order.

## The principals

```
Human      ──► Authentik ──► web apps         (SSO + MFA)
             ──► step-ca  ──► SSH              (user certificate)

Host       ──► step-ca  ──► SSH host identity, TLS services
             ──► MIT KDC ──► SMB shares         (Proposed)

Workload   ──► Authentik ──► HTTP APIs          (client credentials)
             ──► MIT KDC ──► SMB shares         (keytab, Proposed)

AI agent   ──► step-ca  ──► SSH                 (shared agent identity)
             ──► Entra  ──► Azure APIs

Break-glass ──► fleet key + local admins ──► anything, when an authority is down
```

| Principal | What it is | How it proves itself | Credential issued by |
|---|---|---|---|
| **Human** | the operator — one person | SSO + MFA for web apps; a short-lived certificate for SSH | Authentik (web) · step-ca (SSH, identity from Authentik) |
| **Host** | each LAN machine | a host certificate for SSH and TLS; a Kerberos ticket for SMB | step-ca · MIT KDC (Proposed) |
| **Workload** | a service or container acting on its own | an OIDC client-credentials token for HTTP; a keytab ticket for SMB | Authentik · MIT KDC (Proposed) |
| **AI agent** | opencode, Copilot, Hermes | a shared agent certificate for SSH, per-agent key ID for audit; a platform credential for Azure | step-ca · Entra |
| **Break-glass** | the fleet key and local admin accounts | the key itself — no authority involved | nobody — [ADR 28](decisions/28-fleet-admin-account-and-key.md) |

One principal may hold several credentials — one per protocol it speaks, each issued by a different
authority — and revoking it means disabling it in every authority that issued one. When a human is present,
the human's own identity is used, never the workload's.

## The authorities

| Authority | Identifies | Protocols it owns |
|---|---|---|
| [Authentik](decisions/44-authentik-identity-provider.md) | people, and `svc-` workload accounts for HTTP | HTTP: OIDC, forward auth |
| [step-ca](decisions/41-ssh-certificates-step-ca.md) | humans, hosts, AI agents | SSH, TLS, mTLS for services |
| [MIT KDC](decisions/56-mit-kdc-kerberized-smb.md) (Proposed) | machines and workloads | SMB / NFS file access |
| platform-native | Azure resources, pods | Entra service principals, k3s service-account tokens — stay with their platform ([ADR 16](decisions/16-agent-identity-pattern.md) · [ADR 22](decisions/22-k3s-arc-homelab.md)) |

Nothing syncs between the authorities: a person is an Authentik object, a machine or workload is a KDC
principal, and each is reached only through the protocol it owns — compromise of one says nothing about the
others. The one trust relationship between them: step-ca's certificate chain roots in the offline root CA
([ADR 38](decisions/38-private-ca-hierarchy-and-custody.md)); the others stand on their own.

## Invariants

- **One mechanism per protocol** — no service accepts two mechanisms for the same access
  ([ADR 45](decisions/45-workload-identity.md)).
- **No credential at rest** — nothing ships in git, images or volumes; credentials are fetched at start from
  the secret store (the [ADR 16](decisions/16-agent-identity-pattern.md) pattern).
- **No directory, no sync** — [ADR 55](decisions/55-withdraw-freeipa-domain.md) withdrew the directory; each
  authority is its own registry for its own subject.
- **Break-glass never depends on an authority** — every management plane keeps a documented login that works
  when the IdP, the CA or the KDC is down (ADR 44 item 6, ADR 28).
- **Protocol-boundary discipline** — a principal never holds two credentials for the same purpose; different
  purposes on one principal are fine.
