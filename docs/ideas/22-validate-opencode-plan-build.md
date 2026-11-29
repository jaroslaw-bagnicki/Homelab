# Idea 22 — Validate OpenCode's Plan / Build Split Before Trusting It

> [ADR 53 (2026-11-29 amendment)](../decisions/53-retire-opencode-use-mistral-vibe.md) reinstates OpenCode because it is the only supported agent
> with an explicit **Plan / Build** mode split. That is a capability claim, not yet a proven one. This idea is
> the validation that decides whether the reinstatement pays for the sprawl it re-admits.

**Status**: 🧠 **Idea** — nothing started; the instances are live on `lab` and dormant
**Date**: 2026-11-29
**Related**: [ADR 53 (2026-11-29 amendment)](../decisions/53-retire-opencode-use-mistral-vibe.md) · [ADR 53](../decisions/53-retire-opencode-use-mistral-vibe.md) (superseded) ·
[ADR 17](../decisions/17-adopt-opencode.md) · [ADR 18](../decisions/18-opencode-sandbox.md) · [runbook 47](../runbooks/47-migrate-cloudlab-docker-to-lab.md) §6

---

## Context

the ADR 53 amendment's case rests on one claim: OpenCode offers a Plan/Build mode boundary that Copilot and Vibe lack, and
this repo already wants that boundary — `copilot-instructions.md` carries a *"Plan → Build Transition"* rule
("Present one plan step at a time", "no live changes during plan phase") that, with the other two agents,
is only as good as the model's willingness to follow prose.

If the mode boundary is real and enforced, it converts an advisory rule into a structural one. If it is a
prompt-level label — a system message saying "you are in plan mode" with the same mutation tooling behind it
— then it is a weaker guarantee than the amendment claims and the sprawl is not justified.

**That is the whole question**, and it is answerable in a few hours.

## What to establish

| # | Question | How it is settled |
|---|---|---|
| 1 | In Plan mode, are **mutating tools actually unavailable** — or merely discouraged? | Ask for a file write during plan mode and see whether the tool exists or the call is refused at the runtime level |
| 2 | Does Plan mode **survive a long session**, or does it decay? | 30+ turns of planning, then attempt a write |
| 3 | Does Build mode **require an approved plan**, or can it be entered freely? | Try to jump straight to Build |
| 4 | Is the boundary **auditable** — can the session log show which mode every mutation happened in? | Inspect the persisted session format (`data/opencode.db`) |
| 5 | Does it hold across **both instances** and model providers? | Repeat on `homelab` (deepseek) and one other |

Question 1 is the decisive one. Everything else only matters if it passes.

## Why the outcome matters either way

- **Enforced** → the ADR 53 amendment stands on evidence, and the repo can move the Plan/Build rule from prose in
  `copilot-instructions.md` into a structural guarantee for at least one agent.
- **Cosmetic** → the ADR 53 amendment's reasoning collapses to a preference, and the honest move is to reopen ADR 53's
  sprawl argument — keeping two agents for a prompt label is not a trade worth making.

Recording a negative result is as valuable as a positive one here. The reinstatement should not be allowed to
become self-justifying.

## Not in scope

- Re-wiring the Dev Container to OpenCode (the amendment keeps `opencode.json` / `.opencode/` inert).
- New instances or projects — ADR 53 decision #3 defers those until this validation completes.
- Comparing model quality between providers — this idea is about the **mode boundary**, not output quality.


