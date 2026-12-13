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
> **Companion runbook — run this one first:** the disposable pilot client is
> **[runbook 49](49-freeipa-pilot-client.md)**. The role below opens **389/tcp LAN-scoped** and creates
> `jarek`, both of which runbook 49's enrolment and proof need. Execution order: **51, then 49.**
>
> ⚠ **Nothing is stored.** No operator password and no TOTP seed is written anywhere — not to Key
> Vault, not to argv, not to Ansible output, not to this repo. The admin sets a **one-time initial
> password** by hand (§2); the first login forces the operator to **generate a new password** (§3);
> FreeIPA then generates the TOTP seed **once** and shows it once as a URI/QR (§4), which the operator
> scans into the uTrust token with the Key Manager. The seed exists only in LDAP and on the token.
>
> ⚠ **Execution note.** Author on the feature branch; **run only after CR**. The Ansible step runs with
> the `automation` certificate from a LAN workstation on `192.168.2.0/24`; §2–§5 are manual on the IPA
> guest, §4 additionally needs a Windows workstation with an NFC reader and the uTrust Key Manager.
> M2 (backup + rehearsed restore, [runbook 48](48-freeipa-backup-restore.md)) is a **hard gate and is
> done** (2026-11-28).

## Why

M3 has two halves: the operator's identity (this run) and a client enrolling (runbook 49). This run
proves the operator can authenticate to the domain **with a second factor, entirely inside the lab** —
`kinit jarek` asks for the password and then the TOTP code and returns a `jarek@LAB.INTERNAL` TGT (§5).
No external IdP is involved, so a login depends only on the IPA guest being up; break-glass (fleet key
+ local admins) is unchanged. The account is permanent — it is not torn down with the pilot.

## What changes

- **The `ipa` server** — via the `freeipa_operator` role (`freeipa-operator-playbook.yml`, hosts:
  `ipa`):
  1. `ipa hbacrule-add allow_all --usercat=all --hostcat=all --servicecat=all --desc=…` (the installer
     ran `--no-hbac-allow`, so no rule exists yet; explicit categories make the posture
     self-documenting — recorded in §6).
  2. `ipa user-add jarek --first=… --last=… --shell=/bin/bash --email=jarek@lab.internal` — **no
     password at add time**.
  3. firewalld rich rule: **389/tcp from `192.168.2.0/24`** (permanent + immediate) — the port client
     enrolment and SSSD need (runbook 49 §6).
- **Then, once by hand** — a one-time initial password (§2), a forced new password at first login (§3),
  and the TOTP token `jarek-totp` enrolled on the uTrust NFC+ token (§4).
- **Key Vault** — no new secret. The role's only Key Vault read is the M1 admin password (kinit). The
  operator password and the TOTP seed are never stored there or anywhere else.

## Prerequisites

- [x] M1 + M2 complete — server on VM 250, restore drill passed ([runbooks 41](41-deploy-freeipa-server.md), [48](48-freeipa-backup-restore.md)).
- [x] Controller has `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`, `AZURE_TENANT_ID` and the Ansible collections (`requirements.yml`).
- [x] `automation` certificate in `ssh-agent`; `ansible-lint` available; `ipa` guest reachable from the controller.
- [ ] The operator present — they choose their real password at the first login (§3) and keep it in
      their own password manager; the one-time password of §2 is a throwaway typed at the prompt.
- [ ] A **uTrust FIDO2 NFC+** token plus a Windows workstation with an NFC reader and the uTrust Key
      Manager — used once in §4 to scan the registration URI; OTP management needs the **NFC+** SKU, the
      plain 905601 is rejected ([research 54](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md)).

---

## 1. Server-side role: `allow_all`, the `jarek` user, the 389 LAN rule

```powershell
chmod 755 /workspaces/Homelab /workspaces/Homelab/ansible   # dev container only
ansible-playbook ansible/workloads/freeipa/freeipa-operator-playbook.yml --diff
```

All role steps are guarded/idempotent, secrets from AKV with `no_log`. Verify on the guest:

```sh
ssh fleetadm@192.168.2.250 'sudo -i'
kinit admin            # admin password from AKV, over stdin
ipa user-show jarek --all | grep -Ei 'mail|password'   # mail jarek@lab.internal; Password: False (not set yet)
ipa user-find | grep 'User login'                      # admin + jarek only
ipa otptoken-find                                      # no tokens yet
ipa hbacrule-find                                      # allow_all with User/Host/Service category: all
firewall-cmd --list-all | grep 389                     # 389/tcp from 192.168.2.0/24
```

**Firewall choice, recorded:** enrolment and steady-state SSSD use **LDAP 389** (SASL GSSAPI — no
credentials in cleartext; ADR 34 governs plaintext *HTTP*, and 389 carries no plaintext auth), opened
**LAN-scoped**. **636 LDAPS stays open** from M1 for LDAPS consumers (Authentik in #165). Port 80 stays
closed.

## 2. One-time initial password (by hand — stored nowhere)

```sh
ssh fleetadm@192.168.2.250 'sudo -i'
kinit admin            # admin password from AKV, over stdin
ipa passwd jarek       # type a THROWAWAY one-time password (twice if a confirmation prompt appears)
```

Nothing is stored anywhere (not in Key Vault, not in argv, not in Ansible output, not in this repo).
An admin-set password is a *reset*, so the **first login forces a change**: §3 is the operator
generating and entering their real password there. The one-time password is used exactly once and then
ceases to exist — it is replaced at first login and stored nowhere.

## 3. First login, step 1 — forced new password

On the IPA guest (the guest is a Kerberos client of its own realm, so the whole flow runs there):

```sh
ssh fleetadm@192.168.2.250
kinit jarek
# password prompt -> the ONE-TIME password from §2
# then "Password expired. You must change it now." — kpasswd asks for the NEW password:
# generate it now (e.g. openssl rand -base64 24 on your workstation), enter it twice,
# keep it in your own password manager — never in Key Vault or the repo
```

That completes step 1 — the forced change replaces the one-time password (realm history size is 0, so
the throwaway value is never reusable). Note `kinit` itself cannot prompt for a token; step 2 (§4) is
the immediate next action.

## 4. First login, step 2 — enrol the TOTP token on the uTrust token

```sh
# on the IPA guest — enrol the TOTP token (admin ticket):
ssh fleetadm@192.168.2.250 'sudo -i'
kinit admin
ipa otptoken-add jarek-totp --type=totp --owner=jarek
# FreeIPA prints the token's URI/QR (otpauth://totp/...) — copy it NOW, it is shown only once
```

On the Windows workstation with the NFC reader, scan/paste that URI into the **uTrust Key Manager**
OATH-TOTP slot (SHA1, 6 digits, 30 s) of the **uTrust FIDO2 NFC+** token (NFC+ SKU required — the plain
905601 is rejected, research 54). The seed is generated by FreeIPA with no `--key` and shown once: it
is never stored in Key Vault, argv, Ansible output, or this repo — it exists only in LDAP and the
token. Lost token = `ipa otptoken-del jarek-totp` + re-run this step.

## 5. The M3 gate — `kinit jarek` with password + TOTP

```sh
ssh fleetadm@192.168.2.250
kinit jarek
# password prompt -> your NEW password (§3); OTP prompt -> the current 6-digit code from the uTrust token
klist    # Default principal: jarek@LAB.INTERNAL
```

Expected: the TOTP prompt appears after the password, the token's code is accepted, and `kinit`
returns a `jarek@LAB.INTERNAL` TGT. **That is the M3 gate.** Verify the token object:

```sh
ssh fleetadm@192.168.2.250 'sudo -i'
kinit admin
ipa otptoken-show jarek-totp    # type totp, owner jarek (the seed itself is shown only at add)
```

The client-side half of the proof — `kinit jarek` through SSSD and SSH with OTP on an enrolled Linux
client — is [runbook 49](49-freeipa-pilot-client.md) §8.

## 6. Record the `allow_all` HBAC posture

- `ipa hbacrule-find` shows exactly one rule, `allow_all`, with the deferral description — installed
  with `--no-hbac-allow` at M1 and added deliberately here.
- Safe while `jarek` is the only human directory user; `svc-` workload users are `/sbin/nologin`.
- **Revisit triggers** (recorded in the ADR 43 amendment): a second human user, the ADR 44 guest
  amendment (guests must never obtain OS login), or a deny-by-default / central-`sudo` need.
- The ADR 43 amendment (2026-11-30) records that interactive logins now depend only on the IPA guest —
  password + TOTP are both local to the domain; the withdrawn 2026-11-28 cloud-IdP leg had made them
  depend on Entra reachability. Break-glass (fleet key + local admins) is unchanged.

## Verification checklist

- [ ] `freeipa-operator-playbook.yml` green: `allow_all` (all categories), `jarek` created with `mail jarek@lab.internal` and no password, 389/tcp LAN-scoped rich rule
- [ ] §2 done: one-time initial password set by hand (`ipa passwd jarek`, throwaway, stored nowhere)
- [ ] §3 done: first login forced a password change; the operator generated and entered their new password
- [ ] §4 done: `ipa otptoken-add jarek-totp` run once by hand (no `--key`); URI/QR scanned into the uTrust FIDO2 NFC+ token via the Key Manager (NFC+ SKU, research 54); `ipa otptoken-show jarek-totp` confirms; **no seed stored anywhere**
- [ ] §5 M3 gate: `kinit jarek` = new password + TOTP code → `jarek@LAB.INTERNAL` TGT on the IPA guest
- [ ] No operator credential in Key Vault, argv, Ansible output, or the repo (grep-verified)
- [ ] `allow_all` posture recorded (ADR 43 amendment 2026-11-30); HBAC/sudo deferral noted; runbook 49 queued next

## References

- [Runbook 49 — pilot client](49-freeipa-pilot-client.md) (runs after this one) · [ADR 43](../decisions/43-freeipa-domain-realm.md) (amended 2026-11-28, rewritten 2026-11-30) · [ADR 34](../decisions/34-lan-tls-only.md)
- [Plan 01](../plans/01-identity-and-access-stack.md) stage 2 · [research 54 — uTrust FIDO2 NFC+ PIV root diagnostic](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md) (NFC+ vs plain 905601) · [research 59](../research/59-entra-id-freeipa-authentik-federation.md) (withdrawn M3 leg; stage-3 B2B analysis)
- [Runbook 41](41-deploy-freeipa-server.md) (M1, §9 forced-change pattern and the test-user lifecycle) · [runbook 48](48-freeipa-backup-restore.md) (M2)
- [FreeIPA OTP tokens](https://freeipa.readthedocs.io/en/latest/plugins/otp.html)
