# FreeIPA M3 — Pilot Client + the Operator as a Passwordless User (Entra ID Token Exchange)

> Enrol a **disposable Debian pilot client** (LXC **217 `ipapilot`**, `192.168.2.217` on `pve1`, FQDN
> **`ipapilot.lab.internal`**) via OTP, and make the operator a **passwordless** FreeIPA user whose
> authentication is an **Entra ID external IdP** device-flow token exchange. Decision:
> [ADR 43](../decisions/43-freeipa-domain-realm.md) (amended 2026-11-28 — cloud-IdP leg and the
> `allow_all` HBAC posture; see the amendment); tracker:
> [issue #164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) M3; plan:
> [plan 01](../plans/01-identity-and-access-stack.md) stage 2. Analysis:
> [research 59](../research/59-entra-id-freeipa-authentik-federation.md) (the Authentik-side federation
> thread — the FreeIPA leg lands here).
>
> ⚠ **M3 only.** HBAC rules and central `sudo` are **deferred beyond stage 3** — the `allow_all`
> posture is created here and documented (§10), which is safe while `jarek` is the only human
> directory user (`svc-` workload users are `/sbin/nologin` and cannot log in regardless). The LDAPS
> endpoint + `svc-authentik` bind account moved to **#165**. M2 (backup + rehearsed restore,
> [runbook 48](48-freeipa-backup-restore.md)) is a **hard gate and is done** (2026-11-28).
>
> ⚠ **Execution note.** Author on the feature branch; **run only after CR**. The app registration and
> its secrets are **automated** ([§2](#2-provision-the-app-registration-and-secrets) — Bicep + a
> PowerShell wrapper), as are the Ansible steps, which run with the `automation` certificate from a LAN
> workstation on `192.168.2.0/24`. Only the LXC creation and the first device-flow login stay manual.
> The tenant ID, app client ID and client secret live **only in Key Vault** — this public repo carries
> the secret *names* only. The operator address (`jarek@bagnicki.net`) is public on the owner's GitHub
> profile and is named openly, same standing as the git authorship name.

## Why

ADR 43's rollout order is server → rehearsed restore → **one disposable client** → the rest of the
fleet. M3 proves the two things nothing else can prove before the fleet joins: (1) a Linux client
enrols and gets SSSD logins against `LAB.INTERNAL`, and (2) the operator can authenticate **without a
password** by exchanging an Entra ID token — `ipa idp-add --provider entra`, `ipa user-mod jarek
--idp-user-id …`, SSSD's `idp` pre-authentication (device flow), so `kinit jarek` completes at Entra
and returns a `jarek@LAB.INTERNAL` TGT. Entra is **never a source of truth** — nothing is provisioned
from it; the `mail` attribute is only the human-readable link to the account.

## What changes

- **LXC 217 `ipapilot`** on `pve1` — Debian 13 (trixie) template, unprivileged, `.217` in the `21x`
  guest block (`.216` is retired and **not** reused — the ID *is* the address, [ADR 31](../decisions/31-static-address-scheme.md)),
  FQDN `ipapilot.lab.internal`, disposable — destroyed in §11 after the proof.
- **Technitium** — `ipapilot.lab.internal` A record + `.217` PTR (declared in the `technitium` role
  defaults, applied by `playbook-technitium.yml`).
- **The `ipa` server** — via the `freeipa_idp` role (`freeipa-idp-playbook.yml`): the `allow_all` HBAC
  rule with explicit all-categories (posture recorded in §10), the `jarek` user **without a password**
  (`mail` = `jarek@bagnicki.net`, public on the owner's GitHub profile), the `entra` external IdP
  (`ipa idp-add entra --provider microsoft --org <tenant-id> --client-id <app-id> --secret <AKV>` —
  confidential client, no public flows), the binding (`--idp-user-id jarek@bagnicki.net --idp entra` —
  the microsoft template matches the userinfo **email** claim), and a **LAN-scoped 389/tcp** firewall
  rule for client enrolment (§7 records the choice).
- **The pilot client** — via the shared `ipa_client` role (`freeipa-client-playbook.yml`, inventory
  group `[ipaclients]`): OTP enrolment (`ipa-client-install --unattended --password=<OTP>`, OTP from
  `ipa host-add --random`, stored per host in AKV), `sssd-idp` installed, `sssd` + `oddjobd`
  enabled, marker-verified and idempotent.
- **Key Vault** — `entra-idp-tenant-id`, `entra-idp-client-id`, `entra-idp-client-secret`
  (confidential client) written by `bicep/Deploy-HomelabFreeIpaIdpApp.ps1` (§2), and per-host
  `freeipa-client-otp-<host>` written in §6.

## Prerequisites

- [x] M1 + M2 complete — server on VM 250, restore drill passed ([runbooks 41](41-deploy-freeipa-server.md), [48](48-freeipa-backup-restore.md)).
- [x] `pve1` has room for a small LXC (~512 MB / 8 GB — check `free -m`, `pvesm status`); CT 217 and `.217` are free.
- [x] Debian 13 template on `pve1` (`pveam available --section system | grep debian-13`; download if missing, [runbook 33](33-deploy-victorialogs.md) §1).
- [ ] Entra app registration + the three `entra-idp-*` secrets — **automated**, runs on the
      controller ([§2](#2-provision-the-app-registration-and-secrets)).
- [x] Controller has `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`, `AZURE_TENANT_ID` and the Ansible collections (`requirements.yml`).
- [x] `automation` certificate in `ssh-agent`; `ansible-lint` available; Technitium reachable.

### Verification — 2026-11-30

> **Verified 2026-11-30 — 11 of 13 checks pass; M3 is blocked on the §2 Entra app registration.**
> Everything verifiable without executing §2–§7 is green, **including the M1 external-CA gate** the
> workload README treats as a precondition. The two open rows are the manual app registration and the
> secrets that depend on it, so **the first unblocked action is §2**.

| Prerequisite | Evidence |
|---|---|
| M1 — server on VM 250 | ✅ `ipa.internal` (AlmaLinux 9.8), IPA 4.13.4; `ipa`, `dirsrv@LAB-INTERNAL`, `krb5kdc`, `kadmin`, `httpd`, `pki-tomcatd@pki-tomcat` all `active`; realm `LAB.INTERNAL`, domain `lab.internal` |
| M1 — external CA (the re-parent gate) | ✅ `caSigningCert cert-pki-ca` issuer = **`CN=Homelab Internal CA`**; the NSS store carries `Homelab Internal CA` at `CT,C,C`; `/etc/ipa/ca.crt` = the fleet root. The `selfsigned` interim was **not** used ([runbook 41](41-deploy-freeipa-server.md) §11), so there is nothing to re-parent |
| M2 — backup + restore drill | ✅ vzdump job `250 → local`, `keep-daily=7`, `enabled=1`; three artefacts on `pve2`, the **2026-11-28 11:56 sentinel `protected=1`** ([runbook 48](48-freeipa-backup-restore.md) §4) |
| `pve1` capacity | ✅ 7.6 GB RAM, 4.7 GB available, swap idle; `local-lvm` 62 GB free of 72 |
| CT 217 + `.217` free | ✅ `pct list` = 214 `vtstack`, 215 `ca` only; `192.168.2.217` does not answer a ping |
| Debian 13 template | ✅ `local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst` (123.93 MB) |
| `pve1` clock | ✅ chrony synchronised, stratum 3 |
| Technitium | ✅ answering on `:53`; API is **loopback-only** (`127.0.0.1:5380` on `edge`) — reach it over SSH, not from a workstation |
| DNS records (already applied) | ✅ A `ipapilot.lab.internal` → `.217`; PTR `.217` → `ipapilot.lab.internal.`; SRV `_kerberos._tcp` → `0 100 88 ipa.internal.`, `_ldap._tcp` → `0 100 389 ipa.internal.` |
| Controller | ✅ `ansible-core` 2.22.0, `ansible-lint` 26.11.0, `azure.azcollection` 1.19.0, `community.general` 14.0.1, `ansible.posix` 2.2.2; `ipa_client`, `common`, `technitium`, `freeipa_idp` lint clean at the `production` profile |
| Certificate + reachability | ✅ `agent-ai` in `ssh-agent`; `edge`, `pve1`, `ipa` all reachable from the dev container |
| **Entra app registration (§2)** | ❌ **not done** — the tenant (`b48c71d0-…`) holds 13 app registrations, none for FreeIPA/IPA; the confidential client does not exist yet. Now **automated**: `bicep/entra/freeipa-idp.bicep` + `bicep/Deploy-HomelabFreeIpaIdpApp.ps1` |
| **AKV IdP secrets** | ❌ **absent** — `entra-idp-tenant-id`, `entra-idp-client-id`, `entra-idp-client-secret` all missing; the deployment script writes all three in the same run as the registration |

M3 server pre-state is exactly as designed (probed with `kinit admin` from AKV): `0 HBAC rules
matched`, `0 Identity Provider references`, `0 users` for `jarek`, `0 hosts` for
`ipapilot.lab.internal`, and only the **636** LAN rich rule — **no 389**, which §5 adds. The
`freeipa-client-otp-ipapilot` secret is also absent, and **correctly so**: it is created in §6 after
`ipa host-add --random`, not here.

---

## 1. Preflight on `pve1`

```sh
ssh fleetadm@192.168.2.201 'sudo -i'
free -m
pct list
pvesm status
pveam available --section system | grep debian-13
chronyc tracking
```

- CT 217 must not exist; `.217` must be free. The pilot is small (1 vCPU / 512 MB / 8 GB) — `pve1`
  carries the HA guests later, so the pilot is deliberately tiny and disposable.
- chrony on `pve1` must be synchronised — Kerberos tolerates ~5 min of skew, and the *client* pins
  its own chrony in §4.

## 2. Provision the app registration and secrets

```powershell
.\bicep\Deploy-HomelabFreeIpaIdpApp.ps1
```

One run does the whole of §2 — no portal clicks:

1. `bicep/entra/freeipa-idp.bicep` is deployed **tenant-scoped** (`New-AzTenantDeployment`, an app
   registration is a directory object, not an Azure resource) and creates the registration. The
   template is declarative, so re-running it reconciles rather than duplicates.
2. The script mints the **client secret** and writes it straight to `homelab-bysxdb-kv` — the Graph
   schema exposes no writable `secretText`, so a secret *cannot* be minted from Bicep; the JSON
   would carry it, the deployment log would echo it, and it would live in deployment history.
3. `entra-idp-tenant-id`, `entra-idp-client-id`, `entra-idp-client-secret` are all written in the
   same run. The secret is never printed and never leaves Key Vault.

| Property | Value | Why |
|---|---|---|
| `signInAudience` | `AzureADMyOrg` | *this organizational directory only* |
| `isFallbackPublicClient` | `false` | confidential client — no public client flows (owner decision 2026-11-28) |
| redirect URIs | none | device flow has no redirect |
| API permissions | Graph `openid`, `email`, `profile` (delegated) | what the FreeIPA `microsoft` IdP template requests |

The OAuth2 **device authorization grant** (RFC 8628) that `ipa idp-add --provider microsoft` drives
server-side (`ipa-otpd` → `oidc_child`) works with a confidential client: the devicecode endpoint
takes the `client_id`, the token request authenticates with the secret.

> **Rotation** — re-run the script. It mints a new secret, updates Key Vault, then prunes the
> superseded registration credentials, so no orphaned secret is left in the tenant. Expiry defaults to
> 24 months (`-SecretLifetimeMonths`); Key Vault tracks it, and `ipa idp-mod entra --secret …` is the
> only consumer that needs refreshed.

> **The operator account needs no Object ID.** The microsoft IdP template binds on the userinfo
> **`email`** claim (scope `openid email`), so the binding value is `jarek@bagnicki.net` — public on
> the owner's GitHub profile, named openly here.

## 3. Create the pilot LXC 217 on `pve1`

On `pve1` (`sudo -i`), following [runbook 33](33-deploy-victorialogs.md) §1–§2:

```sh
pveam update
pveam download local debian-13-standard_<version>_amd64.tar.zst   # if not already present

pct create 217 local:vztmpl/debian-13-standard_<version>_amd64.tar.zst \
  --hostname ipapilot --unprivileged 1 \
  --cores 1 --memory 512 --swap 512 \
  --rootfs local-lvm:8 \
  --net0 name=eth0,bridge=vmbr0,ip=192.168.2.217/24,gw=192.168.2.1 \
  --onboot 1
pct start 217
```

- The OS hostname stays the **short** `ipapilot` (the `common` role sets it from the inventory
  name). The FQDN `ipapilot.lab.internal` comes from the `/etc/hosts` mapping: `common_fqdn` in
  `host_vars/ipapilot.yml` makes `common` write `127.0.1.1 ipapilot.lab.internal ipapilot`, so
  `hostname -f` returns the FQDN while `hostname` stays short. FreeIPA's installer requires
  `hostname -f` to be a fully qualified name in the IPA domain, and the `ipa_client` role asserts
  `ansible_fqdn == ipapilot.lab.internal`. (The resolv.conf search domain stays `internal`
  fleet-wide — the pilot is an LXC and PVE rewrites its resolv.conf from the host — so the hosts
  mapping plus the Technitium A record is the deterministic FQDN path.)
- `pct start` writes the host's resolvers into the container; `common` pins the Technitium resolver
  durably in §4 (ADR 40 / #174).

Bootstrap `fleetadm` (key-only, NOPASSWD sudo) exactly as runbook 33 §2 — from
`ansible/roles/common/files/ssh/fleetadm.pub` — then verify with the break-glass fleet key (certificate
SSH arrives with §4's `ca_trust`):

```sh
pct exec 217 -- bash -c 'id -u fleetadm && sudo -n whoami'
```

## 4. Base playbook + DNS records

```powershell
chmod 755 /workspaces/Homelab /workspaces/Homelab/ansible   # dev container only
ansible-playbook ansible/playbooks/playbook-ipapilot.yml --diff
ansible-playbook ansible/playbooks/playbook-technitium.yml --diff
```

`playbook-ipapilot.yml` applies the standard Debian base (`common`, `ca_trust`, `security`, `netdata`,
`fluentbit`) — after it, certificate SSH works and the break-glass key can be dropped. The
`technitium` role defaults already carry the `ipapilot.lab.internal` A record and the `.217` PTR.

Verify from a LAN client — **query Technitium directly**, never `getent hosts` (the `myhostname` NSS
module answers with a link-local address):

```sh
dig @192.168.2.240 ipapilot.lab.internal +short          # 192.168.2.217
dig @192.168.2.240 -x 192.168.2.217 +short               # ipapilot.lab.internal.
dig @192.168.2.240 _kerberos._tcp.lab.internal SRV +short  # 0 100 88 ipa.internal.
dig @192.168.2.240 _ldap._tcp.lab.internal SRV +short      # 0 100 389 ipa.internal.
ssh fleetadm@192.168.2.217 'hostname; hostname -f; chronyc tracking'   # via certificate now
# hostname    -> ipapilot            (short, as created)
# hostname -f -> ipapilot.lab.internal  (via the /etc/hosts FQDN mapping)
```

## 5. Server-side M3: `allow_all`, the operator user, the Entra IdP

```powershell
ansible-playbook ansible/workloads/freeipa/freeipa-idp-playbook.yml --diff
```

The `freeipa_idp` role (all steps guarded/idempotent, secrets from AKV with `no_log`):

1. `ipa hbacrule-add allow_all --usercat=all --hostcat=all --servicecat=all --desc=…` (the installer
   ran `--no-hbac-allow`, so no rule exists yet; explicit categories make the posture self-documenting).
2. `ipa user-add jarek --first=… --last=… --shell=/bin/bash --email=jarek@bagnicki.net` — **no password**.
3. `ipa idp-add entra --provider microsoft --org <tenant-id> --client-id <app-id> --secret <AKV>`
   (confidential client; `--provider` enum is `google, github, microsoft, okta, keycloak`).
4. `ipa user-mod jarek --idp-user-id jarek@bagnicki.net --idp entra` — the microsoft template binds on
   the userinfo **email** claim, and `--idp` sets the IdP reference (`ipaIdpConfigLink`); both are needed.
5. firewalld rich rule: **389/tcp from `192.168.2.0/24`** (permanent + immediate).

Verify on the guest:

```sh
ssh fleetadm@192.168.2.250 'sudo -i'
kinit admin            # password from AKV, over stdin
ipa idp-show entra
ipa user-show jarek --all | grep -Ei 'mail|idp'   # mail + ipaIdpSub/ipaIdpConfigLink
ipa hbacrule-find      # allow_all with User/Host/Service category: all
firewall-cmd --list-all | grep 389
```

## 6. Host one-time password

On the `ipa` guest:

```sh
ipa host-add ipapilot.lab.internal --random --desc="M3 pilot, disposable (runbook 49)"
# copy the printed "Random password" — never into the repo, never into a ticket
```

Store the OTP in Key Vault (one-liner, never overwritten by the secrets script):

```powershell
$otp = Read-Host -AsSecureString "One-time password for ipapilot"
Set-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name freeipa-client-otp-ipapilot -SecretValue $otp
```

The OTP is single-use and short-lived; the `ipa_client` role fetches it from this secret at enrolment
time and runs the join with `no_log`.

## 7. Enrol the pilot — firewall choice recorded

```powershell
ansible-playbook ansible/workloads/freeipa/freeipa-client-playbook.yml --diff
```

The `ipa_client` role runs:

```sh
ipa-client-install --unattended --password=<OTP> \
  --server=ipa.internal --domain=lab.internal --realm=LAB.INTERNAL \
  --mkhomedir --no-ntp --no-dns-sshfp
```

and touches its own marker `/etc/ipa/.homelab-client-enrolled` only after the installer exits 0 —
`/etc/ipa/default.conf` is created early by the installer and is **not** a safe "enrolled" flag.
**If the join fails midway, run `ipa-client-install --uninstall` before retrying**; the next run
otherwise re-enters a half-joined host.

**Firewall choice, recorded:** enrolment and steady-state SSSD use **LDAP 389** (SASL GSSAPI — no
credentials in cleartext; ADR 34 governs plaintext *HTTP*, and 389 carries no plaintext auth), opened
**LAN-scoped** in §5. **636 LDAPS stays open** from M1 for LDAPS consumers (Authentik in #165). Port 80
stays closed. SSHFP stays unmanaged — `dig @192.168.2.240 ipapilot.lab.internal SSHFP +short` is empty;
the fleet host-trust path remains step-ca certificates.

Verify on the client:

```sh
ssh fleetadm@192.168.2.217 'sudo -i'
cat /etc/ipa/default.conf | head
systemctl is-active sssd
getent ahostsv4 ipa.internal
ipa host-show ipapilot.lab.internal        # host object with the keytab
ls -l /etc/krb5.keytab
```

> **The host keytab is not how Ansible authenticates.** Automation stays on the `automation`
> certificate via `TrustedUserCAKeys` + `AuthorizedPrincipalsFile` (#161); keytabs are for
> Kerberos-aware services and file protocols only.

## 8. The proof: `kinit jarek` via the Entra device flow

On the pilot client:

```sh
kinit jarek
# → "To authenticate, please visit https://microsoft.com/devicelogin ..." — complete the device
#   flow in a browser with the operator's Entra account, then the TGT is issued:
klist    # Default principal: jarek@LAB.INTERNAL
sssctl user-checks jarek
getent passwd jarek
```

Expected: the device flow at Entra completes, `kinit` returns a `jarek@LAB.INTERNAL` TGT, and SSSD
resolves the user. **Known upstream risk — SSSD #8308:** SSH PAM through the IdP provider
(`pam_sss` → `oidc_child` token parsing) can fail even when `kinit` works, on SSSD versions before
the 2.13-era fix (Debian 13 ships 2.10.x). Test SSH from a LAN workstation:

```sh
ssh jarek@192.168.2.217    # from the workstation; completes the device flow again
```

- If SSH succeeds: both paths proven.
- If SSH fails while `kinit` works (**expected possible outcome on SSSD 2.10**): record it —
  console/`kinit` passes, SSH falls back to the fleet certificate path until the SSSD fix lands; this
  is exactly why M3 is a pilot. Either way the M3 gate is `kinit jarek` returning a TGT.

## 9. Client-side DNS and time asserts

```sh
ssh fleetadm@192.168.2.217 'chronyc tracking; dig @192.168.2.240 _kerberos._tcp.lab.internal SRV +short'
```

A missing SRV record presents as a **wrong password**, not a DNS error — assert with `dig` against
Technitium, never `getent`. chrony must be synchronised before enrolment (it was pinned in §4).

## 10. Record the `allow_all` HBAC posture

- `ipa hbacrule-find` shows exactly one rule, `allow_all`, with the deferral description — installed
  with `--no-hbac-allow` at M1 and added deliberately at M3.
- Safe while `jarek` is the only human directory user; `svc-` workload users are `/sbin/nologin`.
- **Revisit triggers** (recorded in the ADR 43 amendment of 2026-11-28): a second human user, the ADR
  44 guest amendment (guests must never obtain OS login), or a deny-by-default / central-`sudo` need.
- The ADR 43 amendment also records the **cloud-IdP leg**: interactive logins now depend on Entra
  reachability; break-glass (fleet key + local admins) is unchanged.

## 11. Teardown (disposable pilot)

After §8–§10 pass:

```sh
# on pve1
pct stop 217 && pct destroy 217
# on the ipa guest — remove the host object and its keytab material
ipa host-del ipapilot.lab.internal
# delete the OTP secret (single-use, but clean up anyway)
```

```powershell
Remove-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name freeipa-client-otp-ipapilot -Force
```

Also remove the Technitium A/PTR for `.217` through the API by hand (the role only **adds** records —
runbook 41 §4 finding) and revert the two `technitium` default lines.

**Repo-side teardown** (in the M3-execution commit): remove the `ipapilot` line from
`ansible/inventory.ini`, delete `ansible/host_vars/ipapilot.yml` and
`ansible/playbooks/playbook-ipapilot.yml`. Those three are **host-scoped** and die with the guest.
What stays is the **group-scoped** recipe M4 reuses: `freeipa-client-playbook.yml` (`[ipaclients]`),
the `ipa_client` role, and `freeipa-idp-playbook.yml` / `freeipa_idp` on the server.

## Verification checklist

- [ ] LXC 217 `ipapilot.lab.internal` created on `pve1`, base playbook green, certificate SSH works
- [ ] `dig` A/PTR/SRV correct against Technitium (never `getent hosts`)
- [ ] `bicep/Deploy-HomelabFreeIpaIdpApp.ps1` green — app registration `AzureADMyOrg`, `isFallbackPublicClient=false`, Graph `openid`/`email`/`profile` delegated; three `entra-idp-*` secrets in `homelab-bysxdb-kv`; secret **never** printed or in the template; OTP in `freeipa-client-otp-ipapilot`; operator address `jarek@bagnicki.net` public, no secret needed
- [ ] `freeipa-idp-playbook.yml` green: `allow_all` (all categories), `jarek` without password, `entra` IdP via `--provider microsoft`, binding `--idp-user-id jarek@bagnicki.net --idp entra`, 389 LAN rule
- [ ] `freeipa-client-playbook.yml` green: host object + keytab, `sssd` active, `--no-dns-sshfp` (SSHFP empty)
- [ ] `kinit jarek` completes the Entra device flow and returns `jarek@LAB.INTERNAL` (M3 gate)
- [ ] SSH PAM result recorded (SSSD #8308: pass, or fallback documented)
- [ ] Ansible still authenticates by certificate — keytab not used for playbook transport
- [ ] `allow_all` posture + cloud-IdP leg recorded (ADR 43 amendment); HBAC/sudo deferral noted
- [ ] Pilot torn down (§11): guest, host object, OTP secret, DNS records, and the host-scoped repo files (`inventory.ini` line, `host_vars/ipapilot.yml`, `playbook-ipapilot.yml`); the `[ipaclients]` group + `ipa_client` role stay for M4

## References

- [ADR 43](../decisions/43-freeipa-domain-realm.md) (amended 2026-11-28) · [ADR 42](../decisions/42-pki-topology-sibling-cas.md) · [ADR 34](../decisions/34-lan-tls-only.md) · [ADR 31](../decisions/31-static-address-scheme.md)
- [Plan 01](../plans/01-identity-and-access-stack.md) stage 2 · [research 59](../research/59-entra-id-freeipa-authentik-federation.md)
- [Runbook 41](41-deploy-freeipa-server.md) (M1) · [runbook 48](48-freeipa-backup-restore.md) (M2) · [runbook 33](33-deploy-victorialogs.md) (LXC pattern)
- [FreeIPA external IdP docs](https://freeipa.readthedocs.io/en/latest/workshop/12-external-idp-support.html) · [SSSD issue #8308](https://github.com/SSSD/sssd/issues/8308)
