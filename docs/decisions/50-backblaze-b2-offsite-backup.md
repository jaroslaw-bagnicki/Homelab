# Backblaze B2 as the Off-Site Cloud Backup Target (the "1 off-site" of 3‑2‑1)

**Date:** 2026-11-11  
**Status:** Accepted  
**Supersedes:** [ADR 02](02-backup-strategy-restic-blob.md) — off-site target only (Azure Blob → Backblaze B2)  
**Strategy:** [ADR 49](49-backup-3-2-1-strategy.md) (the 3-2-1 rule this vendor choice serves)  
**Rewrite:** 2026-12-22 — scoped to the high-level decision (operator decision). Implementation detail (endpoints, key capabilities, secret names, pricing figures, migration commands) moved to the M1 runbook and [plan 02](../plans/02-backup-3-2-1-rollout.md); the retention line removed — retention policy is owned by ADR 49 / ADR 02, not by this vendor choice.  
**Amended:** 2026-12-27 — Object Lock mode (governance/compliance) is not a decision requirement; the M1 bucket runs compliance mode with a 30-day default retention, accepted (operator: mode distinction negligible for this homelab). See the amendment at the end.

---

## Context

[ADR 49](49-backup-3-2-1-strategy.md) adopts the 3-2-1 rule; the off-site leg needs a vendor. [ADR 02](02-backup-strategy-restic-blob.md) (2026-05) chose Azure Blob when the lab had no local backup target. The operator asked specifically about Backblaze B2 ([idea 20](../ideas/20-backup-3-2-1-strategy.md)); the cost comparison behind the choice is in [research 14](../research/14-backup-cost-comparison.md).

## Decision

Adopt **Backblaze B2** as the lab's off-site backup target, in an **EU region**, with **Object Lock enabled** so the off-site copy is ransomware-resistant. Credentials are **bucket-scoped, without governance-bypass capability**; the master key is held **offline** — its custody is the real ransomware guard. The toolchain is unchanged: restic reaches B2 through its S3-compatible API, and restic's client-side encryption means B2 never sees plaintext.

## Consequences

- The off-site copy sits under EU jurisdiction.
- ADR 02's Azure Blob repo is migrated, then retired; Blob is no longer a backup target.
- Credentials and repo keys live in Azure Key Vault; the DR runbook documents B2 console access separately from Azure.
- Copy topology (TrueNAS as B2's only client, emergency bypass) is owned by [ADR 49's 2026-12-22 amendment](49-backup-3-2-1-strategy.md); bucket layout, endpoints, key capabilities and secret names live in the M1 runbook and [plan 02](../plans/02-backup-3-2-1-rollout.md).

### Alternatives Considered

- **Keep Azure Blob (status quo)** — rejected on cost and data residency, not on function (research 14).
- **Azure Backup / MARS** — the per-instance fee alone exceeds the whole B2 bill (research 14).
- **Two off-site clouds** — doubles cost and credential surface at lab scale; revisit above ~1 TB dataset.
- **Wasabi / other S3 clouds** — minimum storage-duration fees; B2 has no minimums, which suits churning snapshots.

### Amendment — 2026-12-27 — Object Lock mode not decision-level

Operator decision during #241 M1 execution: the governance/compliance mode distinction is
negligible for this homelab and is **not a requirement of this ADR**. The M1 bucket runs
**compliance mode** with a 30-day default retention (API read 2026-12-27) — accepted.
Stated once, for the record: under compliance no one, including the offline master key,
can delete locked objects before retention expiry; reads (emergency restore) are
unaffected. The scoped-key layer (no `bypassGovernance`) is unchanged and remains the
day-to-day ransomware guard.
