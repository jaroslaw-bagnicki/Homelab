# FreeIPA as the Lab's Domain — `lab.internal`, Technitium Keeps DNS

**Date:** 2026-10-25  
**Status:** 🔴 **Superseded 2026-12-19** — FreeIPA is **not adopted**. The lab concluded it is overkill for a
two-node homelab: a second directory, a Kerberos realm, a Dogtag CA and a backup/restore obligation, all to
serve a handful of hosts that already have `step-ca` for TLS and SSH and a working local-admin break-glass
path. Work stops; what was built stays only as documentation. The superseding decision record is authored
separately — this ADR is retained as the history of the analysis, and **nothing below is current guidance**.
**Amended:** 2026-11-07 — the server moves from `pve1` to `pve2` (VM 250, `.250`): `pve1`'s memory cannot carry it beside the Home Assistant guests, which are pinned there by the Zigbee coordinator. See the amendment note below.
**Amended:** 2026-11-14 — the guest OS is AlmaLinux 9, not Fedora 45: no `ansible-core` release can manage Fedora 45's Python 3.15. See the second amendment note below.
**Amended:** 2026-11-15 — the realm and DNS domain are `LAB.INTERNAL`/`lab.internal`, not
`IPA.INTERNAL`/`ipa.internal`: the installer rejects a hostname equal to the domain, and the hostname
`ipa.internal` must stay. See the third amendment note below.
**Amended:** 2026-11-22 — the guest is **3 GB**, not 2 GB: at 2048 MB the install timed out at step
22/32 and sshd could no longer accept connections. See the fourth amendment note below.
**Amended:** 2026-11-28 — the rollout order is rescoped and `allow_all` HBAC becomes the documented
posture until stage 3; LDAPS for Authentik moves to #165. See the fifth amendment note below.
**Amended:** 2026-11-30 — the cloud-IdP authentication leg planned on 2026-11-28 is **withdrawn**: the
operator is a **local user** (`jarek@example.com`) with a password plus a **TOTP token on the uTrust
FIDO2 NFC+**; no Entra app registration, no external-domain binding. See the fifth amendment note
(rewritten 2026-11-30).

---

## Context

Authentication in the lab is per service and mostly local: Proxmox PAM realms, OMV's own user database,
basic auth for VictoriaLogs, and one shared fleet key ([ADR 28](28-fleet-admin-account-and-key.md)).
Nothing expresses *"this person may log in on these hosts, with these sudo rights"*, and
[ADR 41](41-ssh-certificates-step-ca.md) now needs an identity source for **human** SSH: it names
**Authentik** as the OIDC provider, which solves the web/SSO layer but provides no OS-level account, no
host registry and no login policy.

[Research 46](../research/46-identity-and-access-stack.md) and [idea 13](../ideas/13-freeipa-domain-controller.md)
analyse FreeIPA for that gap — Kerberos KDC, 389 Directory Server, **HBAC**, central `sudo`, host objects
and host certificates — and the constraints it has to fit:

- `.internal` is the LAN name space with **one** authority ([ADR 37](37-lan-name-space-internal.md),
  [ADR 40](40-internal-dns-proxy-edge.md)); IPA must not become a second one.
- The domain must not take over TLS or SSH issuance — `step-ca` owns both, and
  [ADR 42](42-pki-topology-sibling-cas.md) governs how a second CA relates to the root.
- `pve1` is an 8 GB node that already carries guests, Netdata, NUT, VictoriaLogs and the CA, and the
  Home Assistant guests are pinned to it by the Zigbee coordinator's USB port — so the domain is the
  guest that has to move. **Amended 2026-11-07:** it goes to `pve2`, the second node
  ([ADR 47](47-second-proxmox-node-cluster-qdevice.md)), not to `pve1`.

## Decision

**Adopt FreeIPA as the lab's Linux domain, hosted on `pve2`, with Technitium remaining authoritative for
DNS.**

1. **Realm `LAB.INTERNAL`, DNS domain `lab.internal`** — a name **inside** the LAN name space, not a
   delegated zone. **Amends [ADR 37](37-lan-name-space-internal.md)**: `.internal` stays one authority —
   Technitium serves the `lab.internal` records in the same zone, with no NS delegation to another server —
   and nothing about the rest of the name space changes. **Amended 2026-11-15:** the realm and domain
   were `IPA.INTERNAL`/`ipa.internal`; the server hostname keeps `ipa.internal` and the domain moved to
   `lab.internal`. See the third amendment note below.
2. **Integrated DNS off.** Technitium on `edge` keeps authority ([ADR 40](40-internal-dns-proxy-edge.md))
   and carries the `_kerberos._tcp` / `_ldap._tcp` SRV records plus forward and reverse records for every
   member.
3. **Authentik stays the people-facing IdP.** It binds to FreeIPA over LDAPS and stores no passwords.
   FreeIPA is **not** exposed as an OIDC provider — Kerberos and LDAP are what it offers.
4. **Dogtag serves only IPA's own service certificates**, through `certmonger`, as a sibling under the
   fleet root installed with `--external-ca` ([ADR 42](42-pki-topology-sibling-cas.md)). Fleet LAN TLS
   and SSH certificates stay with `step-ca`; the single exception is **this host's own WebUI certificate**
   (item 5), which Dogtag issues because nothing else consumes it.
5. **The WebUI is reached directly — `https://ipa.internal/ipa/ui`, never through the `edge` Caddy.**
   Its certificate is issued by Dogtag; installed with `--external-ca` it **chains to the fleet root**, so
   browsers that already trust the root need nothing added — a proxy would buy no trust. (In the interim
   self-signed mode of [ADR 42](42-pki-topology-sibling-cas.md) it does **not** chain, so clients must
   import the IPA root until re-parenting.) Access stays direct because
   IPA is the **source of identity** (proxying widens the failure chain for the service that issues every
   other login), because the same httpd serves the `ipa` CLI's `/ipa/json` API and client enrolment, and
   because WebUI Kerberos SSO (`Authorization: Negotiate`) and smartcard login want the connection
   end-to-end. A single front door in front of IPA is a new decision, not a routing tweak.
6. **No Windows domain membership.** FreeIPA enrols Linux/UNIX clients only. If a Windows machine ever
   needs to *be* a member, that is **Samba AD DC** and a new ADR — not a FreeIPA feature to stretch.
7. **Scope of enrolment**: Linux servers whose login policy is worth centralising, plus the travel
   workstation as the first visible client ([idea 12](../ideas/12-travel-workstation-arm-linux.md)). OMV
   is best-effort (its user database is the blocker, [research 44](../research/44-omv-identity-integration.md)),
   OPNsense is manual LDAP+SSSD, and **`pve2` hosts the server and is not a client**.
8. **Break-glass is unchanged.** The [ADR 28](28-fleet-admin-account-and-key.md) fleet key and local admin
   accounts remain; management planes (Proxmox UI, Caddy admin, Portainer) are never behind the domain
   alone.
9. **Rollout order** (rescoped 2026-11-28 — see the fifth amendment note): server → backup and a
   rehearsed restore → one disposable pilot client + the operator account (local user, password +
   TOTP) → fleet enrolment. HBAC rules and central `sudo` are deferred beyond stage 3 with
   `allow_all` documented; the LDAPS endpoint moved to #165.
10. **Non-person workload identities live in this directory too.** A workload that needs a lab-service
    identity is a `svc-<workload>` user — `/sbin/nologin`, no usable password, no MFA enrolment, member of
    **`workloads`** — never an Authentik-local account and never an enrolled container
    ([ADR 45](45-workload-identity.md)). A host object may exist purely to parent service principals: it is
    a **naming shell**, created with `--no-reverse`, granted no `host/` keytab, and never enrolled as a
    client. The `workloads` group never appears in an HBAC or `sudo` rule.

## Consequences

- **One guest becomes an availability dependency for new logins.** Existing sessions and existing
  certificates keep working through an outage; the break-glass path covers the rest. The restore drill is
  therefore part of the design, not an afterthought.
- **The WebUI keeps one fewer dependency than the rest of the LAN.** It needs its own guest and Technitium
  answering `ipa.internal` — not `edge`'s Caddy and not a `step-ca` leaf. That is deliberate: when the
  domain is what is broken, its UI must still be reachable to fix it.
- **The node's memory was the binding constraint, and it decided the placement.** The domain joins
  `pve2`'s 8 GB, which carries no other guest; `pve1` keeps the Home Assistant VM and its two LXCs, the
  `ca` guest, VictoriaLogs, Netdata and NUT. **Amended 2026-11-07** — see the amendment note below.
- **Time and DNS become silent failure modes.** Kerberos tolerates ~5 minutes of skew (chrony everywhere
  before enrolment); a missing SRV record presents as a wrong password.
- **The realm is effectively permanent.** Renaming it is a reinstall for every client, so the name is
  chosen once — here, deliberately the sub-domain, so the LAN name space survives a realm change.
- **Automation stays certificate-based.** Ansible keeps authenticating with `step-ca` certificates under
  the `automation` principal ([ADR 41](41-ssh-certificates-step-ca.md)); keytabs are for file protocols and
  Kerberos-aware services, not for playbook transport.
- **The directory now holds machines as well as people.** `svc-` objects share the user namespace with
  humans, so a naming convention plus group scoping is what keeps HBAC rules and `ipa user-find` sane —
  and a naming-shell host object must not be mistaken for an enrolled client in the host registry.
- **Backups must capture LDAP, Kerberos keys and CA material together.** Restoring one without the others
  leaves a domain nobody can authenticate against.
- **HBAC and sudo rules are only trustworthy once refusal is tested.** Granting is easy to verify;
  denying is the property that matters.

### Alternatives Considered

**Samba AD DC.** Rejected at this stage: it is the right answer only if a Windows machine must hold a
machine account and be governed by GPO — no such requirement exists, and it brings SYSVOL, DNS integration
and a directory model shaped around Windows.

**OpenLDAP + SSSD.** Rejected: a directory without a KDC, without HBAC and without central `sudo` is half
of the problem — it centralises passwords but not *who may log in where*.

**Keycloak or Authentik alone.** Rejected for OS identity: they are web SSO. Authentik keeps its role in
front of FreeIPA rather than replacing it.

**WebUI behind the `edge` Caddy.** Rejected: the certificate already chains to the fleet root, so a proxy
adds no trust; it puts the identity source behind the routing layer it is meant to survive; and it
interferes with `Negotiate` SSO and client-certificate login. The Proxmox UI sits behind Caddy
([ADR 40](40-internal-dns-proxy-edge.md)) because it authenticates against PAM rather than *being* the
identity source — the difference matters.

**Status quo (per-service accounts + the fleet key).** Rejected as the ADR 41 human path lands: a shared
root-equivalent key is exactly what the certificate work exists to retire.

### Amendment — 2026-11-07

**The server moves from `pve1` to `pve2` — VM 250 at `192.168.2.250`.** The placement was the one part of
this decision that the second node was expected to settle, and it has: `pve2` exists
([ADR 47](47-second-proxmox-node-cluster-qdevice.md)) and carries no guests.

The measurement that forced it, taken on both nodes 2026-11-07:

| Node | Total | Available | Guests |
|---|---|---|---|
| `pve1` | 7.76 GB | 5.1 GB | LXC 214 `vtstack`, LXC 215 `ca` |
| `pve2` | 7.65 GB | 5.6 GB | none |

`pve1`'s remaining plan is the Home Assistant VM 210 (4 GB) plus LXCs 211/212 (~1 GB), the domain (2 GB)
and the Authentik guest ([ADR 44](44-authentik-identity-provider.md), ~1.5 GB) — about 8.5 GB of new
guests against 5.1 GB free. **Home Assistant cannot be the guest that moves**: the Zigbee coordinator is
physically plugged into `pve1` ([ADR 25](25-home-assistant-thin-client.md)), so the domain is.

Three things follow, and they are the reason this is an amendment rather than a swap of one word:

- **The identity tier consolidates on `pve2`, and the trust anchor stays on `pve1`.** The domain and the
  IdP ([ADR 44](44-authentik-identity-provider.md)) share one node, so a login never crosses two
  hypervisors; `step-ca` and VictoriaLogs stay where they are. That is a better shape than the original:
  the sibling CAs of [ADR 42](42-pki-topology-sibling-cas.md) no longer share a host, and a `pve1` reboot
  no longer takes every new login with it.
- **`pve2` is the non-client host**, not `pve1` (item 7). `pve1` becomes an ordinary client candidate.
- **The guest block is `25x`** ([ADR 31](31-static-address-scheme.md)): VMID 250, address `.250`. The
  `21x` block belongs to `pve1`, so a guest on `pve2` cannot use it.

Unchanged: the realm, the DNS authority, the CA relation, the WebUI-direct rule, the enrolment scope, the
break-glass path and the rollout order. [ADR 44](44-authentik-identity-provider.md) is amended in the same
change — the IdP follows the domain to `pve2`, because a domain and its IdP on separate nodes buys a
second failure mode rather than redundancy.

### Amendment — 2026-11-14

**The guest OS is AlmaLinux 9, not Fedora 45.** Fedora 45 cannot be managed by Ansible, at any
`ansible-core` version.

Fedora 45 ships **only Python 3.15**. `ansible-core` 2.16 through **2.21.6** (the newest release that
exists) support target Python ≤ 3.14, and every module fails at load:

```
AttributeError: module 'dataclasses' has no attribute '_is_type'
```

`dataclasses._is_type` was a private CPython symbol that 3.15 removed, and Ansible's `_patches` module
imports it. Pointing Ansible at an older interpreter does not rescue it either — Fedora 45 builds both
package backends **only** for 3.15 (`python(abi) = 3.15`), so `python3.14` runs modules but the `dnf`
module then fails with `Could not import the libdnf5 python module`. There is no `python3.14-libdnf5`
package and no PyPI wheel.

AlmaLinux 9 runs **Python 3.9**, which every `ansible-core` supports, and carries **FreeIPA 4.12** in
AppStream. Two further properties make it the better answer rather than merely the workable one:

- **Supported through 2032**, so a major upgrade is not a domain-controller downtime event every 13
  months — the lifecycle problem Fedora brought is gone, not deferred.
- **It is what the research already chose.** [Research 46](../research/46-identity-and-access-stack.md)
  §4 and [idea 13](../ideas/13-freeipa-domain-controller.md) both name AlmaLinux 9 / Rocky 9. Fedora was
  the drift, introduced without an ADR.

Unchanged: everything above — placement, VMID, address, realm, DNS authority, CA relation, rollout
order. Only the distribution changes. The rebuild was free: the VM was hours old and carried nothing
beyond cloud-init and the base role.

### Amendment — 2026-11-15

**The realm and DNS domain are `LAB.INTERNAL` and `lab.internal`; the server keeps the hostname
`ipa.internal`.**

The first real `ipa-server-install` run stopped with:

```
ScriptError: hostname cannot be the same as the domain name
```

Two checks in FreeIPA's own code force this, and both are unavoidable:

- `verify_fqdn()` (`ipaserver/install/installutils.py`) rejects any name without a dot —
  `if len(host_name.split(".")) < 2: raise BadHostError("... must be fully-qualified.")`. A bare
  hostname `ipa` is therefore impossible.
- `install_check()` (`ipaserver/install/server/install.py`) rejects `host_name.lower() == domain_name`.

With the hostname fixed at `ipa.internal`, the domain cannot also be `ipa.internal`. The reason the
equality is refused is structural: the IPA domain is the DNS zone FreeIPA publishes its own SRV records
into (`_kerberos._tcp.<domain>`, `_ldap._tcp.<domain>`), and the server is a host **inside** that zone —
the apex has to stay free for SOA and NS.

The domain becomes `lab.internal` and the realm `LAB.INTERNAL`. The realm follows the domain because
FreeIPA warns loudly when they differ and **AD trust becomes impossible** — worth keeping open even
though item 6 declines Windows membership today.

What this changes, and what it does not:

- **The hostname, the address and the WebUI URL are unchanged** — `ipa.internal`, `192.168.2.250`,
  `https://ipa.internal/ipa/ui`. Nothing a user sees moves.
- **The SRV records move to `lab.internal`.** `lab.internal` already has an A record for the lab node
  (`192.168.2.200`); the apex is now both a host name and the IPA domain. That is harmless with
  integrated DNS off — IPA publishes nothing there — and the SRV targets name `ipa.internal` explicitly.
- **The IPA CA subject is `CN=Certificate Authority,O=LAB.INTERNAL`**, because `--subject-base` defaults
  to `O=<realm>`. The offline signing kit checks that subject, so the kit changed with this amendment.
- **The realm is still effectively permanent** — the consequence above is unchanged. This is the one
  chance to name it, and it is being taken before any client enrols.

### Amendment — 2026-11-22

**The guest is 3 GB, not 2 GB.** The original sizing was too small to complete the install.

The external-CA phase 2 run died at step **22/32** with:

```
ERROR Timeout encountered starting tracking of 'auditSigningCert cert-pki-ca'.
```

Measurement taken at the failure, from the hypervisor: the guest sat at **93 % memory used (1907 of
2048 MB) with 0 % CPU**. It was not computing — it was thrashing. certmonger could not start tracking
the Dogtag audit certificate inside its wait window, and sshd could no longer fork far enough to send
an SSH banner: TCP 22 accepted the connection, then every attempt timed out at the banner exchange.
That last symptom is why the failure looked like a network or key problem for a while.

Two things confirm it is a floor rather than a tuning preference:

- **The installer's own guidance.** Upstream `ipa-server-install` refuses to run below ~1.2 GB and
  recommends 4 GB; [research 46](../research/46-identity-and-access-stack.md) and
  [idea 13](../ideas/13-freeipa-domain-controller.md) both say "≥ 2 GB, 4 GB recommended". 2 GB was
  the floor read as the target.
- **The host has room.** `pve2` carries no other guests and had 3273 MB available, so the extra
  gigabyte costs nothing that was in use.

**3072 MB** is the new figure — a full gigabyte of headroom over the observed 1907 MB working set,
without the 4 GB that would leave `pve2` unable to run a second guest later. The memory is not
hot-pluggable in this configuration, so the change requires a stop/start; it does **not** touch the
disk, so the signed IPA CA and its CSR survive it and need no second IronKey ceremony.

Unchanged: everything else — placement, VMID, address, realm, DNS authority, CA relation, rollout
order.

### Amendment — 2026-11-28 (rewritten 2026-11-30)

**The rollout order is rescoped. The cloud-IdP leg planned on 2026-11-28 is withdrawn on 2026-11-30
(owner decision): the operator is a local directory user with password + TOTP, not an Entra-federated
account.** Agreed with the operator while rescoping #164/#165 (plan 01 stage 2):

- **Rollout order (item 9).** M1 server and M2 backup/restore are done (runbooks
  [41](41-deploy-freeipa-server.md), [48](48-freeipa-backup-restore.md)). M3 is the **pilot client +
  the operator account**; M4 is fleet enrolment (former M6). The HBAC + central `sudo` milestone
  (former M4) is **deferred beyond stage 3**, and the LDAPS endpoint + `svc-authentik` bind account
  (former M5) moved to #165 / stage 3. Runbooks: [51](51-freeipa-operator-account.md) (operator account —
  run first) and [49](49-freeipa-pilot-client.md) (disposable pilot client).
- **`allow_all` HBAC posture.** The server was installed with `--no-hbac-allow`; M3 deliberately adds
  the `allow_all` rule and documents it. This is safe while the operator is the
  **only human directory user** — `svc-` workload users are `/sbin/nologin` and cannot log in
  regardless (item 10). Revisit triggers: a second human user, the ADR 44 guest amendment (guests must
  never obtain OS login), or a deny-by-default / central-`sudo` need.
- **Operator authentication (rewritten 2026-11-30; supersedes the cloud-IdP leg).** The operator's
  account (`jarek`) is a **local FreeIPA user** created **manually by admin in the FreeIPA Web UI**
  (runbook 51 §2) — initial setup completes with `admin` alone and **no Ansible code references any
  user account**; the `freeipa_server` role only applies the `allow_all` posture and the 389 LAN
  rule. `mail` = `jarek@example.com`. Admin then sets a **one-time initial password** via the UI
  Reset Password (CLI equivalent `ipa passwd jarek`, a throwaway typed at the prompt, stored nowhere —
  not in Key Vault, not in the repo); the first login forces the operator to **generate a new
  password** (the
  forced kpasswd change), then the **TOTP token `jarek-totp` is enrolled as MFA** (registered once by
  hand
  (`ipa otptoken-add --type=totp --owner=jarek`, no `--key` — FreeIPA generates the seed and shows it once
  as a URI/QR, which is scanned into the operator's **uTrust FIDO2 NFC+** token with the uTrust Key
  Manager; OTP management requires the NFC+ SKU, the plain 905601 is rejected —
  [research 54](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md)). The seed is a clonable
  credential, so it is deliberately **never stored** — not in Key Vault, not in argv, not in the repo;
  it exists only in LDAP and the token. A lost token is re-enrolled with `otptoken-del` + re-add. `kinit jarek` is then
  password + TOTP code and returns a `jarek@LAB.INTERNAL` TGT; over SSH the OTP goes through PAM
  keyboard-interactive (`KbdInteractiveAuthentication yes` in a 50-* sshd drop-in, first-match-wins
  over the `security` role's `no`). Neither the password nor the seed is stored anywhere — the password
  lives only in the operator's head/password manager and the seed only in LDAP and the token.
  **No external IdP is involved** — the 2026-11-28 plan (Entra external IdP via
  `ipa idp-add --provider microsoft`, app registration in the tenant, `example.com` address binding)
  is withdrawn; [research 59](../research/59-entra-id-freeipa-authentik-federation.md) remains as
  analysis for the separate, optional stage-3 Authentik B2B source.
- **Consequences.** Interactive logins depend only on the **IPA guest** being up — password and TOTP
  are both local to the domain; break-glass (ADR 28 fleet key + local admins) is unchanged. The M3
  gate is `kinit jarek` returning a TGT; the SSH outcome is recorded at the pilot.
- **Firewall.** 389/tcp (LDAP, SASL GSSAPI — no credentials in cleartext) is opened **LAN-scoped** for
  client enrolment and SSSD at M3; 636 LDAPS stays open for LDAPS consumers; plaintext HTTP stays
  closed (ADR 34). The choice is recorded in runbook 51 §1.

## References

- [Research 46 — identity and access stack](../research/46-identity-and-access-stack.md) — the analysis behind this decision · [research 41 — Kerberos and machine identity](../research/41-machine-identity-kerberos.md) · [research 44 — OMV as an identity consumer](../research/44-omv-identity-integration.md)
- [Idea 13 — FreeIPA domain controller](../ideas/13-freeipa-domain-controller.md) · [idea 12 — travel workstation](../ideas/12-travel-workstation-arm-linux.md) · [idea 15 — second Proxmox node](../ideas/15-second-proxmox-node.md)
- [ADR 28 — fleet admin account and key](28-fleet-admin-account-and-key.md) · [ADR 37 — `.internal`](37-lan-name-space-internal.md) · [ADR 40 — DNS and proxy on `edge`](40-internal-dns-proxy-edge.md) · [ADR 41 — SSH certificates](41-ssh-certificates-step-ca.md) · [ADR 42 — PKI topology](42-pki-topology-sibling-cas.md)
- [FreeIPA documentation](https://www.freeipa.org/page/Documentation)
