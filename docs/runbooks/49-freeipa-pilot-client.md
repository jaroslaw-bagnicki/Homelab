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
> ⚠ **Execution note.** Author on the feature branch; **run only after CR**. The LXC creation, the
> Entra app registration and the first device-flow login are manual; the Ansible steps run with the
> `automation` certificate from a LAN workstation on `192.168.2.0/24`. Real tenant/address values
> live **only in Key Vault and the tenant** — this public repo carries `example.com` placeholders and
> secret *names* only.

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
  rule (posture recorded in §10), the `jarek` user **without a password** (`mail` = the operator's
  Entra address from AKV), the `entra` external IdP (`ipa idp-add --provider entra
  --organization <tenant-id> --client-id <app-id>`), the `--idp-user-id` binding (Entra object ID),
  and a **LAN-scoped 389/tcp** firewall rule for client enrolment (§7 records the choice).
- **The pilot client** — via the shared `ipa_client` role (`freeipa-client-playbook.yml`, inventory
  group `[ipaclients]`): OTP enrolment (`ipa-client-install --unattended --password=<OTP>`, OTP from
  `ipa host-add --random`, stored per host in AKV), `sssd-idp` installed, `sssd` + `oddjobd`
  enabled, marker-verified and idempotent.
- **Key Vault** — `entra-idp-tenant-id`, `entra-idp-client-id`, `entra-idp-client-secret` (only for a
  confidential client), `freeipa-operator-mail`, `freeipa-operator-entra-oid`, and per-host
  `freeipa-client-otp-<host>` — provisioned by `scripts/New-HomelabEntraIdpSecrets.ps1` and §6.

## Prerequisites

- [ ] M1 + M2 complete — server on VM 250, restore drill passed ([runbooks 41](41-deploy-freeipa-server.md), [48](48-freeipa-backup-restore.md)).
- [ ] `pve1` has room for a small LXC (~512 MB / 8 GB — check `free -m`, `pvesm status`); CT 217 and `.217` are free.
- [ ] Debian 13 template on `pve1` (`pveam available --section system | grep debian-13`; download if missing, [runbook 33](33-deploy-victorialogs.md) §1).
- [ ] Entra app registration done in the tenant (§2) and the five secrets provisioned in
      `homelab-bysxdb-kv` via `scripts/New-HomelabEntraIdpSecrets.ps1`.
- [ ] Controller has `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`, `AZURE_TENANT_ID` and the Ansible collections (`requirements.yml`).
- [ ] `automation` certificate in `ssh-agent`; `ansible-lint` available; Technitium reachable.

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

## 2. Entra app registration (manual, in the tenant)

In the operator's Entra tenant (portal or `entra app` CLI):

1. **App registrations → New registration** — name `FreeIPA LAB.INTERNAL` (sanitized here; any name
   works), supported account types: *this organizational directory only*.
2. **Authentication → Allow public client flows: Yes** — the FreeIPA device flow is a public-client
   flow. With a public client **no client secret is needed**; if a confidential client is preferred,
   create a secret and store its value in `entra-idp-client-secret`.
3. No redirect URIs, no API permissions beyond defaults — `ipa idp-add --provider entra` drives the
   OAuth2 **device authorization grant** server-side (`ipa-otpd` → `oidc_child`).
4. Note the **Application (client) ID** and the **Directory (tenant) ID**.
5. Note the operator account's **Object ID** (Users → the operator → Properties → Object ID).

Then provision the secrets (pasted interactively, never hardcoded, never overwritten):

```powershell
.\scripts\New-HomelabEntraIdpSecrets.ps1
```

Creates in `homelab-bysxdb-kv`: `entra-idp-tenant-id`, `entra-idp-client-id`,
`entra-idp-client-secret` (skipped if left empty), `freeipa-operator-mail`,
`freeipa-operator-entra-oid`. The repo keeps only the names and `example.com` placeholders.

## 3. Create the pilot LXC 217 on `pve1`

On `pve1` (`sudo -i`), following [runbook 33](33-deploy-victorialogs.md) §1–§2:

```sh
pveam update
pveam download local debian-13-standard_<version>_amd64.tar.zst   # if not already present

pct create 217 local:vztmpl/debian-13-standard_<version>_amd64.tar.zst \
  --hostname ipapilot.lab.internal --unprivileged 1 \
  --cores 1 --memory 512 --swap 512 \
  --rootfs local-lvm:8 \
  --net0 name=eth0,bridge=vmbr0,ip=192.168.2.217/24,gw=192.168.2.1 \
  --onboot 1
pct start 217
```

- The hostname **must be the FQDN** `ipapilot.lab.internal` — FreeIPA requires it and the
  `ipa_client` role asserts it. Do not use a bare `ipapilot`.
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
ssh fleetadm@192.168.2.217 'hostname -f; chronyc tracking'   # via certificate now
```

## 5. Server-side M3: `allow_all`, the operator user, the Entra IdP

```powershell
ansible-playbook ansible/workloads/freeipa/freeipa-idp-playbook.yml --diff
```

The `freeipa_idp` role (all steps guarded/idempotent, secrets from AKV with `no_log`):

1. `ipa hbacrule-add allow_all --desc=…` (the installer ran `--no-hbac-allow`, so no rule exists yet).
2. `ipa user-add jarek --shell=/bin/bash --email=<AKV: freeipa-operator-mail>` — **no password**.
3. `ipa idp-add entra --provider entra --organization <tenant-id> --client-id <app-id>` (+ `--secret`
   only for a confidential client).
4. `ipa user-mod jarek --idp-user-id <Entra object ID>`.
5. firewalld rich rule: **389/tcp from `192.168.2.0/24`** (permanent + immediate).

Verify on the guest:

```sh
ssh fleetadm@192.168.2.250 'sudo -i'
kinit admin            # password from AKV, over stdin
ipa idp-show entra
ipa user-show jarek --all | grep -Ei 'mail|idp'
ipa hbacrule-find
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
- [ ] Five Entra/operator secrets in `homelab-bysxdb-kv`; OTP in `freeipa-client-otp-ipapilot`
- [ ] `freeipa-idp-playbook.yml` green: `allow_all` rule, `jarek` without password, `entra` IdP, binding, 389 LAN rule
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
