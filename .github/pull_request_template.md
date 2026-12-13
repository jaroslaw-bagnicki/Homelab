<!--
Title: state what the change delivers. No (type) prefix — that belongs to commit messages.
This PR is squash-merged, so this body becomes the permanent commit message. Write it to stand alone.
Delete this comment block and the guidance comments below before opening the PR.
-->

<!-- One short paragraph: what this delivers, what it deliberately does not, and where it leaves the system — live, half-applied, or waiting on a follow-up. Skip it for a single-file change. -->

## Changes

<!--
Group by area and add `###` sub-headings once there are more than about five bullets.
Lead each bullet with the file, role, runbook or ADR in bold, then what changed and why this shape.
Use a table when the change is enumerated per layer, host or service.
Name the artefacts this ships — ADR, runbook, CHANGELOG entry — so the PR is self-contained.
-->

- **`path/to/file`** — what changed, and why.
- **`ansible/roles/<role>`** — what changed, and why.

## Notes

<!--
Only what the diff cannot show. Keep the notes that apply, delete the rest.
Bold the lead-in — a reviewer skims these.
-->

- **Verified:** the command and what it returned (`ansible-lint`, `--syntax-check`, `caddy validate`); name any failure confirmed pre-existing and how you confirmed it.
- **Review remarks:** the commit SHA and what each fix changed.
- **Renumbered / re-scoped:** ADR, runbook or PR number moves, and every cross-reference updated with them.
- **After merge:** the playbook runs needed, ordering against other open PRs, and any live state that is currently half-applied.
- **Out of scope:** the gap this PR knowingly leaves, and why it needs a decision rather than a guess.
