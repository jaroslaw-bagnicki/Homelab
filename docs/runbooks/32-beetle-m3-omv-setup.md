# Beetle M-III NAS — Phase 1: OMV 8.x Setup, RAID & Fleet Enrollment

> **Implementation runbook for [issue #98 — NAS build (Wincor Beetle M-III)](https://github.com/jaroslaw-bagnicki/Homelab/issues/98)**
> (successor phase to [issue #54](https://github.com/jaroslaw-bagnicki/Homelab/issues/54) / [#61](https://github.com/jaroslaw-bagnicki/Homelab/issues/61)).
> Covers the OMV 8.x install to the SanDisk SSD, the single mdadm RAID1
> array, the static IP, and the node's **Ansible fleet enrollment** (`netdata` child +
> `nut_client`). Adapted from [runbook 23 — ML110 OMV setup](23-ml110-omv-setup.md); the NAS
> design is [ADR 29](../decisions/29-nas-backup-target-beetle-m3-omv.md), and the board/BIOS —
> including the 2026‑09‑21 BIOS walk — is in
> [research 32](../research/32-wincor-beetle-m3-hardware-diagnostic.md#bios-walk). Runs at
> the **direct console** — the Beetle has no out-of-band management.
>
> **Hostname `nas`** — the node is named for its **role in the fleet** ([ADR 33](../decisions/33-fleet-node-hostnames.md));
> `omv` is the ML110's name and names a workload, so it is not reused. It carries the static
> `192.168.2.209` ([ADR 31](../decisions/31-static-address-scheme.md)) — moved from `.202` on
> 2026-11-07 to free `.202` for `pve2`.

## Goals

- Phase 0: the BIOS walk was completed 2026‑09‑21 and is recorded in
  [research 32](../research/32-wincor-beetle-m3-hardware-diagnostic.md#bios-walk). **Memtest86+ did
  not run** — deliberately deferred (see Status).
- Install **OMV 8.x** on the **SanDisk X600 128 GB SSD** (the Seagates disconnected during install).
- Create the **mdadm RAID1** array `md0` = 2× Seagate 1 TB → **XFS** = **1 TB usable**.
- Set static IP **`192.168.2.209`** on the LAN interface (confirm its name — §4c) and hostname **`nas`**.
- Create `fleetadm` ([ADR 28](../decisions/28-fleet-admin-account-and-key.md)) and enroll the node
  with `playbook-nas.yml`: `common → security → nut_client → netdata`.
- Verify the node appears in the Netdata Parent on `pve1` and joins the NUT rail as an `upsmon`
  **secondary**.

## Status

Authored 2026-09-20, before execution — the checklist fills in as the install runs.

> **Address history.** The NAS was installed at `192.168.2.202` (2026-09-21). It was re-addressed
> to **`192.168.2.209`** on 2026-11-07 to free `.202` for `pve2`; the dated checklist entries below
> record the original `.202` state.
>
> **Re-address executed 2026-11-07** (issue [#177](https://github.com/jaroslaw-bagnicki/Homelab/issues/177),
> stage 1 of the `pve2` rollout). `Network | Interfaces` → `enp0s31f6` → Address `192.168.2.209`,
> applied. Verified: `md0` `[2/2] [UU]` still mounted, OMV engine active, `.202` free. Two follow-ups
> were required and are now part of the procedure:
>
> 1. **`edge` had to be re-applied.** The live `nas.internal` A record and the Caddy `omv.internal`
>    upstream still pointed at `.202` — the repo was already correct (`technitium` defaults →
>    `.209`, `caddy` defaults → `https://192.168.2.209:443`), but `playbook-edge.yml` had not been run
>    since the address change landed. Run it **immediately** after the re-address, or the OMV UI is
>    unreachable through the proxy.
> 2. **The CA SSH host policy had to be regenerated.** `hosts@internal` carries an IP allow-list
>    derived from inventory (`step_ca_ssh_hosts`); it did not contain `.209`, so host-certificate
>    issuance failed with `ip name "192.168.2.209" not allowed`. Re-running
>    `ansible/workloads/step-ca/step-ca-playbook.yml` rebuilds the policy from inventory. Then
>    re-issue the NAS host certificate:
>    `ansible-playbook ansible/playbooks/playbook-nas.yml --diff -e security_ssh_host_cert_force_reissue=true`.

- [x] Phase 0 BIOS walk — 2026‑09‑21, recorded in [research 32](../research/32-wincor-beetle-m3-hardware-diagnostic.md#bios-walk)
- [ ] Phase 0 close-out — **Memtest86+ and the RTC coin cell are deliberately deferred**
      (2026‑09‑21): both need a powered-off, case-open trip, which the install never required.
      Still open in [research 32](../research/32-wincor-beetle-m3-hardware-diagnostic.md).
- [x] OMV 8.x installed on the SanDisk SSD; hostname `nas` — 2026‑09‑21
- [x] Static IP `192.168.2.202` set and verified from `lab` — 2026‑09‑21
- [x] Re-addressed to `192.168.2.209` — 2026‑11‑07; `md0` intact, `.202` freed for `pve2`, `edge`
      DNS + Caddy re-applied, NAS host certificate re-issued with the `.209` principal
- [x] Domain corrected `home` → `internal` (FQDN `nas.internal`) — 2026‑11‑07
- [x] `md0` (2× Seagate 1 TB → XFS) online and mounted — 2026‑09‑21; **reboot-survival test
      passed** 2026‑09‑22 (§6)
- [x] Web UI reachable at `https://192.168.2.202` (HTTPS-only) — 2026‑09‑21
  - the fleet name is `https://omv.internal` behind the edge proxy ([runbook 37](37-deploy-internal-access-stack.md)); `nas.internal` stays the host record
- [x] `fleetadm` created at the CLI (key-only, password locked) — 2026‑09‑21; SSH hardening landed
      with the `security` role in §8
- [x] `playbook-nas.yml` applied — `nut-monitor` active, Netdata child streaming and **visible on
      the `pve1` dashboard** — 2026‑09‑21
- [ ] ML110 retired; `192.168.2.210` released — **deferred to Phase 2** (2026‑09‑22): the role must
match a target that can serve shares, so the array being verified is necessary but not sufficient

---

## Prerequisites

### Access

No out-of-band management — all steps run from a **keyboard + monitor** attached to the Beetle.

### Hardware state (from research 32)

| Device | Model | Serial | Role |
|---|---|---|---|
| `sda` | SanDisk X600 `SD9SB8W-128G` 128 GB SSD | `191702804011` | **OMV OS** (SMART PASSED) |
| `sdb` | Seagate ST1000VT001-1RE172 1 TB 2.5" | `WDES3KB7` | `md0` member (0 reallocated) |
| `sdc` | Seagate ST1000VT001-1RE172 1 TB 2.5" | `WL10C3NG` | `md0` mirror — fitted **2026-10-17** (0 reallocated, 11 head-flying hours) |
| — | Seagate ST1000VT001-1RE172 1 TB 2.5" | `WDEPBVR3` | 🪦 **retired 2026-10-11** — failed under the monthly scrub; replaced by `WL10C3NG` ([runbook 38](38-nas-disk-replacement.md)) |

> **Device letters are a snapshot, not an identity.** They rotate between boots and across servicing
> (§5); the serial is the only stable handle.

> **Confirm on the unit** — the values below are research 32's audit; verify the LAN interface name
> at the console.

- NIC — Intel I219-V `enp0s31f6`, MAC `00:01:2e:8e:14:0d`.
- Board — `M2.0-H110-uATX` (rev `D3460-D22`), Intel H110; BIOS core `5.0.0.12` / rev `R1.8.0`.
- CPU — Pentium G4400 (VT-d and CPU AES `Enabled`); RAM — 8 GB DDR4, free slot **CHA1**.
- SATA — **5 ports**: 0 *white* = SanDisk SSD, 1 *blue* / 2 *black* = the two Seagates, plus empty
  **mSATA (3) and M.2 (4)**. Return the Seagates to their original ports (§5).
- Boot — **`LEGACY`**; Secure Boot is absent on this board.
- The rest of the firmware picture (fans, ME/AMT, TPM, event log, RTC) is in
  [research 32](../research/32-wincor-beetle-m3-hardware-diagnostic.md#bios-walk).

### Media & tools

- **OMV 8.x ISO** — [SourceForge](https://sourceforge.net/projects/openmediavault/files/).
- **Ventoy USB** — reuse the Kingston DataTraveler 3.0 stick from the audit; copy the ISO onto it.
- The disk lettering (`sda`/`sdb`/`sdc`) **shifts** across boots — always match drives by **serial**.

> ⚠ **Disconnect the 2 Seagates during install.** The OMV installer is minimal-interaction and
> **auto-picks the first disk it finds**. Leave only the SanDisk SSD attached so the installer
> targets it. Reconnect the Seagates after first boot (§5).

---

## 1. Phase 0 close-out — BIOS configuration & Memtest86+

> **The BIOS walk was completed 2026‑09‑21 and now lives in
> [research 32 — BIOS walk](../research/32-wincor-beetle-m3-hardware-diagnostic.md#bios-walk)**:
> the full worksheet, this board's own menu paths, the boot-mode and Wake-on-LAN reasoning, the
> event-log findings and the RTC call. Only **two** settings departed from the defaults.

Enter the AMI BIOS at POST (`Del`/`F2`) and set:

| Screen | Setting | Target |
|---|---|---|
| `Power` | Restore AC Power Loss | **`Last State`** |
| `Power → Wake-Up Resources` | LAN | **`Enabled`** — Wake-on-LAN |

**Re-apply both after any battery swap or CMOS clear** — an RTC reset silently discards them.

**Do not change `Boot → Boot mode select`.** It stays **`LEGACY`**, and the decision has to hold for
the whole install — changing it afterwards needs a bootloader repair or a reinstall. Leave every
other BIOS setting at its shipped value: in particular **never set an HDD password**, and leave
`Advanced → SMART Settings` off (it is a POST-time self-test, not SMART monitoring).

**Memtest86+** — run **one full pass** on the 8 GB stick (Ventoy menu), then reboot.

## 2. Flash the OMV 8.x ISO to USB

1. Download the latest **OMV 8.x** ISO (Debian 13 base).
2. Copy the ISO onto the **Ventoy** stick (Ventoy boots ISOs directly).
3. Boot the Beetle from the USB stick — the board is in **`LEGACY`** boot mode (§1), which the
   Ventoy stick handles. If it fails to boot, retry with Ventoy's *normal* mode for that ISO.

> If the OMV ISO fails to boot under Ventoy's default mode, use Ventoy's *normal* (safe) mode for
> that ISO, or write a dedicated stick with `dd`.

## 3. Install OMV 8.x on the SanDisk SSD

With **only the SanDisk SSD attached** (Seagates disconnected):

1. Boot the ISO → the installer prompts for **location**, **language**, **keyboard**, then
   **hostname** and **domain name**, then a **root password**.
   - **Hostname `nas`** — the installer's default is not `nas`; set it.
   - **Domain `internal`** — the LAN name space ([ADR 37](../decisions/37-lan-name-space-internal.md)),
     so the FQDN is `nas.internal`. The original install used `home` (the fleet domain as it stood
     under [ADR 06](../decisions/06-local-dns-dnsmasq.md)) and was corrected on 2026-11-07 — see §4c.
     The field **prefills `Internal`**, so replace it. `.local` is independent — Avahi publishes
     `nas.local` from the short hostname (§8).
   - Record the root password.
2. It deploys to the **first disk found** — the SanDisk SSD.
3. On completion the machine reboots — **remove the USB stick**.
4. The console login screen shows the **DHCP-assigned IP** for the web UI. Note it.

## 4. Post-install: web UI, time, static IP

### 4a. First login

- Browse to the DHCP IP; login `admin` / `openmediavault` (default). Change the admin password
  immediately (`System | Settings | Web Administration`).

### 4b. Timezone + NTP

- **NTP needs nothing done.** OMV ships **chrony** `active` and `enabled`, with `systemd-timesyncd`
  and `ntp` **masked** so they cannot fight it. `System | Date & Time` is only worth opening to
  change the timezone or add servers.
- The `common` role (§8) starts and enables **whichever service it finds running — `chrony` if
  present, otherwise `systemd-timesyncd`** — so it defers to OMV's choice rather than replacing it.
- **Timezone** — confirm it, but the role enforces **`Etc/UTC`** on every run
  ([§8](#8-fleet-enrollment--ansible)), so a value set in the OMV UI here is overwritten. Verify with
  `timedatectl` — expect `Time zone: Etc/UTC` and `System clock synchronized: yes`.

### 4c. Static IP `192.168.2.209` and hostname `nas`

Per [ADR 31](../decisions/31-static-address-scheme.md), the NAS owns `192.168.2.209` (physical-server
block, moved from `.202` on 2026-11-07 to free `.202` for `pve2`):

- **Confirm the interface name first:** `ip -br addr` (research 32 records `enp0s31f6`; the kernel
  name can differ across boots/enumeration). Then `Network | Interfaces` → edit that interface
  (Intel I219-V, MAC `00:01:2e:8e:14:0d`).
- Method: **Static** — IP `192.168.2.209`, netmask `255.255.255.0`, gateway `192.168.2.1`, DNS `192.168.2.1`.
- Apply. Verify from `lab`: `ping 192.168.2.209`.
- **Hostname and domain** — `Network → General` (a **top-level** `Network` item, not
  `System → Network`): hostname **`nas`**, domain **`internal`** — the LAN name space is `.internal`
  ([ADR 37](../decisions/37-lan-name-space-internal.md)), so the FQDN is **`nas.internal`**. The
  original install used `home`; it was corrected on 2026-11-07. Avahi publishes mDNS `nas.local` from
  the short hostname regardless (runbook 23 §8 pattern). The `common` role also enforces the inventory
  name `nas` ([§8](#8-fleet-enrollment--ansible)).

  > **The domain change needs the OMV apply step.** Saving `Network → General` only writes
  > `conf.system.network.dns` (`domainname: internal`); `/etc/hosts` and the FQDN are regenerated by
  > the pending-configuration **Apply** in the banner at the top of the workbench. Until it is applied
  > `hostname -f` still returns the old `nas.home`. Verify with `hostname -f` → `nas.internal` and
  > `grep 192.168.2.209 /etc/hosts` → `192.168.2.209 nas.internal nas`.
  >
  > **Apply also resets `/etc/resolv.conf`** to the systemd-resolved stub
  > (`nameserver 127.0.0.53`). Re-run `playbook-nas.yml` afterwards so the `common` role restores the
  > fleet resolver (`nameserver 192.168.2.240`, `search internal`) — the role replaces the symlink
  > rather than writing through it.

### 4d. HTTPS-only web UI

> **Mandated by [ADR 34 — LAN services are TLS-only](../decisions/34-lan-tls-only.md):** the OMV UI
> must not be reachable over plaintext HTTP. This step exists to satisfy that — issue the
> certificate, turn on `Force SSL/TLS`, and let §8's `security` role deny `80/tcp`.

**1. Issue the certificate** — `System → Certificates → SSL` → **Create**:

| Field | Value |
|---|---|
| Key size | `4096b` |
| Period of validity | `1 year` |
| **Common Name** | **`nas.local`** — the name Avahi advertises |
| Country | your own |
| Organization / Unit / City / State / Email, Tags | leave blank (Tags auto-fills from the subject) |

> **Why `nas.local` and not `nas.internal`.** Both names now resolve — `nas.internal` → `.209` via
> Technitium ([ADR 40](../decisions/40-internal-dns-proxy-edge.md)), `nas.local` via Avahi — but the
> **certificate** is the constraint, not the name. OMV's self-signed certificate is not the right home
> for the internal name: `nas.internal` is served by the edge Caddy with a short-lived `step-ca` leaf
> ([ADR 38](../decisions/38-private-ca-hierarchy-and-custody.md)), and the workbench is reached as
> **`https://omv.internal`** through that proxy ([runbook 37](37-deploy-internal-access-stack.md)).
> This certificate only covers the **direct** UI on `https://192.168.2.209:443`, where `nas.local` is
> the name that matches. OMV adds **`subjectAltName=DNS:<Common Name>`**, so `https://nas.local`
> matches on name and only the untrusted-issuer warning remains, which is inherent to a self-signed
> certificate. An X.509 certificate can match an IP when that address is included as an `iPAddress`
> SAN, but this OMV-generated certificate has only a DNS SAN, so `https://192.168.2.209` warns on the
> name — use the `.local` name.

**2. Enforce TLS** — `System | Workbench | Settings`:

| Setting | Value |
|---|---|
| SSL/TLS enabled | ✅ |
| Certificate | the one issued above |
| HTTPS port | `443` |
| Force SSL/TLS | ✅ — HTTP `80` only 301-redirects to HTTPS |

**3. Verify** — nginx must listen on 443 (`ss -ltnp | grep 443`), and the served certificate should
carry the SAN:

```sh
echo | openssl s_client -connect 127.0.0.1:443 -servername nas.local 2>/dev/null \
  | openssl x509 -noout -subject -dates -ext subjectAltName
```
- **Why the listener stays.** OMV 8 rejects an HTTP port of `0`, so port 80 cannot be removed in
  the UI — the TLS-only stance is enforced instead by **UFW denying `80/tcp`** (the `security` role
  in §8), with `Force SSL/TLS` redirecting clients that reach for `http://`. No plaintext content
  is served.

> ⚠ **Do this *before* §8 — it is a prerequisite, not a neighbour.** Until TLS is enabled OMV
> listens on **port 80 only** (`<enablessl>0</enablessl>`, no certificate), and the `security`
> role denies `80/tcp`. Apply §8 first and you firewall off your own management UI, leaving SSH as
> the only way back in. Recovery is in [Troubleshooting](#troubleshooting).

## 5. Create the mdadm RAID1 array

Reconnect the **2 Seagates** to the onboard SATA ports.

> **⚠ First: install the `openmediavault-md` plugin.** In OMV 8 the Software RAID UI is a
> separate plugin, not part of the base install. `System | Plugins` → search `md` → install
> **`openmediavault-md`** (may also upgrade OMV). Then **full page reload** so
> `Storage | Multiple Device` appears.

OMV's RAID page is a GUI wrapper around **`mdadm`** — arrays are standard Linux `/dev/md*`,
portable to any Linux box, with per-disk SMART intact.

1. `Storage | Disks` — **wipe** both Seagates (quick wipe clears old signatures; the drives carry
   prior surveillance-recorder data). Match by **serial**, not `/dev/sdX`.

   > **Gotcha — the wipe dialog screams on healthy disks.** Both Seagates still carried a remnant
   > GPT, so OMV's wipe (`sgdisk --zap-all`) printed *"invalid main GPT header, but valid backup"*,
   > *"Invalid CRC on main header data"*, *"Invalid partition data!"* and *"** CONNECTION LOST **"*,
   > then exited **2** — because `sgdisk` writes its warnings to stderr, OMV treats any stderr output
   > as failure, and the progress console loses its stream. **The wipe had in fact succeeded.**
   > Judge the result by the disk, not the dialog:
   > ```sh
   > sudo blkid /dev/sdX; sudo wipefs -n /dev/sdX; sudo sgdisk -p /dev/sdX
   > # all three come back empty; "Creating new GPT entries in memory" is the empty-GPT case
   > ```

2. `Storage | Multiple Device` → **Create** — **Level 1 (Mirror)**, the two Seagate devices
   (`WDES3KB7` + `WDEPBVR3`) → **`md0`**.

   > **Gotcha — this dropdown shows no serials.** Its entries read
   > `ST1000VT001-1RE172 [/dev/sda, 931.51 GiB]` — and *both* Seagates carry that identical model
   > string, so the two rows are indistinguishable here. Cross-check the `/dev/sdX` letters against
   > **`Storage | Disks` in the same session** (they shift across boots). It is harmless in this
   > step — the tier is a 2-disk mirror so both members are selected anyway, and the SSD holding the
   > OS never appears because its filesystem is mounted.

> ⚠ **Never trust `/dev/sdX` in this step.** The letters are assigned in **probe-completion order**,
> not port order, and they demonstrably change between boots on **unchanged** hardware — measured
> 2026‑09‑21 across two reboots with identical cabling:
>
> | Port (`by-path` / BIOS) | Connector | Serial | Disk | Boot A | Boot B | Boot C |
> |---|---|---|---|---|---|---|
> | `ata-1` / 0 | *white* | `191702804011` | SanDisk SSD — **the OS disk** | `sdb` | `sdc` | `sda` |
> | `ata-2` / 1 | *blue* | `WDES3KB7` | Seagate — 0 reallocated | `sda` | `sda` | `sdc` |
> | `ata-3` / 2 | *black* | `WDEPBVR3` | Seagate — reallocated count now **0** (1,056 released) — **monitor** | `sdc` | `sdb` | `sdb` |
>
> Boot A/B (2026‑09‑21) saw the OS disk and the degraded disk **swap letters**; Boot C (2026‑09‑22)
> rotated them **again** — the SSD has now been `sdb`, `sdc` *and* `sda` on hardware that was never
> touched. **`scsi_mod.scan=sync`
> was tried and does not fix it** — that parameter governs the SCSI *host* scan, while libata
> discovers ATA links asynchronously; the letters still moved, so the setting was reverted.
>
> So the "`sdb` + `sdc`" in an earlier draft of this step could have put the **OS disk into the
> array**. Pick `md0`'s members by **serial** in `Storage | Disks`.
>
> Nothing else depends on the letters: GRUB and `/etc/fstab` use UUIDs, OMV addresses disks `by-id`,
> and mdadm records members by UUID — the array assembles identically whichever letters the kernel
> hands out. **Measured:** Boot C came up fully rotated and `md0` still assembled as
> `sdb[1] sdc[0]` → `[2/2] [UU]`, i.e. slot 0 (`WDES3KB7`) moved `sda → sdc` with no effect at all.
>
> **Physical anchor — identify by SERIAL, never by connector colour.** The colours moved during the
> 2026-10-11 replacement: `WL10C3NG` was fitted on **blue** and `WDES3KB7` now sits on **black**
> (measured `by-path`, 2026-10-17):
>
> | `by-path` | Connector | Serial | Disk |
> |---|---|---|---|
> | `ata-1` | *white* | `191702804011` | SanDisk SSD — the OS disk |
> | `ata-2` | *blue* | `WL10C3NG` | Seagate — `md0` mirror |
> | `ata-3` | *black* | `WDES3KB7` | Seagate — `md0` mirror |
>
> (The Boot A/B/C columns above record the 2026-09-21/22 pair `WDES3KB7` (blue) + `WDEPBVR3`
> (black), before that replacement.) Pick the member to pull from `Storage | Disks`, by serial.
3. Wait for the initial resync. Optionally speed it up:
   ```sh
   echo 50000 > /proc/sys/dev/raid/speed_limit_min
   ```

### Replacing a failed member

Replacing a member is [runbook 38](38-nas-disk-replacement.md) (identify by serial → destructive
test → `mdadm --add` → resync → verify). Lessons from the first failure (2026-10-11, `WDEPBVR3`):

- **SMART "PASSED" is not a health verdict.** The drive died under the monthly scrub with
  `Reallocated_Sector_Ct` climbing `0 → 40 → 56` and `8 / 8` pending / offline-uncorrectable — while
  the overall-health flag still read **PASSED**. Judge by the counters and the self-test.
- **Attribute 9 `Power_On_Hours` is bogus on the ST1000VT001** (`smartctl` "not in database"):
  every unit reports ~65.5 k, which cannot be real. Read **Head_Flying_Hours (240)** and the LBA
  counters (**241/242**) instead — a genuinely unused drive showed **11 h** head-flying and
  **~3.5 GB** written.
- **The decisive tests** are the **extended self-test** (`smartctl -t long`) and a **destructive
  write pass** (`badblocks -w`). In a degraded mirror, a bad sector on the surviving disk is an I/O
  error to the filesystem — never resync from an unverified source.
- **The OMV RAID UI lists live arrays.** `Storage | Multiple Device` shows `md0` even though
  `config.xml` carries no `<mdadm>` block (verified 2026-10-17), so use its **Recover** action for a
  degraded array — it runs `mdadm --add` underneath. The **S.M.A.R.T. monitor list**
  (`<smart><monitor><device>`) is a separate record: it keeps stale serials in `config.xml` and lists
  only *detected* disks in the UI, so enable monitoring for the new disk after fitting it.

### Filesystem

`Storage | File Systems` → **Create and mount a file system** → **XFS** → device `md0`.
OMV derives the mount point itself: `/srv/dev-disk-by-uuid-<fs-uuid>`.

> **⚠ In OMV 8 the create step only runs `mkfs` — it does not register or mount the filesystem.**
> When `mkfs.xfs` finishes, the File Systems list is **still empty**, because `FileSystemMgmt.getList`
> returns only *registered* mount points from `conf.system.filesystem.mountpoint` — never
> detected-but-unconfigured filesystems. Mounting is a **second, separate action**:
>
> 1. `Storage | File Systems` → **Mount an existing file system** → `/dev/md0 [XFS, …]` → **Save**
> 2. **Apply** the pending configuration changes
>
> Only the Apply writes `/etc/fstab` and performs the first mount — confirm:
> ```sh
> grep dev-disk-by-uuid /etc/fstab   # … xfs defaults,nofail,usrquota,grpquota,inode64 0 2
> mount | grep md0                   # /srv/dev-disk-by-uuid-<fs-uuid>
> ```
>
> ⚠ **`grep md0 /etc/fstab` returns nothing — and that is correct.** OMV registers the
> *filesystem*, not the array: the entry names the **XFS UUID**
> (`/dev/disk/by-uuid/f9481a22-…`), so the string `md0` never appears in `fstab`. Grepping for the
> array name there reads as *"the mount was never registered"* when the mount is in fact fine.

> **Gotcha — a fresh XFS reports ~2% used (≈18 GiB here), and it is not data.** On disk the array is
> **99.95 % free** — `xfs_db -r -c "freesp -s" /dev/md0` reports 244 038 349 of 244 157 616 blocks
> free — and `du -sh /srv/dev-disk-by-uuid-*` is **≈0**. The figure `df` prints is free-space
> *accounting*, reported net of the space XFS reserves internally, not allocated data; it does not
> indicate a problem.
>
> Quota accounting was **ruled out** as the cause (2026‑09‑21): remounting the empty array without
> `usrquota,grpquota` left the reported figure unchanged. Expect a smaller absolute figure on a
> smaller array — runbook 23 saw ~9 GB.

Shared folders / exports are **Phase 2** (successor to [#62](https://github.com/jaroslaw-bagnicki/Homelab/issues/62)) — not created here. Per [ADR 34](../decisions/34-lan-tls-only.md) the NAS storage must be **encrypted**: **NFSv4 with `krb5p`** or **SMB with encryption enabled** — plaintext NFS/SMB is not admitted.

## 6. Verify & post-install tuning

```sh
cat /proc/mdstat
mdadm --detail /dev/md0
mount | grep md0
```

> **Expected failure before §8:** `nut-monitor.service` is already installed but has no UPS
> configured, so `systemctl --failed` lists it as failed. §8's `nut_client` role resolves it — not
> something to chase at this point.

### Reboot persistence

Two things must be in place before `md0` survives a reboot.

**1. `/etc/mdadm/mdadm.conf` carries an `ARRAY` line.** OMV 8 generates this file from Salt
(`/srv/salt/omv/deploy/mdadm/20mdadm.sls`): the template writes a fresh header, then a `cmd.run`
**appends** `mdadm --detail --scan`. The stock Debian file ships **no** `ARRAY` entry, so until that
state runs the array is unregistered. Creating the array marks OMV *"Pending configuration
changes"* — **Apply**, then refresh the initramfs:

```sh
grep ^ARRAY /etc/mdadm/mdadm.conf      # ARRAY /dev/md0 metadata=1.2 UUID=…
sudo update-initramfs -u
```

> ⚠ **Verify the initramfs with `unmkinitramfs`, never with `zstd | cpio`.** Debian's initramfs is
> **multi-part** (an uncompressed early archive followed by a compressed main one), so piping the
> image through `zstd -dc | cpio -idm <path>` silently extracts **nothing** — which reads as *"the
> ARRAY entry is missing"* even when it is present. Check it properly:
> ```sh
> t=$(mktemp -d); sudo unmkinitramfs /boot/initrd.img-$(uname -r) $t
> sudo grep -r ^ARRAY $t/etc/mdadm/mdadm.conf; sudo rm -rf $t
> ```

**2. `/etc/fstab` has the mount point** — written by the Apply in §5, carrying `nofail` so a missing
or degraded array never blocks boot.

**Reboot persistence check:** `sudo reboot`, then confirm `md0` auto-assembles and mounts — the key
resilience test for a backup target. **Never reboot mid-resync:** the initial resync of these 1 TB
mirrors runs **~2 h** (`finish=…min` in `/proc/mdstat`, `Resync Status` in `mdadm --detail`); wait
for `[UU]` with no progress line before rebooting.

> **Verified 2026‑09‑22 — passed.** Rebooted once the resync had finished (`State : clean`, `[UU]`,
> no progress line). Every boot-time dependency held:
>
> | Check | Result after reboot |
> |---|---|
> | `md0` assembled from the initramfs | `md0 : active raid1 sdb[1] sdc[0]` → `[2/2] [UU]`, `State : clean` |
> | Mount restored from `fstab` | `/dev/md0 on /srv/dev-disk-by-uuid-f9481a22-… type xfs` |
> | GRUB still on the intended kernel | `6.12.107+deb13-amd64` — the backports revert held |
> | `security` + `nut_client` survive a boot | `systemctl --failed` **empty**; `nut-monitor` `active`; `upsc` → `OL`, `100 %` |
> | Avahi | `avahi-daemon` `active` → `nas.local` resolves |
>
> The **device letters rotated again** on this boot (`sda ↔ sdc`, see §5) and the array was
> completely unaffected — by-UUID assembly working exactly as designed.

### Disk acoustics — **not applicable to this drive model**

Noise is a concern (43.7 dB(A) measured), but the Seagate **ST1000VT001** exposes **no acoustic
lever**: it does not set the ATA automatic acoustic management feature bit, so **AAM cannot be set**
(measured 2026‑09‑21):

```sh
sudo apt-get install -y hdparm     # not present on a stock OMV 8 — without it AAM is undetectable
sudo hdparm -M /dev/sdX            # WDES3KB7 / WL10C3NG → acoustic = not supported
                                   # (WDEPBVR3 is retired 2026-10-11)
```

`hdparm -I` lists a *Recommended acoustic management value: 128*, but never the
**`Advanced acoustic management feature`** capability line — a recommendation the drive cannot
accept. `Storage | Disks → Edit → Advanced Acoustic Management` therefore has nothing to write and
the field is absent. **Skip this step**; runbook 23's ML110 drives did support it, which is where it
came from.

No acoustic setting is applied at all: **APM is supported but deliberately left off**
(`APM_level = off` — the RAID head-cycle-wear reasoning from runbook 23), and **Spindown** stays
unset (a slow-to-wake drive can be marked failed by mdadm). Noise mitigation for this node is
**physical** — enclosure placement and vibration isolation, not firmware.

### System update

Routine Debian patching via the UI/SSH — **stable/security only**. Then disable the
`trixie-backports` repo so OMV's Updates page stops offering the backports kernel:

```sh
sudo sed -i 's/^deb /#deb /' /etc/apt/sources.list.d/openmediavault-kernel-backports.list
sudo apt update
```

> **Why not the backports kernel** — the reasoning is [runbook 23](23-ml110-omv-setup.md)'s
> (applied 2026‑08‑15): the stock Debian **6.12** kernel is what **OMV 8 is built and tested
> against**; Debian's own stance on backports is *"newer, not necessarily more stable"*, and OMV's
> Updates page lists whatever the enabled repos offer without recommending per-package. On
> fully-supported hardware (**Skylake/H110**) the backports kernel plus ~230 MiB of firmware for
> absent devices is **risk and noise with zero upside** — on a box whose job is holding backups.
>
> ❗ **The trap:** *"install all pending updates" pulls it in while the repo is enabled* — and that
> leaves `linux-image-amd64` **tracking backports**, so every later `apt upgrade` moves the kernel
> forward automatically. That is the real cost, not the kernel version itself. Disable the repo
> **before** patching, or expect to deal with it afterwards.

## 7. Fleet access — `fleetadm` and SSH hardening

The fleet standard is the **`fleetadm`** service account ([ADR 28](../decisions/28-fleet-admin-account-and-key.md)),
created at the CLI (not a web-UI user):

```sh
sudo useradd -m -s /bin/bash fleetadm
sudo usermod -aG sudo,_ssh fleetadm        # _ssh is required for SSH login on OMV
sudo passwd -l fleetadm
echo 'fleetadm ALL=(ALL) NOPASSWD:ALL' | sudo tee /etc/sudoers.d/fleetadm
sudo chmod 440 /etc/sudoers.d/fleetadm
sudo install -d -m 700 -o fleetadm -g fleetadm /home/fleetadm/.ssh
# append the fleetadm@homelab public key to /home/fleetadm/.ssh/authorized_keys (chmod 600)
```

> **Gotcha — OMV requires `_ssh` group membership for SSH.** UI-created users get it automatically;
> CLI-created users must be added manually. Missing it = `Permission denied (publickey)` despite a
> correct key.

SSH hardening is applied by the **`security` role** in §8: **UFW** restricts SSH to
`192.168.2.0/24`, and the role's `sshd_config.d` drop-in sets `PasswordAuthentication no`
outside the LAN and **allows password auth from the LAN**, with `PermitRootLogin
prohibit-password` (root by key, not password). That is the fleet policy — it differs from the
ML110's manual key-only root-console-only stance (runbook 23). The OMV `Services | SSH` UI can be
left at defaults; the drop-in takes precedence. Verify `ssh fleetadm@nas` then `sudo -n whoami`
→ `root`.

## 8. Fleet enrollment — Ansible

The node joins the fleet through the shared base playbooks. Two files land in this repo:

- `ansible/inventory.ini` — `nas ansible_host=192.168.2.209 ansible_user=fleetadm`
- `ansible/playbooks/playbook-nas.yml` — `common → security → nut_client → netdata`
- `ansible/host_vars/nas.yml` — Avahi on; UFW allows SSH + OMV web (`443`) from the LAN and denies
  `80` ([ADR 34](../decisions/34-lan-tls-only.md));
  `netdata` as a **child** of `pve1`; `nut_client` rides the **secondary** defaults.

Run from a **LAN workstation** with the fleet key loaded
([fleet-connect skill](../../.agents/skills/fleet-connect/SKILL.md)), and export the Key Vault
credentials **in the same shell** (both `netdata` and `nut_client` fetch secrets from AKV):

```powershell
$env:AZURE_CLIENT_ID="…"; $env:AZURE_CLIENT_SECRET="…"; $env:AZURE_TENANT_ID="…"
ansible-playbook ansible/playbooks/playbook-nas.yml --diff
```

The roles do the following:

| Role | Effect |
|---|---|
| `common` | Enforces hostname **`nas`**, `Etc/UTC`, Avahi, and the fleet SSH key on `fleetadm` |
| `security` | UFW (deny incoming; allow SSH + **80/443** from `192.168.2.0/24`), fail2ban, SSH hardening |
| `nut_client` | `nut-client` + `upsmon` as a **secondary** of the host-native NUT server on `pve1` (`.201`) |
| `netdata` | Agent streaming to the **`pve1` Parent** at `192.168.2.201:19996` (TLS), loopback dashboard |

> **OMV × Ansible interaction.** The `security` role writes a `sshd_config.d` drop-in; OMV manages
> SSH from its own module. The drop-in takes precedence and both express key-only/LAN-only — verify
> after the first run that `ssh fleetadm@nas` and the OMV UI still behave as expected. `common`
> also re-asserts `Etc/UTC`, overriding the OMV UI timezone (§4b).

### Verify

```sh
# NUT client receiving UPS state
ssh fleetadm@nas 'systemctl is-active nut-monitor; upsc ups@192.168.2.201 | grep ups.status'
```

- Netdata: on the `pve1` dashboard (`https://192.168.2.201:19999`), the Nodes view should now list
  **`pve1, lab, edge, nas`**, with `nas` at `hops=1`. Agent footprint is ~130–170 MB RSS.
- Idempotency: re-run `playbook-nas.yml`; the role tasks report `changed=0`.

> **Verified 2026‑09‑21.** First run `nas : ok=39 changed=11 unreachable=0 failed=0 skipped=6`; an
> immediate re-run reports `ok=35 changed=0 unreachable=0 failed=0 skipped=8` — idempotent. The
> **`nas` node was confirmed visible in the `pve1` Netdata dashboard**, `nut-monitor` is `active`,
> and `upsc ups@192.168.2.213` returns `ups.status: OL`, `battery.charge: 100`.

## 9. Wrap-up

- Confirm issue #98 acceptance criteria:
  - OMV installed and bootable; array (`md0`) online; SSD cache/OS configured; share exposed (exports = Phase 2).
  - NAS replaces the ML110 as the backup target, then the ML110 retires.
- **ML110 retirement ordering** — the backup target only moves once the Beetle array is verified
  **and can serve shares** (Phase 2, successor to #62): the array was verified 2026‑09‑22, so the
  remaining gate is the export. Retiring the ML110 before then would leave the role unheld, which is
  why retirement is **sequenced after Phase 2** rather than shipped with this runbook.
  Before the ML110 boots again, change its `192.168.2.210` or set it to DHCP: `.210` is now the HA
  VM's address ([ADR 31](../decisions/31-static-address-scheme.md)).
- Roll the **Netdata child** and **NUT client** out as part of §8 — this closes the corresponding
  entries in `docs/overview.md` (*Netdata children — OMV, Beetle*).
- Update `docs/overview.md`, `docs/hardware.md` (BIOS/IP/status), and add the `CHANGELOG.md` entry
  in the PR that **executes** this runbook.
- Report on issue #98.

## 10. Clean-up — OMV-era automation pruned (2027-01-01, PR #279)

With OMV dead (#187) and the node moving to TrueNAS SCALE ([runbook 62](62-truenas-scale-install.md)), the OMV-era automation was pruned completely. **This runbook stays as the hardware/OMV history — the playbook instructions in §7–§8 and the troubleshooting entries are historical: the files they name no longer exist.**

- **`ansible/playbooks/playbook-nas.yml` deleted** — the OMV base-provision playbook (`common → ca_trust → security → nut_client → netdata → fluentbit`). `nas` re-enrolls under a dedicated `[truenas]` inventory group and is API-managed via `ansible/workloads/truenas` (runbook 62 §5); the `all`-targeting playbooks exclude `!truenas`.
- **`ansible/host_vars/nas.yml` deleted** — OMV-era host vars (Avahi, UFW, patch off-switch, Netdata child).
- **`omv.internal` Caddy site removed** from `ansible/roles/caddy/defaults/main.yml` — it would have kept proxying a dead-OS name to `.209` on every edge run. The `nas.internal` host record stays direct; any edge-proxied NAS name is a fresh decision in #278.
- Living "applied by" lists and runbook instructions (runbooks 30/34/39/40, roles READMEs, `ansible/README.md`) repointed to runbook 62; the dated execution records in this runbook and runbook 40 remain untouched as history.

## Troubleshooting

- **OMV installer picked the wrong disk** — the Seagates were still attached. Reinstall with only
  the SanDisk connected.
- **Ventoy won't boot the OMV ISO** — retry with Ventoy's *normal* mode for that ISO, or `dd` a
  dedicated stick.
- **Drives not visible after reconnect** — confirm they sit on the onboard H110 SATA ports, matching
  the BIOS port map (0 *white* / 1 *blue* / 2 *black*). The board exposes no SATA-mode setting;
  it is AHCI-only, so mdadm always sees raw disks.
- **Web UI unavailable after the static IP** — use the console; `ip a show enp0s31f6` should show
  `192.168.2.209`.
- **`Permission denied (publickey)` for `fleetadm`** — the account is missing the **`_ssh`** group
  (§7), or the fleet key was not installed.
- **UFW blocked the OMV UI** — two different causes, check which:
  - *Before §4d:* `security_ufw_allow_tcp_ports` must include `443` (`80` is deliberately denied
    per [ADR 34](../decisions/34-lan-tls-only.md), not an omission).
  - *After §8 with §4d skipped:* the UI is HTTP-only on port 80 and UFW now denies it. Recover over
    SSH — **UFW's default incoming policy is `deny`, so deleting the rule alone is not enough**, an
    explicit allow is needed:
    ```sh
    sudo ufw status numbered                      # confirm which rules are 80/tcp DENY
    sudo ufw --force delete <n>                   # the IPv4 80/tcp DENY (do the v6 one too)
    sudo ufw allow from 192.168.2.0/24 to any port 80 proto tcp
    # now finish §4d in the UI, then:
    sudo ufw delete allow from 192.168.2.0/24 to any port 80 proto tcp
    ```
    The next `playbook-nas.yml` run re-applies both denies. Verify with `ss -ltnp | grep 443`
    (**nothing listens on 443 until §4d is done**) and `grep -A6 '<webadmin>' /etc/openmediavault/config.xml`.
- **No playbook output visible** — `ansible-playbook` must run in a **visible foreground terminal**
  so the operator follows every task live. A detached/background run finishes silently and reads as
  a hung task; if the operator cannot see it, it is not running visibly.

## References

- [Research 32 — Wincor Beetle M-III hardware diagnostic](../research/32-wincor-beetle-m3-hardware-diagnostic.md) — Phase 0 audit
- [ADR 29 — NAS backup target on the Beetle M-III (OMV)](../decisions/29-nas-backup-target-beetle-m3-omv.md) · [ADR 31 — static address scheme](../decisions/31-static-address-scheme.md) · [ADR 33 — fleet node hostnames](../decisions/33-fleet-node-hostnames.md) · [ADR 34 — LAN services are TLS-only](../decisions/34-lan-tls-only.md)
- [ADR 27 — monitoring strategy](../decisions/27-monitoring-strategy.md) · [runbook 31 — Netdata Parent + children](31-deploy-netdata.md)
- [ADR 30 — UPS graceful shutdown](../decisions/30-ups-nut-graceful-shutdown.md) · [runbook 30 — NUT clients](30-deploy-nut-clients.md)
- [ADR 28 — fleet admin account](../decisions/28-fleet-admin-account-and-key.md) · [runbook 23 — ML110 OMV setup](23-ml110-omv-setup.md) (the adapted base)
- [OMV 8.x — installation via ISO](https://docs.openmediavault.org/en/8.x/installation/via_iso.html) · [Storage / RAID](https://docs.openmediavault.org/en/8.x/administration/storage/raid.html)
- Issue [#98](https://github.com/jaroslaw-bagnicki/Homelab/issues/98) — Phase 1 (this runbook) · [#54](https://github.com/jaroslaw-bagnicki/Homelab/issues/54) / [#62](https://github.com/jaroslaw-bagnicki/Homelab/issues/62) — ML110 predecessors
