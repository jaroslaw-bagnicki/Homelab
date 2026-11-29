# backup_sentinel role

Sentinel rotation for the FreeIPA guest backup ([runbook 48](../../../../docs/runbooks/48-freeipa-backup-restore.md)
§4) on `pve2`: two copy tasks install `/usr/local/sbin/freeipa-sentinel-rotate` and
`/etc/cron.d/freeipa-sentinel-rotate` (daily 03:15, after the 02:30 `vzdump` job).

The script protects the **newest** VM 250 artefact as the single prune-exempt sentinel and
releases the rest, after a 1 GiB size floor (a truncated artefact is never pinned). It is
safe to unprotect-all-then-protect-newest because prune only runs inside the 02:30 job.
A missed cron run (node off) just rotates the next day; the old sentinel stays protected.

## Deploy

```powershell
ansible-playbook ansible/playbooks/playbook-pve2.yml --diff
```

Run only after CR. Verify: `pvesh get /nodes/pve2/storage/local/content --content backup
--vmid 250` shows exactly the newest volid with `protected: 1`; logs under journal tag
`freeipa-sentinel-rotate`.
