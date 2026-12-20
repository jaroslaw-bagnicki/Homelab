# Retire the FreeIPA Domain — Rollback of M1–M3

> Roll back everything the FreeIPA adoption built in the lab: the VM 250 `ipa` server on `pve2`
> (M1, [runbook 41](41-deploy-freeipa-server.md)), its `vzdump` backup job and archives (M2,
> [runbook 48](48-freeipa-backup-restore.md)), the operator account and uTrust TOTP token (M3,
> [runbook 51](51-freeipa-operator-account.md)), the LXC 217 `ipapilot` pilot (M3,
> [runbook 49](49-freeipa-pilot-client.md), **if it was ever created**), the Technitium DNS records,
> the Key Vault secrets and the Dogtag CA the offline fleet root signed.
> Decision: [ADR 55](../decisions/55-withdraw-freeipa-domain.md), superseding
> [ADR 43](../decisions/43-freeipa-domain-realm.md) · Tracker:
> [#164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164).
>
> ⚠ **Destructive.** This run destroys guests and deletes secrets. Nothing in the lab consumes the
> domain — no client ever enrolled and Authentik was never deployed — so the blast radius is the domain
> itself. Even so, **detect first (§1) and confirm each artifact exists before removing it**; several
> M3 artifacts may never have been created.
>
> ⚠ **Order matters.** Record the domain's final state (§2) and stop the backup job (§3) **before**
> destroying VM 250 (§6) — never destroy a guest whose backup job still runs.

## Why

[ADR 55](../decisions/55-withdraw-freeipa-domain.md) reverses the adoption: the domain was overkill for
a one-operator lab, its M3 login gate never passed, and nothing consumes it. The rollback returns
`pve2` to headroom, frees `.250` (and `.217`), and removes every credential and trust artifact the
adoption created. The knowledge is **not** in the guests — it lives in runbooks 41/48/49/51 and the
research thread, which stay in the repository as history. Nothing needs exporting before destruction.

## 1. Detect what exists

Run each check and record the result in the #164 comment **before** changing anything.

| Artifact | Check | Expected (from the runbooks) |
|---|---|---|
| VM 250 `ipa` on `pve2` | `qm list` on `pve2` | **exists** — M1+M2 completed 2026-11-28 |
| LXC 217 `ipapilot` on `pve1` | `pct list` on `pve1` | **probably absent** — M3 paused before runbook 49 §5 |
| Backup job for VM 250 | `pvesh get /cluster/backup --output-format yaml` on any node | **exists** — daily `02:30`, storage `local`, `keep-daily=7` |
| Backup archives | `ls /var/lib/vz/dump/vzdump-qemu-250-*` on `pve2` | **exist** — up to 7 daily copies |
| DNS records | `dig @192.168.2.240 ipa.internal A +short` and the SRV queries in §4 | **exist** |
| Directory contents | on the guest: `kinit admin`, then `ipa user-find` and `ipa otptoken-find`, then `kdestroy` | `admin` + **`jarek`**; token **`jarek-totp`** (M3 §2–§5 done 2026-12-16) |
| Key Vault secrets | `Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv \| Where-Object Name -like 'freeipa*'` | `freeipa-admin-password`, `freeipa-directory-manager-password`, `freeipa-test-user-password` (retired 2026-11-30); `freeipa-client-otp-ipapilot` **only if** runbook 49 §5 ran |
| uTrust OTP slot | uTrust Key Manager → **Applications → OTP** | one OATH slot holding the `jarek-totp` seed |
| Firewall rules beyond the guest | `pve2` host firewall, OPNsense rules for 88/389/464/636 toward `.250` | none expected — the rich rules lived in the **guest's own** firewalld |

> **Do not copy secrets into the issue or this runbook.** Record names and states only — no passwords,
> no OTP seed hex. (Runbook 51 recorded the seed hex during M3; the line is scrubbed in this PR — §7.)
>
> **Execution record — 2026-12-20** · read-only, from the dev container; full table in
> [#164 — comment 7885422537](https://github.com/jaroslaw-bagnicki/Homelab/issues/164#issuecomment-7885422537),
> recorded before any change:
>
> - VM 250 `ipa` on `pve2`: **exists, running** — as expected.
> - LXC 217 `ipapilot` on `pve1`: **exists, running** — deviation from "probably absent". Debian 13,
>   unprivileged, `fleetadm`+sudo, but **no freeipa-client, no `/etc/ipa`** → created, never enrolled
>   (runbook 49 stopped before client install). §5 applies, not N/A.
> - Backup job: **exists** — id `cb498751-e59c-4355-8636-912f1001cbbd` (node `pve2`, vmid 250, daily
>   `02:30`, storage `local`, snapshot, zstd, `keep-daily=7`, enabled).
> - Backup archives: **exist** — 8 sets in `/var/lib/vz/dump/` on `pve2` (manual 2026-11-28 + daily
>   12-14 → 12-20, ~2.6–2.9 GB each); eight despite `keep-daily=7` (initial manual + 7 dailies).
> - DNS @192.168.2.240: A `ipa.internal`→`.250`, PTR 250, **all 7 SRV records exist**; A
>   `ipapilot.lab.internal` and PTR 217 **absent**; `lab.internal` A→`.200` intact (keep).
> - Key Vault `homelab-bysxdb-kv`: 3 active `freeipa*` secrets (`freeipa-admin-password`,
>   `freeipa-directory-manager-password`, `freeipa-test-user-password`); **no**
>   `freeipa-client-otp-ipapilot`; soft-deleted list **empty**.
> - Firewall beyond the guest: `pve2` host firewall **disabled**, no rules. **OPNsense was never
>   deployed** — the live gateway `192.168.2.1` is the **Tenda Nova mesh**, so that leg is N/A.
>   Operator to confirm no Tenda port forwards toward `.250`/`.217`.
> - uTrust OTP slot: manual check pending — operator at Key Manager → Applications → OTP.

## 2. Record the domain's final state

For the history record only: paste the `ipa user-find` / `ipa otptoken-find` **output lists** (names,
no secrets) into the #164 comment. Then `kdestroy`. This is the last authenticated look at the realm.

> **Execution record — 2026-12-20** · last authenticated look at the realm; names only, no secrets
> (also in the #164 comment above). All ticket caches then destroyed on the guest (`kdestroy -A`,
> verified with `klist`):
>
> - `ipa user-find`: **admin**, **jarek** (Jarosław Bagnicki, UID 160200004)
> - `ipa otptoken-find`: **jarek-totp** (TOTP, owner jarek)

## 3. Stop the backup job, then delete the archives

On any cluster node:

```sh
pvesh get /cluster/backup --output-format yaml   # note the job's <id> targeting vmid 250
pvesh delete /cluster/backup/<id>
```

Then on `pve2`, list and **deliberately delete** the archives — they contain the domain database,
including the `jarek` account and the OTP seed:

```sh
ls /var/lib/vz/dump/vzdump-qemu-250-*
rm /var/lib/vz/dump/vzdump-qemu-250-*
```

The overview "What's Next" row *FreeIPA backup off `pve2`'s root disk* ends here — its bridge exists
only for a domain that no longer exists (§10 removes the row).

> **Execution record — 2026-12-20** · operator-confirmed, executed on `pve2` over SSH:
>
> - Backup job `cb498751-e59c-4355-8636-912f1001cbbd` deleted (`pvesh delete /cluster/backup/<id>`);
>   `pvesh get /cluster/backup` now returns `[]` — **no backup jobs remain in the cluster**.
> - All 8 `vzdump-qemu-250-*` sets removed from `/var/lib/vz/dump/` on `pve2` (manual 2026-11-28 +
>   daily 12-14 → 12-20 — logs, `.vma.zst`, `.notes`, `.protected`); the directory is now **empty**.
>   The domain database, the `jarek` account and the OTP seed survive only in VM 250 itself (§6)
>   and the Key Vault secrets (§8).
>
> **Next:** §4 (Technitium DNS records) awaits operator confirmation.

## 4. Remove the Technitium DNS records

Delete **by hand** through the Technitium UI or API on `edge` (the `technitium` role only adds —
runbook 41 §4 learned that SRV deletes go through the API). Remove exactly these:

| Record | Value |
|---|---|
| A `ipa.internal` | `192.168.2.250` |
| A `ipapilot.lab.internal` | `192.168.2.217` |
| PTR `250.2.168.192.in-addr.arpa` | `ipa.internal` |
| PTR `217.2.168.192.in-addr.arpa` | `ipapilot.lab.internal` |
| SRV `_kerberos._tcp` / `_udp.lab.internal` | `ipa.internal:88` |
| SRV `_kerberos-master._tcp` / `_udp.lab.internal` | `ipa.internal:88` |
| SRV `_kpasswd._tcp` / `_udp.lab.internal` | `ipa.internal:464` |
| SRV `_ldap._tcp.lab.internal` | `ipa.internal:389` |

**Keep** the A record `lab.internal → 192.168.2.200` — that is the `lab` node's own name, not a
FreeIPA artifact.

In the **same PR** as the teardown, delete the matching entries from
`ansible/roles/technitium/defaults/main.yml` (`ipa.internal`, `ipapilot.lab.internal`, both PTRs, all
seven SRV records) so the code stops declaring them; re-running `playbook-technitium.yml` must then
leave them absent.

Verify from a LAN client — query Technitium directly:

```sh
dig @192.168.2.240 ipa.internal A +short            # no 192.168.2.250
dig @192.168.2.240 _kerberos._tcp.lab.internal SRV +short   # empty
dig @192.168.2.240 lab.internal A +short            # still 192.168.2.200
```

The `*.internal` wildcard (→ `edge`, `.240`) may answer for `ipa.internal` — that is expected and
harmless; what matters is that no record points at `.250`/`.217` anymore.

> **Execution record — 2026-12-20** · operator-confirmed, executed via the Technitium API on `edge`
> (`127.0.0.1:5380` over SSH; admin password from Key Vault piped via stdin, never on a command line):
>
> - Deleted 9 live records: A `ipa.internal` (`.250`), all 7 SRV (`_kerberos._tcp/_udp` and
>   `_kerberos-master._tcp/_udp` :88, `_kpasswd._tcp/_udp` :464, `_ldap._tcp` :389 → `ipa.internal`),
>   and PTR `250.2.168.192.in-addr.arpa`. The A `ipapilot.lab.internal` and PTR 217 records were
>   **never created live** (§1) — nothing to delete there.
> - The PTR delete call returned a spurious `no such record exists` error, but the record is
>   verifiably gone: zone listing shows only NS+SOA (serial 6→7) and `dig -x 192.168.2.250` is empty.
> - Verified by `dig @192.168.2.240` from `lab`: all seven SRV empty, PTR 250/217 empty,
>   `ipa.internal` answers only via the `*.internal` wildcard (→ `edge` `.240` — expected, harmless),
>   `lab.internal` A still `192.168.2.200`.
> - Code: matching declarations removed from `ansible/roles/technitium/defaults/main.yml`
>   (`ipa.internal`, `ipapilot.lab.internal`, both PTRs, all 7 SRV — `technitium_ptr_records` and
>   `technitium_srv_records` now empty) so re-running `playbook-technitium.yml` leaves them absent.
>
> **Next:** §5 (destroy pilot LXC 217) awaits operator confirmation.

## 5. Destroy the pilot LXC 217 (if it exists)

On `pve1` — skip and mark N/A if §1 showed it was never created:

```sh
pct stop 217 || true                                   # no-op when already stopped
pct destroy 217
pct list                                            # 217 gone
ping -c1 192.168.2.217                              # no answer — .217 is free again
```

> **Execution record — 2026-12-20** · operator-confirmed, executed on `pve1` over SSH:
>
> - §1 found the container **exists** (deviation from "probably absent") but never enrolled —
>   destroyed as planned, not skipped.
> - `pct stop 217` + `pct destroy 217`: logical volume `vm-217-disk-0` removed; `pct list` now
>   shows only 214 (`vtstack`) and 215 (`ca`).
> - `ping 192.168.2.217`: 100% packet loss — `.217` is free again.
>
> **Next:** §6 (destroy VM 250 `ipa` on `pve2`) awaits operator confirmation.

## 6. Destroy VM 250 `ipa` on `pve2`

```sh
qm stop 250 || true                                    # no-op when already stopped
qm destroy 250 --purge                                 # --purge removes the disk from storage
qm list                                             # 250 gone
ping -c1 192.168.2.250                              # no answer — .250 is free again
```

> **Execution record — 2026-12-20** · operator-confirmed, executed on `pve2` over SSH:
>
> - `qm stop 250` + `qm destroy 250 --purge`: logical volume `vm-250-disk-0` removed, VM purged
>   from related configurations. `qm list` on `pve2` is now **empty** — the domain database, the
>   `jarek` account and the LDAP copy of the OTP seed are **permanently destroyed**.
> - `ping 192.168.2.250`: 100% packet loss — `.250` free; `lvs` shows no 250 volumes remain.
>   `pve2`'s guest block `25x` (`.250–.254`) is entirely free again.
> - The guest's own firewalld rich rules died with it. §1 verified no IPA port rules on the `pve2`
>   host firewall (disabled, no `host.fw`/`cluster.fw`); OPNsense was never deployed (N/A).
>   Operator to confirm no Tenda port forwards toward `.250`/`.217`.
>
> **Next:** §7 (clear the uTrust OTP slot — manual, operator at the Key Manager).

The guest's own firewalld rich rules (22, 88, 464, 443, 636, plus the M3 389/tcp LAN rule) die with
it. Confirm §1 found no IPA port rules on the `pve2` host firewall or OPNsense; if any exist, remove
them now. `pve2`'s guest block `25x` (`.250–.254`) is entirely free again.

## 7. Clear the uTrust FIDO2 NFC+ OTP slot

In the uTrust Key Manager: **Applications → OTP → delete the OATH slot**. The seed existed in three
places: the LDAP copy (destroyed with VM 250, §6), this slot (cleared here), and **public git history** —
that copy is permanently compromised. Clearing the live copies revokes the credential, but the
disclosed value must **never be reused**: any future TOTP enrolment generates a fresh seed.

> **Scrubbed in the wind-down PR** ([ADR 55](../decisions/55-withdraw-freeipa-domain.md)): runbook 51
> recorded the seed hex for reprogramming; that line is redacted there. The credential itself dies in
> this run — the LDAP copy with VM 250 (§6), the token slot below.

> **Execution record — 2026-12-20** · manual step, performed by the operator in the uTrust Key
> Manager (Applications → OTP → OATH slot deleted) and confirmed to the agent. The seed's three
> copies now stand at: LDAP — destroyed with VM 250 (§6); token slot — **cleared here**; public git
> history — permanently compromised, never to be reused (any future TOTP enrolment generates a
> fresh seed).
>
> **Next:** §8 (purge the Key Vault secrets) awaits operator confirmation.

## 8. Purge the Key Vault secrets

```powershell
Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv | Where-Object Name -like 'freeipa*'
# expected: freeipa-admin-password, freeipa-directory-manager-password,
#           freeipa-test-user-password, maybe freeipa-client-otp-ipapilot
Remove-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name <name> -Force   # each one
```

If the vault has soft-delete enabled, purge each removed secret
(`Remove-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name <name> -InRemovedState -Force`) so the
install passwords are unrecoverable. Then verify **both** lists are empty — the active list and the
soft-deleted list (a failed purge leaves a recoverable secret the active list cannot see):

```powershell
Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv | Where-Object Name -like 'freeipa*'
Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -InRemovedState | Where-Object Name -like 'freeipa*'
```

> **Execution record — 2026-12-20** · operator-confirmed, executed from the dev container
> (Azure PowerShell):
>
> - Removed the 3 active secrets (`freeipa-admin-password`, `freeipa-directory-manager-password`,
>   `freeipa-test-user-password`); all 3 appeared in the soft-deleted state and were **purged**
>   (`-InRemovedState -Force`) — unrecoverable. (`freeipa-client-otp-ipapilot` never existed.)
> - Verified: active list `[]` and `-InRemovedState` list `[]` — no `freeipa*` secrets remain in
>   either list.
>
> **Next:** §9 (retire the Dogtag CA record — serial from the signing workstation) awaits operator
> confirmation.

## 9. Retire the Dogtag CA record

The IPA CA certificate was signed by the offline fleet root in the ca-signing-kit ceremony
([v1 `04-signing-ipa-ca.md`](../ca-signing-kit/v1-ironkey/04-signing-ipa-ca.md), superseded by the v2
`New-IpaCa.ps1` path). ADR 38 operates **no CRL/OCSP**, so retirement is: the private key destroyed
with VM 250 (§6), the certificate's serial recorded here, and a check that no client trusts it.

```powershell
# on the signing workstation, from the kit's copy of the signed cert:
openssl x509 -in ipa-ca.crt -noout -serial -dates
```

Record the serial and dates in the #164 closing comment. Then verify fleet trust stores carry only
the fleet root and the `step-ca` keys — the `ca_trust` role has no IPA entries (grep-verified), so
any `ipa-ca.crt` found in a client's trust store was a hand import and must be deleted.

> **Execution record — 2026-12-20** · executed from the dev container:
>
> - Serial and dates read from the kit's copy in the repo (`docs/ca-signing-kit/ipa-ca.crt`):
>   serial `368CFCE5393D43159345FC04C42719DC`, valid 2026-11-22 → 2027-11-22, subject
>   `O=LAB.INTERNAL, CN=Certificate Authority`, issuer `CN=Homelab Internal CA` (the offline fleet
>   root). To be recorded in the #164 closing comment at §11 (GH comments on operator request).
> - Private key destroyed with VM 250 (§6); ADR 38 operates no CRL/OCSP, so recording the serial is
>   the whole retirement.
> - Trust stores: `ca_trust` role grep — no IPA entries. Subject search (`LAB.INTERNAL`) across
>   `/etc/ssl/certs` + `/usr/local/share/ca-certificates` on `lab`, `pve1`, `pve2`, `edge`,
>   `vtstack`, `ca`: **no host carries the IPA CA**. `nas` (192.168.2.209) was offline during the
>   run (ARP INCOMPLETE — could not be checked); the operator confirmed on 2026-12-20 that the
>   Dogtag CA was **never installed on `nas`**, closing the gap.
>
> **Next:** §10 (state docs tombstones) awaits operator confirmation.

## 10. Update the state docs — same PR as the teardown

Per the state-docs rule, the map changes in the same change as the teardown:

- `docs/overview.md` — VM 250 row → 🪦 retired (keep the row, mark it); the **FreeIPA** workload row →
  retired with the [ADR 55](../decisions/55-withdraw-freeipa-domain.md) link; remove the *FreeIPA backup
  off `pve2`'s root disk* "What's Next" row (its work item ended in §3).
- `docs/hardware.md` — the `pve2` row's "VM 250 `ipa` deployed" clause → removed/tombstoned.
- `docs/workloads.md` — the FreeIPA row → marked retired, pointing at ADR 55 and this runbook.
- `CHANGELOG.md` — **update** the existing wind-down entry (one entry per workstream), do not add a
  second one.

> **Execution record — 2026-12-20** · operator-confirmed, repo documentation only:
>
> - `docs/overview.md` — VM 250 row tombstoned 🪦 (retired 2026-12-20, runbook 52 link); FreeIPA
>   workload row marked 🪦 withdrawn with the ADR 55 link; the *FreeIPA backup off `pve2`'s root
>   disk* row removed (it sat in **Not Scheduled**; its bridge ended at §3).
> - `docs/hardware.md` — pve2 Role clause: "VM 250 `ipa` deployed" → 🪦 retired 2026-12-20.
> - `docs/workloads.md` — FreeIPA row marked 🪦 retired, pointing at ADR 55 + this runbook.
> - `CHANGELOG.md` — existing wind-down entry updated in place ("M1–M3 torn down per runbook 52"),
>   no second entry added.
>
> **Next:** §11 (close the trackers; repo wind-down is a separate PR) awaits operator confirmation.

## 11. Close the trackers and wind down the repo

- **#164** — comment with the §1 detection table, the §9 CA serial, and the executed checklist; close.
- **#165** (LDAPS for Authentik) — its premise (FreeIPA as the LDAPS source) is withdrawn; comment
  pointing at ADR 55 + the amended ADR 44, then close or rescope to the Authentik-local deployment.
- **#168** (workload identity implementation) — same: point at the ADR 45 amendment, close or rescope.
- **Repo wind-down (separate PR, its own review)** — runbooks 41/48/49/51 are already marked retired
  (index + headers) and plan 01 is refreshed in the withdrawal PR; remove or retire `ansible/workloads/freeipa/`, the
  `ipa_host` / `ipa_client` / `freeipa_server` roles, `host_vars/ipa.yml` + `ipapilot.yml`, the
  inventory entries and `playbook-ipa.yml` / `playbook-ipapilot.yml`; add retired banners to the ca-signing-kit IPA docs, research 41/46/48/51/59 and idea 13.
  The ADRs themselves already carry their amendments — no further edits there.

> **Execution record — 2026-12-20** · operator-directed onto this branch (the "separate PR" note
> above overridden by the operator):
>
> - **Trackers** — #164 closing comment posted (CA serial `368CFCE5393D43159345FC04C42719DC` +
>   executed checklist; the issue was already closed after PR #220); #165 and #168 commented
>   (ADR 55 + amended ADRs 44/45) and closed as *Not planned*.
> - **Repo wind-down** — removed `ansible/workloads/freeipa/` (incl. its `freeipa_server` role),
>   roles `ipa_host`/`ipa_client`, `host_vars/ipa.yml` + `ipapilot.yml`, the `ipa` inventory entry
>   and the `[ipaclients]` group, `playbook-ipa.yml`/`playbook-ipapilot.yml`, and
>   `scripts/New-HomelabFreeIpaPasswords.ps1` (removed beyond the list above: it would have
>   recreated the purged Key Vault secrets — flagged to the operator). References cleaned in
>   `playbook-security.yml`, `ansible/README.md`, `roles/README.md`, `docs/workloads.md`,
>   `docs/plans/01` and runbook 40; inventory re-validated (`ansible-inventory --list`) and
>   `playbook-security.yml` re-linted (0 failures). Retired banners added to the ca-signing-kit
>   IPA docs (v1 `04-signing-ipa-ca.md`, v2 `New-IpaCa.ps1`, both kit READMEs) and research
>   41/46/48/51/59 + idea 13. Runbooks 41/48/49/51 already carried retired banners (headers +
>   index) from PR #220; ADRs untouched per above.
> - **Caveats** — the `nas` (192.168.2.209) trust store could not be checked during the run (host
>   offline, ARP INCOMPLETE); the operator confirmed on 2026-12-20 that the Dogtag CA was never
>   installed on `nas`, so the CA-serial checklist box is checked. Tenda port forwards toward
>   `.250`/`.217` remain operator-confirmed (OPNsense was never deployed; the live gateway is the
>   Tenda Nova mesh).
>
> **CR iteration (PR #224 review)** — review remarks resolved 2026-12-20: retired markers added to the
> remaining kit docs (v1 README entries, v2 `03-sign.md` section), the overview.md workload-row
> tombstone re-applied (lost to a same-file edit race during §10; all other edits audited and intact),
> and ADR 55 amended (header + decision #6) to authorize the ansible code removal.

## Verification checklist

- [x] §1 detection table recorded in the #164 comment before any change
- [x] Backup job deleted; no `vzdump-qemu-250-*` archives remain on `pve2`
- [x] `dig`: no record points at `.250`/`.217`; all seven SRV records gone; `lab.internal` A (`.200`) intact
- [x] `pct list` on `pve1`: no 217 · `qm list` on `pve2`: no 250 · both IPs answer nothing
- [x] No IPA port rules on the `pve2` host firewall or OPNsense
- [x] uTrust OTP slot cleared
- [x] `Get-AzKeyVaultSecret` (active **and** `-InRemovedState`): no `freeipa*` secrets remain in either list
- [x] Dogtag CA serial recorded in the #164 comment; no client trust store carries `ipa-ca.crt`
- [x] `docs/overview.md` / `docs/hardware.md` / `docs/workloads.md` tombstones in the same PR
- [x] #164 closed with the summary comment; #165 and #168 commented

## References

- [ADR 55 — withdraw FreeIPA](../decisions/55-withdraw-freeipa-domain.md) · [ADR 43](../decisions/43-freeipa-domain-realm.md) (superseded) · [ADR 42](../decisions/42-pki-topology-sibling-cas.md) · [ADR 38](../decisions/38-private-ca-hierarchy-and-custody.md)
- [Runbook 41](41-deploy-freeipa-server.md) · [runbook 48](48-freeipa-backup-restore.md) · [runbook 49](49-freeipa-pilot-client.md) · [runbook 51](51-freeipa-operator-account.md)
- Tracker: [#164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164)
