# 60 — Local LLM Server Research

**Source**: [Gemini chat 46 — “Homelab LLM server”](https://gemini.google.com/share/b50ffc32c179a5fd6e0bcea7edd4b9cc?skid=97fdf3b8-e06b-4286-9628-1355e9f10f25)  
(thread created 2026-12-25 09:34, published 2026-12-26 07:50; conversation in Polish; **55 user turns**, captured 2026-12-26 and transcribed here in English), plus supplementary [Gemini chat 47 — “Tesla P100 vs Quadro P5000”](https://share.gemini.google/JzfWxq9t6bOC) (created/published 2026-12-26; **3 user turns**, §11.1).  
**Scope**: building a headless local LLM service — HP EliteDesk 800 G3 rejection; HP Z440 as primary platform and Dell Precision T5810 as alternative; Tesla P100/P40 comparison; PSU, passive cooling, BIOS, RAM and PCIe expansion; MoE versus dense model placement; alternative GPUs and tower platforms; import/VAT considerations; NVMe capacity, model swapping, boot layout and individual drive listings. Feeds [idea 23](../ideas/23-llm-server.md); earlier local-LLM context is in [research 02](02-llm-requirements.md) and [research 08](08-llm-server-hardware.md).  
**Status**: 📝 Analysis — no purchase, implementation or ADR. The operator’s current direction is a **headless service**, **HP Z440 / Dell Precision T5810**, and **Pascal only as the starting GPU architecture**. The working workload distinction is **P100 16 GB + RAM offload for MoE models such as Qwen 35B**, versus **P40 24 GB for dense models such as Muse Glimmer 1.5**. This is a hypothesis to benchmark, not a verified compatibility claim. A later Quadro P5000 consideration is **rejected for the LLM role at current quoted prices**: P100 1,179 PLN versus P5000 1,499 PLN (§11.1).

> ⚠️ **Verification status**: this is a detailed archive of AI conversations, not independent hardware/model research. Prices, availability, seller claims, model names and sizes, token/s estimates, idle power, RAM bandwidth, BIOS behavior and slot maps were not independently verified. The threads repeatedly reversed advice as new prices arrived and gave **two contradictory Z440 PCIe-slot layouts**. Video benchmark figures are second-hand summaries, not local measurements. Manufacturer documentation, exact model artifacts and live measurements must decide any purchase.

---

## Decision summary

| Question | What the thread discussed | Current interpretation / status |
|---|---|---|
| Can an HP EliteDesk 800 G3 host a Tesla P40? | Physically possible but poor base: 250/500 W PSU options, proprietary HP power wiring, reported no Above 4G Decoding, passive-card cooling and price | **Rejected** — §1 |
| Is Radeon Pro VII a better fit for that G3? | Easier active cooling and standard PCIe power, but same 250 W class, 16 GB and less straightforward modern ROCm support | **Not preferred** — §1 |
| What platform should replace the G3? | HP Z440/Z640/Z840, Dell T5810/T7810 and Lenovo P510/P520 offer better PSU/PCIe expansion | **Z440 primary; T5810 alternative to validate** — §1, §10 |
| Does a Z440 accept P40/P100? | Yes in principle; 700 W PSU preferred, Above 4G Decoding reported available, temporary display GPU needed because Xeon/Tesla setup has no normal display path | **Promising but unit-specific verification required** — §2 |
| What is Quadro K620’s role? | Cheap low-profile display adapter for BIOS/OS setup; 2 GB DDR3 makes it unsuitable for LLM compute | **Temporary setup only; remove for headless steady state** — §2 |
| P40 or P100? | P40: 24 GB/346 GB/s/DP4A; P100: 16 GB/732 GB/s/strong FP16. Advice changed with price and target model | **MoE + RAM offload → P100 start; dense model needing capacity → P40** — §3, §8 |
| Is 32 GB system RAM enough? | Enough for OS/serving and GPU-resident models; larger hybrid workloads may need 64–128 GB | **Start at 32 GB; measure before expanding** — §4, §7 |
| What idle power should be expected? | Thread estimated 55–80 W at wall, usually 65–70 W, with persistence mode, C-states, WoL/suspend and display-GPU removal as optimizations | **Unmeasured estimate; measure actual unit** — §4 |
| Which Z440 listing is sensible? | Cheap E5-1620 listings rejected for PSU uncertainty/price; later E5-2680 v3 + 32 GB + K620 + 700 W Blastnet offer praised | **Historical leads only, not current recommendations** — §5 |
| Can a second GPU be added? | Two full-length x16 slots discussed, but 700 W power/cabling/cooling become limiting; power limit or secondary ATX PSU proposed | **Expansion hypothesis, not approved design** — §6 |
| What RAM should expansion use? | DDR4 ECC RDIMM, not mixed RDIMM/LRDIMM/UDIMM; 64/96/128 GB layouts discussed | **Verify installed DIMMs and vendor population rules** — §7 |
| Will the passive-card blower fit? | P40/P100-compatible shroud and 4-pin PWM discussed; length, cable clearance, price and noise questioned; case photo then judged to have room | **Physical fit and sustained temperatures still require testing** — §7 |
| How should Qwen 35B MoE be hosted? | Q4 weights estimated around 20–22 GB plus context; P40 could hold more in VRAM, P100 would offload experts to RAM; NVMe offload rejected as much slower | **P100 + RAM offload is the current MoE starting hypothesis** — §8 |
| Does Muse Glimmer 1.5 change the GPU choice? | Thread described a dense ~30B model whose Q4 weights exceed 16 GB but fit 24 GB; dense offload penalized heavily | **P40 24 GB is current dense-model starting hypothesis; model claims unverified** — §8 |
| Is P100 still sensible if Glimmer is not required? | Yes: lower entry cost, faster HBM2 for 8B–14B and hybrid MoE learning | **Supports P100 as starting point, not universal winner** — §8 |
| What does P100 + P40 or P100 + 128 GB enable? | Mixed 40 GB VRAM, separate model roles, and very large MoE hybrid configurations discussed | **Unbenchmarked expansion paths** — §6, §8 |
| Can the GPU be replaced later? | Newer PCIe cards are backward-compatible; PSU leads, physical thickness and power become the limits | **Keep architecture open; Pascal is only the start** — §9 |
| Are T3600/Z640/A2/GRID K1 sensible alternatives? | T3600 rejected; Z640 conditional; A2 low-power but low bandwidth; GRID K1 rejected as four old 4 GB Kepler GPUs | **Detailed alternatives recorded** — §10, §11 |
| Is Quadro P5000 a better 16 GB alternative? | Supplementary thread compared GP104 P5000 with GP100 P100 and discussed a two-card Qwen video; operator quoted P5000 1,499 PLN versus P100 1,179 PLN | **Rejected for this headless LLM role** — P100 is 320 PLN cheaper and thread-claimed 732 versus 288 GB/s; P5000 only offers installation/display conveniences — §11.1 |
| Are cheap import GPU offers trustworthy? | eBay UK/China DDU and Alibaba offers raised VAT, invoice, mislabeling, SXM2-vs-PCIe and seller-risk concerns | **Prefer documented EU/PL invoice and exact board evidence** — §12 |
| What storage is needed? | 512 GB NVMe favored for a rotating model library; separate SATA OS SSD avoids NVMe-boot uncertainty; 2242 adapter compatibility matters | **Layout is a reasoned proposal, not tested** — §13, §14 |

---

## §1 — First platform rejection: HP EliteDesk 800 G3 and Radeon Pro VII

The thread began with a specific HP EliteDesk 800 G3 Tower listing and asked whether a Tesla P40 could be installed. The answer was “physically possible, but not a good combination.”

### Tesla P40 on the G3 — obstacles identified

- **Power:** P40 was described as 250 W TDP with an **EPS-12V 8-pin CPU-style connector**, not a normal PCIe GPU lead. The thread warned that using an incorrectly wired PCIe-to-EPS adapter could damage the card or PSU.
- **PSU:** the G3 was said to come with 250 W or 500 W PSUs. The 250 W version was rejected outright; even 500 W was considered marginal and complicated by proprietary HP motherboard connectors.
- **Large BAR:** the G3 BIOS was reported not to expose **Above 4G Decoding**, needed for correct addressing of the P40’s large BAR1 aperture. Windows was expected to produce Code 12/POST problems; Linux might require kernel parameters such as `pci=realloc,nocrs`.
- **Cooling:** P40 is passive. The G3 tower was judged not to provide server-style airflow, so a printed shroud and blower would be needed.
- **Fit:** P40 was quoted as 267 mm long and dual-slot; drive-cage clearance needed checking.
- **Value:** the discussed i3/32 GB/250 GB HDD listing at 1,130 PLN was considered expensive for that platform.

### Radeon Pro VII alternative

Radeon Pro VII was considered easier to install because it has its own blower, standard `1× 8-pin + 1× 6-pin` PCIe power and six Mini DisplayPort outputs. But it retained important problems:

| Attribute | Thread claim |
|---|---|
| Memory | 16 GB HBM2 |
| Bandwidth | 1,024 GB/s |
| Board power | 250 W, same class as P40 |
| Length / slots | About 267 mm / dual-slot |
| Software | Vega 20/GCN 5.1; newer ROCm support described as limited, with `llama.cpp`/Ollama/Vulkan possible but less plug-and-play than CUDA |
| Platform issues | PSU and Above 4G Decoding concerns remained |

**Thread conclusion:** if already owning a G3 with a suitable 500 W PSU, Radeon Pro VII was physically simpler than P40; buying the discussed G3 specifically for either card still made little sense. HP Z440, Dell Precision 5810/7810 and Lenovo P510/P520 were suggested instead.

## §2 — Z440 as the practical base, and Quadro K620 as setup display

The next turns moved to **HP Z440 Tower + Tesla P40**. The thread called it a popular budget combination, subject to three checks.

### Z440 requirements discussed

| Area | Thread guidance |
|---|---|
| PSU | Z440 offered **525 W and 700 W**; choose 700 W. It was described as having two factory PCIe 6-pin leads and enough capacity for one 250 W Tesla plus Xeon |
| GPU power | A documented `2× PCIe 6/8-pin → EPS-12V 8-pin` adapter was still considered necessary for the Tesla |
| Cooling | Z440 airflow alone was judged insufficient for a passive Tesla; add a shroud with 40–60 mm blower or equivalent forced-air mounting |
| BIOS | Above 4G Decoding reported available, sometimes after BIOS update, under advanced device/slot configuration |
| Display | Tesla has no video outputs and Xeon E5 has no integrated GPU; use a cheap display card for BIOS/OS installation or operate headless |
| Physical fit | 267 mm dual-slot Tesla reported to fit without drive-cage collision |

**Operator refinement recorded in this archive:** the target service is **headless in steady state**. A display adapter is only a temporary installation aid, not a permanent second GPU.

### Quadro K620

The K620 was assessed as a good temporary display card beside the Tesla:

- 45 W maximum, powered from PCIe slot, no extra power lead.
- Low-profile, single-slot.
- `1× DisplayPort 1.2 + 1× DVI-I`.
- Usually 50–100 PLN in the thread’s market snapshot.
- Only **2 GB DDR3**, about 29 GB/s, Maxwell GM107 — explicitly rejected as an LLM accelerator.

The recommended arrangement was Tesla in the main x16 slot and K620 in another slot for setup. For the current headless goal, remove the K620 after proving display-free boot, SSH management and network inference access.

## §3 — P40 versus P100: capacity, bandwidth and instruction support

The first direct comparison recommended **P40 decisively** for general local LLM hosting. Later turns qualified and sometimes reversed that advice as prices and target models changed.

| Parameter | Tesla P40 | Tesla P100 PCIe 16 GB | Thread interpretation |
|---|---|---|---|
| GPU / CUDA architecture | GP102, `sm_61` | GP100, `sm_60` | Both Pascal, but not identical compute capabilities |
| VRAM | **24 GB GDDR5** | **16 GB HBM2** | P40 capacity advantage |
| Memory bandwidth | **346 GB/s** | **732 GB/s** | P100 bandwidth advantage, >2× |
| FP16 | Limited native FP16 throughput | Strong native FP16 | P100 potentially better for FP16/prefill paths |
| INT8 | DP4A present; thread quoted 47 TOPS | No DP4A | P40 potential quantized/inference advantage; actual backend gain unmeasured |
| TDP | 250 W | 250 W | Same power class |
| Cooling | Passive | Passive | Both need forced-air shroud |
| Power connector | EPS-12V 8-pin in discussed PCIe card | EPS-12V 8-pin in discussed PCIe card | Verify exact board and cable pinout |
| Video | None | None | Temporary display GPU or headless setup |

### Initial P40 rationale

- A 32B Q4_K_M model was estimated around 19–20 GB, leaving room for KV cache on 24 GB but not comfortably on 16 GB.
- 14B/22B models could use higher-quality quantizations on P40.
- DP4A was expected to help quantized prompt processing in `llama.cpp`/Ollama.
- P100 was considered better only when the workload definitely fit 16 GB, especially 8B–14B models.

### Later refinement

The conversation subsequently favored P100 at 1,150 PLN for a beginner, then P40 when Muse Glimmer 1.5 entered the target list, then P100 again when the operator said Glimmer was not a must-have. The durable result is therefore **not “P40 always wins” or “P100 always wins”**, but:

- **MoE + system-RAM offload:** P100 16 GB is a reasonable lower-cost starting point.
- **Dense model that needs the extra capacity:** P40 24 GB is the starting point.
- **Same workload fits both cards:** P100’s bandwidth may win, but measure the actual backend.
- **Long context/higher quantization:** extra P40 capacity may matter more than P100 bandwidth.

All performance numbers remain hypotheses until measured with the same model artifact, quantization, context and serving build.

## §4 — RAM sizing and idle-power/TCO discussion

### Is 32 GB enough?

The thread said yes for a Z440 + P40 starting point:

- Linux/Proxmox, `llama.cpp`/Ollama and loading a GPU-resident model were estimated to need roughly 4–10 GB system RAM.
- 32 GB left room for containers, monitoring and other homelab services.
- Partial offload of models larger than 24 GB could fill 32 GB and lead to swap; 64 GB was recommended for that scenario.
- Keeping multiple models cached could also make 32 GB tight.
- Z440’s quad-channel memory controller favored **4× 8 GB** over 1× 32 GB or 2× 16 GB for full bandwidth.
- Eight DIMM slots and inexpensive DDR4 ECC RDIMM made later expansion to 64 GB plausible.

### Idle power estimate

The thread estimated the following wall-power breakdown for Z440 + P40 + K620 + 32 GB:

| Component | Estimated idle draw |
|---|---:|
| Z440 board, Xeon E5 v3/v4, 4× 8 GB, SSD, fans and PSU losses | 35–50 W |
| Tesla P40 in P8 deep idle | 10–12 W |
| Quadro K620 | 5–8 W |
| Additional blower | 2–5 W |
| **Whole system** | **55–80 W; usually 65–70 W** |

At an assumed continuous 70 W, the thread calculated approximately:

- 1.68 kWh/day.
- 50 kWh/month.
- 610 kWh/year.
- About 50–58 PLN/month at an assumed 1.00–1.15 PLN/kWh tariff.

Optimizations discussed:

1. `sudo nvidia-smi -pm 1` persistence mode so the Tesla can enter P8 instead of remaining at higher clocks.
2. Remove K620 after setup for headless operation.
3. Use suspend/Wake-on-LAN instead of 24/7 idle.
4. Linux `powersave`/`ondemand` CPU governor and BIOS C3/C6 states.

These are **estimates and proposed optimizations**, not measurements of the candidate machine.

## §5 — Listing evaluation and the market-price reversal

This part of the thread is principally a time-stamped purchasing narrative. It matters because the recommendation changed as the operator supplied real prices.

### Z440 listings

| Listing scenario | Thread assessment |
|---|---|
| 1,199 PLN: E5-1620, 32 GB as 4× 8 GB, K620; PSU and disk unclear | Good RAM/display configuration, but seller had to confirm 700 W PSU and storage; four-core CPU considered limiting for hybrid work |
| 1,600 PLN: similar E5-1620 but confirmed 700 W | Rejected as too expensive; a used 700 W PSU was estimated at 150–250 PLN, so the 400 PLN premium was not justified |
| Blastnet: E5-2680 v3 12C/24T, 32 GB, K620, 700 W, no disk | Praised at **780 PLN net / 959.40 PLN gross**, with `TPZWB2026` mentioned as a possible 10% code reducing this to ~702 PLN net/~863 PLN gross; Polish FV and three-month refurbished warranty noted |

The Blastnet CPU was viewed as a major improvement over E5-1620 for hybrid inference and additional VMs/containers. The RAM module layout still needed confirmation. These are historical listing claims, not verified current offers.

### GPU and alternative-system price shocks

| Operator-supplied price | How the thread’s advice changed |
|---|---|
| P40 at 2,000 PLN | Initially rejected; RTX 3090, dual RTX 3060, mini PC/APU, Mac or API recommended instead. The thread also caveated that Pascal lacked BF16, Flash Attention 2/3 and FP8 support |
| RTX 3090 at 6,500 PLN | Rejected as poor homelab value; dual RTX 3060 or low-power unified-memory systems favored |
| RTX 3060 12 GB at 1,800 PLN each | Dual-card option rejected at ~3,600 PLN; API/mini PC/Mac favored |
| 64 GB DDR5 SO-DIMM quoted around 8,000 PLN | DIY Minisforum X1 Lite rejected at ~10,000 PLN total; ready Mac mini M4 Pro/GMKtec EVO-X2 looked comparatively better |
| P40 later found around 1,250–1,350 PLN on eBay | Z440 + P40 became attractive again at an estimated ~2,800–3,100 PLN complete |
| P100 around 1,150 PLN and P40 around 1,950 PLN | Final GPU choice became workload-dependent rather than purely price-dependent |

Earlier DDR5 quotes illustrated the same volatility: Crucial 64 GB was listed around 1,683–1,777 PLN versus other retail quotes around 4,767–6,399 PLN. With barebone and SSD, the thread calculated ~3,600–3,850 PLN in the optimistic case versus ~6,700–8,450 PLN at higher retail RAM prices; the operator then reported an ~8,000 PLN Crucial price.

Later complete-system estimates with invoices were:

- **P40 path:** ~2,540–2,620 PLN net / ~3,130–3,220 PLN gross using the Blastnet base, P40 at 1,950 PLN gross, SSD/adapter/EPS/shroud.
- **P100 path:** ~1,890–1,965 PLN net / ~2,320–2,420 PLN gross using the same base and P100 at 1,150 PLN gross.

These totals were estimates built from unverified listings, not quotations or measured TCO.

### Alternative 64 GB systems discussed

| Option | Memory / bandwidth claimed | Price claimed | Idle claimed | Main trade-off |
|---|---|---:|---:|---|
| Minisforum X1 Lite Ryzen 7 255 DIY | 64 GB DDR5-5600, ~89 GB/s | Barebone ~1,600–1,650 PLN plus RAM/SSD; ~10,000 PLN with 8,000 PLN RAM | 7–12 W | Low power but poor value at quoted RAM price |
| Apple Mac mini M4 Pro 64 GB | Unified memory, ~273 GB/s | ~10,999–12,133 PLN | 5–7 W | Quiet/efficient, macOS and limited upgradeability |
| GMKtec EVO-X2 Ryzen AI Max+ 395 | 64 GB LPDDR5X, ~256 GB/s | ~12,536–12,599 PLN with 1 TB | 10–15 W | Linux/ROCm fit, high purchase price |

The thread’s TCO comparison therefore reversed more than once. **Do not reuse its old prices as a current buying guide.**

## §6 — PCIe expansion, second GPU and PSU options

### Slot-layout contradiction

The thread first described five PCIe slots plus legacy PCI: two PCIe 3.0 x16 slots, one PCIe 3.0 x8, one PCIe 2.0 x4, one PCIe 2.0 x1 and one legacy PCI. It assigned the first x16 to P40, the second x16 to K620/a future GPU, and x4/x8 to NVMe. A later answer gave this different numbered layout:

| Later slot map | Assignment claimed |
|---|---|
| Slot 1, PCIe 2.0 x4 | Free for NVMe adapter |
| Slot 2, PCIe 3.0 x16 | First P40, occupying slots 2–3 physically |
| Slot 3, PCIe 2.0 x1 | Covered by first P40 |
| Slot 4, PCIe 3.0 x8/open | Free or K620 |
| Slot 5, PCIe 3.0 x16 | Second P40, occupying slots 5–6 physically |
| Slot 6, PCI | Covered by second P40 |

This conflicts with the earlier layout and must not be used for installation. Consult the exact HP service manual and inspect the unit.

### Two Tesla cards on 700 W

The thread calculated:

- `2× 250 W = 500 W` for two P40 cards.
- Another 150–180 W for a 120 W Xeon, board, RAM, disks and fans.
- Total around 650–680 W before transient headroom.

Options recorded:

1. **Power-limit both cards**, for example `sudo nvidia-smi -pl 160`, `170` or `175`, then measure wall power and token/s. The thread expected limited LLM loss because memory bandwidth dominates, but this is unproven.
2. **Secondary ATX PSU + ADD2PSU** for the second card. A 550–650 W ATX PSU with native EPS-12V could power the second Tesla directly. The thread described a Molex/SATA lead from the main PSU triggering the ADD2PSU and secondary ATX supply. Its explicit safety warnings were to maintain common ground through the ADD2PSU and to power each card from only one PSU—not to mix leads from both supplies on one card.
3. **Replace the internal PSU:** considered problematic because HP uses proprietary `18-pin + 12-pin` motherboard connectors, ATX mounting differs, and cheap adapters may overheat. The thread said 700 W was the strongest factory Z440 PSU.

Two dual-slot cards would also displace the temporary K620 and make cooling tighter. The current design remains headless, so no permanent display card is assumed.

### NVMe with two GPUs

The thread said an NVMe adapter could remain in the upper PCIe 2.0 x4 slot, with real throughput around 1,500–1,600 MB/s. It warned that older Z440 BIOS versions might not boot reliably from NVMe through a passive adapter and suggested:

- Small SATA SSD for OS.
- NVMe only for `.gguf` models/containers/cache.
- Or a bootloader workaround, which was not recommended over the simpler split-drive layout.

## §7 — RAM expansion and passive-GPU cooling

### DDR4 ECC RDIMM expansion

For the discussed E5-2680 v3, the thread specified:

- **DDR4 ECC Registered DIMM (RDIMM)**.
- Native 2,133 MT/s (`PC4-17000R` / `PC4-2133P`).
- Faster 2,400/2,666 RDIMM should downclock if supported.
- 1.2 V standard DDR4.
- Do **not** mix RDIMM with LRDIMM or UDIMM.
- Inspect actual modules using labels or `dmidecode -t memory`.

Example layouts discussed:

| Starting DIMMs | 64 GB proposal | 96 GB proposal | Caveat |
|---|---|---|---|
| 4× 8 GB | Add 4× 8 GB, filling eight slots | Add 4× 16 GB and pair 16+8 GB per channel | Symmetry claimed, but vendor population rules must be checked |
| 2× 16 GB | Add 2× 16 GB for four-channel population | Add 4× 16 GB for 6× 16 GB total | Six DIMMs across four channels was acknowledged as asymmetric |
| Any | 8× 16 GB = 128 GB discussed later | — | Replace or supplement existing DIMMs according to actual layout |

Samsung, SK Hynix and Micron server-pull DIMMs were suggested. These are purchasing suggestions, not compatibility certification.

### Blower/shroud assessment

A listed U-shaped blower shroud for P40/P100/V100 was judged technically compatible and to have a standard 4-pin PWM lead. Concerns:

- It could add roughly 5–8 cm to the 267 mm card.
- Drive-cage/cable clearance needed checking.
- Listing price plus shipping/import charges made it poor value versus a local or printed shroud.
- Small server blowers can be very loud; PWM curves should reduce idle speed.

After the operator supplied an interior Z440 photo, the thread reversed its fit concern: the drive cage appeared to end above the main x16 slot, leaving room for card plus shroud. It still advised securing the front cable bundle so the blower could not ingest it.

**Current verification requirement:** a photograph is not a thermal test. Prove secure mounting, cable clearance, inlet/exhaust airflow and sustained GPU temperatures under inference.

## §8 — Model placement: Qwen MoE, Muse dense and Mistral Nano claims

This is the thread’s most important technical discussion, but also one of its least reliable because model identities and sizes were not independently checked.

### Qwen 35B-class MoE

The thread discussed `Qwen3-30B-A3B` / `Qwen4-35B-A3B` as MoE models with roughly 3B active parameters per token.

| Quantization / resource | Thread estimate |
|---|---:|
| Q4_K_M / IQ4_XS weights | ~20–22 GB |
| Context / KV cache | ~2–6 GB |
| Total Q4 working set | ~22–28 GB |
| Q8_0 weights | ~36–38 GB |
| Total Q8 working set | ~40–44 GB |

Three configurations were proposed:

| Configuration | Thread expectation |
|---|---|
| One P40 24 GB | Q4 model mostly/entirely in VRAM with limited context headroom; thread estimated 30–50+ token/s |
| P100 16 GB or smaller GPU + system RAM | Shared attention/router/KV layers on GPU, experts in DDR4; thread estimated 10–25 token/s depending on configuration |
| Two P40 cards, 48 GB | Q8 and longer context entirely in VRAM, subject to PSU/cooling |

For the specific P100 hybrid case, the thread estimated **~12–14 GB of weights on the P100 and ~6–8 GB of experts in system RAM**, with shared attention/router/KV cache kept on the GPU. It put Z440 quad-channel DDR4 real bandwidth at ~68 GB/s and estimated ~15–25 token/s. In the later direct MoE comparison it also described larger-model splits of roughly **P40 24 GB GPU + ~30 GB RAM** versus **P100 16 GB GPU + ~37 GB RAM** for a claimed ~53 GB MXFP4 model. These are placement estimates, not measurements.

`llama.cpp` / `ik_llama.cpp` options mentioned included `--n-cpu-moe` and `-ot`. The thread argued MoE offload can be usable because only a subset of experts is active per token.

**Current operator-aligned interpretation:** P100 16 GB + RAM offload is the starting hypothesis for Qwen 35B-class MoE. It is not proof of fit or acceptable performance; the estimated 6–8 GB expert working set also needs to be measured before deciding whether 32 GB system RAM suffices.

### N-gram / Engram / NVMe offload

The thread discussed `--lookup-cache-dynamic` and N-gram/Engram tables on NVMe for repetitive coding/RAG workloads. It also said NVMe weight offload was undesirable when the model already fit VRAM: PCIe 2.0 x4 at ~1.5 GB/s is far slower than 346 GB/s VRAM.

These claims require exact model/backend documentation. Do not buy storage or expect speculative-decoding gains based solely on this conversation.

### Muse Glimmer 1.5 — dense counterexample

The thread described Muse Glimmer 1.5 as a Meta dense **29.6–29.8B** coding/agent model including a vision encoder, released 2026-12-18, Apache-2.0, with 1M context and a DFlash-2 drafter. Its memory figures were not fully consistent:

- Q4 weights around **18.3–19 GB**.
- Full weights plus 1M KV cache around **22.1 GiB** with quantized KV cache and before runtime buffers.
- A separate allowance of roughly **2.5–3.5 GiB runtime buffers**.
- Practical 24 GB operation with up to 512K context, or 1M with some vision-encoder offload.
- A P40 comparison claiming roughly **4–5 GB left for context/buffers**.

The 4–5 GB headroom follows approximately from weights alone, not from the separate 22.1 GiB weights-plus-1M-KV figure. These must be treated as **conflicting thread estimates**, not a coherent capacity calculation.

| Card | Thread assessment |
|---|---|
| P100 16 GB | Weights alone exceed VRAM; lower quantization or ~5–7 GB CPU offload required |
| P40 24 GB | Weights fit and the thread claimed useful context headroom; exact 1M-context/runtime-buffer fit was not consistently calculated |

Because the model was described as **dense**, every token reads all parameters; partial RAM offload was expected to hurt badly. This turned the recommendation back toward P40.

**Current operator-aligned interpretation:** P40 24 GB is the starting hypothesis for dense Muse Glimmer 1.5, not a guarantee that the desired context fits. The model’s existence, exact revision, license, weight size, KV-cache behavior, runtime buffers and drafter support are **unverified** and must be checked against official artifacts and a real load test.

### Beginner priority and mixed GPUs

When the operator said local LLM experimentation was just beginning and Glimmer was not a must-have, the thread returned to P100 at 1,150 PLN:

- Better HBM2 bandwidth for 8B–14B learning.
- Qwen MoE still possible through RAM offload.
- Less capital at risk if hosted API proves preferable.
- Later second P100 or P40 preserved an upgrade path.

For **P100 + P40**, the thread claimed 40 GB aggregate VRAM could support:

- Muse Glimmer Q4/Q8 with large context.
- Qwen 35B MoE Q8.
- Some 70B dense models at aggressive Q3/IQ4 quantizations.
- Separate roles: fast small/embedding/vision work on P100, main model on P40.

It suggested `--tensor-split 16,24` and building for `-DCMAKE_CUDA_ARCHITECTURES="60;61"`. It also acknowledged that a split model can be limited by the slower P40 and PCIe transfers. Two cards do **not** form one unified 40 GB memory pool.

### Mistral 5 Nano and 128 GB RAM

The thread described Mistral 5 Nano as a 95.2B-total / 6.7B-active MoE with 1M context and unusually small KV cache. Quantization estimates quoted were:

| Quantization | Claimed weight size |
|---|---:|
| MXFP4_MOE | ~53.4 GB |
| Q4_K_M | ~59.1 GB |
| IQ2_M | ~34.7 GB |
| IQ2_XXS | ~29.0 GB |
| IQ1_S | ~23.9 GB |

Proposed configurations:

- P100 16 GB + 32 GB RAM: aggressive IQ2_XXS hybrid.
- P100 or P40 + 64 GB RAM: MXFP4/Q4 hybrid “sweet spot.”
- P100 + 128 GB RAM: Q8_0 (~100 GB claimed), with shared layers/KV cache and some experts on P100 and roughly 85–90 GB of experts in RAM, leaving an estimated 35–40 GB free; Q4/MXFP4 was expected to leave much more free RAM.
- P40 alone: only extreme IQ1_S, described as experimental and undesirable.

For 128 GB, the thread also claimed ~10 GB KV cache for 1M context, roughly half the Q4 speed at Q8 because twice as many bytes must be read, and ~68 GB/s real RAM bandwidth from 8× 16 GB RDIMM. It noted that an existing 4× 8 GB kit would need replacement for 8× 16 GB, while an existing 2× 16 GB kit could be supplemented with six more 16 GB DIMMs.

The thread claimed 1 GB KV cache could cover ~97K tokens. None of these model/cache/bandwidth/speed figures was independently verified. Treat this entire subsection as a record of speculation, not an implementation guide.

## §9 — Future GPU replacement

The thread was asked whether P100 could later be replaced if GPU prices fell. Its answer was yes, with constraints:

1. **PCIe backward compatibility:** newer PCIe 4.0/5.0 cards should work in PCIe 3.0 x16. Once weights reside in VRAM, normal token generation was expected to be insensitive to the older bus; model loading would be slower.
2. **PSU and cabling:** the 700 W PSU and its two PCIe 6-pin leads were considered suitable for some ~300–350 W cards with adapters/power limiting, but 450 W+ flagship cards would need more power/connectors and possibly an external PSU. RTX 3090 examples included `nvidia-smi -pl 280` or `300` to preserve PSU headroom.
3. **Physical size:** newer cards may occupy 3–3.5 slots and block neighbors, although length was not considered a problem in the photographed case.

Suggested future paths included replacing P100 with RTX 3090/4080-class hardware or moving P100 to a secondary role for embeddings/Vision/Whisper. No specific future GPU was selected.

**Current convention:** Pascal is only the starting architecture. Any later replacement must recheck PSU transient capacity, native connectors, physical clearance, cooling, driver support and real inference performance.

## §10 — Platform alternatives: Dell T3600, Z440 PSU correction and HP Z640

### Dell Precision T3600

T3600 was rejected as an older base:

| Attribute | T3600 claim | Z440 comparison |
|---|---|---|
| CPU | LGA2011 Xeon E5 v1/Sandy Bridge | LGA2011-3 E5-2680 v3/Haswell in discussed listing |
| RAM | Four DDR3 ECC slots, lower speed/capacity | Eight DDR4 ECC RDIMM slots |
| PSU | 425 W or 635 W, often 425 W | 700 W preferred |
| Instructions | No AVX2 on E5 v1 | AVX2/FMA3 available |
| LLM consequence | Poor CPU-offload performance and limited RAM expansion | Better hybrid MoE starting point |

The thread named **Dell Precision T5810** as the direct Dell alternative, associated with LGA2011-3, DDR4 ECC, eight DIMMs and 425/685 W PSU options. Those details and any actual T5810 listing still require Dell documentation and physical verification.

### Z440 PSU correction

The operator had heard of 700 W and 925 W Z440 PSUs. The thread corrected this:

- Z440: **525 W** basic and **700 W** maximum factory option.
- **925 W** belongs to the larger **Z640**, not Z440.

This correction is recorded as a thread claim and should be checked against HP QuickSpecs for the exact unit.

### HP Z640

Z640 was considered a better expansion platform but not automatically better value:

| Attribute | Z440 | Z640 claim |
|---|---|---|
| Maximum PSU | 700 W | 925 W |
| Factory GPU leads | 2× 6-pin | Still only 2× 6-pin, according to thread |
| CPU | One Xeon E5 v3/v4 | Two Xeons with optional second CPU riser |
| RAM | Eight DIMM slots | Four onboard plus four on second CPU riser |
| Expansion benefit | Lower price/power | More PSU headroom and potential second CPU/eight memory channels |
| Purchase caveat | Discussed cheap complete listing | Often costlier; without riser only four RAM slots; dual CPU raises idle power |

The thread would choose Z640 only near 800–1,000 PLN net with 925 W and second riser; otherwise it favored the cheap Z440 offer. No current price or riser inclusion was verified.

## §11 — Other accelerator alternatives

### §11.1 — Supplementary thread: Quadro P5000 versus Tesla P100

[Gemini chat 47](https://share.gemini.google/JzfWxq9t6bOC), “Tesla P100 vs Quadro P5000,” contained three turns: a specification comparison, whether a consumer equivalent of P100 exists, and a discussion of a YouTube two-GPU Qwen comparison. The operator subsequently quoted **Quadro P5000 at 1,499 PLN and Tesla P100 at 1,179 PLN** and leaned toward rejecting P5000.

#### Specifications claimed by the supplementary thread

| Attribute | Tesla P100 PCIe 16 GB | Quadro P5000 16 GB | LLM/headless consequence |
|---|---|---|---|
| GPU | GP100 | GP104 | Different Pascal compute capabilities |
| CUDA cores | 3,584 | 2,560 | P100 higher claimed compute resources |
| Memory | 16 GB HBM2, 4096-bit | 16 GB GDDR5X, 256-bit | Same nominal capacity, different bandwidth |
| Memory bandwidth | **732 GB/s** | **288 GB/s** | P100 claimed ~2.54× bandwidth, important for memory-bound decode |
| FP32 | ~9.3 TFLOPS | ~8.9 TFLOPS | Similar claimed FP32 |
| FP16 | ~18.7 TFLOPS, native 2:1 | ~0.14 TFLOPS, 1:64 | P100 substantial claimed FP16 advantage |
| FP64 | ~4.7 TFLOPS | ~0.28 TFLOPS | P100 HPC advantage, not normally decisive for quantized LLM inference |
| Board power | 250 W | **180 W** | P5000 saves a claimed 70 W |
| Power connector | 1× 8-pin EPS-12V | **1× standard 8-pin PCIe** | P5000 simpler; P100 requires verified correct wiring |
| Cooling | Passive, forced air required | **Active blower** | P5000 avoids custom shroud |
| Video outputs | None | **4× DisplayPort 1.4 + DVI-D** | P5000 can assist setup, unnecessary in headless steady state |
| Bus | PCIe 3.0 x16 | PCIe 3.0 x16 | Same claimed interface |
| **Operator price, 2026-12-26** | **1,179 PLN** | **1,499 PLN** | **P100 costs 320 PLN less (~21.3% of P5000 price; P5000 costs ~27.1% more than P100)** |

The supplementary thread claimed neither card has Tensor cores or Turing/Ampere-style hardware DP4A INT8. That statement needs architecture-specific verification and should not be generalized to every Pascal card: research chat 46 separately attributed DP4A to P40.

#### Interpretation for this server

- **For LLM inference/value, P100 is the stronger candidate.** It is cheaper at the operator’s quoted prices and has much higher claimed memory bandwidth and native FP16 throughput.
- **P5000’s advantages are real but misaligned with the requirement.** Standard PCIe power, active cooling, lower board power and video outputs simplify installation. They do not compensate for lower claimed LLM bandwidth when the service will run headless and a temporary setup GPU is already acceptable.
- **Do not double-count the video advantage.** P5000 could replace the temporary K620 during installation, but that does not justify keeping it as the compute card after setup.
- **Power/TCO still needs measurement.** P5000’s claimed 70 W lower board power could matter over time, but no idle/load wall-power measurements or cooling costs were supplied. At 70 W continuous difference, the theoretical energy difference is ~613 kWh/year before PSU/fan differences; this is only a calculation, not a measured payback.
- **Current disposition:** reject P5000 for the main inference role at **1,499 PLN versus P100 at 1,179 PLN**. Reconsider only if a future price/availability comparison or a measured software requirement changes the value proposition.

#### Consumer/professional GP100 alternatives mentioned

The second turn said there was no mainstream GeForce GTX 10-series equivalent of GP100. It distinguished:

- **GP100:** HBM2, native FP16 and strong FP64, used in Tesla P100 PCIe/SXM2 and rare Quadro GP100.
- **GP102:** GDDR5X and no comparable native FP16, used in GTX 1080 Ti, Titan X/Xp, Quadro P6000 and Tesla P40 according to the thread.

Possible actively cooled/display-equipped alternatives mentioned were rare/expensive **Quadro GP100**, **Titan V 12 GB HBM2** (Volta, Tensor cores), and AMD **Radeon VII 16 GB HBM2** (~1 TB/s claimed but weaker software ecosystem). RX Vega 56/64 was mentioned only as 8 GB HBM2. None displaced P100 at the operator’s budget.

#### Two-GPU Qwen video claims — not a single-card benchmark

The third turn summarized Token Garage’s video [“6 Old GPUs for Local AI: Qwen 4 35B at 153 tok/s”](https://www.youtube.com/watch?v=D0BTOK-gEdE). The video was **not independently watched or reproduced** for this archive; the following are Gemini’s second-hand claims:

| Claimed test result | 2× Tesla P100 16 GB | 2× Quadro P5000 16 GB |
|---|---:|---:|
| Generation using specialized `Scream` software | **153 token/s** | **81 token/s** |
| P100 fallback using `llama.cpp` | 42 token/s | Not stated |
| Prompt processing | **2,067 token/s** | **696 token/s** |
| ~39K-token prompt time | ~18 s | Under 1 minute |
| Estimated pair price, eBay US Dec 2026 | ~$440 | ~$490 |
| Claimed cost per generated token/s | Below $3 | ~$6 |
| Power during test | Limited to 125 W/card | No measured data; 180 W TDP/card |

The thread said `Scream` was written specifically for two cards, required Linux and about 64 GB RAM, and used both GPUs in parallel. It also said Above 4G Decoding was required, custom cooling was needed for passive P100 cards, and unsupported models fell back to `llama.cpp`. A code-editing workload reportedly reached ~300 token/s on 2× P100.

**Limits:** these figures compare **pairs**, specialized software and a particular video workload—not one P100 versus one P5000 in this Z440/T5810 design. They must not be used as expected local token/s or as proof of single-card MoE RAM-offload performance. The P5000 recommendation in the video was for plug-and-play convenience/quieter desktop use, not maximum LLM value.

### NVIDIA A2 16 GB

A2 was compared as a low-power Ampere alternative:

| Attribute | A2 claim | P100 | P40 |
|---|---|---|---|
| Architecture | Ampere; BF16/INT8/newer features | Pascal FP16 | Pascal DP4A |
| Memory | 16 GB GDDR6 | 16 GB HBM2 | 24 GB GDDR5 |
| Bandwidth | **200 GB/s** | **732 GB/s** | **346 GB/s** |
| CUDA cores | 1,280 | 3,584 | 3,840 |
| Power | 40–60 W, slot-powered | 250 W | 250 W |
| Format | Single-slot low-profile | Dual-slot full-length | Dual-slot full-length |

The thread rejected A2 as the main 30B+ LLM card because memory bandwidth dominates token generation. It remained interesting only for small models, embeddings, Whisper, OCR/VLM or power-constrained small nodes.

### HP J0G94A / NVIDIA GRID K1

J0G94A was identified in the thread as a GRID K1 VDI card:

- Four separate GK107 Kepler GPUs with **4 GB DDR3 each**, not one unified 16 GB pool.
- 768 total CUDA cores, 192 per GPU.
- Designed for old ProLiant VDI, not modern LLM frameworks.
- 130 W and passive cooling.
- Modern CUDA/PyTorch/llama.cpp support described as effectively absent.

**Verdict:** reject for this LLM service.

## §12 — Import offers, seller risk and VAT discussion

### eBay UK P40 offer

A £239 P40 listing (`900-2G610-0000-000`) was assessed as high risk:

- Seller presented as British but company details pointed to China.
- Ships from Shenzhen using SpeedPAK **DDU**, so import VAT/customs handling were extra.
- Little technical description, only two photos, no load-test evidence.
- Account created June 2026; positive feedback did not prove GPU expertise.
- Thread estimated ~1,550–1,620 PLN after VAT and handling, and suggested a lower best offer plus questions before purchase.

### VAT/JDG distinction

The operator noted running a business and deducting EU VAT. The thread distinguished:

- **Import from China:** import VAT may be deductible with proper customs documentation, but cash-flow and invoice paperwork are more complicated.
- **EU intra-community B2B purchase:** potential reverse-charge/0% invoice with valid VAT-EU details.
- **Polish purchase with FV 23%:** VAT deductible if eligible; simpler local warranty/returns.

This is not accounting advice. Any net-cost comparison needs a valid invoice and confirmed deductibility.

### Alibaba P100 offer

The thread first said it **could not directly access the Alibaba page**, so it could not assess the live seller, price or reviews. It then assessed the operator’s screenshot of a listing titled “P100 16GB GDDR5” and raised these red flags:

- Real P100 16 GB uses **HBM2**, not GDDR5.
- 674.90 PLN headline price was suspiciously low.
- Only five sales/two reviews visible; stock photo and no seller verification evidence.
- Shipping, 23% VAT and customs handling could erase the apparent saving.
- SXM2 versus PCIe identity had to be proven.

Requested evidence included real photos of PCIe bracket/EPS connector/serial label, an `nvidia-smi` screenshot identifying `Tesla P100-PCIE-16GB`, full DDP quotation and Trade Assurance payment. No off-platform transfer was recommended. This was a screenshot-based risk assessment, not verification of the listing.

### EU P100 offers and Chinese supply

The thread listed historical asking prices around:

- Allegro P100 PCIe `699-2H400`: 1,179 PLN / 1,189.49 PLN delivered.
- eBay.de business offer: €249 (~1,070 PLN at the thread’s exchange rate).
- eBay.de private offers: €225–240 plus possible shipping.
- eBay.de with mounted fan: €319 (~1,370 PLN).
- OLX cooling kit: 148 PLN delivered.

It warned that €111–125 offers were often SXM2 modules and that “aus China” listings on eBay.de still meant import risk.

The proposed explanation for Chinese supply was large-scale data-center refresh/resale, export arbitrage, older Pascal hardware not subject to newer AI export restrictions, and lower European ITAD part-out volume. This market explanation was not independently researched.

## §13 — NVMe capacity, model swapping and boot layout

### Initial 1 TB pricing

The thread quoted new 1 TB NVMe drives around 635–799 PLN and passive PCIe-to-M.2 adapters around 30–60 PLN. It advised not paying for PCIe 4.0/5.0 performance that the old slot could not use.

### Is a smaller drive enough?

For one Qwen model plus an N-gram/Engram table, the thread claimed:

- Model Q4/IQ4: ~20–22 GB.
- N-gram table: often several to 15–20 GB.
- Total: ~25–45 GB.

It suggested 256 GB could suffice for a small library and 512 GB was the comfortable choice. The N-gram size claim is unverified.

### Frequent model swapping

For several model changes per day, the thread recommended **512 GB NVMe minimum comfort**, with an example library:

| Content | Claimed space |
|---|---:|
| Qwen4-35B-A3B Q4 + N-gram | ~35–45 GB |
| Mistral 5 Nano MXFP4 | ~53–55 GB, or Q8 ~100 GB |
| Muse Glimmer 1.5 Q4 | ~19 GB |
| Small 8B–14B/vision/embedding model | ~10–15 GB |
| OS, containers and cache | ~40–60 GB |
| **Example total** | **~160–240 GB** |

Estimated loading times:

| Storage path | Claimed throughput | 20 GB model | 55 GB model |
|---|---:|---:|---:|
| PCIe 2.0 x4 NVMe adapter | ~1,500–1,600 MB/s | ~13 s | ~35 s |
| Free PCIe 3.0 x16 NVMe adapter | ~3,200–3,500 MB/s | ~6 s | ~16 s |
| SATA SSD | ~500 MB/s | — | Nearly 2 minutes |

The workload was described as mostly sequential reads, so endurance was considered less important than healthy SMART and reliable sequential read. These are calculations, not measured load times.

### Boot drive separation

The thread said newer Z440 BIOS/UEFI might boot NVMe through an adapter, but some drives/adapters could be invisible in the boot menu. Conditions it listed were a current BIOS (it suggested the `02.50+` line/latest available), UEFI/GPT installation with Legacy/CSM disabled and a standard NVMe drive. It also mentioned Clover/rEFInd on a small internal USB device as a workaround, but preferred the simpler split-drive layout:

- **120–256 GB SATA SSD:** Proxmox/Linux, Docker, configuration, Ansible/logs.
- **512 GB/1 TB NVMe on PCIe adapter:** model library mounted under something like `/mnt/models`.

Advantages claimed: reliable boot independent of NVMe Option ROM behavior, clean OS/model separation, and model data surviving OS reinstallation. This layout remains a proposal until tested on the exact BIOS and adapter.

## §14 — Individual NVMe listings and final storage choice

Four 512 GB candidates were compared—three short M.2 2242 drives and one full-size M.2 2280 drive:

| Drive | Form factor | Delivered price claimed | Condition | Thread assessment |
|---|---|---:|---|---|
| Union Memory AE531 | 2242 | 305.95 PLN | New OEM/Lenovo | Cheapest base price but only one rating |
| **Micron 2500** | 2242 | **309.00 PLN** | Repacked, free SMART delivery | **Final thread preference** — newer PCIe Gen4 x4 and good value |
| WD PC SN5000S | 2242 | 335.95 PLN | New | Preferred alternative if paying more for new condition/brand confidence |
| SK hynix BC511 | 2280 | 319 PLN | Display/ex-display, PCIe 3.0 | Slower older drive; 2280 mounting advantage but not worth choosing over Micron in thread |

The three 2242 drives required an adapter with a 42 mm mounting position. For the repacked Micron, the thread advised checking:

```bash
smartctl -a /dev/nvme0n1
```

Specifically power-on hours and data units written. No drive was actually tested.

## §15 — Contradictions, reliability limits and verification plan

### Contradictions to preserve

1. **P40 versus P100:** initial decisive P40 recommendation; later P100 value recommendation; P40 again for Muse; P100 again when Muse was optional. The stable output is the workload/price decision rule.
2. **Market TCO:** Z440 + P40 was rejected, rehabilitated, rejected and rehabilitated again as GPU/RAM prices changed.
3. **PCIe layout:** two different Z440 slot maps were supplied. Neither is authoritative.
4. **Blower fit:** initial length concern was reversed after viewing a case photo; thermal performance remains untested.
5. **Precision versus evidence:** token/s, power, memory bandwidth, model sizes and KV-cache claims were often stated as precise facts without measurements or citations.
6. **Cross-thread architecture claims:** chat 47 generalized that P100 and P5000 lacked hardware DP4A INT8, while chat 46 attributed DP4A to P40. Verify per-GPU capabilities rather than generalizing across Pascal.
7. **Second-hand benchmark scope:** chat 47’s 153 versus 81 token/s figures compare two-card pairs using specialized `Scream`, not single cards or this server’s proposed RAM-offload configuration.

### Verification before purchase or ADR

1. **Platform evidence:** collect HP Z440 and Dell T5810 QuickSpecs/service manuals; record exact CPU, PSU, BIOS, DIMM and PCIe details for the candidate units.
2. **GPU evidence:** confirm PCIe board identity, memory type/capacity, power connector, cooler requirements and current driver/backend support. Treat P100/P40 Pascal as the starting point and keep later GPU replacement open. P5000 is rejected at the operator’s current 1,499 PLN versus P100 1,179 PLN quotes unless new evidence changes that comparison.
3. **Safety review:** approve power adapter pinout, PSU headroom, shroud mounting and airflow before energizing a passive card.
4. **Headless software spike:** install the chosen Linux/Proxmox stack with temporary setup peripherals, remove the display adapter, then prove display-free boot, SSH management, GPU passthrough (if used), driver visibility and a small real model through the network API.
5. **MoE benchmark:** verify the exact Qwen 35B model/quantization and test P100 16 GB with expert RAM offload; record tensor placement, RAM working set, swap, prefill/decode speed and output sanity.
6. **Dense benchmark:** if Muse Glimmer 1.5 is required, verify its exact artifact and test whether P40 24 GB holds weights plus intended KV cache; compare against RAM offload instead of assuming fit.
7. **Measured benchmark:** record context length, temperatures, fan noise and wall power for P100 and—if available—P40 under equivalent conditions.
8. **Storage test:** prove chosen NVMe/adapter visibility, throughput, SMART health and the selected SATA/NVMe boot layout.
9. **TCO comparison:** use current delivered prices and measured power against mini-PC/unified-memory options and cloud API usage.
10. **Decision:** only then author an ADR selecting the initial platform/GPU and defining headless workload placement and future GPU replacement criteria.

## Open questions

- Which exact Qwen 35B and Muse Glimmer 1.5 artifacts, quantizations and context lengths are real targets?
- Does the chosen inference backend support the required MoE expert offload and Pascal compute capabilities?
- What measured prefill/decode speed and quality result from P100 + RAM offload versus P40 VRAM residency?
- Can the exact Z440/T5810 power and cool a passive 250 W card safely and quietly?
- What is the correct PCIe slot map and NVMe boot behavior of the actual unit?
- Is 32 GB sufficient for the measured MoE working set, or is 64 GB justified immediately?
- Does display-free boot/recovery work reliably after removing the setup GPU?
- Do current delivered prices still beat low-power local systems and hosted API TCO?
- Do actual single-card P100 measurements confirm its value over P5000 after accounting for the P100 shroud, correct EPS wiring, power draw and noise?

## Appendix A — 55-turn coverage map

This map records where every user question in the captured thread is addressed. Grouped turns share a section when they form one continuous evaluation.

| Turns | User topic | Archive section |
|---:|---|---|
| 1–2 | P40 and Radeon Pro VII in HP EliteDesk 800 G3 | §1 |
| 3 | Three high-level local LLM hardware paths and budget/idle/model questions | §5 |
| 4–5 | P40 in Z440; Quadro K620 role | §2 |
| 6–8 | P40 versus P100; 32 GB RAM; idle power | §3–§4 |
| 9–13 | Z440 listings and P40/RTX 3090/RTX 3060 price shocks | §5 |
| 14–16 | Mini PC/Mac 64 GB alternatives and DDR5 pricing | §5 |
| 17–20 | Z440 + P40 TCO reversal; eBay P40 price, UK/China offer and VAT | §5, §12 |
| 21 | Blastnet Z440 E5-2680 v3 listing | §5 |
| 22–28 | PCIe slots, second GPU, external PSU, NVMe fit, RAM expansion, blower and case photo | §6–§7 |
| 29–37 | Qwen MoE placement, P100 price, Muse dense model, P40 price, beginner priority, mixed GPUs, Mistral Nano, 128 GB RAM and MoE comparison | §8 |
| 38 | Future replacement with newer GPUs | §9 |
| 39–41 | Dell T3600, Z440 PSU correction and HP Z640 | §10 |
| 42–43 | NVIDIA A2 and HP J0G94A/GRID K1 | §11 |
| 44–46 | Alibaba P100 screenshot risk, EU offers and Chinese supply | §12 |
| 47–55 | 1 TB pricing, smaller NVMe, model swapping, boot layout and four individual drive listings | §13–§14 |

## Appendix B — Supplementary three-turn P5000 thread

| Turn | User topic | Archive section |
|---:|---|---|
| 1 | Tesla P100 versus Quadro P5000 16 GB specifications, power, cooling and LLM suitability | §11.1 |
| 2 | Consumer/professional equivalents of GP100/P100 | §11.1 |
| 3 | Token Garage two-GPU Qwen 35B video comparison | §11.1 |

The operator’s subsequent price comparison—**P5000 1,499 PLN, P100 1,179 PLN**—and rejection leaning are recorded in §11.1 and [idea 23](../ideas/23-llm-server.md).

## Source

- [Gemini chat 46 — Homelab LLM server](https://gemini.google.com/share/b50ffc32c179a5fd6e0bcea7edd4b9cc?skid=97fdf3b8-e06b-4286-9628-1355e9f10f25)
- [Gemini chat 47 — Tesla P100 vs Quadro P5000](https://share.gemini.google/JzfWxq9t6bOC), supplementary §11.1
- Video discussed second-hand in chat 47, not independently reviewed: <https://www.youtube.com/watch?v=D0BTOK-gEdE>

Earlier local-LLM context: [research 02](02-llm-requirements.md) · [research 08](08-llm-server-hardware.md).
