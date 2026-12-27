# Authentik backup pair, restore rehearsal, rebuild gate

> ⚠ **Provenance.** Section moved verbatim from runbook 54 §10 (via the short-lived
> runbook 55) on 2026-12-20. **Authored, NOT executed** — every step ⏸ operator
> confirmation. Decisions: [ADR 44](../decisions/44-authentik-identity-provider.md)
> item 7 · [ADR 49](../decisions/49-backup-3-2-1-strategy.md) ·
> [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md).

## 1. Backup pair, restore rehearsal, rebuild gate  ⏸ needs confirmation

The pair is **PostgreSQL dump + `AUTHENTIK_SECRET_KEY`** — MFA secrets and encrypted fields
are unreadable without the key (ADR 44 item 7). Interim target: **restic → Backblaze B2**
(ADR 49/50) until the TrueNAS target exists (ADR 44 amendment 2026-12-20); re-point when it
does. The repository follows ADR 50's shape — `s3:s3.eu-central-003.backblazeb2.com/homelab-restic-bysxdb/authentik`
over B2's S3-compatible endpoint (EU-Central, Frankfurt); runbook 07's Azure Blob path is
superseded by ADR 50.

> **Repo status (setup moved here from runbook 58, operator decision 2026-12-27):** the repo
> **already exists** at the `authentik/` prefix — repo ID `9c1b842453`, initialized 2026-12-27
> during runbook 58's gate execution (pre-correction script). `restic init` is a no-op; the repo
> is valid and usable as-is. Object Lock compliance mode (30 days) blocks removal before
> ~2026-01-26. Repo password: KV `homelab-bysxdb-kv` → secret `restic-homelab-restic-bysxdb-repo-key`.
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
restic forget --tag authentik --keep-daily 7 --keep-weekly 4 --prune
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

- [ ] Backup pair taken to B2; restore rehearsal done; rebuild gate proven; RTO recorded

## Follow-ups

- **Backup re-point** — move the pair from interim B2 to the TrueNAS target when the
  cutover (idea 17 → superseding ADR 29) lands (ADR 44 amendment 2026-12-20).

## References

- [Runbook 54](54-deploy-authentik.md) — the Authentik init · [runbook 07](07-restic-backup.md) — restic patterns
- [ADR 49](../decisions/49-backup-3-2-1-strategy.md) · [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) · [Issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226)
