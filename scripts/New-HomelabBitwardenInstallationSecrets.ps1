#!/usr/bin/env pwsh
param(
    [Parameter(Mandatory=$true)]
    [string]$InstallationId,

    [Parameter(Mandatory=$true)]
    [string]$InstallationKey,

    [switch]$Force
)

# Stores the Bitwarden self-hosted installation ID/key (obtained from https://bitwarden.com/host/)
# in Key Vault. Values are accepted as parameters — never hardcoded, never printed.
# The bitwarden_stack role fetches them at deploy time (runbook 60 §4).

$vault = "homelab-bysxdb-kv"
$pairs = [ordered]@{
    "bitwarden-installation-id"  = $InstallationId
    "bitwarden-installation-key" = $InstallationKey
}

foreach ($name in $pairs.Keys) {
    $exists = $null
    try {
        $exists = Get-AzKeyVaultSecret -VaultName $vault -Name $name -ErrorAction Stop
    } catch {
        $missing = $_.Exception.Message -match 'SecretNotFound|not found'
        if (-not $missing -and $_.Exception.Response) {
            $missing = $_.Exception.Response.StatusCode.value__ -eq 404
        }
        if (-not $missing) { throw }
    }

    if ($exists) {
        if ($Force) {
            Write-Warning "Secret '${name}' already exists. Overwriting."
        } else {
            Write-Warning "Secret '${name}' already exists. Use -Force to rotate."
            continue
        }
    }

    Set-AzKeyVaultSecret -VaultName $vault -Name $name `
        -SecretValue (ConvertTo-SecureString $pairs[$name] -AsPlainText -Force) `
        -ErrorAction Stop |
        Out-Null

    Write-Host "Secret '${name}' provisioned in '${vault}'."
}

Write-Host "Done. The bitwarden_stack role fetches both at deploy time and renders settings.env (0600)."
Write-Host "Rotation: re-run with -Force and new values from bitwarden.com/host, then re-run the workload playbook."
