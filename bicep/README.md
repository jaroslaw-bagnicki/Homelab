# Bicep

Infrastructure as Code for Azure resources shared across the Homelab — monitoring stack, Key Vault, and SSH keys. Deployed from the dev container via PowerShell.

## Quickstart

```powershell
.\bicep\Deploy-HomelabAzResources.ps1
```

Idempotent — safe to re-run on an already-deployed resource group. Only adds or updates resources.

## Structure

| Path | Purpose |
|---|---|
| `main.bicep` | All Azure resource definitions |
| `Deploy-HomelabAzResources.ps1` | Deploys `main.bicep` via `New-AzResourceGroupDeployment` |
| `entra/freeipa-idp.bicep` | **Tenant-scoped** FreeIPA external-IdP app registration (`Microsoft.Graph/applications`) |
| `entra/bicepconfig.json` | Declares the `microsoftGraphV1_0` extension the Entra template imports |
| `Deploy-HomelabFreeIpaIdpApp.ps1` | Deploys `entra/freeipa-idp.bicep` and writes the `entra-idp-*` secrets to Key Vault |

## What `main.bicep` creates

| Resource | Name | Purpose |
|---|---|---|
| Log Analytics workspace | `homelab-law` | Metric & log sink for Arc servers (PerGB2018, 5 GB/month free) |
| Data Collection Rule | `homelab-vm-dcr` | VM Insights meta-counter (`\VmInsights\DetailedMetrics`) → `InsightsMetrics` table @ 60s |
| DCR associations | `{machine}-vm-dcr-association` | One per Arc server, links each to the shared DCR |
| Azure Monitor Agent | `AzureMonitorAgent` | One AMA extension per Arc server (`AzureMonitorLinuxAgent`, auto-upgrade enabled) |
| Key Vault | `homelab-{suffix}-kv` | RBAC-only, stores SSH keys and secrets |

## Entra ID app registration (`entra/`)

`main.bicep` is subscription/resource-group scoped Azure infrastructure. An **app registration is a
directory object**, so the FreeIPA external-IdP client lives in its own **tenant-scoped** template:

```powershell
.\bicep\Deploy-HomelabFreeIpaIdpApp.ps1
```

`New-AzTenantDeployment` deploys `entra/freeipa-idp.bicep`, then the script mints the client secret and
writes `entra-idp-tenant-id`, `entra-idp-client-id` and `entra-idp-client-secret` to
`homelab-bysxdb-kv`. Consumer: the `freeipa_idp` role, [runbook 49](../docs/runbooks/49-freeipa-pilot-client.md) §2.

**Why the secret is not in the template.** The Microsoft Graph Bicep schema exposes
`passwordCredentials.secretText` as **read-only** — a secret cannot be minted from Bicep. Storing one
in the template would put it in the JSON, the deployment log and the deployment history. The script
mints it through `New-AzADAppCredential` and passes the value directly to Key Vault, so it exists in
exactly one place.

**Rotation** — re-run the script. It mints a new secret, updates Key Vault, then prunes the superseded
registration credentials so the tenant never accumulates orphaned secrets.

## Relationship to Ansible

| Layer | Tool | Scope |
|---|---|---|
| Host provisioning | Ansible | OS hardening, Docker, Arc agent binary |
| Arc enrollment | Ansible (`azure_arc` role) | Installs `azcmagent`, fetches SPN secret from Key Vault, runs `azcmagent connect` |
| Cloud-side resources | Bicep | Monitoring, extensions, DCRs, Key Vault |

Ansible runs first (on the bare host), then Bicep deploys cloud resources. The Arc agent must be enrolled in Azure before Bicep can deploy the AMA extension.

## Deployment notes

- **Region**: `polandcentral` (Warsaw — closest Azure region)
- **Resource group**: `homelab-rg`
- **Incremental mode**: re-running only adds/updates, never deletes
- The AMA extension (`AzureMonitorLinuxAgent`) is deployed via `Microsoft.HybridCompute/machines/extensions` — this requires the Arc server to already be enrolled
- `\VmInsights\DetailedMetrics` is a VM Insights meta-counter that the agent expands into the full perf counter set (CPU, Memory, Disk, Network)

## Known limitations

- **Ubuntu 26.04 not supported**: AMA fails on the physical `homelab` server (Ubuntu 26.04) with `Unsupported operating system` (exit code 51). Root cause: Ubuntu 26.04 ships Python 3.14 which removed `crypt`/`imp` modules, breaking extensions that depend on older Python versions. Tracked upstream: [Azure/azure-linux-extensions#2173](https://github.com/Azure/azure-linux-extensions/issues/2173)
- **Arc agent `extd` crash**: The `gc_linux_service` (extd service) has a memory corruption bug (`double free or corruption`) triggered on restart. If extension deployment gets stuck at "Creating", restart the service on the Arc server: `sudo systemctl restart extd`
- `cloudlab` (Ubuntu 24.04) is fully supported — no issues expected

---

**References:**
- [Runbook 6a: Azure Monitor Setup](../docs/runbooks/06a-azure-monitor.md)
- [ADR 09: Azure Monitor via Arc](../docs/decisions/09-azure-monitor-via-arc.md)
- [Research 17: Arc VM Insights root cause](../docs/research/17-arc-vm-insights-setup.md)
- [VM enable monitoring docs](https://learn.microsoft.com/en-us/azure/azure-monitor/vm/vm-enable-monitoring)
