# 67 — HP Z440 Hardware Diagnostic: Pre-Boot Audit of the LLM Node

**Source**: Operator photo/label audit, 2026-12-29 · issue [#274 — Build the LLM server node](https://github.com/jaroslaw-bagnicki/Homelab/issues/274)

**Scope**: Phase 0 pre-boot audit of the **HP Z440 Workstation** bought as the dedicated local LLM
node ([idea 23](../ideas/23-llm-server.md), [research 60](60-llm-server.md)) — capture the exact
delivered specs from labels and interior photos and find the surprises **before** committing an OS
to the box. Same audit pattern as [28](28-wyse3040-hardware-diagnostic.md) ·
[29](29-wyse5070-hardware-diagnostic.md) · [31](31-futro-s930-hardware-diagnostic.md) ·
[32](32-wincor-beetle-m3-hardware-diagnostic.md) · [52](52-optiplex7050-hardware-diagnostic.md).

**Status**: 🔨 In progress — label/photo audit done (identity, RAM, PSU wattage, GPU power
leads, slot map, display cards, rear I/O) + **BIOS survey (Phase A) done 2027-01-02** + **SystemRescue
live session done 2027-01-02** (see respective sections; **CPU misdescription confirmed by 4
independent sources** — BIOS, lscpu, dmidecode, Memtest86+ all report E5-1620 v3; **claim dropped
by operator 2027-01-02** (deal price accepted) — self-fix CPU ordered (E5-2683 v3)); **pending**: PSU
electrical nameplate, BIOS update + Phase B, MEBx check, Memtest86+ passes 2–4 + post-expansion retest, VGA-card identification,
full PCI inventory (lspci re-run), load wall-power measurement, and the P100 arrival gates
([Pending checks](#pending-checks)).

> ⚠️ **Verification status**: mostly photo- and label-based; the machine has been booted once
> (SystemRescue live session, 2027-01-02 — see below), which confirmed CPU, DIMM population, slot
> occupancy, TPM absence and MEI presence via dmidecode. Wattage data still comes from stickers;
> the full PCI inventory (lspci) is still pending. Items marked *to verify* need
> the pending checks below.

---

## Decision Summary

> **Decision authority:** [idea 23](../ideas/23-llm-server.md) owns the candidate design and
> [research 60](60-llm-server.md) the pre-purchase analysis; no ADR yet. This doc is the Phase 0
> audit output for issue #274 and **corrects two pre-purchase premises**: the delivered PCIe slot
> map (operator-corrected, see below) and the RAM expansion part (the `AFR4N` variant is also a
> RDIMM, not a UDIMM).

| Decision | Outcome (as of 2027-01-02) |
|---|---|
| Hardware | HP **Z440 Workstation** — serial `CZC5430TNZ`, product `F5W13AV`, built Czech Republic ~week 43 of 2015, originally shipped with Windows 7 Pro SP1 (COA present), 3-year warranty long expired |
| CPU | ⚠ **Misdescription confirmed by 4 independent sources (2027-01-02)**: advertised E5-2680 v3 (12C/24T, 2.5 GHz, 30 MB L3, 120 W) but **BIOS + lscpu + dmidecode + Memtest86+ all report E5-1620 v3 (4C/8T, 3.5 GHz, turbo 3.6 GHz, 10 MB L3, 140 W)** — **claim dropped by operator 2027-01-02** (deal price accepted; the delivered 2× 16 GB RAM a positive surprise vs the feared 4× 8 GB); self-fix: **E5-2683 v3 (14C/28T, 120 W) ordered** — drop-in swap on arrival; both LGA2011-3, AVX2, DDR4-2133, **no integrated GPU** (display via add-in cards only) |
| RAM | 32 GB = 2× 16 GB SK hynix **HMA42GR7MFR4N-TF** — 16 GB 2Rx4 PC4-2133P **ECC RDIMM**, date codes 1509/1518; the Z440 is **single-socket** — all **8 DIMM slots are active**, so **6 are free** (headroom to 128 GB per HP QuickSpecs) |
| RAM expansion | Match verified: **HMA42GR7AFR4N-TF** is also a 16 GB 2Rx4 PC4-2133P ECC **RDIMM** (carries HP PN `752369-081`, HP's own Z440/Z640/Z840 kit) — same spec, different die revision; buy 2× → 64 GB, with 6 free slots allowing up to 128 GB with 16 GB sticks. The real label check is **PC4-2133P** (registered) vs **PC4-2133U** (unbuffered UDIMM — won't work) |
| PSU | **700 W confirmed** via asset label; electrical nameplate (+12 V rail amps, OEM model) still pending |
| GPU power | 2× factory **6-pin** PCIe leads → 75 W (slot) + 2× 75 W = **225 W envelope**, matching HP's ≤225 W graphics rating for the Z440; the Tesla **P100 PCIe is 250 W** — ~25 W above the envelope → adapter pinout check + possible `nvidia-smi -pl` power cap at bring-up |
| PCIe slots (operator-corrected map) | S1 PCIe2 ×1 · **S2 PCIe3 ×16 (CPU-direct)** · S3 PCIe2 ×4 · **S4 PCIe3 ×8 (CPU-direct)** · **S5 PCIe3 ×16 (CPU-direct)** · S6 PCI legacy. Placement plan: **P100 → S2**, **NVMe adapter → S4**, **K620 → S5**; the double-width P100 covers the S1/S3 bracket space |
| Display | **Quadro K620** (low-profile, single-slot, slot-powered, DP + DVI outputs) = temporary setup display; a **second VGA-bracket card** is present and unidentified — trace and likely remove |
| Rear I/O | Dedicated **Intel AMT** RJ45 (orange) present — vPro/MEBx provisioning to verify in M2; USB 3.0/2.0, audio jacks |
| Storage | **No disk included** with the unit. OS disk candidate: reused **Goodram C40 120 GB** (s/n `1C9C074614D500572350`) from the ML110 G5 — ⚠ that disk is the system disk of the **powered-off emergency NAS** (cold-standby fallback per [ADR 23](../decisions/23-nas-on-ml110.md) / idea 17, `docs/hardware.md`); pulling it leaves the fallback unbootable unless replaced — **operator decision 2026-12-29: pull anyway**; the operator considers the ML110 superseded by the Beetle M-III, so the emergency-fallback role is **withdrawn** and the ML110 decommissioned (state docs updated in this PR; ADR 23 / idea 17 amendment pending). A SATA OS disk still deliberately avoids NVMe-boot uncertainty (research 60 §13–14); planned 512 GB NVMe on a PCIe adapter (S4) = model library |
| Factory strings | FeatureByte/BID photographed and recorded — HP-proprietary base-89 encoding, no public decoder; only needed for motherboard/BIOS service, no action for the Linux build |
| ⚠ Security | A label photo shows a **Windows 7 Pro COA product key** in plain text — must never be committed or posted (repo is public); irrelevant for the Linux plan |

---

## Context

The Z440 realizes [idea 23](../ideas/23-llm-server.md): a headless LLM node whose primary workload
is **MoE inference with expert offload to system RAM** (Qwen 4 35B first, Mistral 5 Nano second,
likely needing the 64 GB expansion). The workstation arrived 2026-12-29; the **Tesla P100 PCIe
16 GB arrives about a week later**, so this audit covers the base machine and pre-stages every
check the P100 installation will depend on. Tracking: issue #274, milestones M1–M4.

### Purchase record

- Seller: **Blastnet** (listing SKU 07024) — order **#127621** of 2026-12-27, prepaid + courier
- Listing: [blastnet.pl — HP Z440 1X12C E5-2680 V3 2.50 GHz 32GB 2X3,5" QUADRO K620 1X700W W7P](https://blastnet.pl/p/hp-z440-1x12c-e5-2680-v3-2-50-ghz-32gb-2x35-quadro-k620-1x700w-w7p/)
- List 959,40 PLN − discount 95,94 + shipping 17,22 → **final 880,68 PLN** (incl. 164,68 PLN VAT)
- Delivered RAM confirmed by this audit as **2× 16 GB** (HMA42GR7MFR4N-TF), not the 4× 8 GB the
  operator feared — this leaves 6 free DIMM slots, so the 64 GB expansion is an add, not a
  replace (headroom to 128 GB)

## Cost summary (as of 2027-01-02)

| Item | Source / order | Status | Cost (PLN) |
|---|---|---|---|
| HP Z440 workstation (advertised E5-2680 v3, 32 GB, K620, 700 W — delivered E5-1620 v3, see CPU row) | Blastnet #127621, 2026-12-27 | Paid, delivered | 880,68 |
| E5-2683 v3 CPU (14C/28T, `SR1XH`, 120 W — self-fix for the misdescribed CPU) | fp_investment, 2027-01-02 | Ordered, delivery ~Jan 8–11 (35,00 + 4,45 shipping) | 39,45 |
| Tesla P100 16 GB PCIe (`699-2H400`) | AgileStore, 2026-12-27 | Paid, in preparation, ETA ~2027-01-04 | 1 179,00 |
| P100 fan shroud (80 mm, M40-listed) | WeebAll_pl, 2026-12-29 | Paid, ETA ~2026-12-31 | 64,66 |
| SAVIO AK-40 2.5″ caddy | avans_pl, 2026-12-29 | Paid | 11,99 |
| UGREEN CM465 PCIe→NVMe adapter | avans_pl, 2026-12-29 | Paid | 29,90 |
| Arctic P8 MAX 4-pin fan (shroud) | electric_Midas, 2026-12-29 | Paid | 23,99 |
| Arctic PST REV2 4-fan PWM splitter | electric_Midas, 2026-12-29 | Paid | 13,89 |
| Kolink Schuko-C13 power cord ×1 | electric_Midas, 2026-12-29 | Paid | 8,99 |
| WD PC SN7100S 512 GB 2242 Gen4×4 NVMe (Lenovo OEM pull, SMART-verified 1% wear) | SOKOL-PC, 2027-01-01 | Paid, ETA ~2027-01-05 (279,00 + 10,95 shipping) | 289,95 |
| 2× 16 GB ECC RDIMM (HMA42GR7AFR4N-TF / `752369-081`) | TrustComp, 2027-01-01 | Paid, ETA ~2027-01-08, free SMART delivery | 618,00 |
| Goodram C40 120 GB SSD (OS disk) | reused from decommissioned ML110 | Reused | 0,00 |
| **Total — all hardware committed** | | | **3 160,50** |

Notes: most orders shipped free via Allegro SMART; the workstation's 17,22 shipping is included
in its 880,68.
Caveats carried over from the purchase log: the P100 (P/N `699-2H400`, AgileStore) matches the
research 60 quote, ETA ~2027-01-04; the WeebAll shroud is M40-listed — fit-check against the
P100 on arrival; the PST REV2 splitter shares one tach/speed across fans and still needs one
standard 4-pin signal input (proprietary-header question open); the CM465 is the adapter only —
the NVMe drive is separate (the chosen WD SN7100S is 2242 — move the CM465 standoff screw
to the 2242 position; 2280/2260/2230 also supported per its labels); the Kingston Ventoy USB
from earlier audits (research 32/52) serves as installer/memtest media.

## Identity and factory labels

- Serial `CZC5430TNZ` decodes (HP format) to Czech Republic manufacture, ~week 43 of 2015 —
  consistent with the RAM sticks' 2015 date codes; a 2015-era machine with expired warranty, so
  all verification is on us (matches the M1 gate approach).
- Product `F5W13AV` is HP's CTO base SKU for the Z440; the `FeatureByte`/`BID` string encodes the
  factory configuration (base-89 groups indexing HP-proprietary tables). It matches patterns posted
  by other Z440 owners in BIOS-update threads, i.e. intact — recorded for service use only.
- Regulatory label: input 100–240 V~ / 9.5 A, 50/60 Hz — no issue on 230 V mains.

## Memory and the 64 GB expansion

- Installed: 2× **HMA42GR7MFR4N-TF** (16 GB 2Rx4 PC4-2133P ECC RDIMM). The `P` suffix = registered;
  matches the E5-2680 v3's native DDR4-2133 — no downclocking. Live-session dmidecode (2027-01-02):
  factory population is **CPU0-DIMM1** (s/n `236AE52A`) + **CPU0-DIMM8** (s/n `236AE49B`) — the
  outermost pair; DIMM2–DIMM7 empty.
- The Z440 is **single-socket** (HP QuickSpecs; the service manual's CPU1 notes are boilerplate
  from the shared Z440/Z640/Z840 guide) — all **8 DIMM slots are active** with the one CPU, so
  **6 are free**. 64 GB needs only 2 more sticks; headroom reaches 128 GB with 16 GB sticks.
  When adding sticks, follow HP's population order to keep the E5-2680 v3's 4 memory channels
  balanced. ⚠ An earlier revision of this doc claimed only 4 slots are active — that was wrong.
- Expansion match: **HMA42GR7AFR4N-TF** — verified via multiple memory-vendor listings as a
  16 GB 2Rx4 PC4-2133P **RDIMM**, and the photographed stick carries HP PN `752369-081` (HP's
  genuine 16 GB RDIMM kit for Z440/Z640/Z840). The `M`→`A` part-number difference is a die
  revision, **not** buffered-vs-unbuffered. An earlier UDIMM concern about `AFR4N` was wrong;
  the operative check on any listing is the label's **2133P vs 2133U**.
- Observed Allegro pricing for the part on 2026-12-29: ~329–475 PLN per stick (a 320 PLN figure
  circulating in search aggregates was an unavailable listing — disregard). Need 2 sticks.
- After install: Memtest86+ before trusting the mixed-revision population.

## Power delivery: the 225 W envelope vs the 250 W P100

- PSU: 700 W confirmed by asset label; the electrical nameplate (+12 V rail, OEM) is still owed.
- Factory GPU power: **2× 6-pin** PCIe leads. Budget: 75 W slot + 2× 75 W = **225 W** — exactly
  HP's ≤225 W graphics rating for this platform. The P100 PCIe (250 W) sits ~25 W above it.
- Consequences: (1) the card's included power adapter is the critical item — verify its inputs
  accept the 6-pin plugs and whether the card socket is PCIe 8-pin or EPS 8-pin (never
  direct-plug PCIe leads into an EPS socket — idea 23 gate); (2) plan a software power cap
  (`nvidia-smi -pl`, e.g. 220 W) if sustained load trips OCP or throttles; (3) the M1
  temperature/wall-power measurements are gates, not formalities.

## PCIe slot map and placement plan

Operator-corrected map (supersedes an earlier misreading of the PCB silkscreen):

| Slot | Wiring | Planned use |
|---|---|---|
| S1 | PCIe2 ×1 (PCH) | ×1 only; covered by the P100's width |
| **S2** | **PCIe3 ×16 (CPU-direct)** | **Tesla P100** — primary graphics slot |
| S3 | PCIe2 ×4 (PCH) | covered by the P100's double-width body |
| **S4** | **PCIe3 ×8 (CPU-direct)** | **NVMe adapter** (model library) |
| **S5** | **PCIe3 ×16 (CPU-direct)** | **Quadro K620** (setup display) |
| S6 | PCI legacy | avoid |

Live-session dmidecode (2027-01-02) confirms the numbering (SLOT 1–6 = S1–S6) and shows **only
SLOT 2 (×16) In Use** — the K620 per the BIOS survey; all other slots Available. The unidentified
VGA-bracket card is **not detected in any slot** — re-check physically (dummy bracket vs poorly
seated card) and confirm with lspci. Anything in S2 must move before the
P100 arrives.

## Display adapters and the headless path

- **Quadro K620**: low-profile, single-slot, slot-powered (~40 W class, no auxiliary connector),
  DP + DVI outputs — the temporary setup display per idea 23; fits the 225 W envelope trivially.
- A **second card with a VGA bracket** is installed and unidentified — trace it, and remove it if
  redundant with the K620 (power + heat inside the envelope).
- Rear panel has a dedicated **Intel AMT** port — if MEBx/vPro is provisioned, out-of-band power
  control and remote console become available for the headless node; verify in M2.

## Board architecture (HP service manual diagrams)

- **Slot attachment**: S2 (×16), S4 (×8) and S5 (×16) wire directly to CPU0 (dark blue in the
  manual); S1 (×1), S3 (×4) and S6 (PCI) hang off the C612 PCH, which shares its DMI link with
  SATA, USB and LAN. The placement plan (P100→S2, NVMe→S4, K620→S5) puts every performance
  device on CPU0-direct lanes — full bandwidth, no contention with disk/network traffic.
- **Single socket, single NUMA node**: the Z440 takes one CPU only; all 8 DIMM slots and all
  CPU-attached PCIe lanes belong to it. For LLM inference this means no cross-NUMA memory
  penalties — relevant for the MoE RAM-offload hypothesis.
- The manual's "white slots = CPU1" note is boilerplate from the shared Z440/Z640/Z840 service
  guide; the Z440 has no CPU1 socket.

## BIOS walk (Phase A survey, 2027-01-02)

Read-only survey via video-grabber screenshots; no settings changed. Change-set deferred to Phase B.

**System Information (Main):** HP Z440 Workstation · serial `CZC5430TNZ` · SKU `F5W13AV` ·
BIOS **M60 v01.62 (07/22/2015)**, boot block 07/02/2014 · ME firmware 9.1.30.1008, **ME mode: AMT** ·
memory 32 GB ECC RDIMM @ 2133 MHz detected · ⚠ **CPU mismatch: BIOS reports E5-1620 v3 @ 3.50 GHz
(4C/8T), not the advertised E5-2680 v3 (12C/24T)** — misdescription confirmed; claim dropped by
operator 2027-01-02, self-fix CPU ordered.

| Area | Surveyed settings (current values) | Phase B action |
|---|---|---|
| Boot | UEFI Boot Options Enable, order empty (no OS); Legacy Enable, order USB/CDROM/NETWORK (IBA GE); Fast Boot Disable; USB/optical boot Enable; S5 WoL "Boot to Hard Drive" | decide UEFI-only vs mixed; WoL policy for on-demand operation |
| Secure Boot | Legacy Support Enable + **Secure Boot Disable** | decide for Linux install (UEFI-only + shim vs keep mixed) |
| Storage | **SATA + sSATA Controller Mode: RAID** (all ports enabled, eSATA disabled) | 🔴 **change to AHCI before OS install** |
| Option ROM | Launch Policy **All Legacy**; AMT network OROM Enable | revisit if UEFI-only |
| USB | front/rear/internal all Enable | none |
| Power | Runtime PM Enable; Idle Power Savings Extended; C1E Enable; After Power Loss: Previous State; S4/S5 Max Savings Disable; Fan Idle Mode mid-scale dot-bar | decide After-Power-Loss + scheduled power-on (all days currently Disable); consider raising fan idle bar for passive GPU |
| Performance | HT Enable; all cores active; Turbo Enable; **PCIe Performance Mode Disable**; Isoc Enable | enable PCIe Performance Mode for GPU |
| Slots | all Enable, Option ROM Download Enable, Limit PCIe Speed Auto; current speeds: **S2 Gen2 (K620 present)**, others Gen1 (empty); PCI SERR# Enable; latency 128 | move K620 S2→S5 when P100 takes S2 |
| Legacy | DEP Enable | none |
| Manageability | **AMT Enable**; USB Configure Enable; PET Enable; ME Watchdog Disable | MEBx provisioning check (Ctrl+P) pending; decide provision-vs-disable AMT |
| BIOS Power-On | all days Disable, 00:00 | optional scheduled wake for on-demand operation |
| Network update | Update BIOS via Network: source HP, auto Disable, "Check for Updates Now" available | BIOS update path |
| Security | **no BIOS admin password**, no power-on password; TPM Embedded Security grayed (status unknown); System Management Command Enable | set admin password before fleet join; determine TPM status |
| UEFI Drivers | 3rd Party Option ROM Management only (F3 at startup) | none |

**🏁 Above 4G Decoding: absent everywhere in M60 v01.62** (Main, Security, all Advanced submenus,
UEFI Drivers surveyed) → **BIOS update required before the P100 can work** (large-BAR card).
Update paths: Main → Update System BIOS (USB) or Advanced → Update BIOS via Network.

**Still open from the survey:** VT-x/VT-d setting location not yet found (possibly below the visible
Device Configurations list or in System Security); MEBx provisioning check after exit.
*(DIMM slot population + core-count evidence — resolved via the SystemRescue live session, see
below.)*

## SystemRescue live session (2027-01-02)

First boot of the machine — SystemRescue (Ventoy USB) booted **UEFI** (the UEFI boot path works
despite the empty UEFI boot order in the BIOS survey). Read-only commands; full log retained by
the operator.

- **CPU confirmed (4 sources)**: `lscpu` + `dmidecode` both report **E5-1620 v3 @ 3.50 GHz, 4C/8T,
  1 socket, turbo 3.6 GHz** (dmidecode's "Max Speed 4000 MHz" is the socket maximum, not this
  CPU's turbo) — third independent source after the BIOS; Memtest86+ v7.20 later showed the same
  model string, 4C/8T and **10 MB L3** (the E5-2680 v3 has 30 MB) — fourth confirmation. Claim
  dropped by operator 2027-01-02; self-fix CPU ordered.
- **DIMM population**: CPU0-DIMM1 (s/n `236AE52A`) + CPU0-DIMM8 (s/n `236AE49B`) populated, both
  HMA42GR7MFR4N-TF @ 2133 MT/s; DIMM2–DIMM7 empty (6 free).
- **Slots**: dmidecode SLOT 1–6 = physical S1–S6; **only SLOT 2 (×16) In Use** (the K620); the
  VGA-bracket card is not detected in any slot.
- **TPM: absent** — no `/dev/tpm*`; consistent with the grayed BIOS option → no TPM module
  installed (TPM was optional on the Z440).
- **MEI present** — `/dev/mei0` exists (ME alive, driver bound); AMT provisioning state still
  unknown (Ctrl+P MEBx check pending).
- **NIC**: `eno1` (MAC `ec:b1:d7:59:3c:b2`) **NO-CARRIER — no Ethernet cable plugged in**; model
  still to capture (lspci re-run pending).
- **Optical drive present**: hp CDDVDW **SU-208GB** (s/n `S16I6YDG800A4F`, SATA) — occupies a SATA
  port; factor into port planning at OS install.
- **No internal disk in the Z440 yet** — the Goodram C40 (pulled from the ML110 on 2026-12-29,
  SMART-checked while temporarily in `lab`) is destined as the Z440 boot disk; install pending.

## Wall-power baseline (2027-01-02)

Measured at the wall plug (operator), base machine only (no internal disk, K620 as display):

| State | Draw |
|---|---|
| Booting (POST) | 80–85 W |
| SystemRescue idle session | **50 W** |
| Memtest86+ running | 89–115 W (varies by test phase) |

Idle 50 W ≈ ~440 kWh/year if left powered 24/7 — input to the power-policy decisions
(After Power Loss / WoL / scheduled power-on, see BIOS walk table). Full CPU+GPU load
measurement still pending (P100 arrival gates). Memtest86+ pass 1 read **CPU 65–69 °C** across
the run (v7.20 screenshots), wall draw stable at **115 W** through the later test phases; operator
notes the Z440 runs noticeably quieter than the OptiPlex 7050
(pve2) at this load — full CPU+GPU load acoustic test still pending.

Operator note from the same Memtest86+ session: the machine is **acoustically quiet** —
assessment: comparable to the OptiPlex 7050 (`pve2`). Input to the fan-policy decision
(Fan Idle Mode bar, see BIOS walk); full-load noise (CPU + P100 + shroud fan) still unmeasured.

## Pending checks

- [x] OS disk decision: **pull the ML110 Goodram C40** (operator, 2026-12-29) — ML110
  decommissioned, fallback role withdrawn (see Storage row)
- [x] SMART check of the Goodram C40 — done on `lab` (subagent, smartctl 7.4, read-only):
  health **PASSED**, **6% endurance used (~94% remaining)**, 0 reallocated events, empty error
  logs, clean 6.0 Gb/s link; 13 904 POH, 4 417 power cycles, no temperature attribute. Verdict:
  fit for Z440 OS duty with `smartd` monitoring; OMV layout to be wiped at install
- [ ] ~~Before the pull: boot the ML110 once and take an OMV configuration backup~~ — **not
  performed**: the ML110 was decommissioned (2026-12-29) and the OS disk pulled before the backup
  was taken; the config is lost and no revival is planned
- [x] State docs updated (`docs/overview.md`, `docs/hardware.md`) — ML110 tombstoned
- [ ] ADR 23 / idea 17 amendment to record the fallback-role withdrawal (follow-up PR)
- [ ] PSU electrical nameplate photo (+12 V rail amps, OEM model, connector set)
- [x] BIOS survey (Phase A, 2027-01-02) — version M60 v01.62 (2015), 32 GB detected, **CPU
  mismatch found (E5-1620 v3 delivered vs E5-2680 v3 advertised — confirmed by 4 sources;
  claim dropped 2027-01-02)**, Above 4G absent → BIOS update required; see BIOS walk section
- [x] Blastnet claim — **dropped by operator 2027-01-02** (workstation price accepted as a good
  deal; the delivered 2× 16 GB RAM was a positive surprise vs the feared 4× 8 GB) — self-fix
  instead: E5-2683 v3 ordered (39,45 PLN)
- [ ] **CPU swap on arrival (~Jan 8–11)**: install E5-2683 v3 (14C/28T, `SR1XH`, 120 W — drop-in,
  current BIOS supports v3; thermal paste included); verify POST + dmidecode reports 14C/28T;
  keep the E5-1620 v3 as spare
- [ ] BIOS update + Phase B change-set (AHCI mode, Above 4G post-update, VT-d, PCIe Performance
  Mode, admin password, AMT decision, fan idle bar, power policy) — see BIOS walk table
- [ ] Memtest86+ (current 32 GB) — **pass 1 completed 2027-01-02 in 1h13m, 0 errors** (v7.20;
  CPU 67–69 °C, wall draw stable 115 W); pass 2 running — let it reach ~4 passes; re-run after
  the 64 GB expansion
- [ ] Identify the VGA-bracket card and the occupied slot numbers; finalize placement
  (dmidecode 2027-01-02: only SLOT 2 In Use — the card is not detected in any slot; re-check
  physically)
- [x] First boot + OS-side inventory — SystemRescue **UEFI** boot 2027-01-02; dmidecode done
  (CPU, DIMM population, slot occupancy, TPM absent, MEI present — see live-session section)
- [ ] Re-run `lspci -nn`/`-tv` (PCI list, NIC model, GPU enumeration), `sensors`, `dmesg`
  greps; **plug in Ethernet** (`eno1` NO-CARRIER) and capture the NIC model
- [ ] Wall-power: **idle measured — 50 W** (SystemRescue idle; boot transient 80–85 W; Memtest86+
  89–115 W by test phase, see Wall-power baseline) — full CPU+GPU load measurement still pending (P100 gates)
- [ ] P100 arrival gates: adapter input pinout vs the 2× 6-pin leads, card socket PCIe-vs-EPS,
  shroud/fan fit, sustained-load temperatures, possible `nvidia-smi -pl` cap
- [ ] AMT/MEBx provisioning check (M2)
- [x] 64 GB RAM expansion **purchased** (TrustComp, 2027-01-01, 618,00 PLN, ETA ~2027-01-08) —
  install pending: 2× HMA42GR7AFR4N-TF / HP 752369-081 into the free DIMM slots (factory pair is
  DIMM1+DIMM8; next pair per HP population order — verify against the service manual table),
  memtest after

---

## References

- [Idea 23 — Local LLM Server](../ideas/23-llm-server.md) — the candidate design this hardware serves
- [Research 60 — Local LLM server](60-llm-server.md) — pre-purchase platform/GPU/cooling/RAM/NVMe analysis
- Issue [#274](https://github.com/jaroslaw-bagnicki/Homelab/issues/274) — execution tracker (M1–M4)
- Audit pattern: [research 28](28-wyse3040-hardware-diagnostic.md) · [29](29-wyse5070-hardware-diagnostic.md) · [31](31-futro-s930-hardware-diagnostic.md) · [32](32-wincor-beetle-m3-hardware-diagnostic.md) · [52](52-optiplex7050-hardware-diagnostic.md)
- [ADR 31](../decisions/31-static-address-scheme.md) (addressing) · [ADR 33](../decisions/33-fleet-node-hostnames.md) (hostnames) · [ADR 41](../decisions/41-ssh-certificates.md) (SSH access) — for M2
- HP Z440 QuickSpecs — slot map and ≤225 W graphics rating (*to verify against the exact unit*)
- memory.net / vendor listings for **HMA42GR7AFR4N-TF** and HP **752369-081** — RDIMM confirmation of the expansion match
