# Plan 02 — 3-2-1 Backup Rollout

**Status**: 🧠 Authored 2026-12-22 — pending operator review; no milestone started
**Date**: 2026-12-22

**Workstreams**: [B2 adoption #241](https://github.com/jaroslaw-bagnicki/Homelab/issues/241) ·
[TrueNAS cutover #187](https://github.com/jaroslaw-bagnicki/Homelab/issues/187) ·
[local copy leg #243](https://github.com/jaroslaw-bagnicki/Homelab/issues/243) · Authentik backup
pair — [runbook 59](../runbooks/59-authentik-backup.md) under
[#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) (M7) ·
[fleet backup jobs #244](https://github.com/jaroslaw-bagnicki/Homelab/issues/244) ·
[restic Ansible redo #13](https://github.com/jaroslaw-bagnicki/Homelab/issues/13) ·
[k3s/Longhorn #199](https://github.com/jaroslaw-bagnicki/Homelab/issues/199) ·
[Longhorn NFS target #62](https://github.com/jaroslaw-bagnicki/Homelab/issues/62)
**Decisions**: [ADR 49](../decisions/49-backup-3-2-1-strategy.md) (Accepted) ·
[ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) (Accepted) ·
[ADR 29](../decisions/29-nas-backup-target-beetle-m3-omv.md) (to be superseded by the TrueNAS ADR at
M3) · [ADR 44](../decisions/44-authentik-identity-provider.md) amendment (interim B2 until the
TrueNAS target exists) · [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md) (Proposed — the NAS
identity leg)
**Analysis**: [idea 20](../ideas/20-backup-3-2-1-strategy.md) ·
[idea 17](../ideas/17-truenas-vs-omv-nas-os.md) · [research 10](../research/10-backup-strategy.md) ·
[research 14](../research/14-backup-cost-comparison.md) ·
[research 41](../research/41-machine-identity-kerberos.md)

---

## Why this document

The workstreams below answer one question — *where does each copy of the data live, and in what
order are the legs built?* Each can be built in isolation, but the **order** decides whether the
destructive TrueNAS cutover happens with or without a restore-proven safety net. This plan fixes
the order and names each milestone's exit gate, so an implementation session can enter at any
milestone without re-deriving the dependency graph.

The plan is sequencing only. **Authority stays with the ADRs** — where this document and an ADR
disagree, the ADR wins and this document is corrected.

The rule being rolled out ([ADR 49](../decisions/49-backup-3-2-1-strategy.md)): **3 copies** — live
data on the node, a local copy on the NAS, an off-site copy in Backblaze B2 — on **2 media**, with
**1 off-site**. Today only copy 1 exists: the off-site target is decided
([ADR 50](../decisions/50-backblaze-b2-offsite-backup.md), tracked in #241) but not built, and the
local leg waits for the TrueNAS cutover (#187). **OMV is treated as dead** (operator decision
2026-12-22) — no interim backup leg is built on it.

| Question | Answered by | Milestone |
|---|---|---|
| Where is the off-site copy? | restic → Backblaze B2 (ADR 50) | M1, M2 |
| Where is the local second copy? | TrueNAS on the Beetle (#187) | M3, M4 |
| What is backed up, and by which tool? | the idea 20 map, per workload | M5 |
| Who runs the jobs unattended? | the `restic_backup` Ansible role (#13) | M6 |

## Milestone sequence

| # | Milestone | Owner | Depends on | Exit gate |
|---|---|---|---|---|
| **M0** | Decisions | — | — | ADR 49 + ADR 50 **Accepted** ✅; the TrueNAS ADR **Accepted** (not merely written) before M3's pool destruction |
| **M1** | **Off-site foundation (B2)** — account, bucket, keys, Key Vault secrets; Azure Blob POC retired ✅ executed 2026-12-27 | [#241](https://github.com/jaroslaw-bagnicki/Homelab/issues/241) | — | `restic init` + backup + restore proven from a LAN workstation — gate section in [runbook 59](../runbooks/59-authentik-backup.md) §1 (moved from runbook 58 per operator decision); records in [runbook 58](../runbooks/58-b2-offsite-foundation.md) |
| **M2** | **First protected workload — the Authentik pair** — PostgreSQL dump + `AUTHENTIK_SECRET_KEY` | [runbook 59](../runbooks/59-authentik-backup.md) (#226 M7) | M1 | restore rehearsal + rebuild gate proven; RTO recorded |
| **M3** | **TrueNAS cutover** — #187 rescoped (identity leg, OMV-dead, RAM) | [#187](https://github.com/jaroslaw-bagnicki/Homelab/issues/187) | M1–M2 + Accepted TrueNAS ADR + resolved rollback/identity decisions | ZFS mirror on the Beetle; consumers re-pointed over Kerberos SMB (ADR 56) or an explicit ADR 34 exception row — NFS `krb5p` needs its own accepted identity decision (ADR 56 leaves NFS withdrawn) |
| **M4** | **Local copy leg (copy 2) on TrueNAS** — restic local repo + `vzdump` datastore | [#243](https://github.com/jaroslaw-bagnicki/Homelab/issues/243) | M3 | a `vzdump` of a pve guest lands on `nas`; file-level restic restore from the NAS proven |
| **M5** | **Fleet backup jobs** — per-node configs, guests, workloads | [#244](https://github.com/jaroslaw-bagnicki/Homelab/issues/244) (umbrella; per-workload issues split off as jobs start) | M4 | every in-scope node + workload in [workloads.md](../workloads.md) has a scheduled job with a proven restore (VictoriaLogs excluded per #123; 🪦 retired workloads excluded) |
| **M6** | **Automation** — #13 rescoped to NAS + B2 | [#13](https://github.com/jaroslaw-bagnicki/Homelab/issues/13) | M5 | a newly enrolled node gets backup coverage from the playbook alone |
| **M7** | **Deferred consumers** — Longhorn, PBS evaluation | [#199](https://github.com/jaroslaw-bagnicki/Homelab/issues/199) · [#62](https://github.com/jaroslaw-bagnicki/Homelab/issues/62) | k3s unhelds | Longhorn backup target on the NAS → B2 |

## M0 — Decisions

[ADR 49](../decisions/49-backup-3-2-1-strategy.md) (3-2-1) and
[ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) (B2 off-site) are **Accepted** — the
direction is settled; what was missing is execution tracking, now
[#241](https://github.com/jaroslaw-bagnicki/Homelab/issues/241). The TrueNAS ADR (superseding ADR
29's OS choice) is written when #187 starts, per the research-settles/ADR-owns pattern, and must be
**Accepted** — with the rollback and identity decisions resolved — before M3's pool destruction. The
open decisions below are **parked** — the operator takes them when able; each names the milestone it
blocks.

## M1 — Off-site foundation (B2) (#241) ✅ executed 2026-12-27

Execution records: [runbook 58](../runbooks/58-b2-offsite-foundation.md) · gate proof:
[runbook 59](../runbooks/59-authentik-backup.md) §1 (section moved there per operator decision).

- **Operator-only first step**: create the Backblaze account (console signup + billing).
- Bucket in EU-Central (Frankfurt) with Object Lock **compliance mode, 30-day default
  retention** (ADR 50 amendment 2026-12-27 — governance dropped, operator decision);
  concrete name/endpoint in
  [runbook 58](../runbooks/58-b2-offsite-foundation.md) — bucket names are transient,
  runbooks only.
- Bucket-scoped application key, least privilege, **no `bypassGovernance`** (that stays with
  the offline master key; its custody is the real ransomware guard) — exact capability list
  in [runbook 58](../runbooks/58-b2-offsite-foundation.md) §3 (execution-time detail,
  runbooks only).
- Secrets in Azure Key Vault `homelab-bysxdb-kv`: the B2 S3 credentials + the restic repo key —
  looked up at execution, never printed.
- **Retire the Azure Blob POC** per [runbook 58](../runbooks/58-b2-offsite-foundation.md)
  §4–§5 — **executed 2026-12-27**: existing backup files migrated to B2 as a plain folder copy
  (operator decision) and SHA256-verified, then storage account `homelabcloud5` decommissioned
  (containers, orphaned RBAC assignment, account deleted — each on explicit operator confirm).
  OpenCode path: marked retired — runbook 15 / ADR 17 dormant, OpenCode moving to K3s
  (separate effort).
- Exit gate: `restic init` + a backup + a restore proven from a LAN workstation — **passed
  2026-12-27**; the gate section moved to
  [runbook 59](../runbooks/59-authentik-backup.md) §1 (operator decision), repo path generic
  (`gate/` prefix in the script; the executed run used the `authentik/` prefix — see its
  execution record).

## M2 — First protected workload — the Authentik pair (runbook 59, #226 M7)

- The pair is **PostgreSQL dump + `AUTHENTIK_SECRET_KEY`** — MFA secrets and encrypted fields are
  unreadable without the key (ADR 44 item 7).
- Interim target restic → B2 (ADR 44 amendment 2026-12-20) until the TrueNAS target exists; the
  re-point lands at M4.
- Repository: **fresh B2 bucket** for runbook 59 (operator decision 2026-12-27) — `restic init`
  runs there at M2 execution, not a reuse of the M1 bucket's repos. The gate repo is generic
  (`gate/` prefix, runbook 59 §1); the Authentik repo setup lives in runbook 59 §2.
- The gate is the **restore rehearsal + rebuild gate** (ADR 44 item 11): stand a throwaway stack
  from the repo + the restored pair, prove a login works, record the RTO.
- Why this workload first: runbook 59 is authored, it is #226's M7 consumer, and it proves the M1
  mechanics end-to-end (backup → restore → rebuild) before any fleet-wide rollout.

## M3 — TrueNAS cutover (#187, rescoped 2026-12-22)

- **Rescope 1 — identity leg.** #187's step 5 (join realm `IPA.INTERNAL`) is stale after
  [ADR 55](../decisions/55-withdraw-freeipa-domain.md) withdrew FreeIPA; the leg becomes ADR 56's
  bare MIT KDC ([plan 01](01-identity-and-access-stack.md) milestone 6), or an interim plain share
  needs an [ADR 34](../decisions/34-lan-tls-only.md) exception row. Deferred decision.
- **Rescope 2 — OMV is dead** (operator decision 2026-12-22): no interim backup leg is built on
  OMV; the `md0` working-set disposition (stage as rollback per #187 step 1, or abandon) is a
  deferred decision.
- RAM 8 → 16 GB precedes the cutover (TrueNAS documented floor).
- The mdadm → ZFS re-pool is **destructive**. The B2 copies from M1/M2 protect the **backup
  streams only** — they do not cover the Beetle's `md0` working set. The `md0` disposition
  (deferred decision, below) must be resolved — a separately staged and verified copy, or an
  explicit declaration that the working set is disposable — **before** the pool is destroyed.
- Exit gate: ZFS mirror on the Beetle; `nas.internal` via the `edge` Caddy; consumers re-pointed
  over Kerberos SMB (ADR 56) or an explicit ADR 34 exception row — NFS `krb5p` needs its own
  accepted identity decision (ADR 56 explicitly leaves NFS withdrawn); same-ID NFS storage on
  pve1/pve2 per #187.

## M4 — Local copy leg (copy 2) on TrueNAS

- Copy 2 is built **once, on the final appliance** — no interim OMV investment.
- restic local repo on a TrueNAS dataset (the SMB/NFS landing-zone pattern of
  [ADR 29](../decisions/29-nas-backup-target-beetle-m3-omv.md)) + a `vzdump` datastore on
  pve1/pve2 pointing at the NAS NFS export.
- Backup jobs write to the NAS target; the NAS replicates off-site to B2 per the ADR 49
  amendment (TrueNAS as B2's only steady-state client); runbook 59's re-point follow-up lands
  here.
- Owner issue: [#243](https://github.com/jaroslaw-bagnicki/Homelab/issues/243).
- Exit gate: a `vzdump` of a pve guest lands on `nas`; a file-level restic restore from the NAS is
  proven.

## M5 — Fleet backup jobs

- Per-node `/etc` + host configs (restic → NAS; NAS → B2 per the ADR 49 amendment); Proxmox
  guests (`vzdump` → NAS, then NAS → B2 per idea 20); workloads: OpenCode, Zot, step-ca, Home
  Assistant VM 210 + LXC 211/212 (`vzdump`).
- **step-ca is flagged**: the intermediate key is TPM-bound — its backup/restore shape is a
  deferred decision (ADR 38/41 amendment or explicit acceptance).
- **VictoriaLogs is deliberately out of scope** (#123 — 30-day retention; logs are not backed up).
- Owner issue: [#244](https://github.com/jaroslaw-bagnicki/Homelab/issues/244) (umbrella); per-workload issues split off as each job starts.
- Exit gate: every in-scope node + workload in [workloads.md](../workloads.md) has a scheduled job
  with a proven restore (VictoriaLogs excluded per #123; 🪦 retired workloads excluded).

## M6 — Automation (#13, rescoped)

- #13's body still argues from ADR 02's Azure Blob era; rescoped 2026-12-22 to target **B2's S3
  endpoint + the NAS local repo**, credentials from Key Vault, systemd timers — the restore
  chicken-and-egg handling is unchanged.
- Exit gate: a newly enrolled node gets backup coverage from the playbook alone.

## M7 — Deferred consumers

- **Longhorn** (#199/#62) — Held until the k3s migration unhelds; backup target = NFS export on
  `nas`, then to B2.
- **PBS vs `vzdump` + restic** for Proxmox guests — research 41 stays as analysis; deferred
  decision.

## Ordering rationale

**Why off-site first.** No hardware dependency, the cheapest milestone, and the earliest proof
that restic → B2 works end-to-end — the backup streams must be restore-proven before the TrueNAS
cutover starts (the `md0` working set itself is covered by its own deferred disposition decision,
not by these copies).

**Why TrueNAS before the local leg.** Copy 2 is built once, on the final appliance (operator
decision 2026-12-22: OMV is dead). Building it on OMV first would be work thrown away at the
cutover.

**Why the Authentik pair is the first workload.** Runbook 59 is authored and it is #226's M7
consumer; it proves the M1 mechanics end-to-end — backup, restore rehearsal, rebuild gate — before
any fleet-wide rollout.

**Why automation last.** Automate only what has been proven manually once — the same principle
[plan 01](01-identity-and-access-stack.md) applies to identity.

## Deferred decisions

Parked 2026-12-22 — the operator takes them when able; each names the milestone it blocks.

| Decision | Blocks | Note |
|---|---|---|
| Repo topology | — | **Settled 2026-12-22** by the ADR 49 amendment: steady state TrueNAS is B2's only client (workloads → NAS → B2), emergency direct-B2 bypass preserved; concrete repo paths live in runbooks |
| `md0` working set — stage as rollback or abandon | M3 | #187 step 1; OMV treated as dead, data disposition undecided |
| #187 identity leg after the FreeIPA withdrawal | M3 | SMB: ADR 56 MIT KDC (plan 01 milestone 6) vs interim plain share needing an ADR 34 exception row; NFS `krb5p` stays withdrawn per ADR 56 — needs its own accepted decision |
| step-ca backup shape (TPM-bound intermediate) | M5 | needs an ADR 38/41 amendment or explicit acceptance |
| PBS vs `vzdump` + restic for Proxmox guests | M5, M7 | research 41 stays as analysis |
| Two Opencode POC snapshots disposable | M1 | the Blob retirement is destructive; operator confirms at execution |
| OpenCode session-data backup path (`opencode-backups` container, runbook 15 / ADR 17) | M1 (execution) | snapshots declared disposable 2026-12-22 (OpenCode re-provisioned as v2); account retirement is an execution-time operator confirm — re-point to B2 first if the path is still in use, else mark runbook 15 / ADR 17 retired |

## Documentation rules for every milestone

- A `docs/overview.md` "What's Next" row is added when a milestone **starts** and removed by the PR
  that **completes** it.
- A `CHANGELOG.md` entry lands with each completed milestone, linking its runbook.
- A runbook per milestone where operational steps exist (runbook 59 for M2; the #187 cutover
  runbook for M3).
- ADR amendments where reality diverges: ADR 29 superseded by the TrueNAS ADR at M3; the ADR 44
  amendment re-point at M4; ADR 02's retirement confirmed at M1.
