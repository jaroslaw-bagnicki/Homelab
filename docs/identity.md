# Identity & Auth Model

Who is who in the Homelab, and how each principal proves it — on one page.  
**The ADRs are the authority**: where this page and an ADR disagree, the ADR wins and this
page is corrected. [Research](research/README.md) holds the analysis, [runbooks](runbooks/README.md)
the operations, [plan 01](plans/01-identity-and-access-stack.md) the rollout order.

## The model at a glance

One offline trust anchor, one directory as the single source of identities, one IdP in front
of people, and one mechanism per protocol for everything else:

```
offline root CA (IronKey, air-gapped — ADR 38)
   │  signs sibling CAs, never chained (ADR 42)
   ├── step-ca intermediate — TPM 2.0 on `pve1`, served by LXC 215 `ca`
   │     └── leaves: TLS 24 h (ACME) · SSH host certs 7 d (SSHPOP) · SSH user certs ~8 h (OIDC)
   └── Dogtag — FreeIPA's own service certificates only (ADR 43)

FreeIPA, realm LAB.INTERNAL / lab.internal — VM 250 `ipa` on `pve2` (ADR 43)   ← the directory
   ▲  LDAPS — Authentik's only user source (ADR 44)
Authentik at auth.internal — LXC on `pve2` (ADR 44)                            ← the people-facing IdP
   ▲  OIDC provisioner on step-ca (ADR 41)
step-ca SSH certificates: users ← Authentik identity · hosts ← every LAN node · agents ← shared `agent-ai`
```

## Layers

### 1. PKI — machine trust · [ADR 38](decisions/38-private-ca-hierarchy-and-custody.md), [ADR 42](decisions/42-pki-topology-sibling-cas.md)

Three tiers under **`step-ca`** on `ca` (LXC 215, `pve1`): a **10-year root kept offline on an
IronKey** (air-gapped [signing kit](ca-signing-kit/README.md); a uTrust/YubiKey PIV reissue is
planned but deferred — see the ADR 38 amendments and [issue #193](https://github.com/jaroslaw-bagnicki/Homelab/issues/193)),
a **1-year intermediate sealed in the `pve1` TPM 2.0**, and **short-lived leaves** — server
certificates 24 h over ACME, SSH host certificates 7 d. The root signs **sibling** CAs only:
`step-ca` for fleet LAN TLS and SSH, Dogtag for FreeIPA's own certificates; the chain on the wire
is leaf + intermediate, never deeper. The root certificate is distributed to the fleet and
workstations ([runbook 39](runbooks/39-trust-private-ca.md)). The LAN is TLS-only
([ADR 34](decisions/34-lan-tls-only.md)) and named under `.internal`
([ADR 37](decisions/37-lan-name-space-internal.md)).

### 2. Directory — the single source of identities · [ADR 43](decisions/43-freeipa-domain-realm.md)

**FreeIPA** on VM 250 `ipa` (`pve2`), realm `LAB.INTERNAL`, DNS domain `lab.internal` — a name
inside the `.internal` zone: Technitium on `edge` stays DNS-authoritative and carries the SRV/PTR
records; integrated DNS is off. FreeIPA offers **Kerberos and LDAP** (HBAC, central `sudo`) — it is
not exposed as an OIDC provider. Dogtag issues only IPA's own service certificates. The WebUI is
reached directly at `https://ipa.internal/ipa/ui`, never through the `edge` proxy. Enrolment is
Linux/UNIX only — no Windows membership (that would be a Samba AD DC and a new ADR). Non-person
workload identities live here too: `svc-<workload>` users — `/sbin/nologin`, no usable password,
no MFA, members of the `workloads` group, never in an HBAC or `sudo` rule (ADR 43 item 10,
[ADR 45](decisions/45-workload-identity.md)).

**Rollout state (2026-11-30):** M1 server done ([runbook 41](runbooks/41-deploy-freeipa-server.md)),
M2 backup/restore rehearsed ([runbook 48](runbooks/48-freeipa-backup-restore.md)), M3 pilot client +
operator in flight ([runbook 49](runbooks/49-freeipa-pilot-client.md), tracker
[issue #164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) M3). The operator is a **local
user `jarek@lab.internal` with password + TOTP on the uTrust FIDO2 NFC+ token**; the Entra ID
external-IdP leg planned 2026-11-28 was **withdrawn 2026-11-30** (ADR 43 amendment, rewritten same
day). `allow_all` HBAC is the documented posture until stage 3 — safe while `jarek` is the only
human directory user.

### 3. People-facing IdP · [ADR 44](decisions/44-authentik-identity-provider.md)

**Authentik** in an LXC on `pve2`, at `auth.internal` behind the `edge` Caddy with a short-lived
`step-ca` leaf (server + worker + PostgreSQL; configuration as blueprints in Git; the database
dump and `AUTHENTIK_SECRET_KEY` are backed up and restored as a pair). **FreeIPA over LDAPS is the
only user source** — no local accounts beyond the bootstrap `akadmin`; Authentik authenticates
directory users and holds their MFA enrolment. Two integration patterns, never both for one
service: `forward_auth` to the proxy outpost for apps without their own login, plain OIDC proxying
for apps that redirect themselves. Management planes (Proxmox UI, Caddy admin, Portainer, SSH)
join SSO **behind a rehearsed break-glass path**, not by exemption (ADR 44, corrected 2026-11-28).
LAN-only; no cloud IdP is federated; no Authentik-local service accounts. The Entra ID B2B-guest
variant was analysed in [research 59](research/59-entra-id-freeipa-authentik-federation.md) and
stays **analysis only** — it collides with ADR 44 items 4/6/10 (single user source, management
planes, LAN-only scope) and needs an ADR 44 amendment before any guest source could exist.

### 4. SSH access · [ADR 41](decisions/41-ssh-certificates-step-ca.md), [ADR 28](decisions/28-fleet-admin-account-and-key.md)

`step-ca` runs a **separate SSH CA** (user + host keys in the `pve1` TPM): every LAN node presents
a **host certificate** (7 d, renewed via SSHPOP, principals = short name + `.internal` name + IP),
and clients trust the host CA once via a `@cert-authority` line. **Humans** run
`step ssh login` against Authentik's OIDC provisioner and get a **~8 h user certificate** whose
principal is their Authentik identity — Authentik group membership decides *whether* a certificate
can be issued, each host's `AuthorizedPrincipalsFile` decides *which Unix account* accepts it. **AI
agents** share one `agent-ai` principal with an `agent-ai@internal` JWK, the per-agent key ID
(`agent-copilot`, `agent-opencode`) preserved for audit. The `fleetadm` fleet key (ADR 28) is
**break-glass only** — key-only SSH + NOPASSWD sudo, private key in Key Vault, loaded on demand,
no startup path loads it. `cloudlab` has no route to `ca.internal` and stays on the pinned host
key + fleet key.

### 5. Workload identity — one mechanism per protocol · [ADR 45](decisions/45-workload-identity.md), [ADR 16](decisions/16-agent-identity-pattern.md)

| Consumer | Mechanism | Authority |
|---|---|---|
| SMB/NFS `sec=krb5`, GSSAPI LDAP | FreeIPA **keytab** — naming-shell host object, keytab held in Key Vault, KVNO rotation | [ADR 43](decisions/43-freeipa-domain-realm.md) |
| HTTP APIs and web services | Authentik **OIDC** — device flow with a human, `client_credentials` unattended | [ADR 44](decisions/44-authentik-identity-provider.md) |
| SSH to the fleet | `step-ca` certificate under the shared `agent-ai` principal | [ADR 41](decisions/41-ssh-certificates-step-ca.md) |
| Azure resources | Entra service principal (client secret in AKV), or UAMI workload identity on k3s | [ADR 16](decisions/16-agent-identity-pattern.md) |
| Pod → API server, in-cluster | k3s projected service-account token; `--service-account-issuer` fixed at cluster build | [ADR 22](decisions/22-k3s-arc-homelab.md) |

One identity per workload: for lab services it is the directory `svc-<workload>` user; Entra and
k3s identities stay with the platform that manages them. Invariants: the OIDC subject binds to the
synced user, so a token names the workload — when a human is present, their own identity is used
instead. **No credential ships in an image, the repository, `devcontainer.json` or a volume** — it
is fetched from Key Vault at start. Never a keytab inside a pod: kernel-level Kerberos belongs to
the node.

### 6. Secrets

**Azure Key Vault `homelab-bysxdb-kv`** is today's source of truth for secrets — the fleet key, SP
client secrets, keytabs, tunnel tokens — fetched at start, never committed (the ADR 16 pattern).
A self-hosted replacement (Vault/OpenBao/Infisical) is [idea 14](ideas/14-self-hosted-secret-store.md)
with [research 22](research/22-infisical-for-homelab-secret-management.md) and
[research 46 §1.4](research/46-identity-and-access-stack.md) — evaluated, **not decided**.

## Who proves what, how

| Principal | Access | Mechanism | Authority |
|---|---|---|---|
| Human | LAN web apps | Authentik OIDC / `forward_auth` | ADR 44 |
| Human | SSH to a LAN host | `step-ca` user certificate (~8 h) via Authentik OIDC | ADR 41 |
| Host | SSH host identity | `step-ca` host certificate (7 d, SSHPOP) | ADR 41 |
| AI agent | SSH | shared `agent-ai` principal, per-agent key ID | ADR 41 |
| AI agent | Azure APIs | SP / UAMI per workload, secret in AKV | ADR 16 |
| Workload | HTTP lab services | OIDC `client_credentials` as `svc-<workload>` | ADR 45 |
| Workload | SMB/NFS, LDAP GSSAPI | FreeIPA keytab | ADR 43 · ADR 45 |
| Automation / DR | first connection, break-glass | `fleetadm` key — break-glass only | ADR 28 |

## Break-glass

The `fleetadm` key and local admin accounts remain on every host (ADR 28, ADR 43 item 8). Every
management plane needs a documented login that does not depend on the IdP, with its local
credential kept in Key Vault (ADR 44 item 6). The IPA WebUI is reached directly, never through
the `edge` proxy (ADR 43 item 5).

## Where it runs

| Piece | Runs on | Name | Refs |
|---|---|---|---|
| Private CA (`step-ca`) | `pve1`, LXC 215 | `ca.internal` | [ADR 38](decisions/38-private-ca-hierarchy-and-custody.md) · [runbook 35](runbooks/35-deploy-step-ca.md) |
| FreeIPA domain | `pve2`, VM 250 | `ipa.internal`, realm `LAB.INTERNAL` | [ADR 43](decisions/43-freeipa-domain-realm.md) · [runbook 41](runbooks/41-deploy-freeipa-server.md) |
| FreeIPA pilot client (M3) | `pve1`, LXC 217 | `ipapilot.lab.internal` | [runbook 49](runbooks/49-freeipa-pilot-client.md) · [issue #164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) |
| Authentik IdP | `pve2`, LXC (stage 3 of [plan 01](plans/01-identity-and-access-stack.md)) | `auth.internal` | [ADR 44](decisions/44-authentik-identity-provider.md) |
| DNS authority (`.internal` zone) | `edge` | Technitium | [ADR 37](decisions/37-lan-name-space-internal.md) · [ADR 40](decisions/40-internal-dns-proxy-edge.md) |
| Reverse proxy / TLS termination | `edge` | Caddy | [ADR 40](decisions/40-internal-dns-proxy-edge.md) |

## Document map

- **Decisions (authority):** [ADR 16](decisions/16-agent-identity-pattern.md) agent Azure identity ·
  [ADR 28](decisions/28-fleet-admin-account-and-key.md) fleet admin account & break-glass key ·
  [ADR 38](decisions/38-private-ca-hierarchy-and-custody.md) private CA hierarchy ·
  [ADR 41](decisions/41-ssh-certificates-step-ca.md) SSH certificates ·
  [ADR 42](decisions/42-pki-topology-sibling-cas.md) PKI topology ·
  [ADR 43](decisions/43-freeipa-domain-realm.md) FreeIPA domain ·
  [ADR 44](decisions/44-authentik-identity-provider.md) Authentik IdP ·
  [ADR 45](decisions/45-workload-identity.md) workload identity
- **Analysis:** [research 46](research/46-identity-and-access-stack.md) (the umbrella stack analysis) ·
  [41](research/41-machine-identity-kerberos.md) · [42](research/42-authentik-hosting.md) ·
  [43](research/43-ssh-certificates-step-ca.md) · [44](research/44-omv-identity-integration.md) ·
  [48](research/48-pki-topology-step-ca-freeipa.md) · [59](research/59-entra-id-freeipa-authentik-federation.md) (Entra B2B guest analysis — blocked by ADR 44) ·
  [22](research/22-infisical-for-homelab-secret-management.md)
- **Rollout:** [plan 01](plans/01-identity-and-access-stack.md) — stages 0–5 with exit gates
- **Operations:** [runbook 35](runbooks/35-deploy-step-ca.md) · [36](runbooks/36-private-ca-init.md) ·
  [39](runbooks/39-trust-private-ca.md) · [40](runbooks/40-deploy-ssh-certificates.md) ·
  [41](runbooks/41-deploy-freeipa-server.md) · [46](runbooks/46-adopt-utrust-piv-root-custody.md) (deferred) ·
  [48](runbooks/48-freeipa-backup-restore.md) · [49](runbooks/49-freeipa-pilot-client.md)
- **Not yet decided:** self-hosted secret store ([idea 14](ideas/14-self-hosted-secret-store.md)) ·
  PIV-token root custody (deferred, [issue #193](https://github.com/jaroslaw-bagnicki/Homelab/issues/193)) ·
  an optional Entra B2B guest source on Authentik ([research 59](research/59-entra-id-freeipa-authentik-federation.md) — needs an ADR 44 amendment first)
