# 64 — HP Z440 Hardware Diagnostic: Pre-Boot Audit of the LLM Node

**Source**: Operator photo/label audit, 2026-12-29 · issue [#274 — Build the LLM server node](https://github.com/jaroslaw-bagnicki/Homelab/issues/274)

**Scope**: Phase 0 pre-boot audit of the **HP Z440 Workstation** bought as the dedicated local LLM
node ([idea 23](../ideas/23-llm-server.md), [research 60](60-llm-server.md)) — capture the exact
delivered specs from labels and interior photos and find the surprises **before** committing an OS
to the box. Same audit pattern as [28](28-wyse3040-hardware-diagnostic.md) ·
[29](29-wyse5070-hardware-diagnostic.md) · [31](31-futro-s930-hardware-diagnostic.md) ·
[32](32-wincor-beetle-m3-hardware-diagnostic.md) · [52](52-optiplex7050-hardware-diagnostic.md).

**Status**: 🔨 In progress — label/photo audit done (identity, CPU, RAM, PSU wattage, GPU power
leads, slot map, display cards, rear I/O); **pending**: PSU electrical nameplate, BIOS walk,
Memtest86+, VGA-card identification, first boot + OS-side inventory, wall-power measurements, and
the P100 arrival gates ([Pending checks](#pending-checks)).

> ⚠️ **Verification status**: this audit is photo- and label-based — the machine has not been
> booted yet. Wattage and slot data come from stickers, PCB silkscreen and operator reading, not
> from a live OS inventory. Items marked *to verify* need the pending checks below.

---

## Decision Summary

> **Decision authority:** [idea 23](../ideas/23-llm-server.md) owns the candidate design and
> [research 60](60-llm-server.md) the pre-purchase analysis; no ADR yet. This doc is the Phase 0
> audit output for issue #274 and **corrects two pre-purchase premises**: the delivered PCIe slot
> map (operator-corrected, see below) and the RAM expansion part (the `AFR4N` variant is also a
> RDIMM, not a UDIMM).

| Decision | Outcome (as of 2026-12-29) |
|---|---|
| Hardware | HP **Z440 Workstation** — serial `CZC5430TNZ`, product `F5W13AV`, built Czech Republic ~week 43 of 2015, originally shipped with Windows 7 Pro SP1 (COA present), 3-year warranty long expired |
| CPU | Xeon **E5-2680 v3** (12C/24T, 2.5 GHz, 120 W, DDR4-2133, AVX2) — **no integrated GPU**: display exists only via add-in cards |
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

### Accessories order (avans_pl, 2026-12-29)

Cart total **127,35 PLN**: SAVIO AK-40 3.5″→2.5″ disk adapter (11,99 — solves mounting the
Goodram 2.5″ SSD in the 3.5″ bays) · 2× Schuko→IEC C13 power cords (19,98) · 2× USB-C cables
(10,50) · **Arctic P8 MAX** (34,99) + **Arctic P8** (19,99) fans for the P100 shroud / case
airflow · **UGREEN CM465** PCIe 3.0 ×4 → M.2 NVMe adapter (29,90, planned for S4).
Review notes: confirm the printed shroud's fan size/mount and that the fans are the PWM (4-pin)
variants; the CM465 is the adapter only — **the 512 GB NVMe drive itself is still to buy**
(check its M.2 length against the adapter, 2280 vs 2242); the Kingston Ventoy USB from earlier
audits (research 32/52) can serve as installer/memtest media, so the cart's pendrive was left
unchecked. Still to buy: 2× 16 GB RAM (HMA42GR7AFR4N-TF / HP 752369-081).

### Additional orders (2026-12-29) — the cart above was re-placed as split orders

- **WeebAll_pl — 64,66 PLN**: 80 mm fan cooling shroud listed for **Tesla M40** (the P100 PCIe
  shares the Tesla form factor — verify fit on arrival, return window if not)
- **avans_pl — 72,38 PLN paid**: SAVIO AK-40 (11,99) + UGREEN CM465 (29,90) + USB-C cables ×2
  (10,50) + Arctic P8 (19,99) — the last two crossed out by the operator as *not strictly
  LLM-related* (scope annotation, not a cancellation; both remain in the paid order)
- **electric_Midas — 55,86 PLN shown**: Arctic **P8 MAX 4-pin** 5000 rpm (23,99) + Arctic
  **PST REV2 4-fan PWM splitter** (13,89) + Kolink Schuko-C13 cord (8,99; quantity annotated
  2→1 → 46,87 PLN)
- **AgileStore — 1 179,00 PLN, in preparation, ETA ~2027-01-04**: the **Tesla P100 16 GB PCIe**
  itself, board P/N `699-2H400` (matches the research 60 quote)

Notes: the PST REV2 shares one tach/speed across connected fans and still needs one standard
4-pin signal input — the proprietary-header question remains open; the M40-listed shroud must
be fit-checked against the P100 on arrival.

## Cost summary (as of 2026-12-29)

| Item | Source / order | Status | Cost (PLN) |
|---|---|---|---|
| HP Z440 workstation (E5-2680 v3, 32 GB, K620, 700 W) | Blastnet #127621, 2026-12-27 | Paid, delivered | 880,68 |
| Tesla P100 16 GB PCIe (`699-2H400`) | AgileStore, 2026-12-27 | Paid, in preparation, ETA ~2027-01-04 | 1 179,00 |
| P100 fan shroud (80 mm, M40-listed) | WeebAll_pl, 2026-12-29 | Paid, ETA ~2026-12-31 | 64,66 |
| SAVIO AK-40 2.5″ caddy | avans_pl, 2026-12-29 | Paid | 11,99 |
| UGREEN CM465 PCIe→NVMe adapter | avans_pl, 2026-12-29 | Paid | 29,90 |
| Arctic P8 MAX 4-pin fan (shroud) | electric_Midas, 2026-12-29 | Paid | 23,99 |
| Arctic PST REV2 4-fan PWM splitter | electric_Midas, 2026-12-29 | Paid | 13,89 |
| Kolink Schuko-C13 power cord | electric_Midas, 2026-12-29 | Paid (qty annotated 2→1) | 8,99–17,98 |
| Arctic P8 fan (case) ⚠ out of strict LLM scope | avans_pl, 2026-12-29 | Paid | 19,99 |
| USB-C cables ×2 ⚠ out of strict LLM scope | avans_pl, 2026-12-29 | Paid | 10,50 |
| Goodram C40 120 GB SSD (OS disk) | reused from decommissioned ML110 | Reused | 0,00 |
| **Committed subtotal** | | | **2 252,58** |
| 2× 16 GB ECC RDIMM (HMA42GR7AFR4N-TF / `752369-081`) | TrustComp cart | **Pending** | 618,00 |
| Union Memory AM6C1 512 GB 2242 NVMe (used, Lenovo OEM pull) | dudicompit cart | **Pending** | 277,00 |
| **Pending subtotal** | | | **895,00** |
| **Grand total if pending items are purchased** | | | **3 147,58** |

Notes: the committed subtotal uses the order-screenshot totals (power cord ×2); if the quantity
annotation (2→1) was applied it is 2 243,59, and the grand total 3 138,59. Excluding the two
items the operator marked as out of strict LLM scope (USB-C cables 10,50 + P8 fan 19,99 =
30,49), the LLM-strict committed total is 2 222,09 (3 117,09 with pending). Most orders shipped
free via Allegro SMART; the workstation's 17,22 shipping is included in its 880,68.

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
  matches the E5-2680 v3's native DDR4-2133 — no downclocking.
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

Open: which slots currently hold the K620 and the VGA-bracket card — anything in S2 must move
before the P100 arrives.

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

## Still to buy (as of 2026-12-29)

- [ ] **2× 16 GB DDR4-2133 ECC RDIMM** — HMA42GR7AFR4N-TF / HP `752369-081` or spec-equal
  (2Rx4 PC4-2133P); ~329–475 PLN per stick observed on Allegro; verify the seller's label photo
  says **2133P** (registered), not 2133U (UDIMM). 6 free slots: 64 GB now, up to 128 GB later
  if MoE offload measurements justify it
- [ ] **512 GB NVMe SSD** (M.2, prefer 2280 — check against the CM465 adapter's length support) —
  model library, slot S4
- [x] **P100 fan shroud** — ordered (WeebAll, 64,66 PLN, 80 mm fan, M40-listed — fit-check on
  arrival); Arctic P8 MAX (shroud) + P8 (case) + PST REV2 splitter also ordered
- [x] **Fan power solution** — Arctic PST REV2 4-fan PWM splitter ordered (13,89 PLN); the
  proprietary-header question (standard 4-pin signal input) remains open
- [x] ~~Tesla P100 PCIe 16 GB~~ — ordered (AgileStore, 1 179,00 PLN, P/N `699-2H400`, ETA
  ~2027-01-04); on arrival: adapter pinout check vs the 2× 6-pin factory leads, shroud fit,
  sustained-load temps

## Pending checks

- [x] OS disk decision: **pull the ML110 Goodram C40** (operator, 2026-12-29) — ML110
  decommissioned, fallback role withdrawn (see Storage row)
- [ ] SMART check of the Goodram C40 before install (POH, wear level, reallocated sectors)
- [ ] Before the pull: boot the ML110 once and take an OMV configuration backup (useful if the
  box is ever revived)
- [x] State docs updated (`docs/overview.md`, `docs/hardware.md`) — ML110 tombstoned
- [ ] ADR 23 / idea 17 amendment to record the fallback-role withdrawal (follow-up PR)
- [ ] PSU electrical nameplate photo (+12 V rail amps, OEM model, connector set)
- [ ] BIOS walk: version, **Above 4G Decoding**, memory detection (32 GB / E5-2680 v3)
- [ ] Memtest86+ (current 32 GB, then again after the 64 GB expansion)
- [ ] Identify the VGA-bracket card and the occupied slot numbers; finalize placement
- [ ] First boot + OS-side inventory (dmidecode/lspci) to confirm the photo audit
- [ ] Idle and load wall-power measurement
- [ ] P100 arrival gates: adapter input pinout vs the 2× 6-pin leads, card socket PCIe-vs-EPS,
  shroud/fan fit, sustained-load temperatures, possible `nvidia-smi -pl` cap
- [ ] AMT/MEBx provisioning check (M2)
- [ ] 64 GB RAM expansion purchase + install (2× HMA42GR7AFR4N-TF / HP 752369-081 or spec-equal)

---

## References

- [Idea 23 — Local LLM Server](../ideas/23-llm-server.md) — the candidate design this hardware serves
- [Research 60 — Local LLM server](60-llm-server.md) — pre-purchase platform/GPU/cooling/RAM/NVMe analysis
- Issue [#274](https://github.com/jaroslaw-bagnicki/Homelab/issues/274) — execution tracker (M1–M4)
- Audit pattern: [research 28](28-wyse3040-hardware-diagnostic.md) · [29](29-wyse5070-hardware-diagnostic.md) · [31](31-futro-s930-hardware-diagnostic.md) · [32](32-wincor-beetle-m3-hardware-diagnostic.md) · [52](52-optiplex7050-hardware-diagnostic.md)
- [ADR 31](../decisions/31-static-address-scheme.md) (addressing) · [ADR 33](../decisions/33-fleet-node-hostnames.md) (hostnames) · [ADR 41](../decisions/41-ssh-certificates.md) (SSH access) — for M2
- HP Z440 QuickSpecs — slot map and ≤225 W graphics rating (*to verify against the exact unit*)
- memory.net / vendor listings for **HMA42GR7AFR4N-TF** and HP **752369-081** — RDIMM confirmation of the expansion match
