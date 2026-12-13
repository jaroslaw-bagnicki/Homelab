<!--
Title: state what the change delivers. No (type) prefix — that belongs to commit messages.
This PR is squash-merged, so this body becomes the permanent commit message. Write it to stand alone.
Link the issue this PR serves, in the body, every time:
- `Part of #NNN` — advances the issue, does not close it.
- `Closes #NNN` — merging closes it. A bare `#NNN` only links.
- `No issue — <reason>` — a dependency bump, a one-off doc fix, or anything else that serves none.
Delete this comment block and the guidance comments below before opening the PR.
-->

<!-- Optional: one short paragraph framing what this delivers and where it leaves the system — live, half-applied, or waiting on a follow-up. Most PRs start straight at the next heading. -->

## Changes

<!--
One bullet per change, grouped by area. Open the bullet with what it touches — a `path`, role or runbook — and bold the name when a reviewer would skim for it.
Add `###` sub-headings only when the change spans independent areas.
Use a table when the change is enumerated per layer, host or service.
Name the artefacts this ships — ADR, runbook, CHANGELOG entry — so the PR is self-contained.
When one topic needs weight, give it its own `##` section between these two — review-remark fixes, a verification table.
-->

- **`path/to/file`** — what changed, and why.
- `ansible/roles/<role>` — what changed, and why.

## Notes

<!--
Only what the diff cannot show — bullets, lead-in bolded. Keep the notes that apply, delete the rest.
-->

- **Verified:** the command and what it returned (`ansible-lint`, `--syntax-check`, `caddy validate`); name any failure confirmed pre-existing and how you confirmed it.
- **Review remarks:** the commit SHA and what each fix changed.
- **Renumbered / re-scoped:** ADR, runbook or PR number moves, and every cross-reference updated with them.
- **After merge:** the playbook runs needed, ordering against other open PRs, and any live state that is currently half-applied.
- **Out of scope:** the gap this PR knowingly leaves, and why it needs a decision rather than a guess.
