# Backblaze B2 off-site foundation (plan 02 M1, #241)

> ⚠ **Status: partially executed 2026-12-27 — §1–§3 done in the operator's console;
> §4–§5 ⏸ pending, executed one section at a time with operator confirmation.**
> Authored 2026-12-27, recording work that began in chat before this runbook existed.
> Decisions: [ADR 49](../decisions/49-backup-3-2-1-strategy.md) (+ 2026-12-22 amendment) ·
> [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) (rewritten 2026-12-22) ·
> [ADR 02](../decisions/02-backup-strategy-restic-blob.md) (retention amendment 2026-12-22) ·
> [plan 02](../plans/02-backup-3-2-1-rollout.md) M1 ·
> [#241](https://github.com/jaroslaw-bagnicki/Homelab/issues/241).
>
> **Scope.** This runbook covers #241's M1 scope per plan 02 (the sequencing authority).
> Issue #241 item 5 ("execute runbook 59") belongs to **M2 (#247)** and is out of scope
> here — blocked until the §4 exit gate passes.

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
(§5, destructive).

## 1. Backblaze account ✅ done 2026-12-27

**Business requirement:** the off-site copy needs a Backblaze B2 account. Signup + billing
are **operator-only console actions** — credentials are never shared in chat — and this
gates everything below.

> **Execution record — 2026-12-27:** account created in the B2 console by the operator
> (login `jarek@bagnicki.net`). Billing/payment-method confirmation still outstanding (checklist).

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
  exactly: `readBuckets`, `listFiles`, `readFiles`, `writeFiles`, `deleteFiles` — no
  `bypassGovernance`, no `write*Retentions`/`write*LegalHolds`, no `writeBuckets`, no
  `shareFiles`;
- the create-key output is **captured into a variable, never displayed**; the keyID +
  application key go **directly into Key Vault** via Az PowerShell;
- secret names derive from `$BucketName`: `b2-<bucket>-key-id`,
  `b2-<bucket>-application-key` (the restic repo password is generated in §4, at restic
  init);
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
$out = b2 key create --bucket $BucketName "${BucketName}-backup" 'readBuckets,listFiles,readFiles,writeFiles,deleteFiles'
$keyId, $appKey = $out -split ' '
if (-not $keyId -or -not $appKey) { throw 'Unexpected key create output - nothing was stored. Report the error, not the output.' }

# 2. straight into Key Vault — nothing is printed
Set-AzKeyVaultSecret -VaultName $VaultName -Name "b2-${BucketName}-key-id" -SecretValue (ConvertTo-SecureString $keyId -AsPlainText -Force)
Set-AzKeyVaultSecret -VaultName $VaultName -Name "b2-${BucketName}-application-key" -SecretValue (ConvertTo-SecureString $appKey -AsPlainText -Force)
```

Capability mapping (Backblaze S3-compatible API docs): ListObjectsV2→`listFiles`,
GetObject→`readFiles`, PutObject→`writeFiles`, DeleteObject→`deleteFiles` (needed for
`forget --prune`), bucket checks→`readBuckets`.

Master key custody: keep the master application key secret offline (safe / password
manager), never on a machine that runs backups. Do not use "Generate New Master Application
Key" in the console — it cancels the existing master key.

> **Execution record — 2026-12-27:** scoped key `homelab-restic-bysxdb-backup` created via
> `b2 key create --bucket` with exactly the capability list above (operator's console,
> existing authorized CLI session; output captured, never displayed). Both secrets stored
> in Key Vault `homelab-bysxdb-kv`: `b2-homelab-restic-bysxdb-key-id` and
> `b2-homelab-restic-bysxdb-application-key`. **§3 complete.**

## 4. Install restic + prove the repo — EXIT GATE ⏸

restic has never been used in the homelab, so install it first on the LAN workstation
(official binary from restic.net / github.com/restic/restic/releases for Windows x64;
verify with `restic version`). This also satisfies runbook 59's "restic installed"
precondition for M2.

Then, in one PowerShell session on that workstation — the repo password is generated
here (masked prompt, stored in Key Vault), the B2 credentials looked up from Key Vault at
execution time, nothing printed:

```powershell
# §4 — restic proof from the LAN workstation. One PowerShell session, start to finish.
# Requires: restic installed (restic version works), Az PowerShell (Connect-AzAccount done).
$VaultName  = 'homelab-bysxdb-kv'
$BucketName = 'homelab-restic-bysxdb'

# repo password — generated here, at init: masked prompt, straight to Key Vault
$repoPwd = Read-Host 'restic repo password (operator-generated)' -AsSecureString
Set-AzKeyVaultSecret -VaultName $VaultName -Name "restic-${BucketName}-repo-key" -SecretValue $repoPwd

# credentials from Key Vault into env vars — never printed
$env:AWS_ACCESS_KEY_ID     = Get-AzKeyVaultSecret -VaultName $VaultName -Name "b2-${BucketName}-key-id" -AsPlainText
$env:AWS_SECRET_ACCESS_KEY = Get-AzKeyVaultSecret -VaultName $VaultName -Name "b2-${BucketName}-application-key" -AsPlainText
$env:RESTIC_PASSWORD       = Get-AzKeyVaultSecret -VaultName $VaultName -Name "restic-${BucketName}-repo-key" -AsPlainText
$env:RESTIC_REPOSITORY     = "s3:s3.eu-central-003.backblazeb2.com/${BucketName}/authentik"

# test payload with known content
$src = "$env:TEMP\m1-gate-src"
New-Item -ItemType Directory -Force $src | Out-Null
"homelab M1 gate proof" | Set-Content "$src\proof.txt"

# the proof
restic init
restic backup $src --tag m1-gate
restic restore latest --target "$env:TEMP\m1-gate-restore"
restic snapshots

# verify the restored file matches the source byte-for-byte
$hash = (Get-FileHash "$src\proof.txt").Hash
$restored = Get-ChildItem "$env:TEMP\m1-gate-restore" -Recurse -Filter proof.txt | Select-Object -First 1
if (-not $restored -or (Get-FileHash $restored.FullName).Hash -ne $hash) { throw 'RESTORE MISMATCH - gate FAILED' }
'RESTORE OK - hashes match'

# cleanup — credentials leave the session
Remove-Item Env:AWS_ACCESS_KEY_ID, Env:AWS_SECRET_ACCESS_KEY, Env:RESTIC_PASSWORD, Env:RESTIC_REPOSITORY
```

Retention per ADR 02 amendment: `restic forget --keep-daily 30 --keep-monthly 12`. Object
Lock note: pruned packs are not reclaimable by B2 for up to 30 days after prune.

**Gate passes when init + backup + restore (with content verification) all succeed from the
LAN workstation.** M2 (#247) unblocks; runbook 59's `restic init` becomes a no-op (its
idempotent guard).

## 5. Azure Blob POC retirement ⏸ DESTRUCTIVE — explicit confirm per artifact

Detect first (runbook 53 pattern: list-first, Az PowerShell only, never print values).
**List every container on `homelabcloud5`** — known ones: `backups` and `opencode-backups`
(runbook 15's OpenCode path). Each container is handled individually, with its own explicit
confirm, before the account is touched.

Migration path per container (operator decision 2026-12-27: non-restic backups migrate to
B2 first, then retire):

1. Download the container's content to a root-only local staging directory.
2. `restic backup <staging dir> --tag blob-migration --tag <container>` into the §4 repo —
   restic encrypts client-side with the operator-owned key (ADR 49 amendment).
3. Verify: `restic restore latest --tag blob-migration --target <verify dir>`, compare
   checksums against the staging dir — only a verified copy counts as migrated.
4. Only then, on your explicit confirm: delete the container, then the Arc managed-identity
   RBAC assignment, then the account `homelabcloud5` itself (separate explicit confirm).
5. runbook 15 / ADR 17: re-point the OpenCode path to B2 if still in use, else mark retired.

If the migration cannot be proven for a container, that container and the account stay
untouched — retirement waits.

## Verification Checklist

- [ ] Billing confirmed on the B2 account (§1)
- [x] Object Lock mode resolved under §2: compliance accepted via ADR 50 amendment 2026-12-27 (retention 30 days confirmed)
- [x] Scoped key created with exactly the §3 capability list (no `bypassGovernance`) (§3, 2026-12-27)
- [x] Both B2 secrets in Key Vault `homelab-bysxdb-kv`: keyID, application key (§3, 2026-12-27)
- [ ] restic installed on the LAN workstation; repo password generated + stored in Key Vault (§4)
- [ ] **EXIT GATE: restic init + backup + restore (content-verified) proven from the LAN workstation (§4)**
- [ ] Azure Blob POC retired (explicit confirm, §5)

## References

[#241](https://github.com/jaroslaw-bagnicki/Homelab/issues/241) ·
[plan 02](../plans/02-backup-3-2-1-rollout.md) M1 · [ADR 49](../decisions/49-backup-3-2-1-strategy.md) ·
[ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) · [ADR 02](../decisions/02-backup-strategy-restic-blob.md) ·
[runbook 59](59-authentik-backup.md) (M2 consumer) · [runbook 07](07-restic-backup.md) ·
runbook 15 (OpenCode Blob path) · [runbook 53](53-retire-fleet-node.md) (retirement pattern) ·
Backblaze docs: S3-compatible API capability mapping, Object Lock, `b2_create_key`, B2 Native API
