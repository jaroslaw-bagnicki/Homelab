# Retire a Fleet Node — Config, Credentials, Records

> Tear down a retired host's remaining traces: repo config, Azure credentials, DNS and
> state docs. Worked example: the `cloudlab` Contabo VPS (destroyed 2026-12-16; stack
> migration in [runbook 47](47-migrate-cloudlab-docker-to-lab.md), repo cleanup in
> [PR #227](https://github.com/jaroslaw-bagnicki/Homelab/pull/227)). Reuse for the next
> retirement — `nas` when [#187](https://github.com/jaroslaw-bagnicki/Homelab/issues/187) lands.
>
> ⚠ **Destructive.** Secret and resource deletion cannot be undone (Key Vault soft-delete
> holds names ~90 days unless purged). **List first, and confirm with the operator before
> every delete** — never delete on your own judgment.
>
> ⚠ **Rules.** Azure via **Az PowerShell only** (never `az` CLI); never print, log or commit
> secret values (the repo is public); run destructive commands **bare in the persistent
> terminal** so the operator watches them live.

## 1. Pre-flight — confirm the host is really gone

- [ ] Provider termination confirmed (portal/billing), not just "powered off"
- [ ] Workloads migrated and verified on the target host (cloudlab: runbook 47, issue #44)

## 2. Repo config — remove the host from operational config

- [ ] Inventory group/entry, `host_vars/<host>.yml`, host-only playbooks deleted
- [ ] Dead defaults, host assertions (`inventory_hostname in [...]`) and
      `groups['all'] | difference([...])` exclusions cleaned
- [ ] Host key scripts deleted; agent-facing docs updated (skills, AGENTS.md, devcontainer)
- [ ] Bicep: host resources removed from `bicep/main.bicep` (`bicep build` to verify)
- [ ] State docs: 🪦 tombstone rows kept, What's Next row removed, CHANGELOG entry added
- Worked example: [PR #227](https://github.com/jaroslaw-bagnicki/Homelab/pull/227)

## 3. Azure credentials — list first, confirm, then delete

Vault `homelab-bysxdb-kv`, resource group `homelab-rg` (subscription/tenant IDs in
`ansible/roles/azure_arc/defaults/main.yml`; `Set-AzContext` to that subscription first).

- [ ] `Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv` — names only, filter for the host
- [ ] `Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -InRemovedState` — soft-deleted too
- [ ] `Get-AzSshKey -ResourceGroupName homelab-rg` — SSH public-key resources
- [ ] `Get-AzResource -ResourceGroupName homelab-rg` — Arc machines
      (`Microsoft.HybridCompute/machines`), extensions, DCR associations
- [ ] **Present the found names and WAIT for operator confirmation**
- [ ] On confirmation, delete bare in the terminal, e.g.:
      `Remove-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name <host>-vps-key-priv -Force`
      `Remove-AzSshKey -ResourceGroupName homelab-rg -Name <host>-vps-key -Force`
      `Remove-AzResource -ResourceGroupName homelab-rg -ResourceName <host> -ResourceType Microsoft.HybridCompute/machines -Force`
- [ ] Optional, on explicit request only: purge soft-deleted secrets so names are freed
      (`Remove-AzKeyVaultSecret -VaultName ... -Name ... -InRemovedState -Force`)

## 4. External checks (owner actions)

- [ ] DNS records pointing at the old IP/hostnames removed
- [ ] Provider portal: no residual billing or resources
- [ ] Monitoring dashboards/alerts scoped to the host retired

## 5. Verify and record

- [ ] Re-list: secrets, SSH keys, Arc resources — the host is absent everywhere
- [ ] `ansible-inventory --list` shows no trace; no playbook targets the host
- [ ] Report found / deleted / left (names only) — record as a PR or issue comment
