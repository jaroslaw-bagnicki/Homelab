# 64 — AI-assisted CAD, a First 3D Printer, and a Tesla P100 Fan Shroud

- **Source**: [Gemini chat 48 — “Narzędzia AI do CAD”](https://gemini.google.com/share/1dd62c134d2cb15ca9b52333cd4a7550?skid=0b39657a-edd5-4eef-8292-e8be860085ab) (canonical share link displayed by Gemini: `https://share.gemini.google/ha9umAi9fdR7`).
- **Thread dates**: created 2026-12-28 08:47, published 2026-12-30 07:33; captured 2026-12-30. Three user turns in Polish, transcribed and structured here in English.
- **Scope**: AI tools for CAD and 3D-model generation; new and used beginner FDM printers; the cost and material choice for a printed fan adapter/shroud for the passive NVIDIA Tesla P100 considered in [research 60](60-llm-server.md). Feeds [idea 24](../ideas/24-3d-printer-ender-3-v3.md) and complements [idea 23](../ideas/23-llm-server.md).
- **Status**: 📝 Analysis — no purchase, implementation or ADR.

> ⚠️ **Verification status**: this is an archive of AI-generated advice, not independent product research or a measured thermal design. Prices, availability, specifications, material-temperature ranges, print times and supplier claims were not independently verified. The thread compared the **Ender-3 V3 SE/KE**, not the base **Ender-3 V3**; the operator's preference for the latter is recorded separately in [idea 24](../ideas/24-3d-printer-ender-3-v3.md). Two uploaded shroud photos were present, but no verified dimensions, part number, fitting drawing or thermal measurements accompanied them.

## Decision summary

| Question | Thread finding | Status for the homelab |
|---|---|---|
| Can AI generate editable CAD? | Zoo, Adam AI and Leo AI were presented as text-to-CAD or design-assistant options | Evaluate only against an actual part; verify export, parametric editing, tolerances, price and data handling |
| Can AI assist established CAD packages? | Autodesk, Dassault, Siemens, PTC and FreeCAD options were listed | Possible workflow accelerator, not a replacement for engineering judgment |
| Are generated meshes enough for printing? | Meshy AI, Tripo AI and Hunyuan 3D can export STL/OBJ | Suitable only for concept models without tight engineering tolerances; inspect and repair before printing |
| Which printer technology for a beginner? | FDM/filament, preferably with automatic calibration | Reasonable starting direction; exact model still open |
| Which printers were compared? | Bambu Lab A1 Mini/A1, Prusa MK3S+, Creality Ender-3 V3 SE/KE; enclosed P1S/P2S, K1C and QIDI Q2C | Historical thread shortlist, not current verified pricing |
| Is the preferred Ender-3 V3 covered? | **No** — only V3 SE/KE appeared in the comparison | Operator preference added in idea 24; manufacturer specifications and current offers required |
| Should ABS/ASA drive the purchase? | The thread recommended an enclosed printer for these materials | Treat as a requirement gate, not an assumption; an open printer may not meet the intended material workflow |
| What does a P100 shroud cost? | Ready-made 45–90 PLN plus shipping; outsourced printing 25–50 PLN; own-material/electricity estimate 4–8 PLN | Unverified estimates; compare complete cost and safety, not filament cost alone |
| Which filament near a passive P100? | Avoid PLA; PETG as minimum, ABS/ASA/PC preferred in the thread | Not a safe operating specification — measure part temperature and validate material, mounting and airflow first |

## §1 — AI tools for CAD and 3D-model generation

The thread divided the market into three categories: generating editable geometry from prompts, assistants embedded in established CAD systems, and architecture/interior tools. It separately identified image/text-to-3D mesh generators for printing.

### Text-to-CAD and design assistants

| Tool | Thread description | Quoted commercial terms |
|---|---|---|
| **Zoo** (formerly KittyCAD) | Generate editable solid/B-rep models from text; standard CAD operations including Extrude, Loft, Revolve, Fillet and Chamfer; intended for quick mechanical parts and prototypes | Free plan with monthly starting credits; paid plan from **20 USD/month** |
| **Adam AI** | Mechanical models and prototypes, text-to-3D with parametrization and part editing | From approximately **10 USD/month** |
| **Leo AI** | Engineering assistant for research, calculations and 2D/3D concept generation within a design process | From **39 USD/month** |

These claims do not establish dimensional accuracy, export fidelity or suitability for a load-bearing/thermally exposed part. A trial must use a real homelab component and inspect the resulting geometry before any purchase or subscription.

### Assistants embedded in established CAD systems

| Platform | Thread description |
|---|---|
| **Autodesk Fusion / AutoCAD / Inventor** | Autodesk Assistant and MCP-server integration for modelling, drawing automation and operation prediction |
| **SolidWorks / CATIA (Dassault Systèmes)** | 3DEXPERIENCE assistants such as AURA and LEO for assembly-structure generation, constraint prediction and Generative Design |
| **Siemens Designcenter** (formerly NX) | “Design Copilot” for natural-language and voice commands, model operations, topology optimization and 2D-documentation acceleration |
| **PTC Creo 13** | AI functions divided into Advise (recommendations), Assist (model-data extraction) and Automate (sandboxed model changes) |
| **FreeCAD** | Community-developed MCP-based additions intended to connect an AI agent to model control |

The thread's practical caveat is important: for engineering work, AI is currently better treated as an **accelerator** for initial geometry, constraints, drawings and scripts than as a replacement for full parametric design, especially where exact tolerances and manufacturing constraints matter.

### Architecture and interiors (AEC)

| Tool | Thread description | Quoted commercial terms |
|---|---|---|
| **Maket** | Residential floor-plan and layout generation with analysis of local building regulations | From **30 USD/month** |
| **Autodesk Forma** | Early-stage planning, environmental/site analysis and concept generation | Approximately **315–460 USD/month**, or in an AEC bundle |

These are outside the immediate homelab printer use case and are recorded only to preserve the thread's scope.

### Image/text-to-3D meshes

The thread named **Meshy AI**, **Tripo AI** and open-source **Hunyuan 3D**, with STL/OBJ export. It positioned these for figures, conceptual enclosures and props without strict engineering tolerances — not for verified mechanical fit. A generated mesh still needs inspection, scaling, repair and test fitting before it becomes a printable part.

## §2 — Beginner 3D-printer recommendations

### Technology and buying approach

The thread recommended **FDM** (filament from a spool) as the cheapest, cleanest and simplest starting technology. For used equipment, it favored models with full automatic calibration so the buyer spends less time on manual bed levelling.

| Model | Format and build volume quoted by the thread | Quoted used price | Thread rationale |
|---|---|---:|---|
| **Bambu Lab A1 Mini** | Open, 180 × 180 × 180 mm | **650–750 PLN**; **900–1,050 PLN** with AMS Lite | Best start: quiet, small, low-maintenance and fast; enclosures, holders and learning |
| **Bambu Lab A1** | Open, 256 × 256 × 256 mm | **1,000–1,150 PLN**; Combo approximately **1,500 PLN** | A1 Mini experience with a much larger bed; more universal if desk space allows |
| **Prusa MK3S+** | Open, 250 × 210 × 210 mm | **700–1,000 PLN** | Open-source classic; slower than Bambu, robust, repairable and useful for learning printer mechanics |
| **Creality Ender-3 V3 SE / KE** | Open, 220 × 220 × 250 mm | **500–800 PLN**; new from approximately **730–960 PLN** | Budget alternative with CR-Touch automatic bed levelling and direct-drive extruder |

The thread explicitly warned against very old used **Ender-3 Pro/V2** or **Anycubic i3 Mega** listings at **300–400 PLN**: the apparent 200 PLN saving could be consumed by manual calibration and mechanical remediation. This is a thread opinion, not a measured total-cost comparison.

### Open versus enclosed machines

The thread said ordinary household parts and gadgets can be printed in **PLA** and **PETG** on an open printer. For temperature-resistant technical materials such as **ABS** or **ASA**, it recommended looking for an enclosed chamber and listed:

- **Bambu Lab P1S** or newer **P2S**;
- **Creality K1C**, quoted at approximately **1,500 PLN new**;
- **QIDI Q2C**.

An enclosed machine is therefore a requirements decision, not an automatic upgrade. The intended materials, ventilation, placement and exposure constraints must be settled before comparing prices.

### Used-printer inspection checklist from the thread

1. **Operating hours:** Bambu Lab and Prusa menus can show total print time; the thread called anything below **200–300 hours** practically like new. Verify the counter and actual condition rather than relying on this rule alone.
2. **Test print:** request a video or inspect a pickup test — for example a short first-layer square or a Benchy.
3. **PEI build plate:** check for deep scratches or tears. The thread estimated a replacement plate at **50–80 PLN**, which should be included in the offer comparison.
4. **Multi-material bundle:** an AMS/CFS bundle may be worthwhile not only for colour but also for convenience such as automatic spool change when filament runs out.
5. **Initial consumables:** one or two spools of PLA or PETG were quoted at **50–80 PLN/kg**.

## §3 — Printed Tesla P100 fan adapter/shroud

The third turn included two uploaded photos and asked what a second fan adapter for the Tesla P100 might cost. The answers below are Gemini's estimates; the photos do not constitute a verified mechanical design.

### Cost routes quoted by the thread

| Route | Quoted cost | What the thread included |
|---|---:|---|
| **Ready-made adapter from a store/Allegro** (example seller: WeebAll) | **45–90 PLN + shipping** | Design or fitting, machine time, material and seller margin |
| **Outsource printing from a supplied STL** (3D-print shop/OLX/Allegro) | **25–50 PLN** for printing | Assumes a finished STL; typical shroud weight **35–60 g**, print time **2–4 h** on a modern printer; hobby/shop rates around **8–15 PLN/machine-hour** plus filament |
| **Print on your own printer** | **4–8 PLN** material + electricity | PETG/ABS/ASA filament approximately **3–6 PLN** at **70–100 PLN/kg**, electricity below **1 PLN** |

The own-print figure excludes the printer, setup, failed prints, design time, labour and depreciation. It must not be used alone to justify buying a printer.

### Thermal warning recorded in the thread

The adapter would sit next to a passive server card that can become hot. The thread advised:

- avoid ordinary **PLA**, which it said can soften around **55–60 °C**;
- use **PETG** as a reasonable minimum, quoted around **75–80 °C**;
- prefer **ABS**, **ASA** or **PC**, quoted around **95–110 °C+**.

These are generic AI-provided ranges, **not certified continuous-use temperatures for this part**. Actual resistance depends on the exact filament, print orientation, geometry, stress and local temperature. The P100 shroud remains subject to the forced-air cooling, secure-mounting and cable-clearance gates in [idea 23](../ideas/23-llm-server.md). A printed polymer part must not obstruct airflow, contact hot surfaces, or be installed unattended without measured temperatures and a supervised load test.

## Alternatives and assessment

| Option | Verdict for the proposed idea |
|---|---|
| Buy the operator-preferred **Creality Ender-3 V3** | **Active candidate, unverified** — added by the operator after the thread; do not inherit V3 SE/KE specifications or prices |
| Buy a thread-listed V3 SE/KE, A1 Mini/A1 or Prusa MK3S+ | Alternatives to compare only after current specifications, offers and intended materials are known |
| Buy an enclosed P1S/P2S, K1C or QIDI Q2C | Conditional on a real ABS/ASA requirement and acceptable ventilation/placement |
| Buy a ready-made P100 shroud | Useful benchmark and possible first article; verify exact fit and thermal suitability |
| Outsource the first shroud print | Lower-commitment way to test fit before buying a printer; still requires a safe thermal design |
| Print the first shroud immediately on a new printer | **Not preferred** — establish printer calibration and non-critical prints first |
| Use AI-generated CAD/mesh output without review | **Rejected** — dimensional, mechanical and thermal review remains mandatory |

## Open questions

- Which exact **Ender-3 V3** variant is available, at what current delivered price, and with which verified specifications?
- Is the printer mainly for general lab parts, or does the P100 shroud alone justify the purchase?
- What materials and temperature range does the final shroud actually require, and does that require an enclosed printer?
- What are the shroud's measured dimensions, fan/duct requirements, mounting points, cable clearances and maximum local temperatures?
- Which CAD route produces an editable, dimensionally verified model — conventional parametric CAD, an AI assistant, or a reviewed community model?
- Where will the printer operate, and are noise, power, emissions/ventilation and fire-safety constraints acceptable?
- Does remote job submission/monitoring add value, and can it be restricted to the trusted LAN without exposing a new management surface?

## Source

[Gemini chat 48 — “Narzędzia AI do CAD”](https://gemini.google.com/share/1dd62c134d2cb15ca9b52333cd4a7550?skid=0b39657a-edd5-4eef-8292-e8be860085ab)
