# Backblaze B2 off-site foundation (plan 02 M1, #241)

> ⚠ **Status: partially executed 2026-12-27 — §1–§2 done in the operator's console;
> §3–§10 ⏸ pending, executed one section at a time with operator confirmation.**
> Authored 2026-12-27, recording work that began in chat before this runbook existed.
> Decisions: [ADR 49](../decisions/49-backup-3-2-1-strategy.md) (+ 2026-12-22 amendment) ·
> [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) (rewritten 2026-12-22) ·
> [ADR 02](../decisions/02-backup-strategy-restic-blob.md) (retention amendment 2026-12-22) ·
> [plan 02](../plans/02-backup-3-2-1-rollout.md) M1 ·
> [#241](https://github.com/jaroslaw-bagnicki/Homelab/issues/241).
>
> **Scope.** This runbook covers #241's M1 scope per plan 02 (the sequencing authority).
> Issue #241 item 5 ("execute runbook 59") belongs to **M2 (#247)** and is out of scope
> here — blocked until the §7 exit gate passes.

## What

[plan 02](../plans/02-backup-3-2-1-rollout.md) is the sequencing plan for the lab's 3-2-1
backup rule ([ADR 49](../decisions/49-backup-3-2-1-strategy.md)): three copies of the data —
live on the node, a local copy on the NAS, an off-site copy in Backblaze B2
([ADR 50](../decisions/50-backblaze-b2-offsite-backup.md)) — rolled out in a fixed milestone
order, so the destructive TrueNAS cutover (M3) never starts without a restore-proven
off-site safety net. Each milestone names an exit gate; later milestones stay blocked until
earlier gates pass.

This runbook executes **M1 — the off-site foundation**, the first milestone: no hardware
dependency, and the cheapest end-to-end proof that restic → B2 works before anything
destructive begins. M1 delivers the B2 account and bucket with Object Lock, a least-privilege
application key, secrets in Key Vault, restic installed on a LAN workstation, and a repo
with backup + restore proven from that workstation — the exit gate. M2 (the Authentik pair,
runbook 59) stays blocked until the gate passes. The Azure Blob POC is retired within M1
(§8, destructive).

## 1. Backblaze account ✅ done 2026-12-27

**Business requirement:** the off-site copy needs a Backblaze B2 account. Signup + billing
are **operator-only console actions** — credentials are never shared in chat — and this
gates everything below.

> **Execution record — 2026-12-27:** account created in the B2 console by the operator
> (login `jarek`). Billing/payment-method confirmation still outstanding (checklist).

## 2. Bucket creation ✅ done 2026-12-27

**Business requirement:** copy 3 of the 3-2-1 rule needs a dedicated B2 bucket in an **EU
region** (ADR 50 — EU jurisdiction), **Private**, with **Object Lock** for ransomware
resistance, and **no lifecycle rules** (nothing may auto-delete). B2 bucket names are
globally unique across all customers and transient — the concrete name lives only in this
runbook, not in ADRs, plans, or the issue.

> **Execution record — 2026-12-27:** bucket `homelab-restic-bysxdb` created in the console —
> the name `homelab-restic` was globally taken, so the `bysxdb` suffix follows the Key Vault
> convention. ID `42e35b5a6181b274ac2b031c`, endpoint `s3.eu-central-003.backblazeb2.com`
> (EU-Central, Frankfurt), Private, empty (0 files), lifecycle "Keep all versions", SSE-B2
> encryption on (Backblaze-managed; the operator-owned-key layer is restic's client-side
> encryption, ADR 49 amendment). Object Lock was enabled after creation (B2 allows
> post-creation enablement) — mode/retention verification is §3.

## 3. Object Lock configuration ⏸

**Required:** mode **Governance**, default retention **30 days**. **Current:** enabled,
mode and retention unverified.

Operator: bucket → Object Lock panel; confirm here before continuing. If the mode is
Compliance, stop — it cannot be relaxed; the bucket is empty so a recreate is cheap, but it
is destructive and needs your explicit confirm.

## 4. Delete the over-privileged key ⏸ destructive — explicit confirm immediately before

**Current fact:** key `homelab-restic-bysxdb-backup` (keyID `00323ba1124cb3c0000000001`)
exists — the console "Read and Write" preset granted `bypassGovernance` and near-full
capabilities. Never used; its secret was saved in the operator's Bitwarden.

Operator: console → Application Keys → delete that keyID (verify the ID matches first),
then remove the Bitwarden entry.

## 5. Create the scoped key via the B2 CLI ⏸

Script below — reviewed with you before execution; you run it on the workstation.
Requires Python + `pip install b2` (official Backblaze CLI) and Az PowerShell
(`Connect-AzAccount` done beforehand). Capability list confirmed at execution:

- the master key is entered at the **CLI's own masked prompt** (`b2 authorize-account`
  with no arguments prompts) — never in env vars, command arguments, files, or chat;
- `b2 create-key --bucket` restricts the key to `homelab-restic-bysxdb`, capabilities
  exactly: `readBuckets`, `listFiles`, `readFiles`, `writeFiles`, `deleteFiles` — no
  `bypassGovernance`, no `write*Retentions`/`write*LegalHolds`, no `writeBuckets`, no
  `shareFiles`;
- the `--json` output is **captured into a variable, never displayed**, and the resulting
  keyID + application key are written **directly into Key Vault** (§6) via Az PowerShell —
  secrets path is prompt → variable → Key Vault only, never chat/files/commits.

```powershell
# §5 — create the bucket-scoped B2 key via the official B2 CLI, store it in Key Vault.
# Run on the operator workstation. The CLI prompts for the master key with masked input —
# no credentials in env vars, arguments, files, or chat. Requires: pip install b2,
# Az PowerShell (Connect-AzAccount done beforehand).
$VaultName  = 'homelab-bysxdb-kv'
$BucketName = 'homelab-restic-bysxdb'

# 1. authorize — the CLI prompts for keyID + application key (masked input)
b2 authorize-account

# 2. create the scoped key; --json output is captured into a variable, never displayed
$key = b2 create-key --bucket $BucketName "${BucketName}-backup" `
  'readBuckets,listFiles,readFiles,writeFiles,deleteFiles' --json | ConvertFrom-Json

# 3. straight into Key Vault — the application key is never printed
Set-AzKeyVaultSecret -VaultName $VaultName -Name "b2-${BucketName}-key-id" `
  -SecretValue (ConvertTo-SecureString $key.keyId -AsPlainText -Force)
Set-AzKeyVaultSecret -VaultName $VaultName -Name "b2-${BucketName}-application-key" `
  -SecretValue (ConvertTo-SecureString $key.applicationKey -AsPlainText -Force)
```

Capability mapping (Backblaze S3-compatible API docs): ListObjectsV2→`listFiles`,
GetObject→`readFiles`, PutObject→`writeFiles`, DeleteObject→`deleteFiles` (needed for
`forget --prune`), bucket checks→`readBuckets`.

## 6. Secrets in Key Vault `homelab-bysxdb-kv` ⏸

Az PowerShell only (`az` CLI banned in this repo). Secret names **derive from the bucket
name** (set once as `$BucketName` in §5 — a bucket rename changes one line, everything
follows): `b2-<bucket>-key-id`, `b2-<bucket>-application-key`, plus the restic repo
password (**operator-generated**, `restic-<bucket>-repo-key`).
Never printed, never committed; looked up at execution time only.

Master key custody: you keep the master application key secret offline (safe / password
manager), never on a machine that runs backups. Do not use "Generate New Master Application
Key" in the console — it cancels the existing master key.

## 7. Install restic + prove the repo — EXIT GATE ⏸

restic has never been used in the homelab, so install it first on the LAN workstation
(official binary from restic.net / github.com/restic/restic/releases for Windows x64, or
via WSL; verify with `restic version`). This also satisfies runbook 59's "restic installed"
precondition for M2.

Then, from that workstation, credentials looked up from Key Vault at execution time (never
printed):

```sh
export RESTIC_REPOSITORY="s3:s3.eu-central-003.backblazeb2.com/homelab-restic-bysxdb/authentik"
restic init
restic backup <test payload with known content> --tag m1-gate
restic restore latest --target <restore dir>
# verify the restored files match the payload byte-for-byte
restic snapshots
```

Retention per ADR 02 amendment: `restic forget --keep-daily 30 --keep-monthly 12`. Object
Lock note: pruned packs are not reclaimable by B2 for up to 30 days after prune.

**Gate passes when init + backup + restore (with content verification) all succeed from the
LAN workstation.** M2 (#247) unblocks; runbook 59's `restic init` becomes a no-op (its
idempotent guard).

## 8. Azure Blob POC retirement ⏸ DESTRUCTIVE — explicit confirm per artifact

Detect first (runbook 53 pattern: list-first, Az PowerShell only, never print values).
**List every container on `homelabcloud5`** — known ones: `backups` and `opencode-backups`
(runbook 15's OpenCode path). Each container is handled individually, with its own explicit
confirm, before the account is touched.

Migration path per container (operator decision 2026-12-27: non-restic backups migrate to
B2 first, then retire):

1. Download the container's content to a root-only local staging directory.
2. `restic backup <staging dir> --tag blob-migration --tag <container>` into the §7 repo —
   restic encrypts client-side with the operator-owned key (ADR 49 amendment).
3. Verify: `restic restore latest --tag blob-migration --target <verify dir>`, compare
   checksums against the staging dir — only a verified copy counts as migrated.
4. Only then, on your explicit confirm: delete the container, then the Arc managed-identity
   RBAC assignment, then the account `homelabcloud5` itself (separate explicit confirm).
5. runbook 15 / ADR 17: re-point the OpenCode path to B2 if still in use, else mark retired.

If the migration cannot be proven for a container, that container and the account stay
untouched — retirement waits.

## 9. Tracker + docs — operator rules (2026-12-27) ⏸

- Issue #241's description stays the **pre-action starting point** — no execution details in
  it; execution facts go in issue **comments**.
- The bucket name is **transient**: concrete bucket names/paths live **only in runbooks**,
  not in ADRs, plans, or the issue description.
- Execution-time details (exact key capabilities, retention flags) are settled **during
  runbook execution**, not at authoring time.
- runbook 59 in its current form is a **placeholder** — to be authored properly at M2.

## 10. Milestone closeout ⏸ (plan 02 documentation rules; with your go)

- `docs/overview.md` What's Next row for M1 (added at start, removed by the completing PR).
- `CHANGELOG.md` entry linking this runbook.
- Scoped `(type) description` commits on `feat/b2-offsite-foundation`, push, then STOP —
  no PR, no merge unless you explicitly ask. GitHub operations via GitHub MCP tools only.

## Verification Checklist

- [ ] Billing confirmed on the B2 account (§1)
- [ ] Object Lock verified: Governance + 30 days (§3)
- [ ] Over-privileged key deleted; Bitwarden entry removed (§4)
- [ ] Scoped key created via the B2 CLI with exactly the §5 capability list (no `bypassGovernance`)
- [ ] Secrets in Key Vault `homelab-bysxdb-kv` (§6)
- [ ] restic installed on the LAN workstation (§7)
- [ ] **EXIT GATE: restic init + backup + restore (content-verified) proven from the LAN workstation (§7)**
- [ ] Azure Blob POC retired (explicit confirm, §8)
- [ ] Tracker + doc rules applied (§9)
- [ ] Closeout done (§10)

## References

[#241](https://github.com/jaroslaw-bagnicki/Homelab/issues/241) ·
[plan 02](../plans/02-backup-3-2-1-rollout.md) M1 · [ADR 49](../decisions/49-backup-3-2-1-strategy.md) ·
[ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) · [ADR 02](../decisions/02-backup-strategy-restic-blob.md) ·
[runbook 59](59-authentik-backup.md) (M2 consumer) · [runbook 07](07-restic-backup.md) ·
runbook 15 (OpenCode Blob path) · [runbook 53](53-retire-fleet-node.md) (retirement pattern) ·
Backblaze docs: S3-compatible API capability mapping, Object Lock, `b2_create_key`, B2 CLI
