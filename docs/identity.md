# Identity & Auth Model

Who is who in the Homelab, and how each principal proves it — on one page.  
**The ADRs are the authority**: where this page and an ADR disagree, the ADR wins and this page is corrected.
[Research](research/README.md) holds the analysis, [runbooks](runbooks/README.md) the operations,
[plan 01](plans/01-identity-and-access-stack.md) the rollout order.

> This page replaces the FreeIPA-era draft (PR #214, closed unmerged). FreeIPA was withdrawn 2026-12-19
> ([ADR 55](decisions/55-withdraw-freeipa-domain.md), rollback in
> [runbook 52](runbooks/52-retire-freeipa-domain.md)); everything below describes the post-withdrawal model.

## The model at a glance

One offline trust anchor, **no directory**, and three authorities that each own the protocols the others
cannot speak:

```
offline root CA (IronKey, air-gapped — ADR 38)
   │  signs sibling CAs, never chained (ADR 42)
   └── step-ca intermediate — TPM 2.0 on `pve1`, LXC 215 `ca`
         └── leaves: TLS 24 h (ACME) · SSH host certs 7 d (SSHPOP) · SSH user certs ~8 h (OIDC)
             (Dogtag retired with FreeIPA — step-ca is the only online subordinate CA)

Authentik at auth.internal — LXC on `pve2` (ADR 44)          ← people · HTTP / OIDC
step-ca SSH certificates (ADR 41)                             ← humans, hosts, agents · SSH / TLS
MIT KDC, realm INTERNAL — LXC on `pve2` (ADR 56, Proposed)   ← machines, workloads · SMB
```

No directory exists and nothing syncs between the three: people are Authentik-local objects, machines and
workloads are KDC principals, and each authority is reached only by the protocol it owns.

## Layers

### 1. PKI — machine trust · [ADR 38](decisions/38-private-ca-hierarchy-and-custody.md), [ADR 42](decisions/42-pki-topology-sibling-cas.md)

Three tiers under **`step-ca`** on `ca` (LXC 215, `pve1`): a **10-year root kept offline on an IronKey**
(air-gapped [signing kit](ca-signing-kit/README.md); a uTrust/YubiKey PIV reissue is planned but deferred —
see the ADR 38 amendments and [issue #193](https://github.com/jaroslaw-bagnicki/Homelab/issues/193)), a
**1-year intermediate sealed in the `pve1` TPM 2.0**, and **short-lived leaves** — server certificates 24 h
over ACME, SSH host certificates 7 d. The root signs **sibling** CAs only; with FreeIPA withdrawn,
`step-ca` is the **only online subordinate CA** (ADR 42 amendment 2026-12-19 — the Dogtag CA was retired with
the guest, its serial recorded by runbook 52). The root certificate is distributed to the fleet and
workstations ([runbook 39](runbooks/39-trust-private-ca.md)). The LAN is TLS-only
([ADR 34](decisions/34-lan-tls-only.md)) and named under `.internal`
([ADR 37](decisions/37-lan-name-space-internal.md)).

### 2. People — Authentik with local users · [ADR 44](decisions/44-authentik-identity-provider.md)

**Authentik** in an LXC on `pve2`, at `auth.internal` behind the `edge` Caddy with a short-lived `step-ca`
leaf (server + worker + PostgreSQL; configuration as blueprints in Git; the database dump and
`AUTHENTIK_SECRET_KEY` are backed up and restored as a pair). **Authentik-local users are the only source**
(ADR 44 amendment 2026-12-19) — no directory, no LDAPS bind, no sync; PostgreSQL is the primary identity
store for people and `svc-<workload>` service accounts, and the backup pair now carries people and MFA
enrolment as well as configuration. Two integration patterns, never both for one service: `forward_auth` to
the proxy outpost for apps without their own login, plain OIDC proxying for apps that redirect themselves.
Management planes (Proxmox UI, Caddy admin, Portainer, SSH) join SSO **behind a rehearsed break-glass path**,
not by exemption (ADR 44 item 6). LAN-only; no cloud IdP is federated. The Entra ID B2B-guest variant stays
**analysis only** ([research 59](research/59-entra-id-freeipa-authentik-federation.md)) — it needs an ADR 44
amendment before any guest source could exist.

### 3. SSH access · [ADR 41](decisions/41-ssh-certificates-step-ca.md), [ADR 28](decisions/28-fleet-admin-account-and-key.md)

`step-ca` runs a **separate SSH CA** (user + host keys in the `pve1` TPM): every LAN node presents a **host
certificate** (7 d, renewed via SSHPOP, principals = short name + `.internal` name + IP), and clients trust
the host CA once via a `@cert-authority` line. **Humans** run `step ssh login` against Authentik's OIDC
provisioner and get a **~8 h user certificate** whose principal is their Authentik identity — Authentik group
membership decides *whether* a certificate can be issued, each host's `AuthorizedPrincipalsFile` decides
*which Unix account* accepts it. **AI agents** share one `agent-ai` principal with an `agent-ai@internal`
JWK, the per-agent key ID (`agent-copilot`, `agent-opencode`) preserved for audit. The `fleetadm` fleet key
(ADR 28) is **break-glass only** — key-only SSH + NOPASSWD sudo, private key in Key Vault, loaded on demand,
no startup path loads it. `cloudlab` 🪦 has no route to `ca.internal` and stays on the pinned host key +
fleet key.

### 4. File access — a bare MIT KDC · [ADR 56](decisions/56-mit-kdc-kerberized-smb.md) (Proposed)

A **bare MIT KDC** (`krb5-kdc`, ~15 MB) in an LXC on `pve2` — `kdc.internal`, realm `INTERNAL` — provides
Kerberos for **SMB file access only**: no directory, no domain join, no HBAC. Principals are machines
(`host/<fqdn>`), workloads (`svc-<workload>`) and the NAS service (`cifs/<nas-fqdn>`); **no human
principals** — people never `kinit`. Keytabs live in Key Vault, are fetched at start and injected into tmpfs
(the ADR 16 pattern); rotation is a **managed runbook step** because TrueNAS does not auto-refresh a
dedicated keytab. Technitium on `edge` carries the `_kerberos` SRV records; fleet time sync is enforced.
**Status: Proposed, not deployed** — adoption is gated on a POC proving a `sec=krb5` mount against TrueNAS
(the NAS target per [idea 17](ideas/17-truenas-vs-omv-nas-os.md)); Samba AD DC is the recorded fallback.

### 5. Workload identity — one mechanism per protocol · [ADR 45](decisions/45-workload-identity.md), [ADR 16](decisions/16-agent-identity-pattern.md)

| Consumer | Mechanism | Authority |
|---|---|---|
| SMB/NFS `sec=krb5` | MIT KDC **keytab** — Key Vault custody, managed rotation | [ADR 56](decisions/56-mit-kdc-kerberized-smb.md) (Proposed) |
| HTTP APIs and web services | Authentik **OIDC** — device flow with a human, `client_credentials` unattended, as an Authentik-local `svc-<workload>` | [ADR 44](decisions/44-authentik-identity-provider.md) · [ADR 45](decisions/45-workload-identity.md) |
| SSH to the fleet | `step-ca` certificate under the shared `agent-ai` principal, per-agent key ID | [ADR 41](decisions/41-ssh-certificates-step-ca.md) |
| Azure resources | Entra service principal (client secret in AKV), or UAMI workload identity on k3s | [ADR 16](decisions/16-agent-identity-pattern.md) |
| Pod → API server, in-cluster | k3s projected service-account token; `--service-account-issuer` fixed at cluster build | [ADR 22](decisions/22-k3s-arc-homelab.md) |

One workload can hold several of these — **one credential per protocol it speaks, each issued by a different
authority**, and revocation must cover every authority that issued one. Invariants: when a human is present,
their own identity is used, never the workload's; **no credential ships in an image, the repository,
`devcontainer.json` or a volume** — it is fetched from Key Vault at start; never a keytab inside a pod
(kernel-level Kerberos belongs to the node).

### 6. Secrets

**Azure Key Vault `homelab-bysxdb-kv`** is today's source of truth for secrets — the fleet key, SP client
secrets, keytabs, tunnel tokens — fetched at start, never committed (the ADR 16 pattern). A self-hosted
replacement (Vault/OpenBao/Infisical) is [idea 14](ideas/14-self-hosted-secret-store.md) with
[research 22](research/22-infisical-for-homelab-secret-management.md) and
[research 46 §1.4](research/46-identity-and-access-stack.md) — evaluated, **not decided**.

## Who proves what, how

| Principal | Access | Mechanism | Authority |
|---|---|---|---|
| Human | LAN web apps | Authentik OIDC / `forward_auth` | ADR 44 |
| Human | SSH to a LAN host | `step-ca` user certificate (~8 h) via Authentik OIDC | ADR 41 |
| Host | SSH host identity | `step-ca` host certificate (7 d, SSHPOP) | ADR 41 |
| Host / workload | SMB shares | MIT KDC ticket from a keytab (`sec=krb5`) | ADR 56 (Proposed) |
| AI agent | SSH | shared `agent-ai` principal, per-agent key ID | ADR 41 |
| AI agent | Azure APIs | SP / UAMI per workload, secret in AKV | ADR 16 |
| Workload | HTTP lab services | OIDC `client_credentials` as `svc-<workload>` | ADR 45 |
| Automation / DR | first connection, break-glass | `fleetadm` key — break-glass only | ADR 28 |

## Break-glass

The `fleetadm` key and local admin accounts remain on every host (ADR 28). Every management plane needs a
documented login that does not depend on the IdP, with its local credential kept in Key Vault (ADR 44 item 6).
SMB shares keep local credentials as the fallback while the KDC is Proposed and single-instance. FreeIPA's
WebUI login path is gone with the domain (ADR 55, runbook 52).

## Where it runs

| Piece | Runs on | Name | Refs |
|---|---|---|---|
| Private CA (`step-ca`) | `pve1`, LXC 215 | `ca.internal` | [ADR 38](decisions/38-private-ca-hierarchy-and-custody.md) · [runbook 35](runbooks/35-deploy-step-ca.md) |
| Authentik IdP | `pve2`, LXC (plan 01 stage 3) | `auth.internal` | [ADR 44](decisions/44-authentik-identity-provider.md) |
| MIT KDC | `pve2`, LXC (planned — ADR 56 Proposed) | `kdc.internal`, realm `INTERNAL` | [ADR 56](decisions/56-mit-kdc-kerberized-smb.md) |
| DNS authority (`.internal` zone) | `edge` | Technitium | [ADR 37](decisions/37-lan-name-space-internal.md) · [ADR 40](decisions/40-internal-dns-proxy-edge.md) |
| Reverse proxy / TLS termination | `edge` | Caddy | [ADR 40](decisions/40-internal-dns-proxy-edge.md) |
| 🪦 FreeIPA domain | `pve2`, VM 250 — withdrawn 2026-12-19, rollback in runbook 52 | `ipa.internal`, realm `LAB.INTERNAL` | [ADR 55](decisions/55-withdraw-freeipa-domain.md) |

## Document map

- **Decisions (authority):** [ADR 16](decisions/16-agent-identity-pattern.md) agent Azure identity ·
  [ADR 28](decisions/28-fleet-admin-account-and-key.md) fleet admin account & break-glass key ·
  [ADR 38](decisions/38-private-ca-hierarchy-and-custody.md) private CA hierarchy ·
  [ADR 41](decisions/41-ssh-certificates-step-ca.md) SSH certificates ·
  [ADR 42](decisions/42-pki-topology-sibling-cas.md) PKI topology ·
  [ADR 44](decisions/44-authentik-identity-provider.md) Authentik IdP ·
  [ADR 45](decisions/45-workload-identity.md) workload identity ·
  [ADR 55](decisions/55-withdraw-freeipa-domain.md) FreeIPA withdrawal ·
  [ADR 56](decisions/56-mit-kdc-kerberized-smb.md) MIT KDC for SMB (Proposed)
- **Analysis:** [research 46](research/46-identity-and-access-stack.md) (the umbrella stack analysis) ·
  [41](research/41-machine-identity-kerberos.md) · [42](research/42-authentik-hosting.md) ·
  [43](research/43-ssh-certificates-step-ca.md) · [44](research/44-omv-identity-integration.md) (OMV-era) ·
  [48](research/48-pki-topology-step-ca-freeipa.md) ·
  [59](research/59-entra-id-freeipa-authentik-federation.md) (Entra B2B guest analysis — blocked by ADR 44) ·
  [22](research/22-infisical-for-homelab-secret-management.md)
- **Rollout:** [plan 01](plans/01-identity-and-access-stack.md) — stages 0–6 with exit gates
- **Operations:** [runbook 35](runbooks/35-deploy-step-ca.md) · [36](runbooks/36-private-ca-init.md) ·
  [39](runbooks/39-trust-private-ca.md) · [40](runbooks/40-deploy-ssh-certificates.md) ·
  [52](runbooks/52-retire-freeipa-domain.md) (FreeIPA rollback; runbooks 41/48/49/51 remain as retired history)
- **Not yet decided:** self-hosted secret store ([idea 14](ideas/14-self-hosted-secret-store.md)) ·
  PIV-token root custody (deferred, [issue #193](https://github.com/jaroslaw-bagnicki/Homelab/issues/193)) ·
  an optional Entra B2B guest source on Authentik ([research 59](research/59-entra-id-freeipa-authentik-federation.md) — needs an ADR 44 amendment first) ·
  the TrueNAS cutover ([idea 17](ideas/17-truenas-vs-omv-nas-os.md) — supersedes ADR 29 when decided)
