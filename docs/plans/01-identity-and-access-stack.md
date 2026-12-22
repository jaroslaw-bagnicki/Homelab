# Plan 01 — Identity and Access Stack Rollout

**Status**: 🔨 Active — milestone 1 delivered; **milestone 2 withdrawn 2026-12-19** ([ADR 55](../decisions/55-withdraw-freeipa-domain.md)
supersedes ADR 43; rollback in [runbook 52](../runbooks/52-retire-freeipa-domain.md)); milestones 3–5 rescoped to
Authentik-local identities — see the milestone notes below; **milestone 6 (Kerberized SMB) added 2026-12-20** — [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md) (Proposed) resolves the deferred keytab question; **milestone 3 executing 2026-12-20** — [#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) · [runbook 54](../runbooks/54-deploy-authentik.md) (§1–§7 done) · consumers in runbooks 55–59
**Date**: 2026-10-27

**Workstreams**: [SSH host + agent certs #161](https://github.com/jaroslaw-bagnicki/Homelab/issues/161) · [SSH identity loading #170](https://github.com/jaroslaw-bagnicki/Homelab/issues/170) · [SSH human certs #166](https://github.com/jaroslaw-bagnicki/Homelab/issues/166) · [FreeIPA #164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) *(withdrawn 2026-12-19)* · [Authentik #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) (rescoped tracker; #165 closed as not-planned 2026-12-20) *(withdrawn 2026-12-20)* · [Workload identity #168](https://github.com/jaroslaw-bagnicki/Homelab/issues/168) *(withdrawn 2026-12-20)*
**Decisions**: [ADR 41](../decisions/41-ssh-certificates-step-ca.md) (Accepted) · [ADR 42](../decisions/42-pki-topology-sibling-cas.md) (Accepted, amended 2026-12-19) · [ADR 43](../decisions/43-freeipa-domain-realm.md) (Superseded by ADR 55) · [ADR 44](../decisions/44-authentik-identity-provider.md) (Accepted, amended 2026-12-19) · [ADR 45](../decisions/45-workload-identity.md) (Accepted, amended 2026-12-19) · [ADR 55](../decisions/55-withdraw-freeipa-domain.md) (Accepted 2026-12-19) · [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md) (Proposed 2026-12-20)
**Analysis**: [research 41](../research/41-machine-identity-kerberos.md) · [research 42](../research/42-authentik-hosting.md) · [research 43](../research/43-ssh-certificates-step-ca.md) · [research 46](../research/46-identity-and-access-stack.md) · [research 48](../research/48-pki-topology-step-ca-freeipa.md) · [research 59](../research/59-entra-id-freeipa-authentik-federation.md)
**Ideas**: [11 Authentik](../ideas/11-authentik-idp.md) · [13 FreeIPA](../ideas/13-freeipa-domain-controller.md) · [15 second Proxmox node](../ideas/15-second-proxmox-node.md)

---

## Why this document

The workstreams below answer one question — *who is this, and what may they do?* Each can be built in
isolation, but the **order** decides whether an artefact is built once or twice: a principal, an
Authentik user, a CA signature. This plan fixes the order and names each milestone's exit gate, so an
implementation session can enter at any milestone without re-deriving the dependency graph.

The plan is sequencing only. **Authority stays with the ADRs** — where this document and an ADR
disagree, the ADR wins and this document is corrected.

| Question | Answered by | Milestone |
|---|---|---|
| Is this really the operator, and which identity? | SSH client certificate from `step-ca`, OIDC-issued | 1, 4 |
| Which Unix account accepts that identity? | `AuthorizedPrincipalsFile`, principal → account | 1, 4 |
| May this user log in on *this* host, with *these* sudo rights? | **Not centralised** — per-service local accounts + the ADR 28 fleet account ([ADR 55](../decisions/55-withdraw-freeipa-domain.md)); revisit on a second human user | — |
| Which web services may this person open? | Authentik OIDC / forward auth | 3 |
| Which Unix *agent* (opencode, copilot) is acting? | Shared `agent-ai` principal with a per-agent key ID | 1 |
| Which **workload** is acting, and with which credential? | [ADR 45](../decisions/45-workload-identity.md) — one mechanism per protocol | 5 |

## Milestone sequence

| # | Milestone | Owner issue | Depends on | Exit gate |
|---|---|---|---|---|
| **0** | Decisions | — | — | ADR 42 **Accepted**; ADR 43 accepted 2026-10-25, then **superseded by ADR 55** 2026-12-19; ADR 44 + 45 written (amended 2026-12-19/20) |
| **1** | **SSH CA foundation** — #161 M1–M5: `ssh` block in `ca.json` with TPM-held keys, trust distribution, host certificates, `hosts@internal` issuance, `automation` principal, shared `agent-ai` identity; explicit identity loading | [#161](https://github.com/jaroslaw-bagnicki/Homelab/issues/161) · [#170](https://github.com/jaroslaw-bagnicki/Homelab/issues/170) | nothing — no IdP, no directory | `tpmkms:` signers proven on `ca` (else ADR 41 amended to file custody); host certificates live on every LAN node (`cloudlab` excepted); fleet key out of daily LAN paths; agent starts empty and loads an explicit identity; every playbook green |
| **2** | ~~**FreeIPA domain**~~ — **withdrawn 2026-12-19** ([ADR 55](../decisions/55-withdraw-freeipa-domain.md)): M1+M2 delivered, M3 built but never passed its gate; rollback in [runbook 52](../runbooks/52-retire-freeipa-domain.md). Section kept as history below | [#164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) | — | — |
| **3** | **Authentik IdP** — LXC on `pve2`, `auth.internal`, **Authentik-local users** (ADR 44 amendment 2026-12-19 — no LDAPS source, no directory sync), people + MFA enrolment (consumers — Proxmox SSO, Technitium SSO, step-ca, backup — in runbooks 55–59) | [#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) · [runbook 54](../runbooks/54-deploy-authentik.md) · runbooks 55–59 ([#165](https://github.com/jaroslaw-bagnicki/Homelab/issues/165) closed as not-planned 2026-12-20) | milestone 1 only — no dependency on the withdrawn milestone 2 | Operator login with MFA works end-to-end and `akadmin` break-glass is verified (runbook 54 §7); the OIDC refusal gate moved to runbook 57 §1 |
| **4** | **Human certificates** — OIDC provisioner, `admin@internal` `enableSSHCA: false`, principals on final names, runbook, close-out (split out of #161) | [#166](https://github.com/jaroslaw-bagnicki/Homelab/issues/166) · [runbook 57](../runbooks/57-authentik-stepca.md) | milestone 3 | A non-member **cannot** obtain a certificate; no human-held JWK path can mint an SSH certificate — ✅ both proven 2026-12-22 (runbook 57 §1 refusal + §3 step 6 negative test) |
| **5** | **Workload identity** — dev container and agent workloads: **Authentik-local `svc-` service accounts** (ADR 45 amendment 2026-12-19), Authentik client credentials, shared `agent-ai` certificates with per-agent key IDs; **keytab question resolved 2026-12-20** by ADR 56 (milestone 6) | [#168](https://github.com/jaroslaw-bagnicki/Homelab/issues/168) | milestones 1, 3, 4 — one slice attaches to each | A workload obtains a token with no credential in git, the image or a persistent volume; a deactivated identity stops issuing immediately; the shared `agent-ai` principal carries a per-agent key ID |
| **6** | **Kerberized SMB** — bare MIT KDC (realm `INTERNAL`) in an LXC on `pve2` for passwordless SMB; POC on TrueNAS first, then machine principals and workload keytabs | [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md) (Proposed) — owner issue TBD | milestones 3, 5 + the TrueNAS target ([idea 17](../ideas/17-truenas-vs-omv-nas-os.md)) | A `sec=krb5` mount on TrueNAS works with a KDC-issued ticket; a workload mounts with no credential on disk |

## Milestone 0 — Decisions

> ✅ **Complete 2026-10-27** — ADR 42 and ADR 43 accepted, [ADR 44](../decisions/44-authentik-identity-provider.md) written, and [ADR 45](../decisions/45-workload-identity.md) added for milestone 5.
>
> ⚠ **Reversed 2026-12-19** — [ADR 55](../decisions/55-withdraw-freeipa-domain.md) supersedes ADR 43: milestone 2 is withdrawn and rolled back ([runbook 52](../runbooks/52-retire-freeipa-domain.md)); milestones 3–5 are rescoped to Authentik-local identities. The milestone 2 section below is kept as history.

- **Accept ADR 43 and ADR 42.** A realm cannot be built on a *Proposed* ADR, and ADR 42 is the rule
  that governs IPA's CA at install time.
- **Write ADR 44 — Authentik.** Idea 11 has no decision yet. It must settle: host (`pve2`), name
  (`auth.internal`), forward-auth scope, outpost placement, break-glass path, and the backup pair
  (PostgreSQL dump **with** `AUTHENTIK_SECRET_KEY` — MFA secrets and encrypted fields depend on it).
- ADR 44 lands before milestone 2 starts, not before milestone 1 — milestone 1 touches no identity.

## Milestone 1 — SSH CA foundation (#161 M1–M5)

The only milestone that shrinks the current exposure, and it needs neither an IdP nor a directory. Host
certificates authenticate the **machines**; `automation` and `agent-ai` are fixed principals that
live outside any directory, so nothing here can be invalidated by a later identity decision.

Order inside the milestone: TPM custody proof → trust distribution → host certificates → `automation`
principal → the shared AI-agent identity. The TPM proof is the gate — if the guest cannot serve `tpmkms:`
signers, ADR 41 is amended to file custody **before** any host depends on the result.

**Identity loading (#170) — done.** No startup path loads a key: `ssh-agent` starts empty, and Ansible
authenticates only with the identity placed there by the operator, the broker, or the agent. An AI agent
issues its certificate with the shared `agent-ai` JWK, and reaches for the fleet key only by running
`scripts/Import-HomelabFleetKey.ps1` (1 h) — break-glass, never a default. No Ansible wrapper exists. Multiplexing stays on with
`ControlPersist=60s`, and every loader runs `Reset-HomelabSshIdentity.ps1` first — emptying the agent
and clearing `~/.ansible/cp` — so a switch of identity neither stacks credentials nor reuses a
connection opened under the previous one.

Deliberately **not** in this milestone: human user certificates. See "Why human certificates are last".

## Milestone 2 — FreeIPA domain

> 🪦 **Withdrawn 2026-12-19** — [ADR 55](../decisions/55-withdraw-freeipa-domain.md) supersedes ADR 43. M1+M2 were delivered and M3 was built but never passed its gate; the deployment is rolled back by [runbook 52](../runbooks/52-retire-freeipa-domain.md). Everything below is kept as the history of what was built and decided.

**Rescoped 2026-11-28** (ADR 43 item 9 amended by this change), **operator login rescoped again 2026-11-30**:
server ✅ → `vzdump` + rehearsed restore ✅ → **operator account** (M3, [runbook 51](../runbooks/51-freeipa-operator-account.md))
→ **pilot client** (M3, [runbook 49](../runbooks/49-freeipa-pilot-client.md)) → **fleet
enrolment** (M4, merged former M6). The two M3 runs are independent — the pilot needs only the
server-side 389 rule (runbook 51 §1), not the operator account. HBAC + central `sudo` (former M4) is **deferred beyond milestone 3** —
with `allow_all` HBAC enabled and a single human directory user, allow-all is equivalent to
allow-the-operator; `svc-` workload users are `/sbin/nologin` and cannot log in regardless. Revisit
triggers: a second human user, the ADR 44 guest amendment (guests must never obtain OS login), or a need
for deny-by-default / central `sudo`. LDAPS for Authentik (former M5) moved to milestone 3 / #165.

The operator's account is a **local FreeIPA user** (`jarek`, `mail` = `jarek@bagnicki.net`), created
**manually by admin in the FreeIPA Web UI** — initial setup completes with `admin` alone and no Ansible
code references any user account (the `freeipa_server` role only applies `allow_all` + the 389 LAN
rule). Admin sets a **one-time initial password** via the UI Reset Password (stored nowhere); the first
login forces a newly generated password. The **TOTP token** is then enrolled on the operator's **uTrust
FIDO2 NFC+** token via the UI OTP Tokens tab (CLI `ipa otptoken-add`, no `--key`) — FreeIPA generates the
seed once and shows it once as a URI/QR; it is never stored in Key Vault or anywhere else (OTP management
needs the NFC+ SKU — [research 54](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md)). `kinit jarek`
is password + TOTP code and returns a `jarek@LAB.INTERNAL` TGT; over SSH the OTP uses PAM
keyboard-interactive (a 50-* sshd drop-in overrides the `security` role's `no`, first-match-wins).
**Rescoped 2026-11-30 (owner decision):** the 2026-11-28 plan to authenticate via an Entra ID external IdP
(device flow, app registration, external-domain mail binding) is **withdrawn** — no external IdP, no
Entra reachability dependency; interactive logins depend only on the IPA guest, and break-glass (fleet
key + local admins) is unchanged. [Research 59](../research/59-entra-id-freeipa-authentik-federation.md)
stays as analysis for the optional milestone-3 Authentik B2B source.

**Key custody:** the Dogtag CA key stays **on disk**; `ipa-backup` is the restore path. TPM-backed
PKCS#11 keys are parked — see [research 51](../research/51-freeipa-dogtag-tpm-custody.md). Revisit a
Dogtag-supported HSM only if hardware-backed CA custody becomes a requirement.

**Guest OS:** AlmaLinux 9 Cloud, pinned by build. Python 3.9 is supported by every `ansible-core`
release — Fedora was dropped because Fedora 45's Python 3.15 breaks every Ansible module, and AlmaLinux is
supported through 2032, so a major upgrade is not a domain-controller downtime event
([ADR 43](../decisions/43-freeipa-domain-realm.md) amendment, 2026-11-14).

Decided at install time, not later:

- **CA shape** ([ADR 42](../decisions/42-pki-topology-sibling-cas.md)) — sign IPA's CSR in the offline
  ceremony (`--external-ca`), or install self-signed as the documented interim and re-parent later.
  Batching matters: every known CSR in one offline session is cheaper than two.
- **DNS** — integrated DNS off; Technitium carries `_kerberos._tcp`, `_ldap._tcp` and forward/reverse
  for every member. The `ipa_host` role also pins the VM's `/etc/resolv.conf` to Technitium, following
  the host-owned resolver rule from [ADR 40](../decisions/40-internal-dns-proxy-edge.md) (#174). A
  missing SRV record presents as a wrong password.
- **SSHFP stays unmanaged.** FreeIPA can publish SSHFP records for hosts; with `@cert-authority` +
  `TrustedUserCAKeys` from milestone 1 that is a second, redundant trust path — leave it off.

The binding constraint was `pve1`'s 8 GB, and it is resolved: the server runs on `pve2`, which carries no
other guest ([ADR 43](../decisions/43-freeipa-domain-realm.md) amendment, 2026-11-07). `pve1` keeps the
Home Assistant guests, which cannot move — the Zigbee coordinator is plugged into it.

## Milestone 3 — Authentik IdP

> ✅ **§1–§7 executed 2026-12-20** — [runbook 54](../runbooks/54-deploy-authentik.md) complete (LXC 250 `auth`, stack healthy, `auth.internal` live, operator user + WebAuthn MFA + `akadmin` break-glass verified), tracked in [#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226). Consumers in runbooks 55–59: [55](../runbooks/55-authentik-proxmox.md) Proxmox UI SSO (Proxmox-only per operator decision 2026-12-22), [56](../runbooks/56-authentik-technitium.md) Technitium console SSO (authored 2026-12-22), [57](../runbooks/57-authentik-stepca.md) step-ca (= milestone 4 #166, wires the CA side), [59](../runbooks/59-authentik-backup.md) backup.

**The LDAPS milestone is withdrawn with milestone 2** (ADR 55, 2026-12-19): no LDAPS endpoint, no
`svc-authentik` bind account, no directory sync. Authentik's user source is its own local user tree
(ADR 44 amendment).

Users are **Authentik-local** from the first user (ADR 44 amendment, 2026-12-19): no directory, no LDAPS
bind, no sync — PostgreSQL is the identity store, and the backup pair carries people and MFA enrolment
as well as configuration. Deliverables are the OIDC application that milestone 4 consumes, plus the
forward-auth front door for services that cannot authenticate themselves (Netdata first — deferred 2026-12-22).

**Optional, gated:** an Entra ID B2B guest as an Authentik OAuth source (the operator's Entra account,
`jarek@example.com` in the sanitized repo) — analysis in [research 59](../research/59-entra-id-freeipa-authentik-federation.md).
Default **not adopted**: ADR 44 item 10 stands until amended, research 59 §7 Q1 (does the VPN already cover
remote access?) is answered first, and if adopted the guest must land on the existing Authentik-local `jarek`
user (email matching is unproven upstream — research 59 §4), sit in a guests group, and never reach a
management plane or SSH-certificate issuance.

Guards from idea 11 stand: management planes (Proxmox UI, Caddy admin, Portainer) sit behind SSO only
with a rehearsed break-glass path — a login that does not depend on the IdP, documented before the plane
is gated ([ADR 44](../decisions/44-authentik-identity-provider.md) decision #6); the outpost hop across
the LAN is TLS or earns an [ADR 34](../decisions/34-lan-tls-only.md)
exception row; Authentik's audit stdout ships through the existing Fluent Bit
([ADR 36](../decisions/36-log-collector-fluentbit.md)) into VictoriaLogs
([ADR 35](../decisions/35-log-store-victorialogs.md)).

## Milestone 4 — Human certificates (#166)

> ✅ **Executed 2026-12-22** — [runbook 57](../runbooks/57-authentik-stepca.md) complete (§1–§5, gate
> passed: OIDC login as `jarek` → certificate principal `jarek` → `ssh fleetadm@<host>` verified on
> lab + pve1; non-member refused at the IdP; `admin@internal` SSH signing disabled and negative-tested),
> merged in [PR #239](https://github.com/jaroslaw-bagnicki/Homelab/pull/239). Deferred follow-ups live
> in the runbook (role-managed OIDC provisioner, MFA enforcement).

`step ssh login` issues short-lived user certificates whose principal is the Authentik-local identity
(ADR 44 amendment, 2026-12-19).
Enforcement is technical, not procedural: **`admin@internal` loses `enableSSHCA`**, so the human-held CA
password can no longer mint an SSH certificate at all. Host issuance already uses the machine-held
`hosts@internal` JWK introduced in milestone 1; host renewal stays on SSHPOP; agents keep the shared
`agent-ai` credential and template-fixed principal with per-agent key IDs.

Between milestone 1 and this one, **humans stay on the fleet key**. That is ADR 41's transition state, and it
is the honest interim — [research 43 §6.2](../research/43-ssh-certificates-step-ca.md) is right that a
JWK-issued user certificate is a shared secret in certificate form and adds no identity guarantee.

## Milestone 5 — Workload identity (#168)

The first milestone that answers "which *workload* is acting" instead of "which person". It owns no artefact
of its own: every slice attaches to the milestone that already delivers its prerequisite, and this milestone is
where they are proven together.

| Slice | Attaches to | Delivers |
|---|---|---|
| Authentik-local `svc-<workload>` service accounts | milestone 3 (#226) | the HTTP identity — no directory object (ADR 45 amendment) |
| Authentik client-credentials provider | milestone 3 (#226) | the HTTP identity, secret in Key Vault |
| `agent-ai` certificate (opencode, Copilot, Hermes) | milestone 1 (#161 M5) | the shared SSH identity; per-agent key ID for audit |
| Dev-container credential flow | milestones 1, 3, 4 | fleet root trusted in-container, device flow for the operator, `client_credentials` when unattended |
| Keytab — **resolved 2026-12-20** by [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md) (Proposed): bare MIT KDC, realm `INTERNAL`; built in milestone 6 | milestone 6 | passwordless SMB for machines and workloads; the TrueNAS POC is the gate |

The boundaries the milestone exists to hold ([ADR 45](../decisions/45-workload-identity.md)):

- **Mechanism per protocol, one per service** — HTTP → Authentik; SSH → `step-ca`; Azure → Entra
  ([ADR 16](../decisions/16-agent-identity-pattern.md)); pod internals → k3s service-account token. Kerberos is **resolved** by [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md) (2026-12-20, Proposed) — SMB speaks no OIDC; built in milestone 6.
- **IdP-local identities** — the identity is created once in Authentik; there is no directory to project
  from and no second authority to reconcile (ADR 44 amendment).
- **A keytab only for a consumer that exists — and one now does.** Passwordless SMB (2026-12-20) is the
  consumer; the keytab question (machine and workload tickets) is resolved by [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md) — built in milestone 6.
- **A credential never rests** in git, the image, `devcontainer.json` or a persistent volume; it is fetched
  at start from Key Vault, as [ADR 16](../decisions/16-agent-identity-pattern.md) already does.

Exit gates: a workload obtains a token with no credential on disk; a user outside the required group is
refused (milestone 3's gate, re-run against the workload application); a deactivated `svc-` identity stops
issuing immediately (Authentik-local, ADR 45 amendment); the shared `agent-ai` principal carries the issuing agent's key ID and
the broker (when deployed) is the per-agent revocation point.

## Milestone 6 — Kerberized SMB (added 2026-12-20)

The follow-up [ADR 55](../decisions/55-withdraw-freeipa-domain.md) deferred — passwordless SMB for
machines and workloads — is resolved by [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md) (Proposed): a
**bare MIT KDC** (`krb5-kdc`, realm `INTERNAL`) in an LXC on `pve2`, with principals for machines and
workloads only — no directory, no domain join, no human principals. Authentik and `step-ca` are untouched;
the KDC owns only the file protocols.

Order inside the milestone: **POC first** — prove a `sec=krb5` mount against TrueNAS (the NAS target per
[idea 17](../ideas/17-truenas-vs-omv-nas-os.md); the OMV-era paths in
[research 44](../research/44-omv-identity-integration.md) are out of scope) via the dedicated-keytab path,
before any production share moves. Then the KDC LXC + Technitium SRV records, then machine principals, then
workload keytabs (Key Vault custody per ADR 45 item 5; rotation a managed runbook step — TrueNAS does not
auto-refresh a dedicated keytab).

Exit gate: a `sec=krb5` mount on TrueNAS works with a KDC-issued ticket, and a workload mounts with no
credential on disk or in the image. Fallback if the POC fails: Samba AD DC (ADR 56's recorded alternative) —
a new amendment, never a FreeIPA revival.

## Ordering rationale

**Why the SSH CA is first.** It is the only milestone with no external dependency, and it is the only one
that retires a shared, non-expiring, root-equivalent secret. Host certificates need no IdP; the fleet key
stays untouched underneath, so the change is reversible by reverting one role.

**Why FreeIPA precedes Authentik.** Build in dependency direction, not front-to-back. ADR 43 puts
Authentik *in front of* FreeIPA, which tempts building the front door first — but then its users are
placeholders that must be re-bound to an LDAP source, and the principals on the first certificates are
names you already know you will replace. A principal is not a temporary artefact: it ends up in
`AuthorizedPrincipalsFile` on every node and in `authority.policy.ssh`. Building the directory first
means every identity is created once, in one direction.

**Reversed 2026-12-19** — with the directory withdrawn (ADR 55) there is no domain-vs-IdP build order
left; Authentik-local users remove the re-bind risk this rationale guarded against.

**Why human certificates are last.** It is the only milestone that consumes the whole chain — certificate →
OIDC → Authentik (the LDAP → FreeIPA hops were removed with milestone 2, ADR 55). Running it earlier would issue certificates against interim names and
require a fleet-wide principals rewrite afterwards, for a few weeks' gain.

**Why workload identity is last.** Every slice consumes an earlier milestone — a `svc-` user needs the
directory, a client credential needs the IdP, an agent certificate needs the CA — so running it earlier
would create workload identities against interim names and re-issue them. It is also the only milestone whose
scope is **conditional**: the keytab half exists only when a non-HTTP consumer does.

**Why OIDC and not Kerberos for `step-ca`.** `step-ca` has no Kerberos provisioner and cannot have one:
it validates a bearer token (OIDC) or a shared secret (JWK), while Kerberos is a KDC ticket exchange with
no HTTP token to present. Kerberos's home in this stack was OS login via SSSD + HBAC (milestone 2) — **deferred**: the Kerberized-SMB follow-up ADR (2026-12-20) evaluates a KDC for passwordless SMB — which is a
different question from "who may obtain a certificate".

**Why not a standalone MIT KDC.** FreeIPA *is* a MIT KDC, with 389 Directory Server, HBAC, central
`sudo`, host objects and `certmonger` on top. A bare KDC gives ticket mechanics and nothing else — no
directory, so no "which user", no "who may log in where", no host registry — and FreeIPA or OpenLDAP
would still follow. It stays a sandbox exercise, not a milestone. *(Resolved 2026-12-20 — [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md) adopts a bare MIT KDC for SMB file access only; built as milestone 6.)*

**Why certificates and HBAC do not conflict.** They compose along the authentication / authorization
split: the certificate proves *who* (and which principal), `AuthorizedPrincipalsFile` decides *which Unix
account*, and HBAC decides *whether that user may log in on that host* once the account is directory-
supplied. Only one engine answers each question, which is why both ADRs can stand. *(Historical — HBAC is not
adopted; ADR 55 accepts per-service local login.)*

## Open decision points

| Decision | Needed by | Default if it is not taken |
|---|---|---|
| ~~`pve1` headroom — 2 GB IPA and accept pressure, or pull [idea 15](../ideas/15-second-proxmox-node.md) forward first~~ **Resolved 2026-11-07** — the server runs on `pve2` | milestone 2 | 2 GB guest on `pve2` |
| ~~CA shape at IPA install — offline ceremony or self-signed interim~~ **Resolved 2026-11-22** — `--external-ca`, signed offline from the IronKey bundle; no client imports an IPA anchor, the fleet root is the anchor ([runbook 41](../runbooks/41-deploy-freeipa-server.md) §11) | milestone 2 M1 | — |
| ~~Guest backup destination — where VM 250's artefact lives before the NAS exists~~ **Ended 2026-12-19** — the domain is withdrawn (ADR 55); the job and archives are deleted by [runbook 52](../runbooks/52-retire-freeipa-domain.md) §3 | — | — |
| ~~Principal naming contract — IPA username as the principal~~ **Resolved 2026-11-28** — IPA username (`jarek`); the account is local with password + TOTP (rescoped 2026-11-30); **superseded 2026-12-19** — principals now come from Authentik-local usernames (ADR 44 amendment) | before milestone 4 | — |
| ~~Operator login — passwordless via FreeIPA external IdP (Entra ID token exchange)~~ **Resolved 2026-11-30** — local user `jarek@bagnicki.net`: one-time initial password set by hand (`ipa passwd jarek`, stored nowhere), first login forces a newly generated password, then TOTP on the uTrust FIDO2 NFC+ token enrolled by hand (`ipa otptoken-add` with no `--key` — seed shown once, never stored; `kinit` = password + OTP, SSH via keyboard-interactive). The Entra external-IdP leg is **withdrawn**; the whole FreeIPA login path is withdrawn with milestone 2 (ADR 55, 2026-12-19) | — | — |
| Entra ID B2B guest as an Authentik OAuth source | milestone 3 (#226) | **Not adopted** — ADR 44 item 10 stands; research 59 §7 Q1 (VPN?) first; if adopted: ADR 44 amendment, guests group, lands on the existing Authentik-local user, never management planes / SSH certs |
| Authentik outpost placement and the cross-LAN hop | milestone 3 | embedded outpost over TLS, else an ADR 34 exception row |
| ~~Which hosts enrol as FreeIPA clients~~ **Withdrawn 2026-12-19** — no clients will enrol (ADR 55) | — | — |
| ~~HBAC + central `sudo` (refusal proven) — deferred beyond milestone 3~~ **Not adopted 2026-12-19** — ADR 55 accepts per-service local login; revisit on a second human user | — | — |
| ~~Authentik LDAP-source scoping~~ **Moot 2026-12-19** — no LDAP source (ADR 44 amendment); service accounts are Authentik-local (ADR 45 amendment) | — | — |
| When the keytab slice is built — **resolved 2026-12-20**: [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md) (Proposed) adopts a bare MIT KDC; built in milestone 6, gated on the TrueNAS POC | milestone 6 | bare MIT KDC; Samba AD DC as the recorded fallback |
| Whether the fleet key is ever removed from `authorized_keys` | after milestone 4 | it stays as break-glass |

## Documentation rules for every milestone

- A `docs/overview.md` "What's Next" row is added when a milestone **starts** and removed by the PR that
  **completes** it.
- A `CHANGELOG.md` entry lands with each completed milestone, linking the milestone's runbook.
- A runbook per milestone: SSH CA, FreeIPA install and restore, Authentik deployment.
- ADR amendments where reality diverges: ADR 41 if TPM custody falls back or a milestone changes shape;
  ADR 43 if the realm, DNS authority or CA shape moves; ADR 45 if the mechanism map or the `svc-`
  convention moves; ADR 55 governs the 2026-12-19 withdrawal.
