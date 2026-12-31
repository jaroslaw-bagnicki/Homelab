# Authentik backup pair, restore rehearsal, rebuild gate

> ⚠ **Provenance.** §1 moved from runbook 58 on 2026-12-27 (operator decision) — **executed**.
> §2 moved verbatim from runbook 54 §10 (via the short-lived runbook 55) on
> 2026-12-20 — **authored, NOT executed**, every step ⏸ operator confirmation. Decisions:
> [ADR 44](../decisions/44-authentik-identity-provider.md) item 7 ·
> [ADR 49](../decisions/49-backup-3-2-1-strategy.md) ·
> [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md).
>
> **Bucket decision — 2026-12-27 (operator):** a **fresh B2 bucket** will be created for this
> runbook. All bucket-specific values below (`homelab-restic-bysxdb`, the `authentik/` repo
> `9c1b842453` status, the KV secret names) describe the **current** bucket — §1's execution
> record stays as history, but everything forward-looking must be re-pointed to the fresh
> bucket at execution: bucket name, region, endpoint, Object Lock settings, plus a new scoped
> key and KV secrets per the runbook 58 §3 pattern.

## 1. Install restic + prove the repo ✅ done 2026-12-27

(moved from runbook 58 §4, operator decision 2026-12-27)

restic has never been used in the homelab, so install it first on the LAN workstation
(`winget install --id restic.restic` — official binary, puts restic on PATH; verify with
`restic version`). This satisfies the "restic installed" precondition for §2 below.

Then, in one PowerShell session on that workstation — the repo password is generated
here (CSPRNG, stored in Key Vault, never printed), the B2 credentials looked up from Key
Vault at execution time, nothing printed:

```powershell
# §1 — restic proof from the LAN workstation. One PowerShell session, start to finish.
# Requires: restic installed (restic version works), Az PowerShell (Connect-AzAccount done).
$VaultName  = 'homelab-bysxdb-kv'
$BucketName = 'homelab-restic-bysxdb'

# repo password — generated here (operator instruction 2026-12-27): 32 bytes from the
# CSPRNG, base64, stored straight to Key Vault; the value is never printed
$bytes  = [System.Security.Cryptography.RandomNumberGenerator]::GetBytes(32)
$pwd    = [Convert]::ToBase64String($bytes)
$secure = ConvertTo-SecureString $pwd -AsPlainText -Force
Set-AzKeyVaultSecret -VaultName $VaultName -Name "restic-${BucketName}-repo-key" -SecretValue $secure

# credentials from Key Vault into env vars — never printed
$env:AWS_ACCESS_KEY_ID     = Get-AzKeyVaultSecret -VaultName $VaultName -Name "b2-${BucketName}-key-id" -AsPlainText
$env:AWS_SECRET_ACCESS_KEY = Get-AzKeyVaultSecret -VaultName $VaultName -Name "b2-${BucketName}-application-key" -AsPlainText
$env:RESTIC_PASSWORD       = Get-AzKeyVaultSecret -VaultName $VaultName -Name "restic-${BucketName}-repo-key" -AsPlainText
$env:RESTIC_REPOSITORY     = "s3:s3.eu-central-003.backblazeb2.com/${BucketName}/gate"

try {
  # test payload with known content
  $src = "$env:TEMP\m1-gate-src"
  New-Item -ItemType Directory -Force $src | Out-Null
  "homelab M1 gate proof" | Set-Content "$src\proof.txt"

  # the proof
  restic init
  restic backup $src --tag m1-gate
  Remove-Item "$env:TEMP\m1-gate-restore" -Recurse -Force -ErrorAction SilentlyContinue
  restic restore latest --target "$env:TEMP\m1-gate-restore"
  restic snapshots

  # verify the restored file matches the source byte-for-byte — the hash comparison is
  # the gate (restic restore may exit 1 on Windows over a directory-timestamp metadata
  # error while all content restores fine; -Force is required because restic preserves
  # the Hidden attribute on restored directories; target cleared above so a failed
  # restore cannot false-match a stale proof.txt)
  $hash = (Get-FileHash "$src\proof.txt").Hash
  $restored = Get-ChildItem "$env:TEMP\m1-gate-restore" -Recurse -Force -Filter proof.txt | Select-Object -First 1
  if (-not $restored -or (Get-FileHash $restored.FullName).Hash -ne $hash) { throw 'RESTORE MISMATCH - gate FAILED' }
  'RESTORE OK - hashes match'
} finally {
  # cleanup — credentials leave the session even on failure (CR remark)
  Remove-Item Env:AWS_ACCESS_KEY_ID, Env:AWS_SECRET_ACCESS_KEY, Env:RESTIC_PASSWORD, Env:RESTIC_REPOSITORY
}
```

Retention per ADR 02 amendment: `restic forget --keep-daily 30 --keep-monthly 12`. Object
Lock note: pruned packs are not reclaimable by B2 for up to 30 days after prune.

**Gate passes when init + backup + restore (with content verification) all succeed from the
LAN workstation.** M2 (#247) unblocks. The gate repo is generic — its own prefix (`gate/`),
never the bucket root; workload repos (like Authentik's in §2) are set up in their own
sections.

> **Execution record — 2026-12-27 (executed by the agent on the operator's workstation,
> per operator instruction):** restic 0.20.0 installed via winget. Repo password generated
> by CSPRNG script and stored in KV (`restic-homelab-restic-bysxdb-repo-key`, version
> `6532f8d552084090a42c3075b4b4e68c`) — value never printed. `restic init`
> created repository `9c1b842453` at
> `s3:s3.eu-central-003.backblazeb2.com/homelab-restic-bysxdb/authentik`; backup snapshots
> `ad11e90b` + `7fe936fd` (tag `m1-gate`, 23 B test file); restore content-verified —
> SHA256 `6EC322A55863B3C826903846B8D77A8FBD5DDD555CCD30ADF937D58E6D46B4C3` identical
> source vs restored. Two Windows quirks found and worked around: restic restore exits 1
> on a directory-timestamp metadata error while all content restores (gate on the hash,
> not the exit code), and restored directories keep the Hidden attribute
> (`Get-ChildItem` needs `-Force`). **§1 complete — M2 (#247) unblocked.**
>
> **Note — 2026-12-27:** the executed gate ran with the `authentik/` prefix (pre-correction
> script), so the repo it created is the §2 repo — see Repo status there. The script above now
> uses the `gate/` prefix so future runs never write repo files to the bucket root.

## 2. Backup pair, restore rehearsal, rebuild gate  ⏸ needs confirmation

The pair is **PostgreSQL dump + `AUTHENTIK_SECRET_KEY`** — MFA secrets and encrypted fields
are unreadable without the key (ADR 44 item 7). Interim target: **restic → Backblaze B2**
(ADR 49/50) until the TrueNAS target exists (ADR 44 amendment 2026-12-20); re-point when it
does. The repository follows ADR 50's shape — `s3:s3.eu-central-003.backblazeb2.com/homelab-restic-bysxdb/authentik`
over B2's S3-compatible endpoint (EU-Central, Frankfurt); runbook 07's Azure Blob path is
superseded by ADR 50.

> **Repo status (setup moved here from runbook 58, operator decision 2026-12-27):** the repo
> **already exists** at the `authentik/` prefix — repo ID `9c1b842453`, initialized 2026-12-27
> during the §1 gate execution (pre-correction script, then in runbook 58). `restic init` is a no-op; the repo
> is valid and usable as-is. Object Lock compliance mode (30 days) blocks removal before
> ~2027-01-26. Repo password: KV `homelab-bysxdb-kv` → secret `restic-homelab-restic-bysxdb-repo-key`.
> S3 credentials: same vault → secrets `b2-homelab-restic-bysxdb-key-id` +
> `b2-homelab-restic-bysxdb-application-key` (key `00323ba1124cb3c0000000009`, bucket-restricted;
> capabilities include `listBuckets` + `listAllBucketNames`, required by the S3 API for
> restricted keys).

**Backup — from a LAN workstation with restic installed and the B2 S3 credentials in the
environment (`AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` from Key Vault, never printed):**

```sh
export RESTIC_REPOSITORY="s3:s3.eu-central-003.backblazeb2.com/homelab-restic-bysxdb/authentik"
export RESTIC_PASSWORD=<restic repo key from Key Vault: restic-homelab-restic-bysxdb-repo-key>   # ADR 50
restic cat config >/dev/null 2>&1 || restic init   # no-op: repo 9c1b842453 already exists (see Repo status above)

# 1. dump on the guest, streamed to the controller (no intermediate on the guest)
ssh fleetadm@192.168.2.250 'sudo docker compose -f /opt/authentik/docker-compose.yml exec -T postgresql \
  pg_dump -U authentik authentik' > /secure/tmp/authentik-pg.sql

# 2. place the secret key beside the dump in a root-only temp file (never printed).
#    Aborts on an empty Key Vault lookup; WriteAllText adds no trailing newline, so the
#    restored key stays byte-identical to the Key Vault value.
umask 077
pwsh -NoProfile -Command "\$s = Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name authentik-secret-key -AsPlainText; if ([string]::IsNullOrEmpty(\$s)) { throw 'Key Vault lookup returned empty - aborting before archiving' }; [IO.File]::WriteAllText('/secure/tmp/authentik-secret-key.txt', \$s)"

# 3. back up the pair, apply retention, then shred the local copies
restic backup /secure/tmp/authentik-pg.sql /secure/tmp/authentik-secret-key.txt \
  --tag authentik --tag identity-pair
restic forget --tag authentik --keep-daily 30 --keep-monthly 12 --prune
shred -u /secure/tmp/authentik-pg.sql /secure/tmp/authentik-secret-key.txt
restic snapshots --tag authentik
```

**Restore rehearsal — the gate:**

```sh
restic restore latest --tag authentik --target /secure/tmp/authentik-restore
ls -l /secure/tmp/authentik-restore          # → authentik-pg.sql + authentik-secret-key.txt

# rebuild gate: stand a throwaway stack from the repo + the restored pair
# (fresh guest or container, /opt/authentik from git, env from the restored secret,
#  postgres seeded with the restored dump), then prove a login works — ADR 44 item 11.
# Record the RTO, then shred the restored secrets:
shred -u /secure/tmp/authentik-restore/authentik-secret-key.txt /secure/tmp/authentik-restore/authentik-pg.sql
```

Re-point the repository to the TrueNAS target when it exists (ADR 44 amendment 2026-12-20).

## Verification Checklist

- [x] restic installed; repo password in KV; gate init + backup + restore content-verified (§1, 2026-12-27)
- [ ] Backup pair taken to B2; restore rehearsal done; rebuild gate proven; RTO recorded (§2)

## Follow-ups

- **Backup re-point** — move the pair from interim B2 to the TrueNAS target when the
  cutover (idea 17 → superseding ADR 29) lands (ADR 44 amendment 2026-12-20).

## References

- [Runbook 54](54-deploy-authentik.md) — the Authentik init · [runbook 07](07-restic-backup.md) — restic patterns
- [ADR 49](../decisions/49-backup-3-2-1-strategy.md) · [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) · [Issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226)
