# Backblaze B2 off-site foundation (plan 02 M1, #241)

> ⚠ **Status: fully executed 2026-12-27 — §1–§5 done.** §4 backup-files migration complete +
> verified; §5 decommissioning complete (containers, orphaned RBAC assignment and account
> `homelabcloud5` deleted; OpenCode Blob path retired — runbook 15 / ADR 17 dormant, OpenCode
> moving to K3s). The restic gate proof lives in [runbook 59](59-authentik-backup.md) §1
> (moved there per operator decision 2026-12-27).
> Authored 2026-12-27, recording work that began in chat before this runbook existed.
> Decisions: [ADR 49](../decisions/49-backup-3-2-1-strategy.md) (+ 2026-12-22 amendment) ·
> [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) (rewritten 2026-12-22) ·
> [ADR 02](../decisions/02-backup-strategy-restic-blob.md) (retention amendment 2026-12-22) ·
> [plan 02](../plans/02-backup-3-2-1-rollout.md) M1 ·
> [#241](https://github.com/jaroslaw-bagnicki/Homelab/issues/241).
>
> **Scope.** This runbook covers #241's M1 scope per plan 02 (the sequencing authority).
> Issue #241 item 5 ("execute runbook 59") belongs to **M2 (#247)** and is out of scope
> here — the restic gate in [runbook 59](59-authentik-backup.md) §1 **passed 2026-12-27**, so
> M2 is unblocked; only M2's Authentik backup work remains.

## What

[plan 02](../plans/02-backup-3-2-1-rollout.md) is the sequencing plan for the lab's 3-2-1
backup rule ([ADR 49](../decisions/49-backup-3-2-1-strategy.md)): three copies of the data —
live on the node, a local copy on the NAS, an off-site copy in Backblaze B2
([ADR 50](../decisions/50-backblaze-b2-offsite-backup.md)) — rolled out in a fixed milestone
order, so the destructive TrueNAS cutover (M3) never starts without a restore-proven
off-site safety net. Each milestone names an exit gate; later milestones stay blocked until
earlier gates pass.

This runbook executes **M1 — the off-site foundation**, the first milestone: no hardware
dependency. M1 delivers the B2 account and bucket with Object Lock, a least-privilege
application key, and secrets in Key Vault. The restic proof (install + repo init + backup +
restore — the exit gate) lives in [runbook 59](59-authentik-backup.md) §1, moved there per
operator decision 2026-12-27. M2 (the Authentik pair, runbook 59) is unblocked — the gate
passed 2026-12-27; only M2's Authentik backup work remains. The Azure Blob POC is retired within M1 — backup files migrated (§4, done),
account decommissioned (§5, done); OpenCode Blob path retired (dormant — K3s migration separate).

## 1. Backblaze account ✅ done 2026-12-27

**Business requirement:** the off-site copy needs a Backblaze B2 account. Signup + billing
are **operator-only console actions** — credentials are never shared in chat — and this
gates everything below.

> **Execution record — 2026-12-27:** account created in the B2 console by the operator
> (login `jarek@example.com` — real domain sanitized per repo security rules). Billing/payment-method confirmed by the operator 2026-12-27.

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
> post-creation enablement).
>
> **Panel inspection — 2026-12-27 (operator screenshots):** bucket card confirms ID, endpoint,
> Private, 0 files / 0 bytes, lifecycle "Keep all versions", encryption Enabled, Object Lock
> Enabled. Bucket Settings dialog: Private selected, SSE-B2 default encryption. Lifecycle
> Settings: "Keep all versions of the file (default)" — no auto-delete. CORS Rules: "Do not
> share any files with any origin" (default). **Object Lock dialog: the "Default Retention
> Policy for Bucket" field is EMPTY — no default retention days are set — and no
> Governance/Compliance mode selector is visible in this panel.**
>
> **Update — 2026-12-27 (operator screenshot):** bucket card now shows **"Object Lock:
> Default 30 Days"** — default retention 30 days **confirmed**. Mode (Governance/Compliance)
> is still not displayed anywhere in the console.
>
> **API read — 2026-12-27 (operator, `b2 bucket get`):** `defaultRetention.mode =
> "compliance"`, period 30 days; `isFileLockEnabled = true`. **ADR 50 requirement
> (governance) NOT met.** Bucket is empty (0 files), so no objects are locked yet.

**Mode resolution (2026-12-27):** the API read showed `defaultRetention.mode =
"compliance"` (30 days). Operator decision: the mode distinction is negligible for this
homelab — [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) amended to drop
governance as a requirement and accept the current compliance mode. Object Lock blocks
deletion/modification, not reads, so emergency restore is unaffected. **§2 complete.**

## 3. Create the scoped key and store the secrets ✅ done 2026-12-27

Script below — reviewed with you before execution; you run it on the workstation.
Requires Python + `pip install b2` (official Backblaze CLI) and Az PowerShell
(`Connect-AzAccount` done beforehand). Uses your existing authorized CLI session — no
credentials appear in the script. Capability list confirmed at execution:

> **Secret store (operator decision 2026-12-27):** proceed with **Azure Key Vault
> `homelab-bysxdb-kv`** for now. ADR 61 (accepted 2026-12-27, after PR #267 merged) makes
> HashiCorp Vault the replacement store — setup #268, migration #269; AKV stays live until
> consumers move, so these secrets become #269 migration consumers.

- uses your **existing authorized CLI session** (you ran `b2 account authorize` earlier) —
  no credentials in the script, none in env vars, arguments, files, or chat;
- `b2 key create --bucket` restricts the key to `homelab-restic-bysxdb`, capabilities
  exactly: `listBuckets`, `listAllBucketNames`, `readBuckets`, `listFiles`, `readFiles`,
  `writeFiles`, `deleteFiles` — no `bypassGovernance`, no `write*Retentions`/
  `write*LegalHolds`, no `writeBuckets`, no `shareFiles`, no `deleteBuckets`
  (`listBuckets` + `listAllBucketNames` added at the gate execution in runbook 59 §1: the
  S3-compatible API requires both for bucket-restricted keys — Head Bucket / SDK
  compatibility);
- the create-key output is **captured into a variable, never displayed**; the keyID +
  application key go **directly into Key Vault** via Az PowerShell;
- secret names derive from `$BucketName`: `b2-<bucket>-key-id`,
  `b2-<bucket>-application-key` (the restic repo password is generated in runbook 59 §1,
  at restic init);
- secrets path is variable → Key Vault only, never chat/files/commits.

```powershell
# §3 — create the bucket-scoped B2 key via the official B2 CLI, store secrets in Key Vault.
# Run on the operator workstation, in the terminal where you already ran
# b2 account authorize. Requires: pip install b2, Az PowerShell (Connect-AzAccount done).
# Every command is a single line — paste the whole block at once, no line continuations.
$VaultName  = 'homelab-bysxdb-kv'
$BucketName = 'homelab-restic-bysxdb'

# 1. create the scoped key — output captured into a variable, never displayed
#    (your CLI prints one line: "<appKeyId> <appKeyValue>", space-separated)
$out = b2 key create --bucket $BucketName "${BucketName}-backup" 'listBuckets,listAllBucketNames,readBuckets,listFiles,readFiles,writeFiles,deleteFiles'
$keyId, $appKey = $out -split ' '
if (-not $keyId -or -not $appKey) { throw 'Unexpected key create output - nothing was stored. Report the error, not the output.' }

# 2. straight into Key Vault — nothing is printed
Set-AzKeyVaultSecret -VaultName $VaultName -Name "b2-${BucketName}-key-id" -SecretValue (ConvertTo-SecureString $keyId -AsPlainText -Force)
Set-AzKeyVaultSecret -VaultName $VaultName -Name "b2-${BucketName}-application-key" -SecretValue (ConvertTo-SecureString $appKey -AsPlainText -Force)
```

Capability mapping (Backblaze S3-compatible API docs): ListObjectsV2→`listFiles`,
GetObject/HeadObject→`readFiles`, PutObject→`writeFiles`, DeleteObject→`deleteFiles`
(needed for `forget --prune`), Head Bucket/List Buckets→`listBuckets` (+ `listAllBucketNames`
for bucket-restricted keys — required for SDK compatibility), Get Bucket Location→`readBuckets`.

Master key custody: keep the master application key secret offline (safe / password
manager), never on a machine that runs backups. Do not use "Generate New Master Application
Key" in the console — it cancels the existing master key.

> **Execution record — 2026-12-27:** scoped key `homelab-restic-bysxdb-backup` created via
> `b2 key create --bucket` with exactly the capability list above (operator's console,
> existing authorized CLI session; output captured, never displayed). Both secrets stored
> in Key Vault `homelab-bysxdb-kv`: `b2-homelab-restic-bysxdb-key-id` and
> `b2-homelab-restic-bysxdb-application-key`.
>
> **Amendment — 2026-12-27 (found at the gate execution in runbook 59 §1):** the first key (`00323ba1124cb3c0000000006`,
> without `listBuckets`/`listAllBucketNames`) got 403 Access Denied from restic's S3 calls —
> the S3 API requires both for bucket-restricted keys. Key replaced with
> `00323ba1124cb3c0000000009` (corrected capability list above; created and verified via the
> b2 CLI, pair stored in KV as new secret versions, old key deleted). Orphan keys
> `...0002`–`...0005` from repeated console pastes were deleted the same day; only `...0009`
> exists. **§3 complete.**

## 4. Existing backup files migration ✅ done 2026-12-27

Detect first (runbook 53 pattern: list-first, Az PowerShell only, never print values).
**List every container on `homelabcloud5`** — known ones: `backups` and `opencode-backups`
(runbook 15's OpenCode path).

Migration path per container (operator decision 2026-12-27: non-restic backups migrate to
B2 first; decommissioning is §5; corrected 2026-12-27 — **plain folder copy, not a restic repo**):

1. Download the container's content to a root-only local staging directory.
2. Upload the files as **plain files** under a container-named prefix (e.g. `opencode-backups/`)
   via `b2 file upload <bucket> <localPath> <prefix>/<name>` — a folder copy, no restic repo.
3. Verify: download the uploaded files back and compare SHA256 checksums against the staging
   dir — only a verified copy counts as migrated.

> **Execution record — 2026-12-27 (agent, per operator instruction "drop backups and migrate
> only opencode-backups"):**
> - **Detect:** account `homelabcloud5` (RG `homelab-rg`, polandcentral, StorageV2/LRS);
>   containers `backups` (2 blobs) + `opencode-backups` (2 blobs, 51.86 MB). Blob soft-delete
>   **not enabled** — deletions are permanent.
> - **Migrated `opencode-backups`** (source untouched): both tar.gz downloaded to staging,
>   SHA256 recorded; snapshot `072b9464` (tags `blob-migration` + `opencode-backups`, 51.860 MiB);
>   restore + per-file SHA256 verify — **both checksums match**
>   (`91125226…A3B3`, `607E5C60…C840`).
> - **Correction — 2026-12-27 (operator decision: folder copy, not a second repo):** the
>   bucket-root repo `3467d6869a` was created in error. Both tar.gz were restored from snapshot
>   `072b9464` (checksums re-verified) and uploaded as **plain files** under `opencode-backups/`
>   via `b2 file upload`; download-back SHA256 verify — **both match**. The root repo files
>   remain locked by Object Lock compliance until ~2027-01-26 and can be deleted after that.
>   **§4 complete.**

## 5. Decommissioning of the Storage Account ✅ done 2026-12-27

All deletions below are permanent (blob soft-delete is **not enabled** on `homelabcloud5`).
Each step needs its own explicit confirm. If the §4 migration cannot be proven for a
container, that container and the account stay untouched — decommissioning waits.

1. Delete the `opencode-backups` container (migration verified in §4).
2. Delete the Arc managed-identity RBAC assignment.
3. Delete the account `homelabcloud5` itself (separate explicit confirm).
4. runbook 15 / ADR 17: re-point the OpenCode path to B2 if still in use, else mark retired.

> **Execution record — 2026-12-27 (agent, per operator instruction "process with step 5"):**
> - Container `backups` already dropped during §4 per operator instruction ("drop backups and
>   migrate only opencode-backups") — it held only an unused restic repo skeleton (`config`
>   155 B + one `keys/` file 445 B, June 2026, no data); permanent (no soft-delete). Gone, verified.
> - **Step 1 done:** `opencode-backups` container deleted (data verified in B2, §4 snapshot
>   `072b9464`); no containers remain on the account.
> - **Step 2 done:** orphaned account-scope RBAC assignment removed (ObjectId `9fb95db8…`,
>   `Storage Blob Data Contributor`; principal resolves as neither service principal, group nor
>   user in Entra ID — orphaned, granted nothing). Account scope now has 0 assignments.
>   (First attempt failed: `-Force` is not a parameter of `Remove-AzRoleAssignment` in this Az
>   version; retried without it, verified 0 after.)
> - **Step 3 done:** account `homelabcloud5` deleted (operator confirm received; emptiness
>   guard passed first: 0 containers/shares/queues/tables). Note: `Remove-AzStorageAccount`
>   crashed with a null-reference error in Az.Storage 8.0.0 (twice) — deletion completed via
>   the ARM-level `Remove-AzResource` fallback; verified gone, no storage accounts remain in
>   `homelab-rg`.
> - **Step 4 done (decision):** OpenCode path **not re-pointed to B2** — runbook 15 / ADR 17 is
>   dormant; OpenCode is being migrated to K3s (separate effort, outside this runbook). The
>   OpenCode Azure Blob path is marked retired. **§5 complete — runbook 58 fully executed.**

## Verification Checklist

- [x] Billing confirmed on the B2 account (§1, 2026-12-27 — operator confirmed)
- [x] Object Lock mode resolved under §2: compliance accepted via ADR 50 amendment 2026-12-27 (retention 30 days confirmed)
- [x] Scoped key created with exactly the §3 capability list (no `bypassGovernance`) (§3, 2026-12-27)
- [x] Both B2 secrets in Key Vault `homelab-bysxdb-kv`: keyID, application key (§3, 2026-12-27)
- [x] restic installed on the LAN workstation; repo password generated + stored in Key Vault (runbook 59 §1, 2026-12-27)
- [x] Existing backup files migrated to B2 + checksum-verified (§4, 2026-12-27)
- [x] Storage account decommissioned (§5, 2026-12-27: containers, orphaned RBAC assignment and account `homelabcloud5` deleted; OpenCode Blob path retired — dormant, K3s migration separate; `backups` dropped during §4)

## References

[#241](https://github.com/jaroslaw-bagnicki/Homelab/issues/241) ·
[plan 02](../plans/02-backup-3-2-1-rollout.md) M1 · [ADR 49](../decisions/49-backup-3-2-1-strategy.md) ·
[ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) · [ADR 02](../decisions/02-backup-strategy-restic-blob.md) ·
[runbook 59](59-authentik-backup.md) (M2 consumer; also holds the restic gate proof, moved from this runbook) · [runbook 07](07-restic-backup.md) ·
runbook 15 (OpenCode Blob path) · [runbook 53](53-retire-fleet-node.md) (retirement pattern) ·
Backblaze docs: S3-compatible API capability mapping, Object Lock, `b2_create_key`, B2 Native API
