# FreeIPA M3 — Pilot Client (disposable LXC 217 `ipapilot`)

> Enrol a **disposable Debian pilot client** (LXC **217 `ipapilot`**, `192.168.2.217` on `pve1`, FQDN
> **`ipapilot.lab.internal`**) via a one-time password against realm `LAB.INTERNAL`, and prove SSSD
> logins on it. Decision: [ADR 43](../decisions/43-freeipa-domain-realm.md) (amended 2026-11-28, rewritten
> 2026-11-30); tracker: [issue #164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) M3; plan:
> [plan 01](../plans/01-identity-and-access-stack.md) stage 2.
>
> **Companion runbook:** the operator account (`jarek@lab.internal`, password + uTrust TOTP) is
> **[runbook 51](51-freeipa-operator-account.md)** — a separate, permanent deliverable. The two runs are
> **independent**: this run proves machine enrolment, runbook 51 proves the human login. The only shared
> piece is server-side infrastructure — the **389/tcp LAN-scoped rule** (and `allow_all`), applied by the
> role in runbook 51 §1; run that playbook first if 389 is not open yet. The pilot does **not** need the
> operator account.
>
> ⚠ **M3 only.** HBAC rules and central `sudo` are **deferred beyond stage 3** — the `allow_all`
> posture is created and recorded in runbook 51 §6. M2 (backup + rehearsed restore,
> [runbook 48](48-freeipa-backup-restore.md)) is a **hard gate and is done** (2026-11-28).
>
> ⚠ **Execution note.** Author on the feature branch; **run only after CR**. The Ansible steps run with
> the `automation` certificate from a LAN workstation on `192.168.2.0/24`. The LXC creation stays manual.
> The only M3 value written to Key Vault is the per-host enrolment OTP (§5) — no operator credential is
> provisioned or stored anywhere.

## Why

ADR 43's rollout order is server → rehearsed restore → **one disposable client** → the rest of the
fleet. This run proves the one thing nothing else can prove before the fleet joins: a Linux client
**enrols** against `LAB.INTERNAL` — host object, keytab, `sssd` active, and directory users resolving
through SSSD from the client (§8). It deliberately does **not** depend on the human operator account:
the password + TOTP login is proven on the IPA guest in [runbook 51](51-freeipa-operator-account.md) §6,
and can be cross-checked from the pilot optionally (§8). Break-glass (fleet key + local admins) is
unchanged.

## What changes

- **LXC 217 `ipapilot`** on `pve1` — Debian 13 (trixie) template, unprivileged, `.217` in the `21x`
  guest block (`.216` is retired and **not** reused — the ID *is* the address, [ADR 31](../decisions/31-static-address-scheme.md)),
  FQDN `ipapilot.lab.internal`, disposable — destroyed in §9 after the proof.
- **Technitium** — `ipapilot.lab.internal` A record + `.217` PTR (declared in the `technitium` role
  defaults, applied by `playbook-technitium.yml`).
- **The pilot client** — via the shared `ipa_client` role (`freeipa-client-playbook.yml`, inventory
  group `[ipaclients]`): OTP enrolment (`ipa-client-install --unattended --password=<OTP>`, OTP from
  `ipa host-add --random`, stored per host in AKV), a `50-ipaclient-otp.conf` sshd drop-in setting
  `KbdInteractiveAuthentication yes` (first-match-wins over the `security` role's `no` in its 99-*
  file — SSH logins with OTP go through PAM keyboard-interactive), `sssd` enabled, marker-verified and
  idempotent.
- **Key Vault** — only the per-host `freeipa-client-otp-<host>` written in §5 (plus the M1 install
  secrets from runbook 41). Nothing else: no operator password, no TOTP seed, no test-user secret.
- **The `ipa` server is not touched by this run** — `allow_all` and the 389 LAN rule are applied by the
  server-side role in runbook 51 §1 (run that playbook first if 389 is not open yet); the operator
  account is runbook 51's and is not needed here.

## Prerequisites

- [x] M1 + M2 complete — server on VM 250, restore drill passed ([runbooks 41](41-deploy-freeipa-server.md), [48](48-freeipa-backup-restore.md)).
- [ ] **389/tcp open LAN-scoped on the IPA server** (with `allow_all` in place) — both applied by the
      server-side role in [runbook 51](51-freeipa-operator-account.md) §1; run that playbook first if
      not yet applied. The operator **account** is not needed for this run.
- [x] `pve1` has room for a small LXC (~512 MB / 8 GB — check `free -m`, `pvesm status`); CT 217 and `.217` are free.
- [x] Debian 13 template on `pve1` (`pveam available --section system | grep debian-13`; download if missing, [runbook 33](33-deploy-victorialogs.md) §1).
- [x] Controller has `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`, `AZURE_TENANT_ID` and the Ansible collections (`requirements.yml`).
- [x] `automation` certificate in `ssh-agent`; `ansible-lint` available; Technitium reachable.

### Verification — 2026-11-30 (pre-rescope state)

> **Verified 2026-11-30, before the rescope.** Everything verifiable without executing §1–§6 is green,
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

M3 server pre-state (probed with `kinit admin` from AKV, before runbook 51): `0 HBAC rules matched`,
`0 users` for `jarek`, `0 OTP tokens`, `0 hosts` for `ipapilot.lab.internal`, and only the **636** LAN
rich rule — **no 389**, which runbook 51 §1 adds. The `freeipa-client-otp-ipapilot` secret is also
absent, and **correctly so**: it is created in §5 after `ipa host-add --random`, not before.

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

## 2. Secrets: only the per-host enrolment OTP

`scripts/New-HomelabFreeIpaPasswords.ps1` covers only the M1 install secrets
(`freeipa-directory-manager-password`, `freeipa-admin-password`) and does not need to run for M3 —
the only M3 value ever written to Key Vault is the per-host enrolment OTP in §5. The operator's
credentials are **not provisioned at all** (they are set by hand in runbook 51 §2/§4 and stored
nowhere); the M1 test user's secret was retired with runbook 41 §9 owning that user's lifecycle.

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
> `fluentbit` have **not** run — the guest is part-configured and must not be enrolled against (§6)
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

## 5. Host one-time password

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

## 6. Enrol the pilot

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

**Firewall:** no client-side change — enrolment and steady-state SSSD use **LDAP 389** (SASL GSSAPI —
no credentials in cleartext), opened **LAN-scoped on the server** by runbook 51 §1; 636 LDAPS stays open
from M1, port 80 stays closed (ADR 34 governs plaintext *HTTP*). SSHFP stays unmanaged —
`dig @192.168.2.240 ipapilot.lab.internal SSHFP +short` is empty; the fleet host-trust path remains
step-ca certificates.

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

## 7. Client-side DNS and time asserts

```sh
ssh fleetadm@192.168.2.217 'chronyc tracking; dig @192.168.2.240 _kerberos._tcp.lab.internal SRV +short'
```

A missing SRV record presents as a **wrong password**, not a DNS error — assert with `dig` against
Technitium, never `getent`. chrony must be synchronised before enrolment (it was pinned in §4) — TOTP
codes are time-based, so client clock skew also breaks the OTP step in §8.

## 8. Proof on the pilot — enrolment + SSSD resolution

The pilot proves **machine enrolment**, not a human login. On the pilot:

```sh
ssh fleetadm@192.168.2.217 'sudo -i'
ipa host-show ipapilot.lab.internal     # host object with the keytab
ls -l /etc/krb5.keytab
systemctl is-active sssd
getent passwd admin                     # directory user resolves through SSSD (admin is the M1 account — no human account needed)
sssctl user-checks admin                # PAM account checks pass (allow_all)
```

**Optional cross-check — only if [runbook 51](51-freeipa-operator-account.md) is already done** (so the
operator account exists with password + TOTP): prove the human path *from a client* too —

```sh
ssh fleetadm@192.168.2.217
kinit jarek        # password + TOTP code -> jarek@LAB.INTERNAL TGT through SSSD
# from a LAN workstation, SSH uses keyboard-interactive (the §6 drop-in):
ssh jarek@192.168.2.217    # password + OTP at the PAM prompts
```

This is a cross-check between the two runs, **not a prerequisite**: enrolment does not need it, and the
M3 gate stands on its own in runbook 51 §6 (on the IPA guest). If the SSH login fails while `kinit`
works, record it — the SSH path goes through `pam_sss` + keyboard-interactive, so that is a PAM/sshd
issue on the client, not a KDC authentication failure.

## 9. Teardown (disposable pilot)

After §8 passes:

```sh
# on pve1
pct stop 217 && pct destroy 217
# on the ipa guest — remove the host object and its keytab material
ipa host-del ipapilot.lab.internal
```

```powershell
Remove-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name freeipa-client-otp-ipapilot -Force
```

Also remove the Technitium A/PTR for `.217` through the API by hand (the role only **adds** records —
runbook 41 §4 finding) and revert the two `technitium` default lines.

**What stays:** everything from runbook 51 — the operator user `jarek` and its TOTP token, the
`allow_all` rule and the 389 LAN rule — those are the permanent M3 deliverable, not pilot-scoped.
**Repo-side teardown** (in the M3-execution commit): remove the `ipapilot` line from
`ansible/inventory.ini`, delete `ansible/host_vars/ipapilot.yml` and
`ansible/playbooks/playbook-ipapilot.yml`. Those three are **host-scoped** and die with the guest.
What stays is the **group-scoped** recipe M4 reuses: `freeipa-client-playbook.yml` (`[ipaclients]`),
the `ipa_client` role, and (server-side) `freeipa-operator-playbook.yml` / `freeipa_operator`.

## Verification checklist

- [ ] 389/tcp LAN-scoped + `allow_all` in place on the server (server-side role, runbook 51 §1); no operator account needed
- [ ] LXC 217 `ipapilot.lab.internal` created on `pve1`, base playbook green, certificate SSH works
- [ ] `dig` A/PTR/SRV correct against Technitium (never `getent hosts`)
- [ ] `freeipa-client-otp-ipapilot` set in §5 (the only M3 value written to Key Vault)
- [ ] `freeipa-client-playbook.yml` green: host object + keytab, `sssd` active, `sshd -T` shows `kbdinteractiveauthentication yes`, `--no-dns-sshfp` (SSHFP empty)
- [ ] SSSD resolution on the pilot: `getent passwd admin` + `sssctl user-checks admin` pass
- [ ] Optional (only if runbook 51 done): `kinit jarek` on the pilot → `jarek@LAB.INTERNAL` TGT, and SSH `jarek@192.168.2.217` with password + OTP recorded (pass, or the PAM/sshd issue documented)
- [ ] Ansible still authenticates by certificate — keytab not used for playbook transport
- [ ] Pilot torn down (§9): guest, host object, OTP secret, DNS records, and the host-scoped repo files (`inventory.ini` line, `host_vars/ipapilot.yml`, `playbook-ipapilot.yml`); runbook 51's deliverables and the `[ipaclients]` group + `ipa_client` role stay for M4

## References

- [Runbook 51 — operator account](51-freeipa-operator-account.md) (run first) · [ADR 43](../decisions/43-freeipa-domain-realm.md) (amended 2026-11-28, rewritten 2026-11-30) · [ADR 42](../decisions/42-pki-topology-sibling-cas.md) · [ADR 34](../decisions/34-lan-tls-only.md) · [ADR 31](../decisions/31-static-address-scheme.md)
- [Plan 01](../plans/01-identity-and-access-stack.md) stage 2 · [research 54 — uTrust FIDO2 NFC+ PIV root diagnostic](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md) (NFC+ vs plain 905601) · [research 59](../research/59-entra-id-freeipa-authentik-federation.md) (withdrawn M3 leg; stage-3 B2B analysis)
- [Runbook 41](41-deploy-freeipa-server.md) (M1, §9 owns the test-user lifecycle) · [runbook 48](48-freeipa-backup-restore.md) (M2) · [runbook 33](33-deploy-victorialogs.md) (LXC pattern)
- [FreeIPA OTP tokens](https://freeipa.readthedocs.io/en/latest/plugins/otp.html)
