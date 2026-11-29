# Adopt Mistral Vibe as the Homelab's AI Agent

**Date:** 2026-11-21  
**Status:** Accepted

---

## Context

The lab runs agentic AI work in two places: the Dev Container (where the repo is edited) and, more recently,
against cloud-hosted sessions. [ADR 51](51-ai-model-split-deepseek-mistral.md) already settled the model split —
DeepSeek V4.1 as the daily driver, ML4 for heavy work — but the split needs an agent that can carry both, on a
single Pro subscription, and that agent has to be reachable from more than one surface.

Mistral Vibe fits that shape: one engine behind a VS Code extension, a hosted web sandbox, a self-hosted CLI and
a desktop app, all able to reach OpenAI-compatible endpoints. The Dev Container already ships its extension
([ADR 52](52-devcontainer-dependency-cadence.md), runbook 12).

## Decision

**Mistral Vibe is adopted as this repo's AI agent**, in every surface it offers:

- **VS Code extension** (`mistralai.mistral-vibe-code`) — preinstalled in the Dev Container and on desktop
  (runbook 13, runbook 12); in the container its sessions persist on the per-checkout `vibe-home-*` volume
  (`VIBE_HOME=/home/vscode/.vibe`).
- **Vibe Code web** (https://chat.mistral.ai/code) — Mistral-hosted cloud sandbox running the same engine
  against a GitHub repo, reachable from any browser. Sessions live in the cloud, not on the container volume.
- **Self-hosted CLI** — `mistral-vibe` is open source (github.com/mistralai/mistral-vibe):
  `uv tool install mistral-vibe` or `pip install mistral-vibe`, configured via `~/.vibe/config.toml`; any
  OpenAI-compatible endpoint works as the provider (BYOK, runbook 44), and telemetry can be disabled there. In
  the container the CLI shares the extension's `VIBE_HOME` volume; on the host it uses the host's `~/.vibe`.
- **Vibe Desktop** app — GA for macOS and Windows since 2026-11-17 (https://mistral.ai/products/vibe): cloud
  sessions (same engine as Vibe Code web) plus local, CLI-powered sessions against a local checkout.

`AGENTS.md` points agents at `.github/skills/` directly.

## Consequences

- Positive: one engine and one credential store across four surfaces; the session you start in the terminal
  continues in the web sandbox or the desktop app; repo skills (`.github/skills/`) have a single documented
  consumer; BYOK keeps the provider choice open ([ADR 51](51-ai-model-split-deepseek-mistral.md)).
- Negative: the surfaces do **not** share session storage — the extension and CLI use the container's
  `VIBE_HOME` volume, while web and desktop cloud sessions live in Mistral's cloud. Continuity is per-surface,
  not universal, and the container volume is the only copy of local sessions.
- Negative: cloud-hosted surfaces put repo content in Mistral's sandbox. Accepted for this repo, which is
  public; a private or client repo would need the CLI-only path.
- Committed to: the Dev Container installs `mistralai.mistral-vibe-code` and keeps it current under
  [ADR 52](52-devcontainer-dependency-cadence.md)'s cadence.

### Alternatives Considered

- **GitHub Copilot as the only agent** — rejected: it cannot reach the models [ADR 51](51-ai-model-split-deepseek-mistral.md)
  splits across, and Copilot Desktop is not available in the container.
- **Self-hosted CLI only, no hosted surfaces** — rejected: gives up the browser and desktop sessions, which are
  the reason the model split works away from the workstation.
- **A different OpenAI-compatible agent** — deferred rather than rejected: Vibe's four surfaces on one engine
  are the differentiator, and swapping the agent is a smaller decision than swapping the substrate.

---

## Amendment — 2026-11-29 (OpenCode stays as a co-supported agent)

**OpenCode is not retired.** The original decision is an *adoption* of Mistral Vibe, and adopting one agent does
not remove the others: `AGENTS.md`, the Dev Container and the fleet never restricted which agent may run. OpenCode
therefore remains a **co-supported** agent alongside Vibe, and the per-project server instances continue to run —
now on `lab`, after the migration in [runbook 47](../runbooks/47-migrate-cloudlab-docker-to-lab.md).

**Why OpenCode is worth keeping.** It is the only one of the three agents with an **explicit Plan/Build mode split**
— a hard mode gate the operator switches, not a prompt instruction the model may drift from. Copilot and Vibe
both leave planning and building in one continuous context. That is a capability difference, not a preference, and
it is why the instances were migrated rather than deleted with the VPS.

**What this amendment does not do.** It does not revive OpenCode as the *default*. Vibe remains the adoption target
for daily work ([ADR 51](51-ai-model-split-deepseek-mistral.md) splits the models across it), and no new OpenCode
instances or projects are created until [idea 22](../ideas/22-validate-opencode-2.md) settles whether OpenCode 2.0
still provides that boundary and whether its SQLite schema migrates reversibly on a copy.

**Consequences:**

- `ansible/workloads/opencode/` is **active**, not dormant — its status banners say co-supported.
- The instances hold provider API keys and a shell, so they stay **LAN-only** and are reached over the VPN, never a
  public hostname ([ADR 24](24-edge-ingress-appliance.md)'s 2026-11-29 amendment).
- Documents that previously read "retired per ADR 53" keep that history as a dated note; the operative status is
  co-supported.
