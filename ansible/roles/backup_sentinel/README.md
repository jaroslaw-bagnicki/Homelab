# backup_sentinel role

Automates the **protected-sentinel rotation** for the FreeIPA guest backup
([runbook 48](../../../../docs/runbooks/48-freeipa-backup-restore.md) §4, ADR 49) on `pve2`.

## What it does

1. **Ensures the `vzdump` cluster job exists** — idempotent `pvesh get`/`create` of job
   `cb498751-e59c-4355-8636-912f1001cbbd`: node `pve2`, storage `local`, vmid `250`,
   daily `02:30`, `snapshot` + `zstd`, `keep-daily=7`, `repeat-missed` (runbook 48 §2).
2. Installs `/usr/local/sbin/freeipa-sentinel-rotate` plus a systemd oneshot unit and a
   daily timer (`03:15`, `Persistent=true` — same catch-up semantics as the job).

## Rotation script invariants

- Exactly **one** protected artefact at any time: the script **protects the verified
  newest first, then releases** any previous sentinel — never the reverse, so a
  prune-exempt copy always exists.
- The newest artefact is **verified before** it may become the sentinel: size floor
  (1 GiB; measured artefact ≈ 1.71 GiB) and, for `.zstd`, `zstd -t` on the file. On any
  failure the flags are left untouched and the error goes to the journal (tag
  `freeipa-sentinel-rotate`), which Fluent Bit already ships to VictoriaLogs.
- If the newest is already the sentinel, the run is a no-op.

## Deploy

```powershell
ansible-playbook ansible/playbooks/playbook-pve2.yml --diff
```

Run only after CR. After the first timer run, verify with
`pvesh get /nodes/pve2/storage/local/content --content backup --vmid 250` that exactly the
newest volid shows `protected: 1`.
