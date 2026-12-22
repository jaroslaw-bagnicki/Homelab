---
name: repo-analytics
description: >-
  Produce point-in-time delivery analytics decks for the Homelab repo — PR flow
  and PR-size moving averages, issue-tracker maturity (time-to-close, backlog
  aging, staleness, label hygiene) — as self-contained dark-theme HTML reports
  in docs/reports/ plus index rows in docs/reports/README.md, generated from
  live GitHub API data. USE FOR: "analyze PR distribution over time", "issue
  maturity", "backlog health", "delivery cadence", "moving average PR size",
  "refresh/repeat the analytics decks". DO NOT USE FOR: repo quality or process
  assessments (use quality-assessment), one-off doc edits, or applying the
  findings the decks surface (recommend only).
when:
  - user asks for PR, issue, or delivery analytics or cadence reports
  - user asks to refresh or repeat the docs/reports analytics decks
  - user asks about backlog health, time-to-close, staleness, or PR size trends
---

# Repo analytics decks

AGENTS.md remains the authority for git and GitHub rules — this skill must
never contradict it; where they overlap, AGENTS.md wins.

You produce **point-in-time delivery analytics** for `jaroslaw-bagnicki/Homelab`:
how PRs flow and how large they are, and how mature the issue tracker is. The
output is a **self-contained HTML deck** (dark theme, inline SVG charts, **no
external dependencies — it must render offline**) saved to `docs/reports/`,
plus index rows in `docs/reports/README.md`. When producing both a PR deck and
an issue deck, cross-link them in each footer.

Reports are snapshots, not policy: state the snapshot date in the deck header
and footer, and anchor every age/staleness calculation to it.

## Step 1 — Collect the data (GitHub MCP tools, read-only)

Repo: `jaroslaw-bagnicki/Homelab`. Always use the GitHub MCP tools — never the
`gh` CLI. Record the snapshot timestamp first (`new Date().toISOString()`).

**Pull requests**

1. `list_pull_requests` with `state: "all"`, `sort: "created"`, `direction:
   "asc"`, `perPage: 100`, paginating until a short page. The response is
   wrapped: the array lives under `result`.
2. **The list endpoint does not return `additions`/`deletions`/`changed_files`**
   (the `fields` filter drops them too). Fetch sizes per PR with
   `pull_request_read` `method: "get"`, which returns `additions`, `deletions`,
   `changed_files` (also wrapped under `result`).

**Issues**

1. `list_issues` with cursor pagination (`pageInfo.endCursor` → `after`,
   continue while `pageInfo.hasNextPage`), `perPage: 100`, `orderBy:
   "CREATED_AT"`. This endpoint returns issues only (PRs excluded). Response
   shape: `{ result: { issues: [...], pageInfo: {...} } }` (or top-level
   `issues`/`pageInfo`).
2. **`closed_at` and `state_reason` are not in the list response.** Fetch them
   per closed issue with `issue_read` `method: "get"` — the payload nests
   under `result.issue` (`issue.closed_at`, `issue.state_reason`).

**Batching gotchas (learned the hard way):** sandboxed program runs have a ~60 s
budget, so fetch per-item details in chunks of ~40–50 calls per run at
concurrency ≤ 6 (higher concurrency caused failures); collect `ERR` results and
retry them in the next chunk. `setTimeout` with a non-zero delay is unsupported
in the sandbox. Save the raw per-item datasets as JSON (scratchpad or temp
directory) so the analysis is reproducible without refetching.

## Step 2 — Compute the metrics

**PR deck** (size = additions + deletions, per PR):

- Monthly created vs merged counts; merge rate (merged / closed).
- Size stats over merged PRs: mean, median, min, max, p90; changed-files stats.
- **Moving averages of size** — MA-5 / MA-10 (optionally MA-20) over merged PRs
  ordered by merge date, plus a 30-day trailing calendar average; report the
  value at each month end.
- Weekly merge cadence (ISO weeks): merges per active week, max in a week.
- Top-10 largest merged PRs (number, size, files, date).

**Issue deck:**

- Monthly created vs closed, and **backlog at each month end** (created on or
  before the month AND not closed on or before it) — the headline chart.
- Closure rate; `state_reason` split (completed vs not_planned).
- **Time-to-close** = `closed_at − created_at`: mean, median, and buckets
  (<1 day, 1–7 days, 1–4 weeks, >4 weeks); slowest closes.
- **Open-issue age** = snapshot − `created_at`, and **staleness** = snapshot −
  `updated_at`: mean/median, age buckets (<1 week, 1–4 weeks, 1–3 months,
  >3 months), counts stale >30/60/90 days; oldest open issues table (number,
  age, stale days, comments, title).
- Label counts (all issues vs still open), unlabeled count, zero-comment counts,
  most-discussed issues.

**Interpretation guidance for takeaways:** compare PR merge rate against issue
closure rate (issues are the idea parking lot, PRs the execution vehicle); look
for a monotonically growing backlog; distinguish fast clean closures from a
dormant stale tail (bimodal maturity); flag open issues that look superseded by
later ADRs/decisions but were never closed. State outcomes, not configuration.

## Step 3 — Generate the deck

- One self-contained `.html` file per deck: inline CSS (use the shared
  stylesheet `deck.css` in this skill directory for visual consistency with
  previous decks) and **inline SVG charts** generated by a script (Python is
  available; `jq` is not on this machine's Git Bash). No CDN, no Chart.js, no
  web fonts — the file must render offline.
- Standard sections: header (title + repo + date range + snapshot date), stat
  cards grid, numbered chart cards each with a one-line description, a
  takeaways panel (3–5 bullets), footer (data source + metric definitions +
  snapshot date + companion-deck link).
- Chart palette: cyan `#22d3ee`, violet `#a78bfa`, amber `#fbbf24`, pink
  `#f472b6` on `#0b1120` background; gridlines `#1e2d4d`.
- Verify the generated file (size, that cross-reference replacements actually
  landed) before committing.

## Step 4 — Save to the repo

Follow the AGENTS.md worktree workflow exactly: feature branch in a worktree
branched from a fresh `origin/main` (never touch a primary checkout that is
mid-merge on another branch — branch from `origin/main` in a separate
worktree instead), commit, push, stop. Open a PR only on explicit user request.

- File naming: `docs/reports/YYMMDD-<slug>.html` (today's date), e.g.
  `261222-pr-analytics.html`, `261222-issue-tracker-analytics.html`.
- Index: add one row per deck at the **top** of the table in
  `docs/reports/README.md` (newest first):

  ```markdown
  | YYYY-MM-DD | [Deck title](YYMMDD-slug.html) | <one-line headline> |
  ```

- Commit message: `(docs) <description>`. **No `CHANGELOG.md` entry** — report
  bookkeeping is explicitly excluded. Do not create or edit GitHub issues.
- Repo write set: the deck file(s) + `docs/reports/README.md` rows only. Raw
  JSON datasets stay out of the repo (scratchpad/temp).
