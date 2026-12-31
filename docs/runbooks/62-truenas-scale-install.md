# Beetle M-III NAS — TrueNAS SCALE M1: Initial Install & Base Configuration

> **Implementation runbook for [issue #187 — Replace Beetle NAS OS: OMV to TrueNAS Scale](https://github.com/jaroslaw-bagnicki/Homelab/issues/187), milestone M1 (initial TrueNAS setup).**
> Covers the pre-flight gates, the TrueNAS SCALE install to the SanDisk SSD, and base
> configuration (static IP, admin access, updates, first-login hardening). The hardware and
> BIOS picture is [research 32](../research/32-wincor-beetle-m3-hardware-diagnostic.md); the
> OMV install this replaces is [runbook 32](32-beetle-m3-omv-setup.md); the direction is
> [idea 17](../ideas/17-truenas-vs-omv-nas-os.md) option C. Runs at the **direct console** —
> the Beetle has no out-of-band management.
>
> ⚠ **Status: ⏸ authored 2026-12-31, NOT executed.** Written to be executed later under
> operator supervision, one step at a time with a stop-and-prompt after each (the runbook
> 52/54/60/61 execution pattern); each executed § fills in an **Execution record** blockquote
> and the checkboxes below.
>
> ⚠ **Scope — M1 only.** The destructive ZFS re-pool of the 2× Seagate (`md0` → ZFS mirror)
> and the first workload backup are **M2**, a gated follow-up — see [Follow-ups](#follow-ups).
> Nothing in this runbook may destroy, repartition or create a pool on the Seagates.
>
> ⚠ **Rescopes recorded in #187 (binding):**
> - **RAM upgrade 8 → 16 GB DEFERRED** (operator decision 2026-12-31) — the install proceeds
>   on the current **8 GB** (TrueNAS's documented floor); the upgrade is a post-cutover
>   follow-up, not a prerequisite.
> - **OMV is treated as dead** (operator decision 2026-12-22) — no interim backup leg on OMV;
>   the NAS serves nothing between M1 and M2.
> - **Identity / realm join DEFERRED** — FreeIPA was withdrawn ([ADR 55](../decisions/55-withdraw-freeipa-domain.md));
>   the identity leg is [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md)'s bare MIT KDC vs an
>   interim plain share (undecided). **No Kerberos, realm-join or share-ACL identity
>   configuration in this runbook** — fleet-wide propagation and the identity leg are tracked
>   in [#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278).
> - **Runbook 32 is NOT rewritten here** — that is separate work (#187 Record item).

## Goals

- Resolve the **pre-flight gates** as explicit checklist steps (§1–§4): the `md0` working-set
  disposition with a staged, **verified** rollback copy; the superseding TrueNAS ADR
  **Accepted**; the rehearsal done; the ML110 standby boot-tested.
- Install **TrueNAS SCALE** on the **SanDisk X600 128 GB SSD** — non-destructive: the
  Seagates stay **disconnected** for the whole of M1.
- Base configuration: static IP **`192.168.2.209`** ([ADR 31](../decisions/31-static-address-scheme.md)),
  hostname **`nas`**, admin access, pending updates applied, first-login hardening
  (HTTPS-only UI per [ADR 34](../decisions/34-lan-tls-only.md), dedicated admin account,
  config backup taken, native UPS secondary per [ADR 39](../decisions/39-nut-host-native.md)).
- **No pool, no share, no export, no identity configuration** — all M2 / #278.

## Status

Authored 2026-12-31, before execution — the checklist fills in as the install runs.

- [ ] §1 `md0` working set inventoried; disposition decided; rollback copy staged **and verified**
- [ ] §2 Rehearsal done (idea 17 A2 — TrueNAS in a VM on `pve2` or on a spare SSD)
- [ ] §3 ML110 standby re-addressed to a free `20x` and boot-tested (boot-and-serve-one-file)
- [ ] §4 Superseding TrueNAS ADR (amending ADR 29/31) **Accepted** — recorded, gates M2
- [ ] §5 TrueNAS SCALE installed on the SanDisk SSD; Seagates untouched
- [ ] §6 First login done; admin access hardened; pending updates applied
- [ ] §7 Static IP `192.168.2.209` + hostname `nas` set and verified from the LAN
- [ ] §8 First-login hardening complete (HTTPS-only UI, config backup offline, UPS secondary)
- [ ] No pool created on the Seagates; no share/export/identity configured (M2 / #278)

---

## Prerequisites

### Access

No out-of-band management — all steps run from a **keyboard + monitor** attached to the Beetle.
The pre-flight steps (§1–§3) run while the live OMV install is still up, from a LAN
workstation over SSH ([fleet-connect skill](../../.agents/skills/fleet-connect/SKILL.md)).

### Hardware state (from research 32 — confirm on the unit)

| Device | Model | Serial | Role |
|---|---|---|---|
| `sda` (letter rotates) | SanDisk X600 `SD9SB8W-128G` 128 GB SSD | `191702804011` | **TrueNAS OS target** (SMART PASSED) |
| — | Seagate ST1000VT001-1RE172 1 TB 2.5" | `WDES3KB7` | `md0` member — **stays disconnected in M1** |
| — | Seagate ST1000VT001-1RE172 1 TB 2.5" | `WL10C3NG` | `md0` mirror — **stays disconnected in M1** |
| — | HP ProLiant ML110 G5 | — | powered-off **standby** (OMV retained, §3) |

> **Device letters are a snapshot, not an identity.** They rotate between boots on unchanged
> hardware (measured in [runbook 32 §5](32-beetle-m3-omv-setup.md#5-create-the-mdadm-raid1-array));
> the **serial** is the only stable handle. Never trust `/dev/sdX`.

- NIC — Intel I219-V `enp0s31f6`, MAC `00:01:2e:8e:14:0d` (confirm the interface name at the console).
- CPU — Pentium G4400 (2C/2T); RAM — **8 GB DDR4, one free slot (CHA1)** — the 16 GB upgrade is
  deferred (operator decision 2026-12-31); 8 GB is TrueNAS's documented floor, so the install
  proceeds as-is.
- SATA — **5 ports**: 0 *white* = SanDisk SSD, 1 *blue* / 2 *black* = the two Seagates, plus empty
  **mSATA (3) and M.2 (4)**.
- Boot — **`LEGACY`**; Secure Boot is absent on this board. Do not change the boot mode.
- BIOS settings (`Restore AC Power Loss = Last State`, Wake-on-LAN `Enabled`) — already set per
  [runbook 32 §1](32-beetle-m3-omv-setup.md#1-phase-0-close-out--bios-configuration--memtest86);
  re-apply after any battery swap or CMOS clear.

### Media & tools

- **TrueNAS SCALE ISO** — the current stable release from [truenas.com/download](https://www.truenas.com/download/)
  (25.10 or later, Debian 13 base). **Pin the exact version at execution** and confirm the
  installer/UI menu paths against that release — appliance screens move between versions.
- **Ventoy USB** — reuse the Kingston DataTraveler 3.0 stick; copy the ISO onto it. The board is
  in **`LEGACY`** boot mode; if the ISO fails to boot under Ventoy's default mode, retry Ventoy's
  *normal* (safe) mode for that ISO, or write a dedicated stick with `dd`.
- A **spare SSD** (for the §2 rehearsal on the Beetle's free SATA ports) or a VM slot on `pve2`.

> ⚠ **Disconnect the 2 Seagates before the install and leave them disconnected for all of M1.**
> The install is non-destructive only because the data disks are physically absent. Reconnect
> them in M2, under its own gates.

---

## 1. Pre-flight gate — measure `md0`, decide the disposition, stage and VERIFY the rollback

> **This gate hard-blocks M2 (pool destruction).** The install in §5 is non-destructive, but no
> step beyond this runbook may touch the Seagates until this gate — and the §4 ADR gate — are
> recorded as passed. An unverified copy is not a rollback.

Run against the **live OMV install** (still up at this point), from a LAN workstation:

1. **Inventory the `md0` working set** — what is actually on the array, and how big:

   ```sh
   ssh fleetadm@192.168.2.209 'df -h /srv/dev-disk-by-uuid-*; sudo du -sh /srv/dev-disk-by-uuid-*/* 2>/dev/null | sort -h'
   ```

   Record the total. The single number that decides the rollback shape: does the working set fit
   the ML110 standby's **~500 GB usable** `md0` (RAID1 of 2× 500 GB)?
2. **Decide the disposition** (operator decision, recorded in the execution record):
   - **Real data rollback** — the working set fits the ML110's ~500 GB: stage a full copy there.
   - **OS/service-only rollback** — it does not fit: the rollback is booting the standby's intact
     OMV install and re-pointing consumers; the `md0` working set is then **explicitly disposed**
     (a recorded operator decision, not a silent loss).
   - Either way the **`md0` disposition is resolved here** — staged verified copy or explicit
     disposal — before any destructive re-pool. Note: [ADR 02](../decisions/02-backup-strategy-restic-blob.md)'s
     restic/B2 repositories do **not** cover the Beetle — they protect the backup streams only,
     not `md0`.
3. **Stage the copy** (if the data-rollback path was chosen) — copy the working set to the
   standby's `md0` over the LAN (the standby is re-addressed and boot-tested in §3 first), or to
   another target with sufficient free space.
4. **VERIFY the copy** — the gate is a restore proof, not a copy exit code:
   - file count and total bytes match on source and target (`du -sb` / `find | wc -l` both sides);
   - **spot-restore**: read back a sample of files from the copy and checksum-compare
     (`sha256sum` source vs copy);
   - for any restic repository on `md0`: `restic check --read-data` against the **copy**.

**Verify:** the disposition decision and the verification evidence are written into this runbook's
execution record. **M2 stays blocked until this gate and §4 have passed.**

## 2. Pre-flight gate — rehearse (idea 17 A2)

Before the cutover day, see the TrueNAS installer and UI once already:

- **TrueNAS in a VM on `pve2`** (or on a **spare SSD** in the Beetle's free SATA ports — mSATA (3)
  or M.2 (4); the ML110 is **not** a trial target, it is the standby), building a throwaway pool:
  installer, ZFS mirror pool, dataset/share/ACL screens, one NFS export, one SMB share.
- Purpose: the cutover day is the **second** time these screens are seen, not the first. Nothing
  learned here is production data; the throwaway pool is destroyed after.

**Verify:** rehearsal notes (installer flow, pool-creation screen, share/ACL screens) recorded in
the execution record; the throwaway environment destroyed.

## 3. Pre-flight gate — standby re-addressed and boot-tested

The ML110 stays the powered-off emergency NAS ([idea 17](../ideas/17-truenas-vs-omv-nas-os.md)
option A) — but a standby that is never booted is a rumour of a backup.

1. **Re-address before its next boot** — `.210` collides with VM 210 ([ADR 31](../decisions/31-static-address-scheme.md)):
   at the ML110's console, **with the NIC unplugged**, set a free `20x` address (`.203`–`.208`)
   or DHCP, so the first boot at the new address cannot land on top of the HA VM.
2. **Boot-and-serve-one-file test** — boot it, confirm the OMV install comes up, the arrays
   assemble, and it serves one known file over SMB; then power off. Schedule this test before the
   cutover, not after (expect the 2010-era drives to need a check when they wake).

**Verify:** the standby booted, served one file, and is powered off again at its new address;
the test date recorded in the execution record.

## 4. Pre-flight gate — superseding TrueNAS ADR Accepted

The TrueNAS cutover **supersedes [ADR 29](../decisions/29-nas-backup-target-beetle-m3-omv.md)'s
OS choice** and amends [ADR 31](../decisions/31-static-address-scheme.md) (ML110 retained as
standby, not retired). That ADR — the #187 Record item — must be **Accepted before any pool
destruction** (it hard-blocks M2 together with §1). It also settles the appliance-tax questions
this runbook deliberately does not: the Ansible exception for `nas` (do **not** run
`playbook-nas.yml` against TrueNAS — see §8), the Netdata/Fluent Bit posture, and the monitoring
story.

**Verify:** the superseding ADR — [ADR 62](../decisions/62-truenas-scale-on-beetle.md), authored in
the same PR, status Proposed pending review — reaches status **Accepted**; its number and link
recorded in the execution record. (This checkbox is ticked at execution, once the ADR is
Accepted — not before.)

## 5. Install TrueNAS SCALE on the SanDisk SSD

> ⚠ **Detection before destruction — confirm the target disk by SERIAL.** The installer lists
> disks by model; both Seagates share one identical model string and the SSD has rotated through
> `sda`/`sdb`/`sdc` on unchanged hardware ([runbook 32 §5](32-beetle-m3-omv-setup.md#5-create-the-mdadm-raid1-array)).
> With the Seagates **disconnected**, the only disk present must be the SanDisk X600
> (serial `191702804011`). If any second disk appears, stop — power off, re-check the cabling.

With **only the SanDisk SSD attached**:

1. Boot the Ventoy stick → the TrueNAS SCALE installer (console UI).
2. Select **Install/Upgrade** → confirm the target is the **SanDisk X600 128 GB** (verify model
   and capacity on the disk-selection screen; serial where shown).
3. Set the **root password** when prompted — record it in the fleet password manager
   ([runbook 60](60-deploy-bitwarden.md)); never commit it.
4. Boot mode: the board is **`LEGACY`** — install in the mode the installer offers for a BIOS
   boot; do not change the board's boot-mode setting.
5. On completion the machine reboots — **remove the USB stick**.
6. The console setup menu shows the **DHCP-assigned IP** and the URL for the web UI. Note it.

**Verify:** the console menu shows a lease; the UI answers on the DHCP IP; **the Seagates are
still disconnected** (power off, visual check, power on) before continuing.

## 6. First login, admin access, updates

Confirm the exact first-login flow and menu paths against the **pinned release** at execution —
appliance screens move between versions.

1. **First login** at the DHCP IP (`http://<dhcp-ip>` — the UI redirects to HTTPS once §8
   configures the certificate). Log in with the administrative credential created at install
   (root password from §5; recent SCALE releases prompt for or offer a dedicated admin user on
   first login — follow the UI). **Change the password immediately** if the flow used a default.
2. **Dedicated admin account** — create a named administrator user for day-to-day UI access
   (root stays break-glass), store the credential in the fleet password manager
   ([runbook 60](60-deploy-bitwarden.md)); enable MFA for the admin user if the pinned release
   offers it for local users.
3. **Updates** — apply all pending updates for the pinned release train (System → Update in the
   UI). **Appliance upgrades are whole-system events** ([idea 17](../ideas/17-truenas-vs-omv-nas-os.md)
   risks): take a config backup first (§8), and prefer staying on the release the ISO installed
   unless a fix is needed.
4. **Timezone + NTP** — set the timezone and confirm time sync (the fleet standard is `Etc/UTC`;
   Kerberos later will need <5 min skew — [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md)).

**Verify:** UI reachable on HTTPS after the update; admin login works; the update page reports
no pending updates; time synchronized.

## 7. Static IP `192.168.2.209` and hostname `nas`

Per [ADR 31](../decisions/31-static-address-scheme.md), the NAS owns `192.168.2.209`
(physical-server block):

- **Network → Interfaces** (confirm exact path on the pinned release) → edit the LAN interface
  (Intel I219-V, MAC `00:01:2e:8e:14:0d`; confirm the interface name at the console):
  - Address: **static `192.168.2.209/24`**, gateway `192.168.2.1`, DNS **`192.168.2.240`**
    (the fleet resolver on `edge` — [ADR 40](../decisions/40-internal-dns-proxy-edge.md)).
- **Hostname `nas`, domain `internal`** — the LAN name space ([ADR 37](../decisions/37-lan-name-space-internal.md)),
  so the FQDN is **`nas.internal`** ([ADR 33](../decisions/33-fleet-node-hostnames.md) — the node
  is named for its fleet role; `omv` names the ML110's workload and is not reused).
- Apply. The UI session drops — reconnect at **`https://192.168.2.209`**.

**Verify from a LAN workstation:** `ping 192.168.2.209`; `nslookup nas.internal` resolves via the
fleet resolver (the Technitium `nas.internal` A record already points at `.209` from the OMV era —
confirm it still does; the `omv.internal` Caddy site re-point/rename is fleet propagation,
[#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278), not this runbook).

## 8. First-login hardening

1. **HTTPS-only UI** — mandated by [ADR 34](../decisions/34-lan-tls-only.md): no plaintext
   management. Issue/install a certificate for the UI (self-signed for `nas.local` covers the
   direct `https://192.168.2.209` access, the [runbook 32 §4d](32-beetle-m3-omv-setup.md#4d-https-only-web-ui)
   pattern; the fleet-facing name is served by the `edge` Caddy with a `step-ca` leaf — that
   re-point is #278). Enable **HTTP → HTTPS redirect**; verify nothing serves plaintext content.
2. **SSH stays disabled** — the fleet's Ansible enrollment (`playbook-nas.yml`: `common →
   security → nut_client → netdata`) **must not be run against TrueNAS**: the appliance replaces
   system files on update and the roles install Debian packages and manage systemd/UFW
   (`fleetadm`, [ADR 28](../decisions/28-fleet-admin-account-and-key.md)). The supported access
   path for `nas` (SSH or not, monitoring, log shipping) is settled by the **superseding ADR
   (§4)** and fleet propagation (#278) — until then the management plane is **console + UI only**.
3. **Config backup** — save the system configuration file (System → General → Save Config on
   recent releases; confirm the path on the pinned version) after base configuration, and store
   it **offline** (CA kit / password manager) — an appliance config restores in minutes where a
   reinstall does not. Retake after every change.
4. **UPS (NUT) secondary** — TrueNAS ships a **native UPS service**, so [ADR 39](../decisions/39-nut-host-native.md)
   is unaffected: configure it (Services → UPS) as a **secondary** of the host-native NUT server
   on `pve1` (`192.168.2.201`), shutdown on low battery — the [runbook 30](30-deploy-nut-clients.md)
   secondary pattern, natively. The modified-sine pull-the-plug test for the Beetle's active-PFC
   supply ([runbook 29 §7](29-nut-ups-shutdown.md), [#117](https://github.com/jaroslaw-bagnicki/Homelab/issues/117))
   stays a follow-up — now testable against the TrueNAS UPS service.
5. **Leave the Seagates disconnected.** No pool, no dataset, no share, no export, no directory
   service, no Kerberos — all of that is M2 / #278.

**Verify:** UI serves HTTPS only (plaintext port redirects, no content); SSH not listening;
config backup file saved offline; UPS status visible in the UI and `upsc` from the LAN shows the
Beetle as a client of `ups@192.168.2.201`.

---

## Verification Checklist

- [ ] §1 `md0` working set measured; disposition decided and recorded; rollback copy staged and **verified** (restore proof, not copy exit code)
- [ ] §2 Rehearsal done on a VM/spare SSD; throwaway environment destroyed
- [ ] §3 ML110 re-addressed to a free `20x` with NIC unplugged; boot-and-serve-one-file test passed; powered off
- [ ] §4 Superseding TrueNAS ADR **Accepted** (amends ADR 29/31) — M2 unblocked together with §1
- [ ] §5 TrueNAS SCALE installed on the SanDisk SSD (serial `191702804011` confirmed); Seagates disconnected throughout
- [ ] §6 First login done; dedicated admin account created; pending updates applied; time synced
- [ ] §7 Static `192.168.2.209` + hostname `nas`/`nas.internal` verified from the LAN
- [ ] §8 HTTPS-only UI; SSH disabled; config backup offline; UPS secondary live
- [ ] **No pool created on the Seagates; no share/export/identity configured** — M2 and #278 remain gated
- [ ] No credential or secret committed anywhere in this repo

## Follow-ups

- **M2 — backup pool creation + first workload backup** ([issue #187](https://github.com/jaroslaw-bagnicki/Homelab/issues/187)):
  the destructive re-pool of the 2× Seagate ST1000VT001 as a **ZFS mirror** (no in-place
  mdadm/XFS → ZFS conversion) + scrub schedule + re-pointing the restic landing zone. **Gated on
  §1 (staged, verified rollback copy / resolved `md0` disposition) and §4 (superseding ADR
  Accepted)** — after the re-pool the rollback is the staged copy only. A separate runbook
  (next free number) authors that procedure; this runbook deliberately contains none of it.
- **Fleet-wide propagation** — [#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278):
  consumer re-point (Longhorn NFS, restic SMB landing), the `omv.internal` Caddy site
  re-point/rename, DNS records, and the identity leg — [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md)'s
  bare MIT KDC POC on TrueNAS (dedicated keytab + `sec=krb5`) vs an interim plain share with an
  ADR 34 exception row (**undecided** — no identity configuration until it is settled).
  FreeIPA stays withdrawn ([ADR 55](../decisions/55-withdraw-freeipa-domain.md)).
- **RAM upgrade 8 → 16 GB** — deferred (operator decision 2026-12-31); one free DDR4 SODIMM slot
  (CHA1); schedule once the cutover is stable. Re-check the TrueNAS hardware guide's RAM
  guidance at that point.
- **Ansible/monitoring exception for `nas`** — settled by the superseding ADR (§4): exclude `nas`
  from `playbook-nas.yml` entirely or document a per-role exclusion; amend
  [ADR 27](../decisions/27-monitoring-strategy.md)/[ADR 36](../decisions/36-log-collector-fluentbit.md)
  with the documented exception. A silent exception is the one outcome to avoid (idea 17).
- **Runbook 32 rewrite + state docs** — #187 Record item (separate work, not this PR):
  rewritten runbook 32, `docs/overview.md` / `docs/hardware.md` updated when the cutover
  actually executes.
- **Modified-sine UPS re-test** — [#117](https://github.com/jaroslaw-bagnicki/Homelab/issues/117)
  against the TrueNAS native UPS service once M2 has the NAS under real load.

## Troubleshooting

- **Installer sees a second disk** — the Seagates are still attached. Stop, power off, disconnect
  them (ports 1 *blue* / 2 *black*), restart the install. Never proceed on an ambiguous disk list.
- **Ventoy won't boot the TrueNAS ISO in LEGACY mode** — retry Ventoy's *normal* (safe) mode for
  that ISO, or write a dedicated stick with `dd`.
- **UI unreachable after the static IP change** — use the console: the console setup menu can
  re-set the address; confirm the interface name (`enp0s31f6` per research 32, but verify).
- **Wrong disk letter assumptions** — letters rotate between boots on unchanged hardware; match
  every disk by **serial** (`191702804011` = the OS SSD), never by `/dev/sdX` or connector colour.
- **`playbook-nas.yml` was run against TrueNAS by mistake** — stop; the appliance tax is real
  (idea 17): roles install Debian packages and manage systemd/UFW that TrueNAS replaces on
  update. Assess the damage at the console, retake the config backup, and record the incident in
  the execution record; the supported path is console + UI until the superseding ADR (§4) defines
  otherwise.
- **No playbook/installer output visible** — execution runs step-by-step in a visible foreground
  terminal with operator confirmation after each step; a detached run reads as a hung step.

## References

- [Issue #187 — Replace Beetle NAS OS: OMV to TrueNAS Scale](https://github.com/jaroslaw-bagnicki/Homelab/issues/187) (this runbook = M1) · [#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278) (fleet-wide propagation + identity leg) · [#117](https://github.com/jaroslaw-bagnicki/Homelab/issues/117) (UPS re-test)
- [Idea 17 — TrueNAS as the NAS OS (vs OMV)](../ideas/17-truenas-vs-omv-nas-os.md) (option C + A2 rehearsal; the appliance-tax analysis) · [research 32 — Beetle hardware diagnostic](../research/32-wincor-beetle-m3-hardware-diagnostic.md)
- [ADR 29 — NAS backup target, Beetle M-III (OMV)](../decisions/29-nas-backup-target-beetle-m3-omv.md) (the OS choice this supersedes) · [ADR 31 — static address scheme](../decisions/31-static-address-scheme.md) · [ADR 33 — fleet node hostnames](../decisions/33-fleet-node-hostnames.md) · [ADR 34 — LAN TLS-only](../decisions/34-lan-tls-only.md) · [ADR 37 — `.internal` name space](../decisions/37-lan-name-space-internal.md)
- [ADR 55 — withdraw FreeIPA](../decisions/55-withdraw-freeipa-domain.md) · [ADR 56 — bare MIT KDC for Kerberized SMB](../decisions/56-mit-kdc-kerberized-smb.md) (identity leg, deferred) · [ADR 02 — backup strategy](../decisions/02-backup-strategy-restic-blob.md) (why the restic repo is not the `md0` rollback)
- [ADR 39 — NUT host-native](../decisions/39-nut-host-native.md) · [runbook 29 — UPS graceful shutdown](29-nut-ups-shutdown.md) · [runbook 30 — NUT clients](30-deploy-nut-clients.md)
- [Runbook 32 — Beetle OMV setup](32-beetle-m3-omv-setup.md) (the install this replaces; serial-not-letter discipline; §4d TLS pattern) · [runbook 38 — NAS disk replacement](38-nas-disk-replacement.md) · [runbook 23 — ML110 OMV setup](23-ml110-omv-setup.md) · [runbook 60 — Bitwarden](60-deploy-bitwarden.md) (credential custody)
- Upstream: [TrueNAS SCALE documentation](https://www.truenas.com/docs/scale/) · [TrueNAS hardware guide](https://www.truenas.com/docs/scale/25.10/gettingstarted/scalehardwareguide/) (RAM floor) · [download](https://www.truenas.com/download/)
