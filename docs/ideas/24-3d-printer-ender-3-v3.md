# Idea 24 — 3D Printer and AI-assisted CAD for the Homelab

- **Status**: 🧠 Idea — operator preference recorded; no decision, purchase or ADR
- **Date**: 2026-12-30
- **Research**: [research 64 — AI-assisted CAD, a first 3D printer, and a Tesla P100 fan shroud](../research/64-ai-cad-and-3d-printer.md)
- **Related**: [idea 23 — Local LLM server](23-llm-server.md) · [research 60](../research/60-llm-server.md) (Tesla P100 platform and mandatory cooling gates)

## Proposal

Evaluate a small **FDM/filament 3D printer** as a fabrication tool for the homelab: enclosure parts, brackets, cable management, fit prototypes and possibly a forced-air shroud for the passive Tesla P100 considered in [idea 23](23-llm-server.md). AI-assisted CAD is an optional way to accelerate modelling, not a substitute for dimensional and engineering review.

**Preferred device: Creality Ender-3 V3**, selected by the operator on 2026-12-30.

> **Model distinction:** the Gemini thread compared the **Ender-3 V3 SE/KE**, not the base **Ender-3 V3**. No specification, price or suitability claim for the preferred base model is inherited from that comparison. Verify the exact manufacturer variant and a current delivered offer before treating it as the leading purchase candidate.

This is not yet a planned workload or a fleet node. No Ansible role, network service, `docs/overview.md` row or state-doc change is proposed until a printer and its operating model are actually selected.

## Why it may belong in the homelab

- A printer can turn measured lab requirements into custom brackets, ducts and enclosures instead of relying only on off-the-shelf parts.
- The proposed LLM server already has a concrete fabrication problem: its passive P100/P40 cooling concept requires a securely mounted forced-air shroud with verified clearances.
- AI CAD tools may accelerate initial geometry, constraints, scripts and drawings; conventional parametric CAD remains necessary where fit and tolerances matter.
- A first printer can be evaluated through small, reversible projects before committing to safety-related or heat-exposed parts.

The purchase must be justified by the **whole workflow**, not by the thread's estimated **4–8 PLN** material/electricity cost for one shroud. That figure excludes the printer, design labour, setup, failed prints and depreciation.

## Candidate frame

| Candidate | Current disposition | Reason |
|---|---|---|
| **Creality Ender-3 V3** | **Operator-preferred; verification required** | Exact variant, specifications, material capability and current price are not established by the source thread |
| **Creality Ender-3 V3 SE/KE** | Thread alternative | Thread quoted open format, 220 × 220 × 250 mm, CR-Touch and direct drive; used 500–800 PLN/new from 730–960 PLN, all unverified |
| **Bambu Lab A1 Mini / A1** | Thread alternatives | Automatic-calibration-focused, convenient open machines; smaller/larger build volumes and different quoted prices |
| **Prusa MK3S+** | Thread alternative | Repairable open-source-oriented option for learning mechanics; slower than Bambu in the thread |
| **Bambu P1S/P2S, Creality K1C, QIDI Q2C** | Conditional enclosed alternatives | Consider only if verified ABS/ASA requirements justify an enclosed chamber and suitable ventilation |
| Old Ender-3 Pro/V2 or Anycubic i3 Mega | Not preferred | Thread warned that a cheap used unit can consume its savings in calibration and mechanical work |
| Ready-made or outsourced P100 shroud | Parallel benchmark | Tests fit without first buying a printer; exact design and thermal suitability still require verification |

Current specifications and delivered prices must be collected for the actual shortlist. The historical figures above are archived in [research 64](../research/64-ai-cad-and-3d-printer.md), not purchasing quotes.

## First concrete project: P100 fan shroud

The shroud is a useful requirements driver, but **not a safe first unattended print-and-install project**.

1. **Measure the actual installation.** Record the exact GPU/board, available space, heatsink and PCB clearances, fan/duct dimensions, mounting points, cable routing and required airflow direction. The two thread photos are not a fitting drawing.
2. **Define thermal and mechanical acceptance criteria.** Determine expected local air/surface temperatures, secure retention, vibration resistance, acceptable noise and a supervised load-test method. Do not rely on generic filament-temperature numbers as a continuous-use rating.
3. **Benchmark fabrication routes.** Compare a verified ready-made adapter (**45–90 PLN + shipping** in the thread), outsourced printing from a finished STL (**25–50 PLN**) and own printing (**4–8 PLN** estimated consumables only). Include fit risk, design time and safety in the comparison.
4. **Validate the printer separately.** Complete calibration and non-critical dimensional/fit prints away from the GPU before printing a final heat-exposed part.
5. **Select material from evidence.** The thread suggested avoiding PLA and using PETG at minimum or ABS/ASA/PC for higher temperature resistance. Confirm exact filament data and measured part temperatures; if ABS/ASA is genuinely required, reassess whether an open Ender is appropriate and whether enclosure/ventilation requirements change the printer choice.
6. **Install only after review.** Use secure mounting, preserve airflow and cable clearance, monitor temperatures during a supervised load, define stop criteria and do not leave the experimental arrangement unattended. The mandatory PSU, cooling and mounting gates in [idea 23](23-llm-server.md#mandatory-pre-purchase-gates) remain unchanged.

## AI-assisted CAD scope

Evaluate one real part rather than subscribing to a broad tool stack:

| Route | Potential use | Required guardrail |
|---|---|---|
| Conventional parametric CAD | Dimensioned shroud, brackets and enclosures | Preferred baseline where fit and tolerances matter |
| Zoo / Adam AI / Leo AI | Initial editable geometry or design assistance | Verify B-rep/parametric editing, exports, dimensions, current pricing and data handling |
| Autodesk / Dassault / Siemens / PTC assistants | Drawing, constraint and modelling acceleration inside established tools | Keep human engineering review and avoid unreviewed automated model changes |
| FreeCAD + community MCP additions | Open-source agent-assisted modelling experiment | Treat MCP as a new trusted integration; validate every generated operation |
| Meshy AI / Tripo AI / Hunyuan 3D | Concept meshes exported as STL/OBJ | Inspect, scale and repair; not acceptable as unverified engineering geometry |

The thread quoted Zoo from **20 USD/month**, Adam AI from approximately **10 USD/month**, and Leo AI from **39 USD/month**. These are unverified historical claims and do not justify a subscription before a real-part trial.

## Pre-purchase gates

- [ ] Confirm the exact **Ender-3 V3** manufacturer variant and specifications; do not substitute V3 SE/KE data.
- [ ] List the first three non-safety-critical parts and show that buying is cheaper or more capable than outsourcing over the expected workload.
- [ ] Compare current delivered printer, filament, spare-part and optional multi-material costs against the thread alternatives.
- [ ] Decide required materials from measured use cases; if ABS/ASA is mandatory, reassess open versus enclosed machines and ventilation.
- [ ] Confirm desk/rack space, power, noise, emissions/ventilation, fire safety and supervision arrangements.
- [ ] For used hardware, record operating hours, inspect the PEI plate and mechanics, and observe a real test print.
- [ ] Define the CAD/source-file workflow, including editable source retention, STL review, backups and licensing of downloaded models.
- [ ] If remote submission/monitoring is wanted, define LAN-only access and authentication before enabling it; no new exposed management service by default.
- [ ] Complete the P100 mechanical/thermal design and supervised acceptance test before installing any printed shroud.

## Proof of concept and acceptance evidence

1. Produce one measured, non-critical bracket or enclosure and retain its editable CAD source plus exported STL.
2. Record printer/model variant, filament, slicer settings, dimensional result, fit, print time, noise and wall-power use.
3. Compare the complete cost and effort with outsourcing the same part.
4. Demonstrate a repeatable workflow from requirement → reviewed model → sliced print → measured fit.
5. Only then produce a P100 shroud prototype; record fit, airflow, temperatures under supervised load, mounting security and stop/rollback criteria.
6. Promote the idea to 📋 Planned only if the printer has repeated utility beyond one accessory and the exact purchase/operating model supports an ADR.

## Open questions

- Is the base **Ender-3 V3** the best current offer for the intended parts, or does its preference rest on specifications still to be verified?
- Is an open printer sufficient for the actual material and temperature requirements?
- Does the P100 shroud justify acquisition alone, or are there enough recurring lab fabrication tasks?
- Which CAD tool gives an editable, reviewable result without unnecessary subscription or privacy cost?
- Where will the printer live, and who supervises long or heat-exposed prints?
- Is any network integration needed at all, or is local SD/USB operation sufficient for the first phase?

## Exit criteria

Retire or redirect the idea if current pricing and specifications favor outsourcing, the preferred Ender variant cannot meet verified material/safety requirements, placement is unsuitable, or the printer has no recurring use beyond the P100 accessory. Do not promote it merely because a single printed part has a low estimated filament cost.
