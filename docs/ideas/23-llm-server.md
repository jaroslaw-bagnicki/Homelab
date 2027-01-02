# Idea 23 — Local LLM Server

**Status**: 🧠 Idea — candidate hardware direction; no purchase or ADR yet  
**Date**: 2026-12-26  
**Research**: [research 60 — Local LLM server](../research/60-llm-server.md), a 55-turn Gemini archive plus a three-turn P5000 comparison, covering platform/GPU selection, listings and TCO, power/cooling, RAM/PCIe expansion, MoE/dense placement, imports and NVMe storage  
**Related**: [research 02](../research/02-llm-requirements.md) · [research 08](../research/08-llm-server-hardware.md) · [idea 16](16-ai-model-mistral-large-4.md) · [idea 25 — power controller](25-llm-power-controller.md) · [research 65](../research/65-llm-server-power-control.md) (T4 comparison, WoL/shutdown and startup/S3 estimates; all unverified)

## Proposal

Evaluate a dedicated local LLM service that runs **headless in steady state**, managed over SSH and its network API, using:

1. **Platform:** HP **Z440 Tower** as the primary candidate; **Dell Precision T5810** as the alternative.
2. **Starting accelerator:** NVIDIA **Tesla P100 PCIe 16 GB** for MoE models with RAM offload; **Tesla P40 24 GB** when dense models need more VRAM. **Pascal is the starting architecture only** — a later GPU replacement remains open.
3. **Initial system memory:** 32 GB DDR4 ECC RDIMM, expanding to 64 GB only if measured CPU-offload workloads justify it.
4. **Storage:** small SATA SSD for the OS plus a 512 GB NVMe model library on a verified PCIe adapter.
5. **Operation:** headless, with Wake-on-LAN/on-demand power management preferred over continuous 24/7 idle until wall-power measurements justify otherwise.

A temporary display adapter may be used for BIOS and OS installation, then removed. Daily administration and inference access require no monitor, keyboard or display GPU.

This is an experimentation and learning platform, not yet a replacement for the hosted models used for daily repo work ([idea 16](16-ai-model-mistral-large-4.md)).

## Workload-driven accelerator choice

| Target workload | Starting choice | Memory strategy |
|---|---|---|
| **MoE, for example Qwen 35B** | **P100 16 GB** | Keep shared/attention layers and KV cache on the GPU; offload experts to system RAM. Only active experts are needed per token, making hybrid GPU/RAM inference a reasonable starting hypothesis. |
| **Dense, for example Muse Glimmer 1.5** | **P40 24 GB** | Keep the quantized weights and KV cache in VRAM where possible. A dense model reads all parameters per token, so partial RAM offload can severely reduce decode speed. |
| Small models that fit in 16 GB | **P100 16 GB** | Use its higher memory bandwidth without RAM offload. |

This is a **workload fit hypothesis, not a measured compatibility guarantee**. The exact Qwen and Muse model revision, quantization, context length and serving backend must be verified; model names and memory estimates from the Gemini thread are not independently confirmed. RAM offload does not make 16 GB equivalent to 24 GB VRAM, and no token/s target is assumed before benchmarking.

## Why this is worth evaluating

- A used tower server offers PCIe expansion, ECC memory and more CPU/RAM capacity than a mini PC.
- The P100's HBM2 bandwidth may give responsive small-model inference and a lower-cost entry for hybrid MoE workloads.
- The P40's 24 GB VRAM provides more capacity for dense models and KV cache, potentially avoiding performance-heavy RAM offload.
- Cheap DDR4 ECC RDIMM provides a possible upgrade path for large MoE models using hybrid GPU/RAM inference.
- A dedicated node keeps experimental inference separate from production fleet workloads.

## Candidate configurations

| | MoE / hybrid start | Dense / VRAM-capacity alternative |
|---|---|---|
| Platform | HP Z440, 700 W PSU, AVX2-capable Xeon E5 v3/v4 | Same, or Dell Precision T5810 if the exact unit compares better |
| GPU | **Tesla P100 PCIe 16 GB HBM2** | **Tesla P40 24 GB GDDR5** |
| Target example | **Qwen 35B MoE**, with experts offloaded to RAM | **Muse Glimmer 1.5 dense**, with weights and KV cache kept in VRAM where possible |
| Best reason to choose it | Higher bandwidth; lower quoted entry price; hybrid MoE experiments | More VRAM for dense weights, quantization and KV cache; avoids dense-model RAM offload |
| RAM | 32 GB initially; expand only if the measured MoE working set requires it | 32 GB initially; less dependent on RAM offload if the dense model fits |
| Display | None in steady state; temporary low-power GPU such as Quadro K620 for setup only, then removed | Same |
| Storage | SATA OS SSD + 512 GB NVMe model storage | Same |
| Main caveat | RAM-offload speed and exact MoE/backend support are unmeasured | Higher price and lower memory bandwidth than P100; exact dense-model fit is unmeasured |

**Current recommendation:** select **P100 16 GB + RAM offload when the target is MoE such as Qwen 35B**, and **P40 24 GB when the target is dense such as Muse Glimmer 1.5**. Do not treat this as a universal capacity rule: price both delivered with a valid invoice, verify the exact model artifacts and backend, then benchmark the intended quantization and context. The Gemini thread changed its recommendation several times; it does not settle this choice.

## Mandatory pre-purchase gates

- [ ] Verify the exact Z440/T5810 unit against manufacturer documentation: CPU, PSU, BIOS, memory and PCIe wiring.
- [ ] Confirm Above 4G Decoding/large-BAR support and required BIOS version on the actual machine.
- [ ] Confirm the accelerator is the **PCIe** version, not SXM2, and record its exact board/part number.
- [ ] Approve PSU capacity, connector pinout and adapter/cable documentation; never treat PCIe and EPS 8-pin leads as universally interchangeable.
- [ ] Design and test forced-air cooling for the passive GPU, including secure shroud mounting and cable clearance.
- [ ] Verify current NVIDIA driver and chosen inference backend support the card's CUDA architecture.
- [ ] Obtain real photos/test evidence and buyer protection for a used GPU; be wary of mislabeled memory type and imports with unclear VAT/customs charges.
- [ ] Check NVMe adapter slot, boot behavior and M.2 length support (2242 versus 2280).
- [ ] Re-check current prices against low-power mini PCs, unified-memory machines, newer GPUs and cloud API cost.

## Proof of concept and acceptance evidence

1. Install the chosen Linux/Proxmox environment using temporary setup peripherals, then remove the display adapter and prove the server boots and is manageable entirely over SSH/network APIs.
2. Prove GPU visibility/passthrough and expose the inference service through its intended headless network endpoint.
3. Run one small real model fully in VRAM; record the exact model revision, quantization, context and backend build.
4. **MoE test:** run the exact Qwen 35B artifact on P100 16 GB with expert RAM offload; record the tensor-placement configuration, system RAM working set, swap activity, prefill/decode token/s and quality sanity checks.
5. **Dense test:** if Muse Glimmer 1.5 is a target, verify its exact artifact and run it on P40 24 GB; record VRAM/KV-cache headroom and compare against any RAM-offloaded configuration rather than assuming 24 GB is sufficient.
6. Measure GPU/system temperature, fan noise and wall power at idle and under sustained load for each workload.
7. If comparing P100 and P40 on the same model, use the same model artifact, quantization, context and serving configuration.
8. Expand to 64 GB RAM or a second GPU only if the measurements expose a specific need and power/cooling checks pass.
9. Compare measured cost and capability with the existing hosted-model workflow before proposing an ADR.

## Alternatives and disposition

| Alternative | Disposition |
|---|---|
| Dell Precision T5810 | **Active alternative** — validate exact unit rather than assuming parity with Z440 |
| HP Z640 | Conditional if 925 W/expansion benefits justify price, riser configuration and idle power |
| Dell T3600 / HP EliteDesk 800 G3 | Not preferred for this build |
| **Quadro P5000 16 GB** | **Rejected for the main LLM role at current quoted prices** — 1,499 PLN versus P100 1,179 PLN; P100 is 320 PLN cheaper and thread-claimed 732 versus 288 GB/s. P5000’s standard PCIe power, active cooling, 180 W board power and display outputs are setup conveniences, not enough value for this headless server. Reconsider only if pricing or measured requirements change. Details: [research 60 §11.1](../research/60-llm-server.md) |
| NVIDIA A2 / HP GRID K1 / Quadro K620 as compute GPU | Rejected for the main inference role; K620 is temporary setup/display hardware only |
| RTX 3090 / dual RTX 3060 / Radeon Pro VII | Reconsider only if current pricing and software support beat the starting P100/P40 options |
| Ryzen APU mini PC / Apple unified memory | Keep in TCO comparison, especially for 24/7 operation |
| Hosted API | Remains the baseline for daily work and the economic comparison |

## Open questions

- Which exact, currently available models and quantizations justify 16 GB versus 24 GB VRAM?
- What are measured decode/prefill speeds and wall-power draw on the actual hardware?
- Does the selected driver/inference stack still support the starting Pascal cards well enough for the intended workload?
- Can the exact server cool a passive 250 W card safely and quietly with the proposed shroud?
- Can the server boot and recover without a display device, and are SSH/API management sufficient for all routine operations?
- Is on-demand operation acceptable for the intended agent workflows? The proposed WoL/guarded-shutdown/readiness controller and its open questions are tracked separately in [idea 25](25-llm-power-controller.md).
- Should this be bare metal, a Proxmox host, or a GPU-passthrough VM, given fleet operating conventions?
- Does the T5810 alternative match the Z440 on PSU cabling, large-BAR support, memory and slot layout?
- Does the Tesla T4 alternative in [research 65](../research/65-llm-server-power-control.md) change the measured performance, software-support or total-cost comparison?

## Exit criteria

Retire or redirect the idea if verification shows unsafe/impractical power or cooling, inadequate current software support, disappointing measured inference, or worse total cost than a low-power local system or hosted API. Promote it to 📋 Planned only after the hardware and workload evidence supports a specific ADR.
