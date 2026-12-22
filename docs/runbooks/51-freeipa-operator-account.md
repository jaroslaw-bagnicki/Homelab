# FreeIPA M3 — Operator Account (local user `jarek@bagnicki.net`, password + uTrust TOTP)

> 🪦 **Retired 2026-12-19** — FreeIPA is withdrawn as the lab's domain ([ADR 55](../decisions/55-withdraw-freeipa-domain.md), superseding ADR 43). Kept as history; the M3 gate **never passed** (login rejected 2026-12-16) and the account, token and guest are removed by [runbook 52](52-retire-freeipa-domain.md). The OTP seed hex recorded during M3 is scrubbed in this PR. **Do not execute against the current lab.**

> Creates the human operator as a **local FreeIPA user `jarek@bagnicki.net`** whose login is
> **password + TOTP**, the token registered on the **uTrust FIDO2 NFC+** hardware token — entirely
> inside the lab, no external IdP. Decision: [ADR 43](../decisions/43-freeipa-domain-realm.md) (amended
> 2026-11-28, rewritten 2026-11-30 — the cloud-IdP leg is withdrawn, see the amendment); tracker:
> [issue #164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) M3; plan:
> [plan 01](../plans/01-identity-and-access-stack.md) milestone 2. Token analysis:
> [research 54](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md).
>
> ⚠ **Rescope 2026-11-30 (owner decision).** The 2026-11-28 plan to make the operator passwordless via an
> **Entra ID external IdP** (app registration + `bagnicki.net` address binding) is **withdrawn** — no app
> registration, no external domain, no external reachability dependency. [Research 59](../research/59-entra-id-freeipa-authentik-federation.md)
> stays as analysis for the separate, optional milestone-3 Authentik B2B source.
>
> **No SSH anywhere in this run.** §1 is one Ansible playbook (it reaches the guest itself); every other
> step is a browser at **`https://ipa.internal`** — the account, its password, the token and the gate are
> all managed and proven through the Web UI. §5 additionally uses a Windows workstation with an NFC reader
> and the uTrust Key Manager. Nothing here shells into the guest, so the run needs only an admin browser
> and the physical token. M2 (backup + rehearsed restore, [runbook 48](48-freeipa-backup-restore.md)) is a
> **hard gate and is done** (2026-11-28).

## Why

This run creates the human operator's identity and proves the login. It proves the operator can
authenticate to the domain **with a second factor, entirely inside the lab** — the Web UI login at
`https://ipa.internal` rejects the password alone and accepts password *plus* the token's current 6-digit
code (§6). No external IdP is involved, so a login depends only on the IPA guest being up; break-glass
(fleet key + local admins) is unchanged. The account is permanent — it is not torn down with the pilot.

## What changes

- **The `ipa` server, via the `freeipa_server` role** (part of the server playbook
  `freeipa-server-playbook.yml`, hosts: `ipa`) —
  infrastructure only, no users:
  1. `ipa hbacrule-add allow_all --usercat=all --hostcat=all --servicecat=all --desc=…` (the installer
     ran `--no-hbac-allow`, so no rule exists yet; explicit categories make the posture
     self-documenting — recorded in §7).
  2. firewalld rich rule: **389/tcp from `192.168.2.0/24`** (permanent + immediate) — the port client
     enrolment and SSSD need.
- **The operator account — created manually by admin in the FreeIPA Web UI** (§2), given a one-time
  initial password via the UI Reset Password (§3), a forced new password at first login (§4), and the
  TOTP token `jarek-totp` enrolled on the uTrust NFC+ token (§5).
- **Key Vault** — no new secret. The role's only Key Vault read is the M1 admin password, used for its
  own admin ticket. The operator password and the TOTP seed are never stored there or anywhere else.

## Prerequisites

- [x] M1 + M2 complete — server on VM 250, restore drill passed ([runbooks 41](41-deploy-freeipa-server.md), [48](48-freeipa-backup-restore.md)).
- [x] The ephemeral M1 install-verification user is pruned — runbook 41 §9's `ipa user-del m1test`, so the
      directory is `admin` only before §2 (done 2026-12-16).
- [x] Controller has `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`, `AZURE_TENANT_ID` and the Ansible
      collections (`requirements.yml`); `automation` certificate in `ssh-agent`; `ansible-lint` available
      (only §1's playbook uses them — no other step needs a shell).
- [ ] A LAN workstation with a browser — **`https://ipa.internal`** reachable, admin password from AKV.
- [ ] The operator present — they choose their real password at the first login (§4) and keep it in
      their own password manager; the one-time password of §3 is a throwaway typed by admin.
- [ ] A **uTrust FIDO2 NFC+** token plus a Windows workstation with an NFC reader and the uTrust Key
      Manager — used once in §5; note the **encoding split**: FreeIPA's Key field is Base32, the Key
      Manager's slot is hex, both of the same bytes. OTP management needs the **NFC+** SKU, the plain
      905601 is rejected ([research 54](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md)).

---

## 1. Server-side role: `allow_all` + the 389 LAN rule (no users)

```powershell
chmod 755 /workspaces/Homelab /workspaces/Homelab/ansible   # dev container only
ansible-playbook ansible/workloads/freeipa/freeipa-server-playbook.yml --diff
```

All role steps are guarded/idempotent, secrets from AKV with `no_log`. The role creates **no directory
users** and finishes by asserting the `allow_all` rule exists with **User / Host / Service category: all**
— a green run *is* the §1 evidence, so nothing is checked by hand on the guest.

Confirm the posture in the browser: **Policy → HBAC Rules** shows exactly one rule, `allow_all`,
**Enabled**, carrying the deferral description; **Identity → Users** must still show `admin` only.

**Firewall choice, recorded:** enrolment and steady-state SSSD use **LDAP 389** (SASL GSSAPI — no
credentials in cleartext; ADR 34 governs plaintext *HTTP*, and 389 carries no plaintext auth), opened
**LAN-scoped**. **636 LDAPS stays open** from M1 for LDAPS consumers (Authentik in #165). Port 80 stays
closed. The port is exercised for real at client enrolment (M4) — that is its proof, not a manual check.

## 2. Create the operator in the FreeIPA Web UI (admin — manual)

Log in to **`https://ipa.internal`** as **`admin`** (password from AKV), then **Identity → Users → Add**:

1. **User login**: `jarek`
2. **First name** / **Last name**: the operator's (`Jarosław` / `Bagnicki`)
3. **Email address**: overwrite the auto-filled value with **`jarek@bagnicki.net`** — the Add dialog
   defaults to `jarek@lab.internal`, which is not a real mail domain and is not what ADR 43 records.
4. **Login shell**: `/bin/bash`
5. **Leave both password fields empty** — the account is created without a password.
6. **Add and Edit**, confirm the field values the dialog did not carry over (email, shell), then **Save**.

Verify: **Identity → Users** lists `jarek` as **Enabled** with mail `jarek@bagnicki.net`; the **Settings**
tab shows **Password** unset and **`jarek@LAB.INTERNAL`** as the principal alias.

## 3. One-time initial password (admin Reset Password — stored nowhere)

On the `jarek` user page: **Actions → Reset Password**, and admin types a **throwaway one-time password**
into **New Password** and **Verify Password**, then **Reset Password**. The dialog has no field for the
operator's real password — that value is never known to admin.

An admin reset is marked *expired*, so the **first login forces a change** — §4 is the operator generating
and entering their real password. The one-time password is used exactly once and then ceases to exist; it
is stored nowhere (not in Key Vault, not in argv, not in this repo).

## 4. First login — forced new password (Web UI)

In the browser, **Log out** so no admin session lingers, then log in at **`https://ipa.internal`** as
**`jarek`** with the **one-time password** from §3.

The login page detects the expired password and switches to its inline change form — a
**current password / new password / verify** trio under a **Reset Password and Log in** button. The
operator generates the real password in their own password manager (e.g. `openssl rand -base64 24` on
their workstation), enters it twice, and keeps it — never in Key Vault or this repo. The UI then completes
the login.

That completes step 1 — the forced change replaces the one-time password (realm history size is `0`, so
the throwaway value is never reusable). A password login cannot ask for a token, so §5 follows
immediately; until the token exists the account is single-factor.

> **Realm policy: Min lifetime 1 hour.** A *voluntary* change inside that window is refused with
> `IPA Error 4203: DatabaseError — "Too soon to change password"` (the password policy tab shows
> Max lifetime `90` days, Min lifetime `1` hour, History size `0`, Min length `8`). A *forced* change —
> expired password, e.g. right after **Actions → Reset Password** — bypasses it, which is why §3→§4 works
> back to back. To rotate a password sooner than the min lifetime, use the admin **Reset Password** path
> and let the next login force the change.

## 5. Enrol the TOTP token on the uTrust token

> **The two sides take different encodings of the same bytes.** FreeIPA's **Key** field is **Base32**
> (uppercase `A–Z` + `2–7`, `=` padding) — it rejects hex with `IPA Error 903: InternalError`. The uTrust
> Key Manager's OATH-TOTP slot is **hex**. Generate one random byte string and produce both.

**Step 1 — one secret, two encodings** (operator's own workstation; never leaves it):

```powershell
$hex = openssl rand -hex 20                       # 20 bytes — the OATH standard size
$bytes = for ($i = 0; $i -lt $hex.Length; $i += 2) { [Convert]::ToByte($hex.Substring($i,2),16) }
$alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'
$bits = -join ($bytes | ForEach-Object { [Convert]::ToString($_,2).PadLeft(8,'0') })
while ($bits.Length % 5) { $bits += '0' }
$b32 = -join (0..([math]::Floor($bits.Length/5)-1) | ForEach-Object { $alphabet[[Convert]::ToInt32($bits.Substring($_*5,5),2)] })
while ($b32.Length % 8) { $b32 += '=' }

"hex (uTrust):    $hex"
"base32 (FreeIPA): $b32"        # 20 bytes -> exactly 32 chars, no padding
```

The encoder matches the RFC 4226 / RFC 4648 vectors (`12345678901234567890` →
`GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ`). If `$b32` is not **32 characters**, stop — the input was not 20 bytes.

**Step 2 — create the token as `admin`** (logged out of `jarek`). On the `jarek` user page:
**Actions → Add OTP token**. The admin dialog is the only one with a **Key** field:

| Field | Value |
|---|---|
| Type | **Time-based (TOTP)** |
| Unique ID | `jarek-totp` |
| Owner | `jarek` (pre-filled) |
| **Key** | the **Base32** value from step 1 — *not* hex |
| Algorithm | `sha1` |
| Digits | `6` |
| Clock interval (seconds) | `30` — the field is blank by default and must be filled |

**Step 3 — program the token** with the **hex** value from step 1 in the uTrust Key Manager
(**Applications → OTP**, OATH-TOTP, SHA1 / 6 digits / 30 s) and **Finish** on *Key updated on token*.

**Step 4 — verify the token alone** before involving FreeIPA: put the cursor in Notepad and press the
token's button. A 6-digit code must appear and roll over every 30 s. Nothing appearing means the slot
write failed — fix that before going further.

> **Verify the token is time-based, not counter-based.** A TOTP token returns the **same six digits for the
> whole 30-second window**; an HOTP (OATH) token returns a **new code on every touch**. Touch the pad twice
> within a few seconds: identical digits = TOTP, different digits = HOTP. A counter-based token can never
> match a TOTP token in FreeIPA, so the login fails no matter how correct the password is. The Key Manager's
> three dropdowns above **Secret Key (hex)** decide this — set **TOTP / 6 / 30**, not OATH/HOTP.

**Step 5 — remove any earlier attempt.** Under **Authentication → OTP Tokens**, delete any auto-UUID
token left from a self-service attempt so `jarek-totp` is the only token.

> **A stale second token is a silent trap.** IPA accepts **any enabled token** owned by the user, so a
> leftover auto-UUID token lets a login succeed against the *wrong* seed and prove nothing. After step 5
> the list must show **exactly one** row. Confirm the token's own page reads Type `TOTP`, Algorithm
> `sha1`, Digits `6`, Clock interval `30`, Clock offset blank.

The seed is never stored in Key Vault, argv, Ansible output, or this repo — it exists only on the token
and as a value in LDAP. A lost token is deleted under **OTP Tokens** and re-enrolled with this step.

## 6. The M3 gate — Web UI login with password + TOTP

Log out, then log in to **`https://ipa.internal`** as **`jarek`**:

1. The password alone is **rejected** — the account now requires a second factor.
2. The password field's own placeholder is **“Password or Password+One-Time Password”**: IPA appends the
   code to the password in **one field** rather than opening a separate prompt. Enter the real password
   from §4 immediately followed by the token's current **6-digit code** — no space, no separator.
3. The UI accepts it and the session starts as `jarek`.

**That is the M3 gate**: a password + TOTP login to the domain with nothing handed to an external party.
Sanity-check the token object as admin under **Authentication → OTP Tokens** — `jarek-totp`, owner
`jarek`, type TOTP, enabled.

A client-side cross-check (`kinit jarek` through SSSD on an enrolled host, SSH with OTP over
keyboard-interactive) is first exercised at M4 fleet enrolment — this run's gate stands on the Web UI alone.

### If the code is rejected — `Sync OTP Token` (drift only)

The login page's **Sync OTP Token** button opens a form asking for **Username**, **Password**, **First OTP**,
**Second OTP** and **Token ID**. It exists to correct **clock drift**, not a wrong seed: two consecutive
codes let the server measure the token's offset instead of guessing a window. Use `jarek` / the password,
the current code, the **next** code after it rolls (≤30 s), and `jarek-totp`.

It cannot rescue a mis-programmed token — if the token produces no code at all in Notepad, or the seed on
the two sides differs, delete `jarek-totp` under **OTP Tokens** and re-run §5 with a freshly generated
20-byte secret.

## 7. Record the `allow_all` HBAC posture

- **Policy → HBAC Rules** shows exactly one rule, `allow_all`, with the deferral description — installed
  with `--no-hbac-allow` at M1 and added deliberately by the role in §1.
- Safe while `jarek` is the only human directory user; `svc-` workload users are `/sbin/nologin`.
- **Revisit triggers** (recorded in the ADR 43 amendment): a second human user, the ADR 44 guest
  amendment (guests must never obtain OS login), or a deny-by-default / central-`sudo` need.
- The ADR 43 amendment (2026-11-30) records that interactive logins now depend only on the IPA guest —
  password + TOTP are both local to the domain; the withdrawn 2026-11-28 cloud-IdP leg had made them
  depend on Entra reachability. Break-glass (fleet key + local admins) is unchanged.

## Execution status (paused 2026-12-16)

§1–§4 are **done and verified** against the live realm. §5 created the token but its mode is unresolved, so
**§6 has not passed yet**. The issue trail carries the same status:
[#164 comment](https://github.com/jaroslaw-bagnicki/Homelab/issues/164#issuecomment-7762847490).

| Step | State |
|---|---|
| `m1test` prune | ✅ directory is `admin` only |
| §1 `allow_all` + 389/tcp | ✅ playbook green, `changed=2`, role assertion passed |
| §2 `jarek` created | ✅ mail `jarek@bagnicki.net`, shell `/bin/bash`, no password at creation |
| §3 one-time password | ✅ expiry `2026-12-16 06:58:08Z` (forced change armed) |
| §4 forced change | ✅ expiry moved to `2027-03-16 06:59:14Z` |
| §5 token enrolled | ⚠️ `jarek-totp` exists and is the only token (TOTP / sha1 / 6 / 30, no offset); stale auto-UUID token deleted |
| §6 gate | ❌ **fails** — see the blocker below |

### Open blocker: the token appears to be counter-based

A login as `jarek` is rejected with *“The password or username you entered is incorrect”*, while the token
does type 6 digits into Notepad (so the keyboard path and the slot write both work). Two observed facts:

- **Each touch produces a new code.** A TOTP token must return the *same* six digits for the whole 30-second
  window; a new code per touch is HOTP behaviour, which can never match a time-based token regardless of the
  password.
- **The Key Manager offers no mode selector.** On this unit, `Applications → OTP → OATH-OTP` shows only
  **Secret Key (hex)** and **Finish** — no mode, digits or interval control, so the mode cannot be set from
  that page as originally assumed.

Because a HOTP code is rejected before the password is evaluated, **the password cannot yet be blamed or
cleared**. Next step is to settle the mode from the vendor manual
([`FIDO-uTrust-Key-Manager-Software-User-Manual.pdf`](../ca-signing-kit/v2-utrust-token/docs/FIDO-uTrust-Key-Manager-Software-User-Manual.pdf))
and, if the applet is HOTP-only, decide between changing the token object's type in FreeIPA or using a
different second factor.

> **Scrubbed 2026-12-19** (wind-down PR, [ADR 55](../decisions/55-withdraw-freeipa-domain.md)): this
> paragraph originally recorded the seed hex for slot reprogramming. A public repo must not carry a live
> credential — the value is deleted here, and the credential itself dies with the rollback
> ([runbook 52](52-retire-freeipa-domain.md) §7). If the slot is ever reprogrammed, read the seed from
> the directory instead; do **not** hand-convert Base32 to hex.

### Also outstanding

- **Password rotation is deferred** (the value was captured in a screenshot during this run). A voluntary
  change inside the realm's 1-hour min lifetime returns `IPA Error 4203`; **Actions → Reset Password** by
  admin bypasses it because a forced change is exempt.
- The user's authentication types read as **unset** in the UI even though the token is enrolled — worth
  confirming `otp` is actually asserted once the gate passes.

## Verification checklist

- [x] M1 test user pruned before §1 — **Identity → Users** showed `admin` only (2026-12-16)
- [x] §1 done: `freeipa-server-playbook.yml` green — `allow_all` (User/Host/Service category: all) + 389/tcp LAN-scoped rich rule, asserted by the role; the role created **no user** (2026-12-16, `changed=2`)
- [x] §2 done: `jarek` created in the Web UI by admin — login `jarek`, mail **`jarek@bagnicki.net`** (auto-filled `@lab.internal` overwritten), shell `/bin/bash`, no password at creation (2026-12-16)
- [x] §3 done: one-time initial password set via **Actions → Reset Password** (throwaway, stored nowhere) — password now `******`, expiry `2026-12-16 06:58:08Z`, so the forced change is armed (2026-12-16)
- [x] §4 done: first Web UI login as `jarek` forced the password change via the inline **Reset Password and Log in** form; expiry moved to 2027-03-16 06:59:14Z (2026-12-16)
- [ ] §5 done: one random 20-byte secret encoded **two** ways (`openssl rand -hex 20` for the uTrust, Base32 for FreeIPA's Key field — the wrong encoding returns `IPA Error 903`); `jarek-totp` created **as admin** with the Base32 Key and **Clock interval 30**; the hex programmed into the uTrust FIDO2 NFC+ OATH-TOTP slot (NFC+ SKU, research 54); **the token proven time-based** (two touches inside one 30 s window return the *same* code); the stale auto-UUID token **deleted** so exactly one token remains (verified: TOTP / sha1 / 6 / 30 / no offset); **no seed stored anywhere** — *(2026-12-16: token created, single, correct parameters, and it types codes — but it emits a new code per touch, so the time-based proof fails; see the blocker above)*
- [ ] §6 M3 gate: Web UI login as `jarek` succeeds with **password + TOTP code**, and fails with the password alone — *(blocked: rejected as wrong credentials while the token may be counter-based)*
- [ ] No operator account, password, or seed anywhere in the Ansible code (grep-verified: `grep -rn jarek ansible/` is empty) and none in Key Vault/argv/repo
- [ ] `allow_all` posture recorded (ADR 43 amendment 2026-11-30); HBAC/sudo deferral noted

## References

- [ADR 43](../decisions/43-freeipa-domain-realm.md) (amended 2026-11-28, rewritten 2026-11-30) · [ADR 34](../decisions/34-lan-tls-only.md)
- [Plan 01](../plans/01-identity-and-access-stack.md) milestone 2 · [research 54 — uTrust FIDO2 NFC+ PIV root diagnostic](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md) (NFC+ vs plain 905601) · [research 59](../research/59-entra-id-freeipa-authentik-federation.md) (withdrawn M3 leg; milestone-3 B2B analysis)
- [Runbook 41](41-deploy-freeipa-server.md) (M1, §9 the ephemeral test user pruned here) · [runbook 48](48-freeipa-backup-restore.md) (M2)
- [FreeIPA Web UI](https://ipa.internal) · [FreeIPA OTP tokens](https://freeipa.readthedocs.io/en/latest/plugins/otp.html)
