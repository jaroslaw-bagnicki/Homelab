# FreeIPA M3 — Operator Account (local user `jarek@lab.internal`, password + uTrust TOTP)

> Creates the human operator as a **local FreeIPA user `jarek@lab.internal`** whose login is
> **password + TOTP**, the token registered on the **uTrust FIDO2 NFC+** hardware token — entirely
> inside the lab, no external IdP. Decision: [ADR 43](../decisions/43-freeipa-domain-realm.md) (amended
> 2026-11-28, rewritten 2026-11-30 — the cloud-IdP leg is withdrawn, see the amendment); tracker:
> [issue #164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) M3; plan:
> [plan 01](../plans/01-identity-and-access-stack.md) stage 2. Token analysis:
> [research 54](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md).
>
> ⚠ **Rescope 2026-11-30 (owner decision).** The 2026-11-28 plan to make the operator passwordless via an
> **Entra ID external IdP** (app registration + `bagnicki.net` address binding) is **withdrawn** — no app
> registration, no external domain, no external reachability dependency. [Research 59](../research/59-entra-id-freeipa-authentik-federation.md)
> stays as analysis for the separate, optional stage-3 Authentik B2B source.
>
> **Companion runbook:** the disposable pilot client is **[runbook 49](49-freeipa-pilot-client.md)**. The
> two runs are **independent** — the only shared piece is this run's server-side role (§1: `allow_all` +
> **389/tcp LAN-scoped**), which runbook 49's enrolment needs; run §1 before runbook 49 §6 if 389 is not
> open yet. The operator account itself has no relation to the pilot: runbook 49 proves machine
> enrolment, this run proves the human login.
>
> ⚠ **No Ansible code touches the operator account.** The `freeipa_operator` role only applies the
> `allow_all` HBAC posture and the 389 LAN rule — it creates **no users** and holds no password or token.
> The account itself is created **manually by admin in the FreeIPA Web UI** (§2). Initial FreeIPA setup
> therefore completes with `admin` alone; every further user is a manual, per-account decision.
>
> ⚠ **Nothing is stored.** No operator password and no TOTP seed is written anywhere — not to Key
> Vault, not to argv, not to Ansible output, not to this repo. Admin sets a **one-time initial
> password** via the UI Reset Password (§3); the first login forces the operator to **generate a new
> password** (§4); FreeIPA then generates the TOTP seed **once** and shows it once as a URI/QR (§5),
> which the operator scans into the uTrust token with the Key Manager. The seed exists only in LDAP and
> on the token.
>
> ⚠ **Execution note.** Author on the feature branch; **run only after CR**. The Ansible step (§1) runs
> with the `automation` certificate from a LAN workstation on `192.168.2.0/24`; §2–§6 are manual — §2/§3/§5
> in the Web UI at `https://ipa.internal` (admin password from AKV), §5 also on a Windows workstation with
> an NFC reader and the uTrust Key Manager, §4/§6 on the IPA guest. M2 (backup + rehearsed restore,
> [runbook 48](48-freeipa-backup-restore.md)) is a **hard gate and is done** (2026-11-28).

## Why

M3 has two halves: the operator's identity (this run) and a client enrolling (runbook 49). This run
proves the operator can authenticate to the domain **with a second factor, entirely inside the lab** —
`kinit jarek` asks for the password and then the TOTP code and returns a `jarek@LAB.INTERNAL` TGT (§6).
No external IdP is involved, so a login depends only on the IPA guest being up; break-glass (fleet key
+ local admins) is unchanged. The account is permanent — it is not torn down with the pilot.

## What changes

- **The `ipa` server, via the `freeipa_operator` role** (`freeipa-operator-playbook.yml`, hosts: `ipa`) —
  infrastructure only, no users:
  1. `ipa hbacrule-add allow_all --usercat=all --hostcat=all --servicecat=all --desc=…` (the installer
     ran `--no-hbac-allow`, so no rule exists yet; explicit categories make the posture
     self-documenting — recorded in §7).
  2. firewalld rich rule: **389/tcp from `192.168.2.0/24`** (permanent + immediate) — the port client
     enrolment and SSSD need (runbook 49 §6).
- **The operator account — created manually by admin in the FreeIPA Web UI** (§2), given a one-time
  initial password via the UI Reset Password (§3), a forced new password at first login (§4), and the
  TOTP token `jarek-totp` enrolled on the uTrust NFC+ token (§5).
- **Key Vault** — no new secret. The role's only Key Vault read is the M1 admin password (kinit). The
  operator password and the TOTP seed are never stored there or anywhere else.

## Prerequisites

- [x] M1 + M2 complete — server on VM 250, restore drill passed ([runbooks 41](41-deploy-freeipa-server.md), [48](48-freeipa-backup-restore.md)).
- [x] Controller has `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`, `AZURE_TENANT_ID` and the Ansible collections (`requirements.yml`).
- [x] `automation` certificate in `ssh-agent`; `ansible-lint` available; `ipa` guest reachable from the controller.
- [ ] A LAN workstation with a browser — admin access to the FreeIPA Web UI at **`https://ipa.internal`**
      (admin password from AKV) for §2/§3/§5.
- [ ] The operator present — they choose their real password at the first login (§4) and keep it in
      their own password manager; the one-time password of §3 is a throwaway typed by admin.
- [ ] A **uTrust FIDO2 NFC+** token plus a Windows workstation with an NFC reader and the uTrust Key
      Manager — used once in §5 to scan the registration URI; OTP management needs the **NFC+** SKU, the
      plain 905601 is rejected ([research 54](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md)).

---

## 1. Server-side role: `allow_all` + the 389 LAN rule (no users)

```powershell
chmod 755 /workspaces/Homelab /workspaces/Homelab/ansible   # dev container only
ansible-playbook ansible/workloads/freeipa/freeipa-operator-playbook.yml --diff
```

All role steps are guarded/idempotent, secrets from AKV with `no_log`. The role creates **no directory
users** — at this point `ipa user-find` must still show `admin` only. Verify on the guest:

```sh
ssh fleetadm@192.168.2.250 'sudo -i'
kinit admin            # admin password from AKV, over stdin
ipa user-find | grep 'User login'                      # admin only — the operator does not exist yet
ipa hbacrule-find                                      # allow_all with User/Host/Service category: all
firewall-cmd --list-all | grep 389                     # 389/tcp from 192.168.2.0/24
```

**Firewall choice, recorded:** enrolment and steady-state SSSD use **LDAP 389** (SASL GSSAPI — no
credentials in cleartext; ADR 34 governs plaintext *HTTP*, and 389 carries no plaintext auth), opened
**LAN-scoped**. **636 LDAPS stays open** from M1 for LDAPS consumers (Authentik in #165). Port 80 stays
closed.

## 2. Create the operator in the FreeIPA Web UI (admin — manual)

On a LAN workstation, open **`https://ipa.internal`** and log in as **`admin`** (password from AKV):

1. **Identity → Users → Add**
   - User login: `jarek`
   - First name / Last name: the operator's
   - E-mail address: `jarek@lab.internal`
   - Login shell: `/bin/bash`
   - **Leave the password empty** — the account stays disabled until a password is set.
2. Save. Verify: **Identity → Users** lists `jarek`; `ipa user-show jarek` on the guest shows
   `Password: False`.

CLI equivalent (same result, still manual — never in Ansible):

```sh
ssh fleetadm@192.168.2.250 'sudo -i'
kinit admin
ipa user-add jarek --first=<first> --last=<last> --shell=/bin/bash --email=jarek@lab.internal
```

## 3. One-time initial password (admin Reset Password — stored nowhere)

In the Web UI, on the `jarek` user page: **Actions → Reset Password**, and admin types a **throwaway
one-time password**. An admin reset is marked *expired*, so the **first login forces a change** — §4 is
the operator generating and entering their real password there. The one-time password is used exactly
once and then ceases to exist; it is stored nowhere (not in Key Vault, not in argv, not in this repo).

CLI equivalent: `ipa passwd jarek` (type the throwaway twice if a confirmation prompt appears).

## 4. First login, step 1 — forced new password

On the IPA guest (the guest is a Kerberos client of its own realm, so the whole flow runs there):

```sh
ssh fleetadm@192.168.2.250
kinit jarek
# password prompt -> the ONE-TIME password from §3
# then "Password expired. You must change it now." — kpasswd asks for the NEW password:
# generate it now (e.g. openssl rand -base64 24 on your workstation), enter it twice,
# keep it in your own password manager — never in Key Vault or the repo
```

That completes step 1 — the forced change replaces the one-time password (realm history size is 0, so
the throwaway value is never reusable). Note `kinit` itself cannot prompt for a token; step 2 (§5) is
the immediate next action.

## 5. First login, step 2 — enrol the TOTP token on the uTrust token

In the Web UI, on the `jarek` user page: **OTP Tokens → Add**, token ID `jarek-totp`, type TOTP. FreeIPA
prints the token's **URI/QR (`otpauth://totp/...`) — copy it NOW, it is shown only once**.

On the Windows workstation with the NFC reader, scan/paste that URI into the **uTrust Key Manager**
OATH-TOTP slot (SHA1, 6 digits, 30 s) of the **uTrust FIDO2 NFC+** token (NFC+ SKU required — the plain
905601 is rejected, research 54).

CLI equivalent (admin ticket on the guest): `ipa otptoken-add jarek-totp --type=totp --owner=jarek` —
no `--key`: FreeIPA generates the seed and shows it once as a URI/QR. The seed is never stored in Key
Vault, argv, Ansible output, or this repo — it exists only in LDAP and the token. Lost token =
`ipa otptoken-del jarek-totp` + re-run this step.

## 6. The M3 gate — `kinit jarek` with password + TOTP

```sh
ssh fleetadm@192.168.2.250
kinit jarek
# password prompt -> your NEW password (§4); OTP prompt -> the current 6-digit code from the uTrust token
klist    # Default principal: jarek@LAB.INTERNAL
```

Expected: the TOTP prompt appears after the password, the token's code is accepted, and `kinit`
returns a `jarek@LAB.INTERNAL` TGT. **That is the M3 gate.** Verify the token object:

```sh
ssh fleetadm@192.168.2.250 'sudo -i'
kinit admin
ipa otptoken-show jarek-totp    # type totp, owner jarek (the seed itself is shown only at add)
```

An optional client-side cross-check — `kinit jarek` through SSSD and SSH with OTP on the enrolled pilot —
is [runbook 49](49-freeipa-pilot-client.md) §8; it is not a dependency of either run.

## 7. Record the `allow_all` HBAC posture

- `ipa hbacrule-find` shows exactly one rule, `allow_all`, with the deferral description — installed
  with `--no-hbac-allow` at M1 and added deliberately by the role in §1.
- Safe while `jarek` is the only human directory user; `svc-` workload users are `/sbin/nologin`.
- **Revisit triggers** (recorded in the ADR 43 amendment): a second human user, the ADR 44 guest
  amendment (guests must never obtain OS login), or a deny-by-default / central-`sudo` need.
- The ADR 43 amendment (2026-11-30) records that interactive logins now depend only on the IPA guest —
  password + TOTP are both local to the domain; the withdrawn 2026-11-28 cloud-IdP leg had made them
  depend on Entra reachability. Break-glass (fleet key + local admins) is unchanged.

## Verification checklist

- [ ] `freeipa-operator-playbook.yml` green: `allow_all` (all categories) + 389/tcp LAN-scoped rich rule; the role created **no user** (`ipa user-find` shows `admin` only after §1)
- [ ] §2 done: `jarek` created in the FreeIPA Web UI by admin (login `jarek`, mail `jarek@lab.internal`, shell `/bin/bash`, no password at creation)
- [ ] §3 done: one-time initial password set via UI Reset Password (throwaway, stored nowhere)
- [ ] §4 done: first login forced a password change; the operator generated and entered their new password
- [ ] §5 done: TOTP token `jarek-totp` enrolled via the UI OTP Tokens tab (CLI fallback, no `--key`); URI/QR scanned into the uTrust FIDO2 NFC+ token via the Key Manager (NFC+ SKU, research 54); `ipa otptoken-show jarek-totp` confirms; **no seed stored anywhere**
- [ ] §6 M3 gate: `kinit jarek` = new password + TOTP code → `jarek@LAB.INTERNAL` TGT on the IPA guest
- [ ] No operator account, password, or seed anywhere in the Ansible code (grep-verified: `grep -rn jarek ansible/` is empty) and none in Key Vault/argv/repo
- [ ] `allow_all` posture recorded (ADR 43 amendment 2026-11-30); HBAC/sudo deferral noted; runbook 49 queued next

## References

- [Runbook 49 — pilot client](49-freeipa-pilot-client.md) (runs after this one) · [ADR 43](../decisions/43-freeipa-domain-realm.md) (amended 2026-11-28, rewritten 2026-11-30) · [ADR 34](../decisions/34-lan-tls-only.md)
- [Plan 01](../plans/01-identity-and-access-stack.md) stage 2 · [research 54 — uTrust FIDO2 NFC+ PIV root diagnostic](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md) (NFC+ vs plain 905601) · [research 59](../research/59-entra-id-freeipa-authentik-federation.md) (withdrawn M3 leg; stage-3 B2B analysis)
- [Runbook 41](41-deploy-freeipa-server.md) (M1, §9 forced-change pattern and the test-user lifecycle) · [runbook 48](48-freeipa-backup-restore.md) (M2)
- [FreeIPA Web UI](https://ipa.internal) · [FreeIPA OTP tokens](https://freeipa.readthedocs.io/en/latest/plugins/otp.html)
