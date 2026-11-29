# Idea 22 — Validate OpenCode 2.0 on the Homelab Before Committing to It

> **2.0 is a different product, not an upgrade.** It replaces the client/server plumbing with a single shared
> background service, rebuilds the API from scratch, and **breaks 1.x plugins and server-API integrations**.
> The `lab` instances run `1.19.6` and were just migrated with 82 sessions of history
> ([runbook 47](../runbooks/47-migrate-cloudlab-docker-to-lab.md) §6) — so the upgrade is a migration with a
> known compatibility break, not a tag bump. This idea is the evaluation that decides whether it happens.

**Status**: 🧠 **Idea** — nothing started; the three instances run OpenCode **1.19.6** on `lab`
**Date**: 2026-11-29
**Sources**: [The New Stack — OpenCode 2.0 puts its terminal, desktop and web apps on one shared service](https://thenewstack.io/opencode-2-shared-service/) (2026-10-12) · [Anomaly release notes](https://anoma.ly/notes/opencode-2-0/) · [v2 SDK docs](https://opencode.ai/v2/docs/build/sdk)
**Related**: [ADR 53](../decisions/53-retire-opencode-use-mistral-vibe.md) (2026-11-29 amendment reinstates OpenCode) · [ADR 17](../decisions/17-adopt-opencode.md) · [ADR 18](../decisions/18-opencode-sandbox.md) · [ADR 21](../decisions/21-opencode-instance-images.md) · [runbook 47](../runbooks/47-migrate-cloudlab-docker-to-lab.md) · [runbook 17](../runbooks/17-deploy-opencode-on-lab.md)

---

## Context

OpenCode 2.0 entered public beta in July 2026 and became the main release line in October. Anomaly calls it
"a major overhaul", and the parts that matter here are architectural:

| Change | Why it matters to this lab |
|---|---|
| **One shared background service** — the server starts automatically as a single process, and the terminal, web and desktop clients all talk to it | Inverts today's model: each instance is a container running `serve`, reached over HTTP. A single service could collapse three containers into one — or make the per-instance isolation in [ADR 18](../decisions/18-opencode-sandbox.md) harder to hold |
| **Rebuilt API** — "the old API grew haphazardly… it was bad" | The client/server surface the workload role depends on is not the 1.x surface |
| **`@opencode/client` and embeddable `@opencode/sdk`** | An agent can now drive OpenCode programmatically — relevant to the scheduled/automation uses this lab cares about |
| **Code Mode** — agents write JS that chains MCP tools and OpenAPI endpoints in one execution, made the **default** for MCP servers | Large tool catalogs stop eating the context window. Directly relevant: the `homelab` instance carries an Azure MCP server |
| **Background execution** — subagents and shell commands run concurrently, with a shortcut to push a long task to the background | Affects how sessions behave over SSH and in the WebUI |
| **80+ internal plugins, hot reload, plugins promoted from experimental to stable** | Plugin API was reworked; **1.x plugins do not work on 2.0** |

The compatibility statement is explicit: plugins built for 1.0 won't work with 2.0, and integrations built
around the previous server API need updating. Upgrade is manual — `opencode upgrade --major` or `/update` —
since October releases no longer install automatically.

**And it is not installed anywhere here yet.** `lab` runs `1.19.6`, which is a 1.x image.

## Why this needs evaluating rather than just upgrading

Three lab-specific risks, none of them answered by the announcement:

1. **The container model may no longer fit.** The workload deploys one container per project, each running
   `opencode serve` on `:4096`, isolated per [ADR 18](../decisions/18-opencode-sandbox.md). If 2.0's "single
   shared service" wants to own the machine, the per-instance sandboxing rationale needs re-examining — that
   is an ADR-level question, not a version bump.
2. **The session history is the thing at risk.** 82 sessions and 9 610 messages just survived one migration.
   Whether a 2.0 upgrade migrates the SQLite schema forward — and whether it is reversible — is unknown and
   should be tested on a copy, not on the live tree.
3. **Code Mode changes the MCP story.** The `homelab` instance carries an Azure MCP server
   ([ADR 16](../decisions/16-agent-identity-pattern.md)). Code Mode being the default for MCP servers is a
   behaviour change in the exact place this lab already has integration.

## What to establish

| # | Question | How it is settled |
|---|---|---|
| 1 | Does 2.0 **keep the per-project instance model**, or does the shared service assume one per machine? | Read the 2.0 docs for multi-project/container guidance; try two instances against one service |
| 2 | Does the SQLite schema **migrate forward, and is it reversible**? | Snapshot the restored tree, upgrade a **copy**, run `PRAGMA integrity_check`, count sessions/messages, then attempt a downgrade |
| 3 | Do the **basic-auth and reverse-proxy** assumptions still hold? | The origin Caddy proxies `<inst>-oc.internal` to `:4096`; confirm the server still serves the same surface and honours `OPENCODE_SERVER_PASSWORD` |
| 4 | What breaks in **Code Mode** for the Azure MCP server? | Exercise a real MCP call and compare context usage and behaviour against 1.19.6 |
| 5 | Is **Plan/Build** still present, and still enforced? | Carried over from the reinstatement rationale: the mode boundary is why ADR 53 was amended, so 2.0 must not quietly drop it |
| 6 | Do **1.x plugins matter here**? | Inventory what the instances actually load — if nothing custom, the breaking change is moot |

Question 2 is the decisive one. Everything else is worth knowing, but a lossy or one-way schema migration would
make 2.0 a project rather than an upgrade.

## Why the outcome matters either way

- **Compatible** → 2.0 becomes the target, and the three instances are upgraded one at a time with the archive
  pattern from runbook 47 §6 reused as the pre-upgrade snapshot.
- **Incompatible** → stay on 1.19.6 deliberately, pin the digest, and record *why* — the discipline
  [ADR 52](../decisions/52-devcontainer-dependency-cadence.md) asks for on dependency movers.
- **Model mismatch** → if the shared service genuinely wants one instance per host, the honest outcome is an ADR
  reopening [ADR 18](../decisions/18-opencode-sandbox.md)'s isolation model, not a workaround.

Recording a negative result is as valuable as a positive one. "Do not upgrade" with evidence is a better
outcome than an upgrade that costs the session history.

## Not in scope

- **Doing the upgrade.** This is evaluation only; the instances stay on `1.19.6` until it concludes.
- Re-wiring the Dev Container to OpenCode — `opencode.json` / `.opencode/` stay inert per the ADR 53 amendment.
- New instances or projects (ADR 53 decision #3).
- Comparing model quality across providers — this is about the 2.0 architecture and its compatibility here.
