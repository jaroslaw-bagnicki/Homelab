# Homelab — Agent Instructions (Mistral Vibe)

Rules for **autonomous, delegated** agent sessions in this repo. Interactive
sessions under user supervision (e.g. GitHub Copilot Chat) use
`.github/copilot-instructions.md` instead — this file is for the agent when
operating on its own.

## Project Overview

**Homelab** is a personal hub for small, independent mini-projects. Each sub-folder is a self-contained project — research notes, experiments, configs, or small tools. Projects are added organically as new topics emerge.

| Folder | Description |
|---|---|
| `homelab/` | Home lab server research — hardware, OS, local LLM/agent stack |

## Dev Container

- **Default terminal shell is PowerShell Core (`pwsh`)** — run `.ps1` scripts directly (e.g. `.devcontainer/scripts/setup-azps.ps1`), never wrap with `pwsh -File`
- **PowerShell is the primary scripting language in agent sessions** — prefer `pwsh` for commands, one-liners and scripts; use `bash`/`bash -c` only when a task is inherently bash (e.g. `ssh` one-liners, shell-specific syntax) or the script is a `.sh` file
- **Run agent-issued commands bare in the persistent terminal** — invoke the command directly so the operator sees it and its live output. **Do not wrap state-changing or long-running commands in a sub-shell** (`bash -c '...'`, `pwsh -c '...'`, `pwsh -Command ...`) — no `ansible-playbook`, `git push/commit/merge`, `gh` writes, service restarts, or anything that mutates state or produces output the operator must watch. Harmless read-only plumbing one-liners (e.g. `export GH_TOKEN=$(...)`, piping into `Select-Object`/`ConvertFrom-Json` for inspection) are acceptable; when in doubt, run it bare. The one structural exception is passing a one-liner *to a remote host* over `ssh` (e.g. `ssh host 'cmd'`), which is inherent to SSH, not a local sub-shell
- Run bash scripts with `bash script.sh` when needed

## Documentation

- **Decision log (`docs/decisions/`)** — **source of truth** for all settled design decisions.
  ADRs (Architecture Decision Records) record what was decided, when, why, and what
  alternatives were considered. When the agent needs to answer "why did we pick X
  over Y?", consult `docs/decisions/README.md` first — the decision log takes
  precedence over research docs and code comments for design rationale.
- Research docs: `docs/research/` — numbered Markdown files (`01-*.md`, `02-*.md`, …).
  Useful for exploratory context, but ADRs in `docs/decisions/` supersede research
  docs once a direction is settled.
- **Co-authoring pattern: research settles, ADR owns.** When a research/idea doc
  settles a direction (its decision summary or resolved decisions become final),
  author the ADR in the **same phase/PR** as the research — do not defer it to a
  later implementation phase. The research doc links the ADR and defers decision
  authority to it (e.g. a banner above its decision summary); it stays as the
  analysis that fed the decision, not the authority for it.
- Runbooks: `runbooks/` — implementation instructions and operational procedures
- Each area has a `README.md` as the index
- **Fleet node naming**: the hostname (`pve1`, `pve2`, `lab`, `edge`, `cloudlab`) wherever it is an identifier — inventory, playbook/`host_vars` filenames, commands, host lists — and the descriptive label (**Proxmox VE**, "Lab", "Edge Ingress") in state-doc tables and in prose where it reads better. Decision: [ADR 33](docs/decisions/33-fleet-node-hostnames.md).
- **State docs stay current**: when a node or workload is added, removed, or changes
  status, update `docs/overview.md` (nodes/workloads view) and `docs/hardware.md`
  (per-node specs + network appliances) in the same change. Do not let them go stale
  like the old "What's Done" table did.
- **Retired stays visible**: a removed node, guest or workload keeps its row and is marked
  🪦 — the state docs are a map with tombstones, not a diff. History beyond that lives in
  `CHANGELOG.md`.
- **Remove the `docs/overview.md` "What's Next" row in the same PR that completes the
  work** — alongside its `CHANGELOG.md` entry. A completed item leaves the board; an
  item that stalls without a start date moves to `## Not Scheduled` instead.

## ADR Authoring

Avoid ADR bloat — reference other ADRs and issues by name, do not restate their decisions. Bloated ADRs degrade agent context.

## Git Workflow

- **GitHub repository**: `https://github.com/jaroslaw-bagnicki/Homelab` (owner: `jaroslaw-bagnicki`, repo: `Homelab`)
- **Always use GitHub MCP tools for all GitHub operations — reads and writes** (`search_*`, `list_*`, `pull_request_read`, `issue_read`, `issue_write`, `add_issue_comment`, `update_pull_request`, `create_pull_request`, …) — never GitKraken MCP tools for GitHub, and never the `gh` CLI for GitHub operations
- **If a GitHub MCP tool call fails**, report the error to the user and do not attempt the operation via any other tool or CLI
- **Work on a feature branch in a worktree** — see [Worktree Workflow](#worktree-workflow) below; do not commit to `main` from an autonomous session
- **Never open a PR unless the user explicitly asks** — push the branch and report it, then stop. Opening the PR is the user's call, not the agent's; see [Worktree Workflow](#worktree-workflow).
- **Commit message format**: `(type) description` with parentheses. Common types: `docs`, `feat`, `fix`, `chore`, `refactor`
- **Never rebase** — not to catch up with `main`, not to resolve conflicts, not with any flag. Merge `origin/main` into the feature branch instead.
- **PRs are squash-merged — never a merge commit.** The operator always squashes, so the PR's commits collapse into one and the **PR title and description become the commit message**: write them to stand alone as the permanent record, and carry the `(type)` prefix into the squash subject at merge time. A merge commit is never used.
- **Always push** after a commit on a feature branch in a worktree — push immediately, don't defer to user
- **Do not push** to `main`, or after `git commit --amend` — amended commits require user confirmation before force-pushing
- **Scope commits tightly** — one logical change per commit; do not bundle unrelated edits
- **PRs ship with their `CHANGELOG.md` entry** — a notable PR adds or updates its entry (newest first) in the same PR; a PR that fails the notable bar below needs none
- **`CHANGELOG.md` is a compact index, not a narrative.** **One line per entry, one entry per workstream** — fold a multi-commit or multi-PR workstream (its ADR, its runbook, follow-up PRs) into one entry, and update that entry rather than adding a row when a later PR continues it. Headline plus at most one qualifying clause, **under ~200 characters**, ending in **one artefact link** — two when an ADR and its runbook are both new — and never `#NNN` issue links when an artefact link exists. Rationale, measurements, alternatives and configuration detail belong in the linked ADR/runbook/report, not here. **State the outcome, not the configuration** — TLS/auth mechanisms, retention windows, ports, hostnames and VMIDs are noise the ADR/runbook already carries: "Adopt VictoriaLogs as the log store in an LXC on pve1", not "VictoriaLogs on vtstack (LXC 214) — HTTPS + AKV basic auth, 30-day retention, LAN-only". **`(type)` describes what the change delivers, not the file list** — a capability shipped in the lab is `feat` even when the PR carries only docs (hand-built work is recorded, not automated), while a decision, research doc or index/state update is `docs`; when a later PR continues a folded workstream, re-type the entry if what it delivers changed. Entries sit under `## YYYY‑MM` headings (non-breaking hyphen, newest month and newest entry first) — if it will not fit on one line, it is not a changelog entry.
- **Notable changes only.** Log a capability, a fix, a decision or a state change worth reading in a month. Never log instruction-file or PR-policy tweaks, typo/link/format fixes, single-file doc corrections, cross-reference or rename corrections, review-remark fixes, or changelog/report bookkeeping — including changes to these instruction files.

## Workloads as self-contained recipes

Each workload in this repository is its own self-contained recipe, runnable independently via `ansible-playbook ansible/workloads/<workload>/<workload>-playbook.yml`. The per-node playbooks under `ansible/playbooks/` do NOT list workloads.

A new workload is added by:

1. Creating `ansible/workloads/<workload>/` containing the playbook entrypoint, role recipes, and an ansible-side README.
2. Adding a row to the index table in `docs/workloads.md`.
3. Adding a row to `docs/overview.md` "What's Next", and a `CHANGELOG.md` entry on completion — the completing PR removes the row.
4. Optionally: a runbook at `docs/runbooks/NN-deploy-<workload>.md` for operational steps.

Workloads do not import each other. Workloads do not declare shared pre_tasks in the base playbook. Idempotent declarations inside a workload's roles are acceptable (e.g. networks — declare in the role and in the base playbook pre_tasks; first writer wins).

### Standard pattern for LXC+Docker workloads on the Proxmox nodes

New containerized workloads on `pve1`/`pve2` follow the pattern established by VictoriaLogs
(runbook 33) and Authentik (runbook 54) — do not reinvent it per workload:

1. **Unprivileged LXC** on a Proxmox node, `nesting=1` (+ `keyctl=1`, `fuse=1` as the workload
   needs), static IP from the node's guest block ([ADR 31](docs/decisions/31-static-address-scheme.md))
   with the guest ID as the address's last octet.
2. **Base provisioning via a per-host playbook** `ansible/playbooks/playbook-<host>.yml` chaining
   the shared roles — typically `common` → `ca_trust` → `security` → `docker_host` → `fluentbit`.
   Docker always comes from the `docker_host` role (official Docker APT repo) — never a manual install.
3. **The workload as a self-contained recipe** in `ansible/workloads/<name>/` — `<name>-playbook.yml`
   plus a `<name>_stack` role (defaults/handlers/tasks/templates with `docker-compose.yml.j2` + env
   template), stack living in `/opt/<name>/` on the guest.
4. **Deploy via `docker_compose_v2`** (Docker CLI path) — never the `community.docker` Python SDK,
   broken on Debian 13 (runbook 33 §5).
5. **Secrets from Key Vault at deploy time** rendered to a root-only (`0600`) env file — never
   committed. Docker-published ports bypass in-LXC UFW via DNAT (runbook 33 §5): restrict origin
   ports to the edge in the `DOCKER-USER` chain (runbook 02 §2 single-Caddy strategy; ADR 34
   exception-table pattern) rather than relying on in-guest UFW.

## Worktree Workflow

Autonomous sessions always work on a **feature branch inside a git worktree** — `main` stays for merged, reviewed work only, and multiple agents can run in parallel without contention.

### Sync `main` with remote (first, every session)

1. `git fetch origin`
2. From the primary checkout, on `main`: `git merge --ff-only origin/main`
3. If FF fails (unpushed local commits or diverged history): stop and report to the user — never force, rebase, or commit on `main` autonomously

If the session was started in a worktree on a feature branch, switch back to the primary checkout (`cd ..` or use the `workdir` parameter) before syncing.

### Detect / setup

```
git rev-parse --show-toplevel        # current worktree path
git rev-parse --abbrev-ref HEAD      # current branch
```

- **Mistral Vibe sessions (Desktop/CLI): create the worktree with the native
  `enter_worktree` tool** (governed by the `vibe:worktree` skill) — never raw
  `git worktree add`. The native tool registers the worktree with the session
  (re-entry, holder tracking against background cleanup, file links, relative
  paths); a CLI-created worktree is invisible to it and cannot be re-entered.
  To keep the `<type>/<short-kebab-topic>` branch naming (auto-named native
  branches get a `vibe/` prefix), create the branch first —
  `git branch <type>/<short-kebab-topic> origin/main` — then call
  `enter_worktree` with `branch` set to it. Native worktrees live under
  `$VIBE_HOME/worktrees/`, not next to the primary checkout.
- Non-Vibe autonomous sessions (plain git tooling): if `HEAD` is `main` AND
  path matches the primary checkout → not set up:

  ```
  git worktree add ../Homelab-<short-topic> -b <type>/<short-kebab-topic>
  ```

  Use the bash tool's `workdir` parameter for all subsequent commands inside the new worktree.

- Otherwise → already in a worktree on a feature branch, skip setup

### Branch naming

`<type>/<short-kebab-topic>` matching the eventual commit `type`. Examples: `docs/add-adr-19`, `feat/local-llm-stack`, `fix/ansible-vps-timeout`.

### Merge via PR (default path)

Merges always go through a pull request — the agent never merges to `main` locally unless explicitly asked. The agent **pushes the branch and stops**; the PR is opened **only on an explicit user request**, never on the agent's own initiative.

1. In the worktree: `git fetch origin && git merge origin/main` — **merge, never rebase** (rebase is banned outright); resolve any conflicts
2. `git push -u origin <branch>` — push immediately
3. **Stop and report the pushed branch.** Do **not** open the PR on the agent's own initiative — that is the user's call. Only when the user explicitly asks, open it via GitHub MCP tools (`create_pull_request`):
   - **PR title**: no `(type)` prefix (e.g. not `(feat) …`) — use labels to convey the type. The `(type)` prefix convention applies to **commit messages only**.
   - **PR description**: do **not** use the **Why / What / How (WWH)** format — that is **reserved for GitHub Issues only**. PR descriptions are a plain summary of the **Changes** (and any **Notes**) with no WWH headings.
   - **Write it to survive a squash.** The PR is squash-merged, so the title and description become the single commit message — they are the permanent record, not a wrapper around the individual commits.
4. **Stop.** The human reviews (CR). Once the review is done the change is **deployed to the target host** — a live `ansible-playbook … --diff` run for Ansible changes ([Ansible Verification](#ansible-verification)), never before the review — and only then is the PR **squash-merged** via the GitHub UI. A merge commit is never used. The agent never merges the PR itself
5. After the PR is merged, clean up in the primary checkout: `git pull --ff-only origin main`, then `git worktree remove ../Homelab-<short-topic>` and `git branch -d <branch>`

### Local merge (only on explicit ask)

Phrases like "merge locally", "fast-forward to main", "skip the PR", "do it directly". The agent may then `git merge --ff-only <branch>` from the primary checkout. Still confirm before executing — this is a privileged operation.

### Worktree cleanup — only after merge

Never remove a worktree or delete its branch while the branch is unmerged. Cleanup happens only after the PR is merged (default path) or after the local merge completes (explicit-ask path).

### Exceptions to the worktree rule

Work on `main` directly only when the user says so ("commit to main", "no worktree", "skip the worktree step", etc). When in doubt, use a worktree — cleanup is trivial.

## PR Review Remarks Workflow

When asked to process PR review remarks, follow this human-in-the-loop flow:

1. Fetch all review comments from the PR using GitHub MCP tools (`pull_request_read` with `get_review_comments`)
2. Present a resolution proposal as a Markdown table with columns: `#`, `Remark`, `Resolution`
3. **Wait for user confirmation** before applying any changes
4. Apply only the accepted resolutions; commit and push (still on the feature branch)
5. Reply to each review thread via GitHub MCP tools (`add_reply_to_pull_request_comment`) with the resolution taken (accepted or rejected with reason)

## Security

- **NEVER commit credentials**: API keys, passwords, connection strings, tokens, or secrets
- **Use placeholders**: Replace credentials with `[REDACTED]`, `YOUR_API_KEY_HERE`, or environment variables
- **Scripts**: accept credentials as parameters or read from the environment — never hardcode
- **Review before commit**: always check for exposed credentials before committing
- **Sanitize real domain names** — replace any real personal domain (e.g. `my-domain.net`) with `example.com` in all documentation, configs, and code before committing. The repo is public.

## Azure Tooling

- **Azure CLI (`az`) is explicitly banned for new and generated content.** Never run, suggest,
  or write `az` commands for resource operations — in terminals, scripts, runbooks, or
  documentation. All command-line Azure access uses **Azure PowerShell** (`Az` module): use
  `Az` cmdlets (e.g., `Get-AzResourceGroup`, `New-AzResourceGroup`) in any generated scripts
  or commands. If a task appears to need `az`, stop and use the equivalent `Az` cmdlet instead.
- **Grandfathered legacy exceptions** (until a follow-up migration PR): `docs/runbooks/07-restic-backup.md`,
  `docs/runbooks/12-codespaces-devcontainer.md`, `docs/runbooks/19-azure-sp-for-opencode.md`
  and `docs/runbooks/25-m910q-os-refresh.md` still instruct `az login` / `az version`
  (8 auth lines total, no resource operations). Runbook 19's `azure.azcollection` lookups
  authenticate via the CLI token cache, so its `az login` cannot be mechanically replaced with
  `Connect-AzAccount` — that migration needs an auth rework, not a find-replace. The
  devcontainer `azure-cli` feature stays for these legacy flows.
- **Bicep schema lookups**: use the `azure-mcp_bicepschema` MCP tool (`bicepschema_get` subcommand) — never `az bicep build` for schema checks
- For resource-type API versions, look up via the Bicep schema before writing any new resource declaration

## Code Guidelines

### Bicep

- **Always use the latest stable (non-preview) API version** for every resource type — look it up via the provider catalog before writing any new resource declaration
- **No `@description` decorators** — use self-explanatory param names instead
- **Collocate resources by lifecycle** — group resources that are created/deleted together in the same module, not by resource type
- Use `parent:` property for child resources, never `/` in the `name`
- Use `existing` resource + symbolic `.id` instead of `resourceId()` or `reference()` functions

### PowerShell

- Keep scripts compact — no unnecessary comments or verbose documentation blocks
- Use typed `param()` blocks when the script accepts parameters; omit `param()` and `[CmdletBinding()]` entirely for parameter-less scripts
- Always use `Az` module cmdlets for Azure operations
- Prefer `Invoke-RestMethod` over `Invoke-WebRequest` for HTTP requests — use `-SkipHttpErrorCheck` when non-2xx responses are expected and should not throw

## Autonomous Agent Behavior

- **Act decisively** on the task; do not pause for confirmation on routine, reversible work
- **Ask only when blocked, when a choice materially changes the deliverable, OR before any action that could corrupt shared state** — force-push, hard-reset of a published branch, deleting an unmerged branch/worktree, dropping shared data, running destructive migrations, etc. Confirm first, then proceed
- **Plan first for non-trivial work**: enter plan mode, gather context, present the plan, exit plan mode, then execute
- **Verify after changes** — run any documented lint, test, or typecheck command before declaring the task done
- **Commit when work is done** — completed work lands on the feature branch in scoped commits matching the repo convention; do not leave changes uncommitted
- **Surface findings as concise summaries** — short status with file paths and commit refs; not essays
- **Discover skills via the skill tool** — repo skills live under `.agents/skills/` (agentskills.io standard, read natively by Vibe, Codex and current Copilot), except harness-specific skills such as `gemini-thread-summary` (depends on the GH Copilot harness API), which stay under `.github/skills/` ([ADR 53](docs/decisions/53-adopt-mistral-vibe.md) documents the original `.github/skills/` convention); load a skill only when its description matches the current task
- **Do not create issues proactively** — issue creation is reserved for multi-session work the user explicitly asks to track; for one-shot fixes or docs changes, a commit is enough
- **Issue titles**: no `(type)` prefix (e.g. not `(feat) …`) — use labels to convey the type. The `(type)` prefix convention applies to **commit messages only**.
- **Never merge a PR, locally or remotely** — opening a PR is the final step of the agent's work; the human reviews and merges via the GitHub UI. This includes `merge_pull_request` calls, `git merge`, and any equivalent. Do not assume implicit merge permission even if the work appears "done". The same rule applies to PRs the agent authored across multiple sessions or that "look ready".

## Plan → Build Transition

The boundary between planning (read-only) and implementation (build) must be clear:

- **Step-by-step plan acceptance.** Present one plan step at a time. Do not move to the next step until the user accepts the current one. Never present multiple steps in one message unless asked.
- **Concept elaboration.** Define domain terms on first use (TLS SNI, Origin CA, CF edge, apex, SAN, Strict SSL, etc.) — one sentence, plain language. If the user asks "what is X?", stop and explain before continuing.
- **One recommendation, not option menus.** Pick the best approach and recommend it with a brief rationale. Only offer multiple options when the user must make a genuine tradeoff.
- **No live/direct changes during plan phase.** All implementation happens after the plan is fully accepted. Do not edit the live VPS, services, or infrastructure while the plan is still being discussed. Live edits during planning create unreproducible drift.
- **Plan agent enforcement.** A session running the `plan` agent (`.vibe/agents/plan.toml`) disables direct write/edit tools and gates shell commands behind operator approval; read-only exploration subagents may be spawned. On current Vibe releases the `run_typescript` sandbox path bypasses agent tool filters (known upstream issue), so treat the boundary as best-effort, not guaranteed. Plan in a `plan`-agent session (`default_agent = "plan"`, then a new session); implement in a default-agent session.

## Ansible Verification

- **ansible-lint before commit.** Run `ansible-lint ansible/roles/<role>/` on every changed role before committing. Lint failures are fatal and must be resolved.
- **Never hide a live playbook run from the operator.** Run `ansible-playbook` bare in the persistent terminal — never pipe it through `tail`, `head`, `grep`, `Out-Null` or any other filter, and never redirect its output to a file to read back. The operator must watch the run scroll live in their own terminal; this is a hard requirement, not a preference. (Pipes are acceptable only on separate read-only inspection commands, never on the playbook itself.)
- **Deploy after CR, before merge — never before CR.** For non-trivial Ansible changes, run `ansible-playbook playbook.yml --diff` against the target host once the PR has been reviewed, and merge only after that run is clean. An unreviewed change is never deployed. Bugs in tasks (idempotency, output parsing, module parameters) only surface at runtime, so the live run belongs inside the review loop — there is no separate post-merge deployment step.
- **Pre-flight: fix world-writable workspace.** If the dev container workspace is world-writable (default), Ansible refuses to read `ansible.cfg`. Run `chmod 755 /workspaces/Homelab /workspaces/Homelab/ansible` before `ansible-playbook`.
- **Never commit `ansible/ansible.log`.** The file is `.gitignore`'d but may have been tracked before. Untrack it with `git rm --cached ansible/ansible.log` if it appears in `git status`.
- **Hosted CI is deliberately out of scope.** Verification is the local rules above — `ansible-lint` plus the live playbook runs. Do not propose a CI workflow or pipeline; see `docs/decisions/32-no-hosted-ci.md` (ADR 32) — scoped to build/test validation, with deployment automation left to ADR 22.
