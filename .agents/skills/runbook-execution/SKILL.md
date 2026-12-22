---
name: runbook-execution
description: >-
  Executing any docs/runbooks/NN-*.md runbook in the Homelab repo under the
  operator's step-by-step supervision. Defines the binding execution process:
  one step at a time with a stop-and-prompt after each, detection before
  destruction, execution records in the runbook's specified location committed
  and pushed after every step, executed steps marked done with the ✅ emoji,
  and GitHub writes only on explicit operator request.
  USE FOR: executing a runbook, continuing a paused runbook execution,
  operator confirms the next runbook step, recording execution evidence,
  closing runbook trackers.
  DO NOT USE FOR: authoring a new runbook, plain documentation edits,
  Ansible playbook development, ADR work (use adr-authoring).
when:
  - user asks to execute a runbook (e.g. "execute runbook 52")
  - user confirms continuation to the next runbook step
  - user asks to document or record a runbook execution step
  - resuming a session in the middle of a runbook execution
---

# Runbook execution

Binding process for executing any runbook under `docs/runbooks/`.
**AGENTS.md remains the authority** for git, GitHub, and Ansible rules — this
skill must never contradict it; where they overlap, AGENTS.md wins.

1. **One step at a time.** Execute exactly one runbook section, then stop.
   Never continue to the next section on your own initiative.
2. **Report, then prompt.** After each step, summarize that step's output to
   the operator and explicitly prompt for continuation ("Next: §N awaits your
   confirmation"). Wait for the operator's go before proceeding.
3. **Detect first, confirm before destroying.** Run the runbook's read-only
   detection checks before any change. Every destructive step (delete,
   destroy, purge) requires the operator's explicit confirmation immediately
   before execution, with each artifact confirmed to exist first.
4. **Document each step, immediately after execution.** Record what was done,
   deviations from the runbook's expectations, and evidence in the location and
   format the runbook itself specifies (e.g. runbook 48's consolidated
   `## Execution record` at the bottom). When the runbook specifies no
   location, default to a `> **Execution record — <date>**` blockquote under
   that step's section. **Mark the step done with the ✅ emoji** in the same
   commit: replace the step's status marker (e.g. ⏸) in its section header
   with ✅ and tick its checklist checkboxes — an executed step never keeps a
   pending marker. Commit and push after each step so the record is
   visible; a missing documentation update is a failure, not an oversight.
5. **Work on a feature branch, visibly checked out.** Never on `main` — per
   the AGENTS.md worktree workflow, or in the primary checkout when the
   operator explicitly demands it. The operator must see the branch checked
   out in their editor.
6. **GitHub writes only on explicit operator request.** Issue comments, PR
   creation, review replies — nothing without the operator's say-so. The
   operator may additionally ask for documentation as a comment under the
   tracking GH issue.
7. **Live commands stay visible; the agent verifies.** Run commands bare in
   the persistent terminal so the operator watches (AGENTS.md), or hand them
   to the operator when they prefer to run destructive steps themselves —
   always after the point-3 confirmation. The agent verifies results from its
   side with read-only checks and logs.
8. **Verification discipline.** Lint changed roles before commit; never
   parallel-edit the same file; update state docs in the same change as the
   teardown; keep `ansible/ansible.log` untracked.

When the runbook's verification checklist is fully checked and the operator
asks, close the tracking issue with a summary comment.
