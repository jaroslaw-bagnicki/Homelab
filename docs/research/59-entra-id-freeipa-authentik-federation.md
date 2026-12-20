# 59 — Entra ID, FreeIPA and Authentik — Guest Federation, Source of Truth and Per-Service SSO

> 🪦 **Retired 2026-12-20** — FreeIPA is withdrawn as the lab's domain ([ADR 55](../decisions/55-withdraw-freeipa-domain.md), superseding ADR 43); the Entra external-IdP leg was already withdrawn 2026-11-30. Kept as history; the rollback executed in [runbook 52](../runbooks/52-retire-freeipa-domain.md).

**Source**: Gemini thread (Everyday help), created 2026‑11‑10 14:42, published 2026‑11‑28 14:15 —
"Integracja Entra ID z FreeIPA" ([chat](https://gemini.google.com/share/807b1414baf5bfed9642e15a5efc00a6) ·
short link <https://share.gemini.google/xdkcCXAZIr0b>). Four turns, in Polish; transcribed here in English.

**Scope**: three questions in sequence — (1) *can* Entra ID and a lab FreeIPA be integrated, and by which
patterns; (2) can the operator's own **Entra ID account act as a guest identity** that is exchanged for a
token inside the lab; (3) **which LAN services can actually consume** that token (Proxmox, Grafana, TrueNAS,
Netdata). The FreeIPA/Authentik layering itself is **not** reopened — [ADR 43](../decisions/43-freeipa-domain-realm.md)
and [ADR 44](../decisions/44-authentik-identity-provider.md) own it, and
[research 46 §3.4](46-identity-and-access-stack.md) already settled that an Entra guest federates *through
Authentik*, not through FreeIPA. The new axis here is a **cloud IdP leg**, which ADR 44 currently forbids.

**Status**: 📝 Analysis — **no lab decision taken**, and the thread's outcome direction **conflicts with an
accepted ADR**. [ADR 44](../decisions/44-authentik-identity-provider.md) item 10 rules that "no cloud IdP is
federated (an Entra ID guest pattern is a B2B feature this lab has no use for)", and item 4 makes FreeIPA the
*only* user source. Adopting anything in this document needs an **ADR 44 amendment first** (§6).

> **Verification status.** The Authentik side was checked against upstream this pass — the [LDAP source
> reference](https://docs.goauthentik.io/users-sources/sources/protocols/ldap/), the [FreeIPA integration
> guide](https://docs.goauthentik.io/users-sources/sources/directory-sync/freeipa/), the [Password
> stage](https://docs.goauthentik.io/add-secure-apps/flows-stages/stages/password/), the [OAuth
> source](https://docs.goauthentik.io/users-sources/sources/protocols/oauth/) and [source property
> mappings](https://docs.goauthentik.io/users-sources/sources/property-mappings/) — and the Proxmox side
> against the [PVE 9.3 user management chapter](https://pve.proxmox.com/pve-docs/chapter-pveum.html). Entra
> guest billing against [External ID pricing](https://learn.microsoft.com/en-us/entra/external-id/external-identities-pricing).
> **One thread claim is wrong and one is under-specified** (§4); Netdata Cloud SSO and TrueNAS SCALE OIDC
> could not be re-fetched and stay **unverified** (§5).

---

## Decision summary

| Question | What the thread lands on | Status |
|---|---|---|
| How Entra ID can relate to FreeIPA at all | Three patterns — an **OIDC broker** in front (Keycloak/Dex), **user provisioning** Entra → FreeIPA (Microsoft Graph or SCIM), or a **cross-realm trust** requiring a real AD DS | analysis — §1 |
| Which of the three the lab should use | **None as stated** — the operator rewrote the premise mid-thread to "FreeIPA is the source of truth, Authentik is the IdP", which removes the need to sync *into* FreeIPA | superseded by [ADR 44](../decisions/44-authentik-identity-provider.md) — §3 |
| Operator's Entra ID account as a lab identity | **Yes** — invite it as a **B2B guest**, let Entra issue an OIDC JWT, consume it as an **Authentik OAuth source**; no licence needed at homelab scale | leaning — blocked by ADR 44 item 10 — §2 |
| Which system owns what | **FreeIPA** = accounts, groups, POSIX UID/GID, SSH keys, `sudo`; **Authentik** = SSO/OIDC/SAML/proxy + the federation point; **Entra ID** = credential for the guest, nothing else | consistent with ADR 43/44 *except* the federation leg — §3 |
| Password handling | Authentik should **not** store FreeIPA passwords — the Password stage binds to FreeIPA over LDAPS instead | **verified** upstream — §3 |
| Proxmox / Grafana / TrueNAS | Native OIDC in all three | Proxmox **verified**; **contradicts** ADR 44 item 6 for Proxmox — §5, §6 |
| Netdata | Self-hosted Agent has **no** OIDC/SAML → Authentik **proxy outpost forward auth** in front; Netdata Cloud SSO is a paid plan | unverified — §5 |
| What this needs before anything is built | An **ADR 44 amendment** covering a cloud source, guest grouping and the management-plane exemption | pending — §6 |

---

## §1 — The three integration patterns, and why none is the right shape

The thread opens by stating the structural fact correctly: Entra ID is a cloud OIDC/OAuth2/SAML IdP, FreeIPA
is a local Kerberos + 389 Directory Server + SSSD stack, and **there is no native bidirectional "1:1"
replication** between them. It then offers three patterns.

### Variant 1 — Entra ID as an upstream IdP behind a broker

```
[User] ──> [Entra ID (cloud IdP)]
                 │ OIDC / SAML
                 v
          [Keycloak / Dex] <── LDAP read-only ──> [FreeIPA]
                 │
                 v
          [lab web services]
```

- **Claimed for**: SSO into lab web services with the Entra credential, without migrating accounts into LDAP.
- **Stated limits**: no password sync; FreeIPA degrades to "an LDAP directory for services that do not speak OIDC".
- **Reality check for this fleet**: the broker role is already filled by **Authentik**
  ([ADR 44](../decisions/44-authentik-identity-provider.md)), so this variant collapses into §2 — the broker
  is Authentik, not Keycloak/Dex.

### Variant 2 — Provision users from Entra ID *into* FreeIPA

- **Claimed for**: Entra ID as the primary source of identity, but POSIX accounts (UID, GID, SSH keys,
  Kerberos principal) needed on Linux.
- **Mechanisms named**: a **SCIM server** container receiving Entra provisioning webhooks and calling the
  `ipa` API; or a **cron/event-driven script** hitting Microsoft Graph `/v1.0/users` and writing through
  `ipa` CLI / `rpcclient`.
- **The thread's own warning, and it is the decisive one**: **Entra ID never exports passwords** in a form
  that can seed a Kerberos key. Users would need a *second* password for the Kerberos/FreeIPA world, or
  certificate-based login. A passwordless directory is not a domain-controller source of truth.
- **Verdict**: this is the pattern the operator's next message removes — FreeIPA becomes the source of truth,
  so provisioning flows the *other* way (nothing is written into FreeIPA from the cloud).

### Variant 3 — Cross-realm Kerberos trust

- Requires a **real AD DS**: a Windows Server DC (or Samba AD DC) joined to Entra ID via Entra Connect /
  Cloud Sync, then `ipa-adtrust-install` with a one- or two-way trust, and **ID Views** for POSIX mapping.
- **The thread is explicit that Entra ID does not itself offer a cross-realm trust with FreeIPA** — the trust
  is with AD DS, and Entra is only bolted to that DC.
- **Verdict for this fleet**: rejected already — the lab has no Windows member machines
  ([research 46](46-identity-and-access-stack.md) records Windows joining as the Samba AD DC fork, not taken),
  and a Windows DC to bridge a single guest credential is disproportionate.

### The thread's recommended stack (turn 1)

Entra ID as the cloud source of truth (MFA, Conditional Access) · Authentik or Keycloak as the OIDC broker
with an LDAP outpost for legacy apps · FreeIPA dedicated to Linux machines (SSH keys, SSSD, Kerberos tickets,
`sudo` rules), fed by a Graph/SCIM sync script.

That recommendation rests on Variant 2 and is therefore **internally inconsistent with the thread's own
password warning** — the inconsistency the operator's second turn resolves.

## §2 — The B2B guest path: Entra ID account → token in the lab

The operator's actual question: *"can I use my Entra ID account as a guest account, i.e. exchange it for a
token in the homelab?"* — **yes**, and this is the only part of the thread that is both useful and
incompatible with the current ADRs.

**The mechanism.** A personal Microsoft / other-tenant account is invited into the tenant as a **B2B guest**
(`UserType = Guest`). Entra authenticates it at its home IdP and issues an **OIDC ID/access JWT** scoped to
the operator's tenant (`https://login.microsoftonline.com/<TENANT_ID>/v2.0`). Authentik consumes that JWT as
an **OAuth source**, verifies the signature against the tenant's JWKS, and constructs a local Authentik user
from the claims.

### Azure side

1. **Invite the account** — Entra ID → Users → New user → *Invite external user*.
2. **App registration** — App registrations → New registration:
   - Name `Authentik Homelab`;
   - Supported account types: *Accounts in this organizational directory only* (members + invited guests);
   - Redirect URI, Web: `https://authentik.example.com/source/oauth/callback/azure/` — the path is
     Authentik's source callback, keyed by the source **slug** (`azure`).
3. In the app: **Certificates & secrets** → new client secret; **Token configuration** → optional claims
   `email`, `upn`, `family_name`, `given_name`; **API permissions** → `User.Read` (Delegated).

### Authentik side

Directory → Federation and Social login → New source → **OAuth Source**:

| Field | Value |
|---|---|
| Name / slug | `Azure AD` / `azure` |
| Consumer key | Application (client) ID |
| Consumer secret | the client secret |
| Authorization URL | `https://login.microsoftonline.com/<TENANT_ID>/oauth2/v2.0/authorize` |
| Access token URL | `https://login.microsoftonline.com/<TENANT_ID>/oauth2/v2.0/token` |
| OIDC well-known | `https://login.microsoftonline.com/<TENANT_ID>/v2.0/.well-known/openid-configuration` |

The upstream OAuth-source reference adds the **mechanism the thread omits**: a well-known URL is fetched
**once, on save**, and replaces the individual URLs — no re-fetch afterwards, so a tenant change means
re-saving the source. It also documents `login_hint`: when the flow starts from Authentik and the user is
already identified, Authentik passes the email as `login_hint`, which is the supported way to pre-target the
upstream account.

Then bind the source into the default identification flow. The expected observable behaviour — a "Login with
Azure AD" button on the Authentik login page, redirect, return, local account created — matches upstream.

### Licensing — the thread is right, with a caveat it does not draw

Microsoft bills guest authentication under **External ID monthly active users**, and the MAU model applies
specifically to `UserType = Guest` external users in a workforce tenant. A homelab is far inside any free
tier, so **no Entra ID P1/P2 is required to invite guests or run the OIDC federation** — the thread's claim
holds.

**But**: the same thread turn also promises "full Conditional Access and 2FA from Entra ID" (turn 1,
variant 1). **Conditional Access is a P1 feature**; without it a guest is protected by tenant security
defaults and whatever MFA policy applies to guests, not by CA. The document should not claim guest logins get
Conditional Access for free — flagged in §7.

## §3 — FreeIPA as source of truth, Authentik as IdP (the layering the operator chose)

Turn 3 restates the architecture: **FreeIPA owns identity, Authentik is the IdP**. The thread calls it clean
and it agrees with [ADR 44](../decisions/44-authentik-identity-provider.md) — with FreeIPA holding accounts,
groups, SSH keys and POSIX IDs, and Authentik providing OIDC/SAML/OAuth2/proxy for web apps plus the
federation point.

```
   [Entra ID (cloud)]                    optional, guest only
          │ OIDC
          v
   [ Authentik ]  <── LDAPS ──  [ FreeIPA ]        ← source of truth
     IdP / SSO                  accounts · groups
          │                     POSIX · SSH keys · sudo
          │ OIDC / SAML / proxy
          v
   [lab web apps]
```

### Step 1 — the LDAP source, verified against the upstream FreeIPA guide

The thread's settings are close to upstream and are corrected here where they differ:

| Setting | Thread | Upstream FreeIPA guide |
|---|---|---|
| Bind account | `authentik-bind`, read on `cn=users,cn=accounts,…` | a dedicated user with **`User Administrators` role** (needed for password resets from Authentik) |
| Server URI | `ldaps://<ipa>:636` | `ldaps://ipa1.…` (comma-separated for replicas; StartTLS off for `ldaps://`) |
| Base DN | `dc=…,dc=internal` | domain DN |
| Additional user / group DN | not stated | **`cn=users,cn=accounts`** and **`cn=groups,cn=accounts`** |
| User filter / group filter | not stated | `(objectClass=person)` / `(objectClass=groupofnames)` |
| Group membership | not stated | `memberOf` + *Lookup using user attribute* enabled + user membership attribute `distinguishedName` |
| Uniqueness | not stated | **`ipaUniqueID`** |
| Property mappings | `uid`, `mail`, `givenName`, `sn`, `sshPublicKey` | the `authentik default LDAP` + `authentik default OpenLDAP` sets (deselect the AD ones) |

Two upstream details worth keeping:

- **Nested groups.** `memberOf` on FreeIPA returns direct **and indirect** memberships. Direct-only means
  switching to group attribute `member` with *Lookup using user attribute* **disabled**.
- **`ipaUniqueID` as the uniqueness field** — the stable object key, not `uid`.

The thread's claim that Authentik then syncs FreeIPA users periodically is correct and the guide confirms the
direction: **synchronization creates or updates objects in Authentik only**, unless "user password writeback"
is enabled deliberately.

### Step 2 — authentication without storing directory passwords

The thread offers A (LDAP pass-through bind) and B (SSSD/Kerberos on a domain-joined host) and prefers A,
because Authentik then holds no passwords. Upstream confirms the mechanism and sharpens it:

- The **Password stage** has a backend selector — *User database + standard password*, *+ app passwords*,
  **+ LDAP password**, *+ Kerberos password*. The FreeIPA guide's final setup step is exactly *"confirm that
  the User database + LDAP password backend is selected"*.
- **`Update internal password on login`** is the toggle that decides whether a hash of the LDAP password is
  kept for local fallback. Off (the post-2024.2 default) = directory-only login, so **an unreachable FreeIPA
  means nobody can log in**; on = an Authentik-side hash survives an outage. For FreeIPA and AD, upstream also
  notes Authentik **locks the internal password during the next sync**, and that enabling it lets a login
  overwrite Authentik's stored password if the two differ.
- Also documented: to let Authentik reset passwords without forcing a change at next login, add the bind
  account to `passSyncManagersDNs` on `cn=ipa_pwd_extop,cn=plugins,cn=config`. This is the **exact** trap the
  repo already records for `ipa passwd` — an admin-set FreeIPA password is a *reset* that expires the account
  at next login (§4).

Option B (join the Authentik host with `ipa-client-install`, delegate to SSSD/PAM) is upstream-supported as
the *Kerberos password* backend, but it makes the IdP a domain client of the directory it serves — a
dependency the ADR's self-dependency guard points away from.

### Step 3 — the guest leg, and what actually matches accounts

The thread's design: Entra guest logs in via the OAuth source, Authentik reads `email`/`upn`, and a property
mapping links that login to the **already-synced FreeIPA user** by email. **The property-mapping half of that
is wrong — see §4.**

## §4 — Corrections from verification

1. **A property mapping cannot bind an OAuth login to an existing user by email.** Source property mappings
   **construct** the object from claims — the upstream reference defines them as expressions returning a dict
   whose keys are user/group properties, merged after the source's own defaults, with the whole object
   creation aborted if `username` comes back unset. There is no lookup against the existing user table. The
   thread's snippet —

   ```python
   email = info.get("email") or info.get("upn")
   if email:
       return {"attributes": {"entra_oid": info.get("oid")}}
   ```

   stores a claim; it does **not** match an account. Account matching is an **enrollment-flow** decision
   (Authentik's OAuth source is described upstream as *"allows users to enroll themselves with an external
   OAuth-based identity provider"*), bounded by the source's Policies. Whether an enrollment policy can be
   written to accept only an email that already exists in the synced FreeIPA set is **not confirmed in this
   pass** — treat "the guest lands on the same account" as unproven until tested in a lab instance.
2. **The password caveat is real and belongs in the design, not a footnote.** With `Update internal password
   on login` off, FreeIPA is a hard availability dependency for every Authentik login, guests included. That
   is the same self-dependency shape [ADR 44](../decisions/44-authentik-identity-provider.md) item 6 and
   [ADR 43](../decisions/43-freeipa-domain-realm.md) already carry for `pve2`.
3. **Naming.** The thread uses `authentik-bind`; the fleet convention for a workload identity is the **`svc-`
   prefix** ([ADR 45](../decisions/45-workload-identity.md)) — `svc-authentik` is the consistent name, and it
   is the same account the blueprints in ADR 44 item 11 would reference.
4. **DNs follow the amended realm.** [ADR 43](../decisions/43-freeipa-domain-realm.md) settled realm
   `LAB.INTERNAL`, DNS domain `lab.internal` — so the bind DN is
   `uid=svc-authentik,cn=users,cn=accounts,dc=lab,dc=internal` and the base DN `dc=lab,dc=internal`, not the
   thread's generic `dc=<domain>,dc=internal`.
5. **`passSyncManagersDNs` overlaps a known repo pitfall.** The repo already records that an admin-set
   FreeIPA password is a *reset* that expires the account. Upstream's `passSyncManagersDNs` change exists to
   suppress exactly that at next login — worth adopting together with the bind account (it also loosens a
   security policy, so it needs a deliberate decision).

## §5 — Per-service capability: can a token from Authentik actually open the door?

Turn 4's question. The thread's answer:

| Service | Integration | Thread's verdict | Verification |
|---|---|---|---|
| **Grafana** | Native OIDC/OAuth2 — point `[auth.generic_oauth]` in `grafana.ini` at Authentik | works | thread claim, not re-fetched this pass (upstream-supported generically) |
| **Proxmox VE** | Native OIDC realm — Datacenter → Realms → add `openid`, issuer URL + client ID | works | **verified** against PVE 9.3 (§ below) |
| **TrueNAS (SCALE)** | Native OIDC provider in the UI, *or* LDAP against FreeIPA | works | **unverified** — doc page could not be fetched |
| **Netdata Agent (self-hosted)** | **No** native OIDC/SAML. Put the **Authentik proxy outpost** (forward auth) in front via Caddy/Traefik/nginx | works via proxy | consistent with [ADR 44](../decisions/44-authentik-identity-provider.md) item 5 |
| **Netdata Cloud** | SAML 2.0 / OIDC SSO | **paid Business/Enterprise plan only** | **unverified** |

**Proxmox specifics that matter (verified, PVE 9.3):** the `openid` realm takes `issuer-url`, `client-id`,
optional `client-key`, and — important for usernames — **`username-claim`** (`subject` by default, which yields
unreadable random usernames; `username` or `email` are the human-readable options and require the provider to
guarantee uniqueness). `autocreate` is needed because *every* OIDC user still needs an entry in Proxmox's
`user.cfg`. Groups come from **`groups-claim`**, are suffixed **`-<realm>`** to avoid collisions, are ignored
unless already present in PVE unless `groups-autocreate` is set, and **append** to existing groups unless
`groups-overwrite` is set. Proxmox also runs its own TFA on top of a realm, independent of the IdP.

**The general rule the thread implies and the ADRs already state**: forward auth for apps with no login of
their own, native OIDC for apps that speak it, and **never both** — stacking `forward_auth` in front of an app
that already authenticates produces a second login prompt.

## §6 — Where this collides with the accepted decisions

These are the reasons this document is analysis and not a plan.

| ADR / doc | What it says | Collision |
|---|---|---|
| [ADR 44](../decisions/44-authentik-identity-provider.md) item 10 | Scope is **LAN-only**; "no cloud IdP is federated (an Entra ID guest pattern is a B2B feature this lab has no use for)" | The whole of §2 is that feature. An amendment is required before any guest source is created |
| [ADR 44](../decisions/44-authentik-identity-provider.md) item 4 | **FreeIPA over LDAPS is the only user source**; no local accounts beyond bootstrap | A second identity source (Entra guests) creates Authentik identities *outside* the directory — needs an explicit exception and a group convention |
| [ADR 44](../decisions/44-authentik-identity-provider.md) item 6 | **Management planes never sit behind SSO** — Proxmox UI, Caddy admin, Portainer, SSH stay on their own credentials | Turn 4's headline answer ("log into Proxmox with the Entra account") is **exactly** what item 6 forbids. Grafana is not a management plane; **Proxmox and TrueNAS are**. Note the ADR's own tension: its Consequences list "the Proxmox OIDC realm on the running version" as an *unverified implementation gate*, so the boundary needs restating even before any guest source is added |
| [ADR 44](../decisions/44-authentik-identity-provider.md) item 11 | Configuration is declared as **blueprints in Git**, not clicked in the UI | The thread's Azure/Authentik walkthrough is click-by-click; the source must land as a blueprint with the client secret from Key Vault |
| [ADR 41](../decisions/41-ssh-certificates-step-ca.md) + [research 43](43-ssh-certificates-step-ca.md) | Authentik claims drive **SSH certificate principals** | A guest that reaches Authentik may become eligible for SSH certificates. Guest handling must be excluded from principal issuance, or the guest path becomes a route into fleet SSH |
| [research 42 §4](42-authentik-hosting.md) | Entra guests are modelled as a **group fed by a property mapping on the OIDC/SAML claim**, because Authentik has no `userType` | Agrees with the thread's intent and is the mechanism to reuse — the grouping, not email matching, is the supported lever |
| [ADR 45](../decisions/45-workload-identity.md) | One `svc-` directory identity per workload | Renames the thread's bind account (§4) |

## §7 — Open questions

1. **Is the guest leg wanted at all?** The operator asked the question, but ADR 44 answered "no" a month
   earlier. The lab's actual requirement is *remote access to the LAN* — which
   [idea 07](../ideas/07-opnsense-futro-s930.md)/[ADR 48](../decisions/48-lan-router-futro-s930.md) serve with
   a **VPN** (WireGuard/Tailscale per [research 53](53-opnsense-vlans-segmentation-vpn.md)). A VPN already
   carries the operator's laptop into the LAN; SSO federation is a *convenience and audit* question on top.
   **This is the decision to make first**, and it may close the whole thread.
2. **What is a guest allowed to be?** If a guest can reach Grafana but not Proxmox, the exempt-list in ADR 44
   item 6 needs to name services, not categories — and the guest group, not the source, should carry it.
3. **Account matching**, unresolved in §4: does an Entra guest ever become the *same* Authentik user as the
   FreeIPA-synced one, or a parallel guest identity in a `guests` group? Upstream does not document an
   email-matching mode for OAuth sources; it must be tested on the `auth.internal` instance.
4. **Does MFA come from Entra or from Authentik** for a guest? Two MFA enrolments for one person is worse
   than one; the source's flow decides which, and Conditional Access (P1) is not available for free.
5. **TrueNAS and Netdata Cloud** capability claims are unverified (§5) — re-check upstream before they are
   quoted anywhere else.
6. **Break-glass unchanged.** No part of this thread may put Authentik or FreeIPA on the only path into
   Proxmox — ADR 44 item 6 already fixes that, and the `pve2` co-tenancy of the two guests makes it sharper.

## Source

<https://gemini.google.com/share/807b1414baf5bfed9642e15a5efc00a6> (short: <https://share.gemini.google/xdkcCXAZIr0b>)
