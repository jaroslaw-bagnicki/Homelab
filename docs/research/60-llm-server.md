# 60 — Local LLM Server Research

**Date**: 2026-12-26
**Source**: [Gemini chat 46 — Homelab LLM server](https://gemini.google.com/share/b50ffc32c179a5fd6e0bcea7edd4b9cc?skid=97fdf3b8-e06b-4286-9628-1355e9f10f25), created 2026-12-25, captured 2026-12-26
**Scope**: Headless local LLM service on HP Z440 / Dell Precision T5810; NVIDIA Tesla P100 PCIe vs P40 as starting accelerators; power, cooling, RAM, storage and expansion
**Status**: Research captured from an AI conversation — **not independently verified and not an adopted decision**
**Feeds**: [idea 23](../ideas/23-llm-server.md)

> **Evidence warning:** this document preserves the thread's findings, including its changes of recommendation. Prices, listing availability, model names/sizes, token/s estimates, power draw and some platform details were not independently checked. The thread also contains contradictory PCIe-slot layouts. Treat every purchase and performance figure as a hypothesis to verify against manufacturer documentation, the exact physical unit and a live benchmark.

## Executive summary

The intended service runs **headless in steady state**, with no display GPU or local console required after installation. The thread evaluated a used tower server plus a passive NVIDIA accelerator as a low-entry-cost way to experiment with local LLMs; **Pascal (P100/P40) is only the starting GPU architecture, not a long-term platform constraint**:

- **Primary platform:** HP Z440 Tower with the **700 W** PSU, a Xeon E5 v3/v4 CPU with AVX2, and 32 GB DDR4 ECC RDIMM as a starting point.
- **Alternative platform:** **Dell Precision T5810** — mentioned in the thread as the comparable Dell platform, but not evaluated as deeply as the Z440.
- **MoE-oriented GPU start:** **Tesla P100 PCIe 16 GB HBM2** — higher memory bandwidth and a quoted price around 1,150 PLN. With RAM offload, it is the starting candidate for MoE models such as **Qwen 35B**: shared layers and KV cache can remain on the GPU while experts are placed in system RAM.
- **Dense-model GPU:** **Tesla P40 24 GB GDDR5** — the starting candidate for dense models such as **Muse Glimmer 1.5**, where the additional 8 GB may keep quantized weights and KV cache in VRAM and avoid severe dense-model RAM-offload penalties; quoted later at about 1,950 PLN.
- **Expansion:** 64–128 GB DDR4 ECC RDIMM for CPU/RAM offload of large MoE models; a second GPU is possible only after power, cabling, cooling and slot layout are revalidated.

The workload distinction is **16 GB accelerator + RAM offload for MoE models such as Qwen 35B**, versus **24 GB VRAM for dense models such as Muse Glimmer 1.5**. This is a design hypothesis, not proof that those exact models fit or run at acceptable speed: their revisions, quantizations, context requirements and backend support remain unverified. The thread's final recommendation was also conditional and changed several times, so it must not be cited as a settled P100-versus-P40 decision.

## GPU comparison captured from the thread

| Attribute | Tesla P100 PCIe 16 GB | Tesla P40 24 GB | Practical consequence |
|---|---|---|---|
| Architecture | Pascal GP100, `sm_60` | Pascal GP102, `sm_61` | Both are old; verify current driver and inference-backend support |
| Memory | 16 GB HBM2 | 24 GB GDDR5 | P40 has 8 GB more capacity |
| Memory bandwidth | 732 GB/s | 346 GB/s | P100 should decode faster when the same workload fits in either card |
| FP16 | Strong native FP16 | Limited FP16 throughput | P100 may help prefill/FP16 paths, subject to backend support |
| INT8 / DP4A | No DP4A | DP4A present | Do not assume a token/s gain without measuring the actual quantized backend |
| Board power | 250 W | 250 W | Both need suitable PSU capacity and correct power wiring |
| Cooling | Passive | Passive | Both require a verified forced-air shroud/blower in a tower server |
| Power connector | 8-pin EPS12V on the PCIe card discussed | 8-pin EPS12V | Verify the exact card and adapter pinout; never substitute a generic PCIe lead blindly |
| Video outputs | None | None | Service runs headless; use a temporary display GPU only for BIOS/OS setup |
| Thread price snapshot | ~1,150 PLN | ~1,950 PLN later in thread; earlier quotes varied widely | Re-price both, delivered and with invoice, before comparing |
| Starting workload fit | **MoE such as Qwen 35B with RAM offload**; smaller models fully in VRAM | **Dense such as Muse Glimmer 1.5** when 24 GB keeps weights/KV cache in VRAM | Model architecture changes the offload trade-off |

### P100 versus P40 — decision rule, not a benchmark result

| Target workload | Starting leaning | Reason |
|---|---|---|
| Small/medium models that fit in 16 GB | **P100** | Higher memory bandwidth for the same or lower quoted price |
| **MoE such as Qwen 35B** | **P100 16 GB + RAM offload** | GPU can hold shared layers/KV cache while experts reside in RAM; only active experts are needed per token, but actual speed depends on the backend and memory layout |
| **Dense such as Muse Glimmer 1.5** | **P40 24 GB** | Extra VRAM may avoid partial RAM offload; dense inference reads all parameters per token, so offload can sharply reduce decode speed |
| Large MoE that exceeds either card | **P100 initially, with more system RAM** | Both require offload; spend the saving on RAM and measure |
| Long context or higher-quality quantization | **Usually P40** | More VRAM remains for weights plus KV cache |
| Two separate models/roles | **Mixed P100 + P40 is possible in principle** | Validate multi-GPU support and split strategy; aggregate VRAM is not a single unified pool |

All token/s figures in the thread (for example 15–25, 30–50+, or other ranges) are **unmeasured estimates**. They must not be used as acceptance criteria. Measure prefill and decode separately, with model, quantization, context length, backend build and GPU clocks recorded. In particular, verify the actual Qwen 35B and Muse Glimmer 1.5 artifacts rather than assuming the thread's model sizes or offload behavior.

## Platform findings

### HP Z440 — primary candidate

The thread identified these desirable characteristics:

- Xeon E5 v3/v4 platform with AVX2; the discussed listing had an **E5-2680 v3, 12 cores / 24 threads**.
- Eight DDR4 DIMM slots and quad-channel memory; 32 GB is a reasonable initial capacity for GPU-resident models, while 64–128 GB enables larger CPU-offload experiments.
- **700 W PSU** preferred over 525 W; the thread says the Z440's factory maximum was 700 W and that 925 W belongs to the Z640. Confirm against HP QuickSpecs for the exact unit.
- Above 4G Decoding reported available, sometimes requiring a BIOS update. Verify the setting and large-BAR behavior on the actual BIOS.
- Room for a full-length, dual-slot passive accelerator plus a shroud; the photographed case appeared to have space, but cable routing and airflow still need inspection.
- A temporary Quadro K620 can provide DisplayPort/DVI output during BIOS/OS setup. It is **not** an LLM accelerator (2 GB DDR3 in the thread). The target service is headless: remove it after setup and verify boot, SSH management and inference API access without any display device.

A Polish Blastnet listing discussed in the thread advertised a Z440 with E5-2680 v3, 32 GB RAM, Quadro K620 and 700 W PSU for **780 PLN net / 959.40 PLN gross**, with a discount code mentioned. This is a historical conversation snapshot, not a verified current offer.

### Dell Precision T5810 — alternative to validate

The thread names the **T5810** as the direct Dell alternative and associates it with LGA 2011-3, DDR4 ECC, eight DIMM slots and 425/685 W PSU options. Those details and every listing-specific claim require Dell documentation and physical inspection. Select it only if the exact unit matches or beats the Z440 on:

1. CPU instruction support and core count.
2. PSU wattage **and available, correct GPU power leads**.
3. BIOS large-BAR/Above 4G behavior.
4. PCIe slot electrical wiring and physical clearance.
5. Memory type/capacity and balanced channel population.
6. Passive-GPU airflow and measured noise/temperature.
7. Total delivered price with invoice and warranty.

### Other platforms considered

| Option | Thread verdict | Reason / caveat |
|---|---|---|
| HP EliteDesk 800 G3 Tower | Reject for this build | PSU constraints, reported lack of Above 4G Decoding and passive-GPU cooling work |
| Dell Precision T3600 | Reject | Older platform; thread cites DDR3, fewer DIMM slots, lower PSU options and lack of AVX2 on its E5 v1 CPUs |
| HP Z640 | Conditional alternative | 925 W PSU and optional second CPU/riser help expansion, but cost, RAM-slot availability with riser, idle power and price must be checked |
| Lenovo ThinkStation P510/P520; Dell T5810/T7810; HP Z640/Z840 | Keep as comparison candidates | Similar tower-server class; no equally detailed evaluation in thread |
| Mini PC with Ryzen APU/DDR5 | Deferred | Much lower idle power and Linux fit, but thread's quoted 64 GB DDR5 prices made it expensive; re-check current market |
| Apple Mac mini/studio with unified memory | Deferred | Good bandwidth/power characteristics, but macOS and upgrade/integration trade-offs |
| RTX 3090 / dual RTX 3060 | Deferred at quoted prices | Newer software ecosystem and active cooling, but quoted prices undermined TCO |
| Radeon Pro VII | Not preferred | Active cooling and high bandwidth, but 16 GB and weaker/less straightforward modern ROCm support |
| NVIDIA A2 16 GB | Reject as primary LLM GPU | Low power and newer architecture, but thread cites only ~200 GB/s memory bandwidth |
| HP J0G94A / GRID K1 | Reject | Old Kepler VDI card; four separate 4 GB GPUs, not a unified 16 GB LLM pool |

## Power, cooling and expansion constraints

### Single Pascal GPU

Before installation, verify all of the following on the exact hardware:

- PSU label, HP/Dell service documentation and available power cables.
- GPU board part number and whether it is **PCIe**, not an SXM2 module.
- Connector type and pinout. The thread repeatedly calls for a `2× PCIe → EPS12V 8-pin` adapter; a wrongly wired adapter can damage equipment. Use a documented, suitable adapter/cable rather than assuming all 8-pin connectors are interchangeable.
- A passive-card shroud with controlled PWM fan, secure mounting and no cable obstruction. Validate temperatures under sustained inference, not only at idle.
- BIOS Above 4G Decoding / large-BAR configuration and current firmware.
- NVIDIA persistence mode (`sudo nvidia-smi -pm 1`) if supported by the installed driver; measure actual idle draw afterward.

The thread estimated **55–80 W idle at the wall**, commonly 65–70 W, for Z440 + starting Pascal GPU + K620. This is an estimate, not a measurement. At an assumed 70 W continuous draw, energy use is about 613 kWh/year; actual cost depends on the measured draw and tariff. Wake-on-LAN/suspend and removal of the temporary display GPU after setup may reduce running cost.

### Second GPU / mixed P100 + P40

The thread says two dual-slot cards physically fit, but its slot-number maps conflict. Do not rely on either map. A second 250 W card plus a 120 W CPU and the rest of the system can approach the 700 W PSU's practical limit.

Options recorded, none adopted:

- Reduce board power with `nvidia-smi -pl` after confirming supported limits and measuring performance.
- Use a correctly synchronized secondary ATX PSU (ADD2PSU-style) dedicated to the second card; never mix power sources arbitrarily on one card.
- Replace the PSU only with a documented compatible solution; proprietary HP connectors and cheap adapters are a risk.
- Retain headless operation; no display GPU is part of the steady-state design.

For mixed starting-architecture Pascal cards, the thread suggests layer/tensor splitting and building for `sm_60;sm_61`. This needs a live test: two cards do **not** create one unified 40 GB memory pool, PCIe transfers and the slower card can limit a split model, and separate model placement may be more effective.

## RAM and storage findings

### RAM

- Start with **32 GB** for models resident in GPU memory; the thread prefers four matched 8 GB RDIMMs for quad-channel operation.
- Move to **64 GB** before attempting larger hybrid CPU+GPU workloads; **128 GB** is an expansion hypothesis for very large MoE models, not a requirement proven by benchmarks.
- For the discussed E5-2680 v3, the thread specifies **DDR4 ECC Registered (RDIMM)**, 2133 MT/s native; faster RDIMMs should downclock if supported.
- Do not mix RDIMM, LRDIMM and UDIMM. Inspect the installed labels and populate channels according to HP/Dell documentation rather than the thread's generic examples.
- CPU offload performance depends on memory bandwidth and AVX2-capable CPU; measure it instead of assuming MoE offload is always fast.

### Storage

The thread favors separation:

- Small **SATA SSD** for Proxmox/Linux and configuration, avoiding uncertain NVMe boot support through a passive adapter.
- **512 GB NVMe** as an initial model library; 1 TB only if many models/quantizations will be retained.
- A passive PCIe-to-M.2 adapter in a verified slot. An M.2 **2242** drive requires an adapter/mount that supports 2242; 2280 is more common.
- PCIe 4.0 drives provide no benefit in an older slot; sequential read and healthy SMART matter more than headline Gen4 speed.

Listings discussed near the end: Micron 2500 512 GB at 309 PLN delivered (repacked), WD PC SN5000S at about 336 PLN delivered, Union Memory AE531 at about 306 PLN delivered, and SK hynix BC511 at 319 PLN. These are unverified snapshots. The thread's final storage preference was Micron 2500, with WD as the new-in-box alternative; check SMART power-on hours and data written before trusting any OEM/repacked drive.

The thread's claims about N-gram/Engram cache sizes and benefits are unverified. Do not size storage or expect faster decoding around those claims without documentation for the exact model and `llama.cpp` build.

## Model claims requiring independent verification

The conversation names **Qwen4-35B-A3B**, **Muse Glimmer 1.5**, and **Mistral 5 Nano**, and gives detailed parameter counts, quantization sizes, context/KV-cache behavior and performance estimates. These claims were not checked against official model cards or actual GGUF files and may be inaccurate or refer to unavailable models.

Before using them in a buying decision:

1. Confirm the model exists from its official publisher and record the exact model revision.
2. Download/inspect the intended quantization and measure its on-disk and loaded size.
3. Calculate KV-cache needs for the intended context using the serving stack's actual implementation.
4. Verify support in the chosen `llama.cpp`/Ollama/vLLM version and GPU backend.
5. Benchmark the real artifact; do not infer performance from total versus active parameter counts alone.

## Contradictions and reliability notes

- The thread first says **P40 is decisively better**, later recommends **P100 at 1,150 PLN**, then again favors P40 for a named dense model, and finally returns to P100 because that model is not a must-have. The stable conclusion is the **workload/price decision rule**, not a universal winner.
- Two different Z440 PCIe-slot layouts are given. Use the service manual and physical inspection.
- Early price/TCO conclusions reverse as the user supplies new prices. All listings and discount codes are time-sensitive.
- The thread sometimes presents estimated token/s, idle power, RAM bandwidth and model sizes as precise facts. They are hypotheses only.
- Tax/VAT discussion is context-specific and not accounting advice. Compare net delivered cost only with a valid invoice and confirmed deductibility.

## Verification plan before purchase or ADR

1. **Platform evidence:** collect HP Z440 and Dell T5810 QuickSpecs/service manuals; record exact CPU, PSU, BIOS, DIMM and PCIe details for the candidate units.
2. **GPU evidence:** confirm PCIe board identity, memory type/capacity, power connector, cooler requirements and current driver/backend support. Treat P100/P40 Pascal as the starting point and keep later GPU replacement open.
3. **Safety review:** approve power adapter pinout, PSU headroom, shroud mounting and airflow before energizing a passive card.
4. **Headless software spike:** install the chosen Linux/Proxmox stack with temporary setup peripherals, remove the display adapter, then prove display-free boot, SSH management, GPU passthrough (if used), driver visibility and a small real model through the network API.
5. **MoE benchmark:** verify the exact Qwen 35B model/quantization and test P100 16 GB with expert RAM offload; record tensor placement, RAM working set, swap, prefill/decode speed and output sanity.
6. **Dense benchmark:** if Muse Glimmer 1.5 is required, verify its exact artifact and test whether P40 24 GB holds weights plus the intended KV cache; compare against RAM offload instead of assuming a fit.
7. **Measured benchmark:** record context length, temperatures, fan noise and wall power for P100 and—if available—P40 under equivalent conditions.
8. **TCO comparison:** compare measured total cost with current mini-PC/unified-memory options and cloud API usage; include idle power and on-demand scheduling.
9. **Decision:** only then author an ADR selecting the initial platform/GPU and defining the headless production workload placement and future GPU replacement criteria.

## Source

- [Gemini chat 46 — Homelab LLM server](https://gemini.google.com/share/b50ffc32c179a5fd6e0bcea7edd4b9cc?skid=97fdf3b8-e06b-4286-9628-1355e9f10f25)
- Earlier local-LLM context: [research 02](02-llm-requirements.md) and [research 08](08-llm-server-hardware.md)
