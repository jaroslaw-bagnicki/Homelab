# Backblaze B2 off-site foundation (plan 02 M1, #241)

> ⚠ **Status: partially executed 2026-12-27 — account + bucket done in the operator's
> console; everything below "Current state" is ⏸ pending, executed one section at a time
> with operator confirmation.** Authored 2026-12-27, recording work that began in chat
> before this runbook existed. Decisions: [ADR 49](../decisions/49-backup-3-2-1-strategy.md)
> (+ 2026-12-22 amendment) · [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md)
> (rewritten 2026-12-22) · [ADR 02](../decisions/02-backup-strategy-restic-blob.md)
> (retention amendment 2026-12-22) · [plan 02](../plans/02-backup-3-2-1-rollout.md) M1 ·
> [#241](https://github.com/jaroslaw-bagnicki/Homelab/issues/241).
>
> **Scope.** This runbook covers #241's M1 scope per plan 02 (the sequencing authority).
> Issue #241 item 5 ("execute runbook 59") belongs to **M2 (#247)** and is out of scope
> here — blocked until the §5 exit gate passes.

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
(§6, destructive).

## Current state (facts, 2026-12-27)

- Account created in the B2 console by the operator. Billing confirmation outstanding.
- Bucket `homelab-restic-bysxdb` — ID `42e35b5a6181b274ac2b031c`, endpoint
  `s3.eu-central-003.backblazeb2.com` (EU-Central, Frankfurt), Private, empty (0 files),
  lifecycle "Keep all versions" (no auto-delete), SSE-B2 encryption on (Backblaze-managed;
  the operator-owned-key layer is restic's client-side encryption, ADR 49 amendment).
- Object Lock: **Enabled** — mode and default retention **not yet verified** (required:
  Governance + 30 days).
- Application key `homelab-restic-bysxdb-backup` (keyID `00323ba1124cb3c0000000001`)
  exists but is **over-privileged** — the console "Read and Write" preset granted
  `bypassGovernance` and more. Never used. To be deleted (§2).
- **restic: not installed anywhere — never used in the homelab so far.**

## 1. Confirm Object Lock configuration ⏸

Operator: bucket → Object Lock panel. Required: **mode Governance, default retention
30 days**. Confirm here before continuing. If the mode is Compliance, stop — it cannot be
relaxed; the bucket is empty so a recreate is cheap, but it is destructive and needs your
explicit confirm.

## 2. Delete the over-privileged key ⏸ destructive — explicit confirm immediately before

Operator: console → Application Keys → delete keyID `00323ba1124cb3c0000000001` (verify the
ID matches first), then remove its Bitwarden entry.

## 3. Create the scoped key via the B2 API ⏸

Script below — reviewed with you before execution; you run it on the workstation.
Capability list confirmed at execution:

- master application key read from an environment variable or prompt — never printed,
  never in chat;
- `b2_authorize_account` + `b2_create_key`, bucket `homelab-restic-bysxdb`, capabilities
  exactly: `readBuckets`, `listFiles`, `readFiles`, `writeFiles`, `deleteFiles` — no
  `bypassGovernance`, no `write*Retentions`/`write*LegalHolds`, no `writeBuckets`, no
  `shareFiles`;
- the resulting keyID + application key written **directly into Key Vault** (§4) via Az
  PowerShell — secrets path is prompt → Key Vault only, never chat/files/commits.

```powershell
# §3 — create the bucket-scoped B2 key, store it in Key Vault. Run on the operator
# workstation. Credentials come from the environment only — never printed, never written
# to disk, never committed. Requires Az PowerShell (Connect-AzAccount done beforehand).
param(
  [string]$VaultName  = 'homelab-bysxdb-kv',
  [string]$BucketName = 'homelab-restic-bysxdb'
)

if (-not $env:B2_MASTER_KEY_ID -or -not $env:B2_MASTER_APPLICATION_KEY) {
  throw 'Set $env:B2_MASTER_KEY_ID and $env:B2_MASTER_APPLICATION_KEY first (offline master key).'
}

$basic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(
  "${env:B2_MASTER_KEY_ID}:${env:B2_MASTER_APPLICATION_KEY}"))
$auth = Invoke-RestMethod -Method Post `
  -Uri 'https://api.backblazeb2.com/b2api/v2/b2_authorize_account' `
  -Headers @{ Authorization = "Basic $basic" }
$h = @{ Authorization = $auth.authorizationToken; 'Content-Type' = 'application/json' }

$bucket = (Invoke-RestMethod -Method Post `
  -Uri 'https://api.backblazeb2.com/b2api/v2/b2_list_buckets' -Headers $h `
  -Body (@{ accountId = $auth.accountId; bucketName = $BucketName } | ConvertTo-Json)).buckets[0]

$key = Invoke-RestMethod -Method Post `
  -Uri 'https://api.backblazeb2.com/b2api/v2/b2_create_key' -Headers $h `
  -Body (@{
    accountId    = $auth.accountId
    keyName      = 'homelab-restic-bysxdb-backup'
    bucketId     = $bucket.bucketId
    capabilities = @('readBuckets', 'listFiles', 'readFiles', 'writeFiles', 'deleteFiles')
  } | ConvertTo-Json)

# straight into Key Vault — the application key is never printed
Set-AzKeyVaultSecret -VaultName $VaultName -Name 'b2-homelab-restic-bysxdb-key-id' `
  -SecretValue (ConvertTo-SecureString $key.keyId -AsPlainText -Force)
Set-AzKeyVaultSecret -VaultName $VaultName -Name 'b2-homelab-restic-bysxdb-application-key' `
  -SecretValue (ConvertTo-SecureString $key.applicationKey -AsPlainText -Force)

Remove-Item Env:B2_MASTER_APPLICATION_KEY -ErrorAction SilentlyContinue
```

Capability mapping (Backblaze S3-compatible API docs): ListObjectsV2→`listFiles`,
GetObject→`readFiles`, PutObject→`writeFiles`, DeleteObject→`deleteFiles` (needed for
`forget --prune`), bucket checks→`readBuckets`.

## 4. Secrets in Key Vault `homelab-bysxdb-kv` ⏸

Az PowerShell only (`az` CLI banned in this repo). Names to confirm at execution:
`b2-homelab-restic-bysxdb-key-id`, `b2-homelab-restic-bysxdb-application-key`, plus the
restic repo password (**operator-generated**, `restic-homelab-restic-bysxdb-repo-key`).
Never printed, never committed; looked up at execution time only.

Master key custody: you keep the master application key secret offline (safe / password
manager), never on a machine that runs backups. Do not use "Generate New Master Application
Key" in the console — it cancels the existing master key.

## 5. Install restic + prove the repo — EXIT GATE ⏸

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

## 6. Azure Blob POC retirement ⏸ DESTRUCTIVE — explicit confirm

Detect first (runbook 53 pattern: list-first, Az PowerShell only, never print values).
**List every container on `homelabcloud5`** — known ones: `backups` and `opencode-backups`
(runbook 15's OpenCode path). Each container is handled individually, with its own explicit
confirm, before the account is touched.

Migration path per container (operator decision 2026-12-27: non-restic backups migrate to
B2 first, then retire):

1. Download the container's content to a root-only local staging directory.
2. `restic backup <staging dir> --tag blob-migration --tag <container>` into the §5 repo —
   restic encrypts client-side with the operator-owned key (ADR 49 amendment).
3. Verify: `restic restore latest --tag blob-migration --target <verify dir>`, compare
   checksums against the staging dir — only a verified copy counts as migrated.
4. Only then, on your explicit confirm: delete the container, then the Arc managed-identity
   RBAC assignment, then the account `homelabcloud5` itself (separate explicit confirm).
5. runbook 15 / ADR 17: re-point the OpenCode path to B2 if still in use, else mark retired.

If the migration cannot be proven for a container, that container and the account stay
untouched — retirement waits.

## 7. Tracker + docs — operator rules (2026-12-27) ⏸

- Issue #241's description stays the **pre-action starting point** — no execution details in
  it; execution facts go in issue **comments**.
- The bucket name is **transient**: concrete bucket names/paths live **only in runbooks**,
  not in ADRs, plans, or the issue description.
- Execution-time details (exact key capabilities, retention flags) are settled **during
  runbook execution**, not at authoring time.
- runbook 59 in its current form is a **placeholder** — to be authored properly at M2.

## 8. Milestone closeout ⏸ (plan 02 documentation rules; with your go)

- `docs/overview.md` What's Next row for M1 (added at start, removed by the completing PR).
- `CHANGELOG.md` entry linking this runbook.
- Scoped `(type) description` commits on `feat/b2-offsite-foundation`, push, then STOP —
  no PR, no merge unless you explicitly ask. GitHub operations via GitHub MCP tools only.

---

## Execution record

| Date | Action | Evidence |
|---|---|---|
| 2026-12-27 | B2 account created (console) | operator console |
| 2026-12-27 | Bucket `homelab-restic-bysxdb` created | ID `42e35b5a6181b274ac2b031c`, endpoint above |
| 2026-12-27 | Object Lock enabled | console card; mode/retention unverified |
| 2026-12-27 | Over-privileged key created (deviation) | keyID `00323ba1124cb3c0000000001`; deletion pending §2 |

## Verification Checklist

- [ ] Billing confirmed on the B2 account
- [ ] Object Lock verified: Governance + 30 days
- [ ] Over-privileged key deleted; Bitwarden entry removed
- [ ] Scoped key created via API with exactly the §3 capability list (no `bypassGovernance`)
- [ ] Secrets in Key Vault `homelab-bysxdb-kv`
- [ ] restic installed on the LAN workstation
- [ ] **EXIT GATE: restic init + backup + restore (content-verified) proven from the LAN workstation**
- [ ] Azure Blob POC retired (explicit confirm, §6)
- [ ] Tracker + doc alignment done (§7)
- [ ] Closeout done (§8)

## References

[#241](https://github.com/jaroslaw-bagnicki/Homelab/issues/241) ·
[plan 02](../plans/02-backup-3-2-1-rollout.md) M1 · [ADR 49](../decisions/49-backup-3-2-1-strategy.md) ·
[ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) · [ADR 02](../decisions/02-backup-strategy-restic-blob.md) ·
[runbook 59](59-authentik-backup.md) (M2 consumer) · [runbook 07](07-restic-backup.md) ·
runbook 15 (OpenCode Blob path) · [runbook 53](53-retire-fleet-node.md) (retirement pattern) ·
Backblaze docs: S3-compatible API capability mapping, Object Lock, `b2_create_key`
