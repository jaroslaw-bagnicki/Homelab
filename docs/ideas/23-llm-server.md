# Idea 23 — Local LLM Server

**Status**: 🧠 Idea — candidate hardware direction; no purchase or ADR yet
**Date**: 2026-12-26
**Research**: [research 60 — Local LLM server](../research/60-llm-server.md)
**Related**: [research 02](../research/02-llm-requirements.md) · [research 08](../research/08-llm-server-hardware.md) · [idea 16](16-ai-model-mistral-large-4.md)

## Proposal

Evaluate a dedicated local LLM service that runs **headless in steady state**, managed over SSH and its network API, using:

1. **Platform:** HP **Z440 Tower** as the primary candidate; **Dell Precision T5810** as the alternative.
2. **Starting accelerator:** NVIDIA **Tesla P100 PCIe 16 GB** for a lower-cost start; **Tesla P40 24 GB** as the capacity-oriented alternative. **Pascal is the starting architecture only** — a later GPU replacement remains open.
3. **Initial system memory:** 32 GB DDR4 ECC RDIMM, expanding to 64 GB only if measured CPU-offload workloads justify it.
4. **Storage:** small SATA SSD for the OS plus a 512 GB NVMe model library on a verified PCIe adapter.
5. **Operation:** headless, with Wake-on-LAN/on-demand power management preferred over continuous 24/7 idle until wall-power measurements justify otherwise.

A temporary display adapter may be used for BIOS and OS installation, then removed. Daily administration and inference access require no monitor, keyboard or display GPU.

This is an experimentation and learning platform, not yet a replacement for the hosted models used for daily repo work ([idea 16](16-ai-model-mistral-large-4.md)).

## Why this is worth evaluating

- A used tower server offers PCIe expansion, ECC memory and more CPU/RAM capacity than a mini PC.
- The P100's HBM2 bandwidth may give responsive small-model inference at a lower entry price.
- The P40's 24 GB VRAM may avoid CPU offload for selected 30B-class quantized models.
- Cheap DDR4 ECC RDIMM provides a possible upgrade path for large MoE models using hybrid GPU/RAM inference.
- A dedicated node keeps experimental inference separate from production fleet workloads.

## Candidate configurations

| | Start / learning | Capacity-oriented alternative |
|---|---|---|
| Platform | HP Z440, 700 W PSU, AVX2-capable Xeon E5 v3/v4 | Same, or Dell Precision T5810 if the exact unit compares better |
| GPU | **Tesla P100 PCIe 16 GB HBM2** | **Tesla P40 24 GB GDDR5** |
| Best reason to choose it | Higher bandwidth; lower quoted entry price; small models and hybrid MoE experiments | More VRAM for larger weights, quantization and KV cache; less CPU offload |
| RAM | 32 GB initially; measure before upgrading | 32 GB initially; 64 GB if hybrid workloads are a proven requirement |
| Display | None in steady state; temporary low-power GPU such as Quadro K620 for setup only, then removed | Same |
| Storage | SATA OS SSD + 512 GB NVMe model storage | Same |
| Main caveat | 16 GB may force offload for desired 30B-class models | Higher price and lower memory bandwidth than P100 |

**Current recommendation:** do not choose the GPU in the abstract. Price both delivered with a valid invoice, identify the first three real models to run, then select P100 if those workloads fit or benefit from its bandwidth, or P40 if the measured workload needs the extra 8 GB. The Gemini thread changed its recommendation several times; it does not settle this choice.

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
4. Measure decode and prefill token/s, GPU/system temperature, fan noise and wall power at idle and under sustained load.
5. Repeat with the intended larger model and context; record any CPU/RAM offload and swap activity.
6. If comparing P100 and P40, use the same model artifacts and serving configuration.
7. Expand to 64 GB RAM or a second GPU only if the measurements expose a specific need and power/cooling checks pass.
8. Compare measured cost and capability with the existing hosted-model workflow before proposing an ADR.

## Alternatives and disposition

| Alternative | Disposition |
|---|---|
| Dell Precision T5810 | **Active alternative** — validate exact unit rather than assuming parity with Z440 |
| HP Z640 | Conditional if 925 W/expansion benefits justify price, riser configuration and idle power |
| Dell T3600 / HP EliteDesk 800 G3 | Not preferred for this build |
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
- Is on-demand operation acceptable for the intended agent workflows?
- Should this be bare metal, a Proxmox host, or a GPU-passthrough VM, given fleet operating conventions?
- Does the T5810 alternative match the Z440 on PSU cabling, large-BAR support, memory and slot layout?

## Exit criteria

Retire or redirect the idea if verification shows unsafe/impractical power or cooling, inadequate current software support, disappointing measured inference, or worse total cost than a low-power local system or hosted API. Promote it to 📋 Planned only after the hardware and workload evidence supports a specific ADR.
