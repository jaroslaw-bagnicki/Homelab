# FreeIPA M3 — Pilot Client + the Operator as a Local User with TOTP (uTrust Token)

> Enrol a **disposable Debian pilot client** (LXC **217 `ipapilot`**, `192.168.2.217` on `pve1`, FQDN
> **`ipapilot.lab.internal`**) via OTP, and create the operator as a **local FreeIPA user
> `jarek@lab.internal`** whose login is **password + TOTP**, the token registered on the uTrust FIDO2
> NFC+** hardware token. Decision: [ADR 43](../decisions/43-freeipa-domain-realm.md) (amended 2026-11-28,
> rewritten 2026-11-30 — the cloud-IdP leg is withdrawn, see the amendment); tracker:
> [issue #164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) M3; plan:
> [plan 01](../plans/01-identity-and-access-stack.md) stage 2. Token analysis:
> [research 54](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md).
>
> ⚠ **Rescope 2026-11-30 (owner decision).** The 2026-11-28 plan to make the operator passwordless via an
> **Entra ID external IdP** (app registration + `bagnicki.net` address binding) is **withdrawn** — no app
> registration, no external domain, no external reachability dependency. The operator is a local
> directory user with MFA held on the uTrust token. [Research 59](../research/59-entra-id-freeipa-authentik-federation.md)
> stays as analysis for the separate, optional stage-3 Authentik B2B source.
>
> ⚠ **M3 only.** HBAC rules and central `sudo` are **deferred beyond stage 3** — the `allow_all`
> posture is created here and documented (§10), which is safe while `jarek` is the only human
> directory user (`svc-` workload users are `/sbin/nologin` and cannot log in regardless). The LDAPS
> endpoint + `svc-authentik` bind account moved to **#165**. M2 (backup + rehearsed restore,
> [runbook 48](48-freeipa-backup-restore.md)) is a **hard gate and is done** (2026-11-28).
>
> ⚠ **Execution note.** Author on the feature branch; **run only after CR**. The Ansible steps run with
> the `automation` certificate from a LAN workstation on `192.168.2.0/24`. The LXC creation, the token
> programming (uTrust Key Manager + NFC reader) and the first login stay manual. Neither the operator
> password nor the TOTP seed is stored anywhere — both are set once by hand in §5 and live only in your
> head/password manager and the token.

## Why

ADR 43's rollout order is server → rehearsed restore → **one disposable client** → the rest of the
fleet. M3 proves the two things nothing else can prove before the fleet joins: (1) a Linux client
enrols and gets SSSD logins against `LAB.INTERNAL`, and (2) the operator can authenticate to the domain
**with a second factor, entirely inside the lab** — `kinit jarek` asks for the password and then the TOTP
code, and returns a `jarek@LAB.INTERNAL` TGT. No external IdP is involved, so a login depends only on the
IPA guest being up; break-glass (fleet key + local admins) is unchanged.

## What changes

- **LXC 217 `ipapilot`** on `pve1` — Debian 13 (trixie) template, unprivileged, `.217` in the `21x`
  guest block (`.216` is retired and **not** reused — the ID *is* the address, [ADR 31](../decisions/31-static-address-scheme.md)),
  FQDN `ipapilot.lab.internal`, disposable — destroyed in §11 after the proof.
- **Technitium** — `ipapilot.lab.internal` A record + `.217` PTR (declared in the `technitium` role
  defaults, applied by `playbook-technitium.yml`).
- **The `ipa` server** — via the `freeipa_operator` role (`freeipa-operator-playbook.yml`): the
  `allow_all` HBAC rule with explicit all-categories (posture recorded in §10), the `jarek` user
  (`mail` = `jarek@lab.internal`) created without a password and then given an **admin-set password**
  created **without a password** — the password is set once by hand in §5 and stored nowhere), and a
  **LAN-scoped 389/tcp** firewall rule for client
  enrolment (§7 records the choice). The **TOTP token** `jarek-totp` is registered once by hand in §5 —
  FreeIPA generates the seed and shows it once as a URI/QR; the seed is never stored in Key Vault, in
  argv, or in this repo.
- **The pilot client** — via the shared `ipa_client` role (`freeipa-client-playbook.yml`, inventory
  group `[ipaclients]`): OTP enrolment (`ipa-client-install --unattended --password=<OTP>`, OTP from
  `ipa host-add --random`, stored per host in AKV), a `50-ipaclient-otp.conf` sshd drop-in setting
  `KbdInteractiveAuthentication yes` (first-match-wins over the `security` role's `no` in its 99-*
  file — SSH logins with OTP go through PAM keyboard-interactive), `sssd` enabled, marker-verified and
  idempotent.
- **Key Vault** — only the per-host `freeipa-client-otp-<host>` written in §6 (plus the M1 install
  secrets from runbook 41). No operator password or TOTP seed is ever stored there.

## Prerequisites

- [x] M1 + M2 complete — server on VM 250, restore drill passed ([runbooks 41](41-deploy-freeipa-server.md), [48](48-freeipa-backup-restore.md)).
- [x] `pve1` has room for a small LXC (~512 MB / 8 GB — check `free -m`, `pvesm status`); CT 217 and `.217` are free.
- [x] Debian 13 template on `pve1` (`pveam available --section system | grep debian-13`; download if missing, [runbook 33](33-deploy-victorialogs.md) §1).
- [ ] The operator present with a password of their choosing for the one-time `ipa passwd jarek` in
      §5 — typed by hand, stored nowhere (their own password manager if anywhere).
- [ ] A **uTrust FIDO2 NFC+** token plus a Windows workstation with an NFC reader and the uTrust Key
      Manager — used once in §5 to scan the registration URI; OTP management needs the **NFC+** SKU, the
      plain 905601 is rejected ([research 54](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md)).
- [x] Controller has `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`, `AZURE_TENANT_ID` and the Ansible collections (`requirements.yml`).
- [x] `automation` certificate in `ssh-agent`; `ansible-lint` available; Technitium reachable.

### Verification — 2026-11-30 (pre-rescope state)

> **Verified 2026-11-30, before the rescope.** Everything verifiable without executing §2–§7 is green,
> **including the M1 external-CA gate** the workload README treats as a precondition.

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
| Controller | ✅ `ansible-core` 2.22.0, `ansible-lint` 26.11.0, `azure.azcollection` 1.19.0, `community.general` 14.0.1, `ansible.posix` 2.2.2; `ipa_client`, `common`, `technitium`, `freeipa_operator` lint clean at the `production` profile |
| Certificate + reachability | ✅ `agent-ai` in `ssh-agent`; `edge`, `pve1`, `ipa` all reachable from the dev container |

M3 server pre-state is exactly as designed (probed with `kinit admin` from AKV): `0 HBAC rules
matched`, `0 users` for `jarek`, `0 OTP tokens`, `0 hosts` for `ipapilot.lab.internal`, and only the
**636** LAN rich rule — **no 389**, which §5 adds. The `freeipa-client-otp-ipapilot` secret is also
absent, and **correctly so**: it is created in §6 after `ipa host-add --random`, not here.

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

## 2. Secrets: nothing new to provision for M3

`scripts/New-HomelabFreeIpaPasswords.ps1` covers only the M1 install secrets
(`freeipa-directory-manager-password`, `freeipa-admin-password`) and does not need to run for M3 —
no M3 value is ever written to Key Vault (the only M3 secret is the per-host enrolment OTP in §6).
The operator's credentials are **not provisioned at all**: the one-time initial password is typed by
hand at `ipa passwd jarek` in §5, and the TOTP seed is generated by FreeIPA once in §8 — neither
touches Key Vault, Ansible, argv, or this repo.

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
- `pct create` warns `Systemd 257 detected` on a Debian 13 unprivileged guest — set the fleet's
  `features: nesting=1` afterwards (`pct set 217 --features nesting=1`), which is what 214 and 215
  carry. Executed that way 2026-12-13.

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

> ⚠ **Blocked 2026-12-13 at the `security` signing task — the CA host policy predates the pilot.**
> The run failed with `The request was forbidden by the certificate authority: dns name "ipapilot" not
> allowed`. The CA's live `authority.policy.ssh.host.allow` is generated from `step_ca_ssh_hosts`
> (`groups['all']` minus `cloudlab`) and was last written while `.216` was still a guest: it carries
> `ca, edge, ipa, lab, nas, pve1, pve2, vtstack` and `.200–.215/.240`, so it has **no `ipapilot` and no
> `.217`**. The missing prerequisite is therefore a CA policy refresh — certificate SSH on a new host
> needs the host in the allow-list, not just `ca_trust` on the guest.
>
> State left behind: LXC 217 exists and is running, `common` and `ca_trust` are applied, `security` is
> applied **up to** the signature, `step ca health` from the controller returns `ok`, and `netdata` /
> `fluentbit` have **not** run — the guest is part-configured and must not be enrolled against (§6–§7)
> until §4 completes. (An earlier attempt failed the same guard once and passed on re-run; runs are
> re-run to converge because a single call can outlive the tool timeout.)
>
> Remediation, owner's call: re-run `ansible/workloads/step-ca/step-ca-playbook.yml --diff` to rewrite
> the policy from the current inventory — it adds `ipapilot`/`.217` and drops the retired `.216`, and
> restarts the CA with existing certificates unaffected — then re-run §4 here. The alternative is to
> skip the pilot's host certificate (`security_ssh_issue_require_controller=false` for this host) and
> keep the pilot on the break-glass fleet key.
>
> Controller note for agent sessions: `pwsh` needs `DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1` (no ICU in
> the dev container), and `AZURE_*` must be exported in the same shell as `ansible-playbook` — `ca_trust`
> and `security` assert the controller principal before doing anything.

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

## 5. Server-side M3: `allow_all`, the operator user with password + TOTP

```powershell
ansible-playbook ansible/workloads/freeipa/freeipa-operator-playbook.yml --diff
```

The `freeipa_operator` role (all steps guarded/idempotent, secrets from AKV with `no_log`):

1. `ipa hbacrule-add allow_all --usercat=all --hostcat=all --servicecat=all --desc=…` (the installer
   ran `--no-hbac-allow`, so no rule exists yet; explicit categories make the posture self-documenting).
2. `ipa user-add jarek --first=… --last=… --shell=/bin/bash --email=jarek@lab.internal` — **no password
   at add time**.
3. firewalld rich rule: **389/tcp from `192.168.2.0/24`** (permanent + immediate).

**Then, once by hand on the IPA guest** — set a **one-time initial password** for the operator.
Nothing is stored anywhere (not in Key Vault, not in argv, not in Ansible output, not in this repo):

```sh
ssh fleetadm@192.168.2.250 'sudo -i'
kinit admin            # admin password from AKV, over stdin
ipa passwd jarek       # type a THROWAWAY one-time password (twice if a confirmation prompt appears)
```

An admin-set password is a *reset*, so the **first login forces a change**: §8 step 1 is the operator
generating and entering their real password there. The one-time password is used exactly once and then
ceases to exist — it is replaced at first login and stored nowhere. (The TOTP token is enrolled at
first login too — §8 step 2.)

Verify on the guest:

```sh
ssh fleetadm@192.168.2.250 'sudo -i'
kinit admin            # password from AKV, over stdin
ipa user-show jarek --all | grep -Ei 'mail|password'   # mail + Password: True
ipa user-find | grep 'User login'                        # admin + jarek only
ipa otptoken-show jarek-totp                            # type totp, owner jarek (seed shown only at add)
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

It also deploys `/etc/ssh/sshd_config.d/50-ipaclient-otp.conf` with
`KbdInteractiveAuthentication yes` and restarts sshd. sshd_config.d is **first-match-wins**, and the
`security` role's `99-homelab-hardening.conf` sets `no` — the 50-* file sorts first, so keyboard-
interactive (the PAM path OTP logins use over SSH) is enabled while password auth stays off. Verify:

```sh
sshd -T | grep -i kbdinteractive   # kbdinteractiveauthentication yes
```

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

## 8. First login: new password, then MFA enrolment — and the proof

The intended first-login flow is two prompts, in this order: **(1) generate a new password**, **(2) set
up the token as MFA**. On the pilot client:

```sh
kinit jarek
# 1. password prompt -> the ONE-TIME password from §5
#    then "Password expired. You must change it now." — kpasswd asks for the NEW password:
#    generate it now (e.g. openssl rand -base64 24 on your workstation), enter it twice,
#    keep it in your own password manager — never in Key Vault or the repo
```

That completes step 1 — the forced change replaces the one-time password (realm history size is 0, so
the throwaway value is never reusable). Note `kinit` itself cannot prompt for a token; step 2 is the
immediate next action:

```sh
# on the IPA guest — enrol the TOTP token (admin ticket):
ssh fleetadm@192.168.2.250 'sudo -i'
kinit admin
ipa otptoken-add jarek-totp --type=totp --owner=jarek
# FreeIPA prints the token's URI/QR (otpauth://totp/...) — copy it NOW, it is shown only once
```

On the Windows workstation with the NFC reader, scan/paste that URI into the **uTrust Key Manager**
OATH-TOTP slot (SHA1, 6 digits, 30 s) of the **uTrust FIDO2 NFC+** token (NFC+ SKU required — the plain
905601 is rejected, research 54). The seed is generated by FreeIPA and shown once: it is never stored
in Key Vault, argv, Ansible output, or this repo — it exists only in LDAP and the token. Lost token =
`ipa otptoken-del jarek-totp` + re-run this step.

Now the M3 gate — `kinit` with the new password + TOTP:

```sh
kinit jarek
# password prompt -> your NEW password; OTP prompt -> the current 6-digit code from the uTrust token
klist    # Default principal: jarek@LAB.INTERNAL
sssctl user-checks jarek
getent passwd jarek
```

Expected: the TOTP prompt appears after the password, the token's code is accepted, and `kinit`
returns a `jarek@LAB.INTERNAL` TGT. That is the **M3 gate**. Then test SSH from a LAN workstation —
OTP over SSH uses keyboard-interactive, enabled by the §7 drop-in:

```sh
ssh jarek@192.168.2.217    # new password + OTP at the PAM prompts
```

- If SSH succeeds: both paths proven — console/`kinit` and SSH PAM with OTP.
- If SSH fails while `kinit` works: record it. `kinit` is the gate; the SSH path goes through
  `pam_sss` + keyboard-interactive, so a failure there is a PAM/sshd_config issue on the client, not an
  authentication failure at the KDC. Either way, `kinit jarek` returning a TGT closes M3.

## 9. Client-side DNS and time asserts

```sh
ssh fleetadm@192.168.2.217 'chronyc tracking; dig @192.168.2.240 _kerberos._tcp.lab.internal SRV +short'
```

A missing SRV record presents as a **wrong password**, not a DNS error — assert with `dig` against
Technitium, never `getent`. chrony must be synchronised before enrolment (it was pinned in §4) — TOTP
codes are time-based, so client clock skew also breaks the OTP step.

## 10. Record the `allow_all` HBAC posture

- `ipa hbacrule-find` shows exactly one rule, `allow_all`, with the deferral description — installed
  with `--no-hbac-allow` at M1 and added deliberately at M3.
- Safe while `jarek` is the only human directory user; `svc-` workload users are `/sbin/nologin`.
- **Revisit triggers** (recorded in the ADR 43 amendment): a second human user, the ADR 44 guest
  amendment (guests must never obtain OS login), or a deny-by-default / central-`sudo` need.
- The ADR 43 amendment (2026-11-30) records that interactive logins now depend only on the IPA guest —
  password + TOTP are both local to the domain; the withdrawn 2026-11-28 cloud-IdP leg had made them
  depend on Entra reachability. Break-glass (fleet key + local admins) is unchanged.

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

**What stays:** the operator user `jarek` and its TOTP token, the `allow_all` rule and the 389 LAN rule —
those are the M3 deliverable, not pilot-scoped. **Repo-side teardown** (in the M3-execution commit): remove
the `ipapilot` line from `ansible/inventory.ini`, delete `ansible/host_vars/ipapilot.yml` and
`ansible/playbooks/playbook-ipapilot.yml`. Those three are **host-scoped** and die with the guest.
What stays is the **group-scoped** recipe M4 reuses: `freeipa-client-playbook.yml` (`[ipaclients]`),
the `ipa_client` role, and `freeipa-operator-playbook.yml` / `freeipa_operator` on the server.

## Verification checklist

- [ ] LXC 217 `ipapilot.lab.internal` created on `pve1`, base playbook green, certificate SSH works
- [ ] `dig` A/PTR/SRV correct against Technitium (never `getent hosts`)
- [ ] `freeipa-client-otp-ipapilot` set in §6 (the only M3 value written to Key Vault)
- [ ] `freeipa-operator-playbook.yml` green: `allow_all` (all categories), `jarek` created with `mail jarek@lab.internal` and no password, 389 LAN rule
- [ ] §5 manual step done: one-time initial password set (`ipa passwd jarek`, throwaway, stored nowhere)
- [ ] §8 first login: forced password change completed with a newly generated password; `jarek-totp` enrolled (URI/QR scanned into the uTrust NFC+ token via Key Manager); `kinit jarek` = new password + TOTP → `jarek@LAB.INTERNAL` TGT
- [ ] `ipa otptoken-add jarek-totp` run once by hand (§5) — URI/QR scanned into the uTrust FIDO2 NFC+ token via the Key Manager (NFC+ SKU, research 54); `ipa otptoken-show jarek-totp` confirms; no seed stored anywhere
- [ ] `freeipa-client-playbook.yml` green: host object + keytab, `sssd` active, `sshd -T` shows `kbdinteractiveauthentication yes`, `--no-dns-sshfp` (SSHFP empty)
- [ ] `kinit jarek` = password (+ one-time forced change) + TOTP code → `jarek@LAB.INTERNAL` TGT (M3 gate)
- [ ] SSH `jarek@192.168.2.217` with password + OTP recorded (pass, or the PAM/sshd issue documented)
- [ ] Ansible still authenticates by certificate — keytab not used for playbook transport
- [ ] `allow_all` posture recorded (ADR 43 amendment 2026-11-30); HBAC/sudo deferral noted
- [ ] Pilot torn down (§11): guest, host object, OTP secret, DNS records, and the host-scoped repo files (`inventory.ini` line, `host_vars/ipapilot.yml`, `playbook-ipapilot.yml`); `jarek` + TOTP + `allow_all` + 389 stay, the `[ipaclients]` group + `ipa_client` role stay for M4

## References

- [ADR 43](../decisions/43-freeipa-domain-realm.md) (amended 2026-11-28, rewritten 2026-11-30) · [ADR 42](../decisions/42-pki-topology-sibling-cas.md) · [ADR 34](../decisions/34-lan-tls-only.md) · [ADR 31](../decisions/31-static-address-scheme.md)
- [Plan 01](../plans/01-identity-and-access-stack.md) stage 2 · [research 54 — uTrust FIDO2 NFC+ PIV root diagnostic](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md) (NFC+ vs plain 905601) · [research 59](../research/59-entra-id-freeipa-authentik-federation.md) (withdrawn M3 leg; stage-3 B2B analysis)
- [Runbook 41](41-deploy-freeipa-server.md) (M1, §9 forced-change pattern) · [runbook 48](48-freeipa-backup-restore.md) (M2) · [runbook 33](33-deploy-victorialogs.md) (LXC pattern)
- [FreeIPA OTP tokens](https://freeipa.readthedocs.io/en/latest/plugins/otp.html)
