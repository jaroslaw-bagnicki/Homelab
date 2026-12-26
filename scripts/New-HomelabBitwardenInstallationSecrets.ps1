#!/usr/bin/env pwsh
param(
    [switch]$Force
)

# Stores the Bitwarden self-hosted installation ID/key (from https://bitwarden.com/host/)
# in Key Vault. Input is MASKED: Read-Host -AsSecureString never echoes the values on
# screen and keeps them out of the command line and shell history. The SecureStrings go
# straight into Set-AzKeyVaultSecret — never converted to plaintext in this script.
# The bitwarden_stack role fetches them at deploy time (runbook 60 §4).

$vault = "homelab-bysxdb-kv"
$names = @("bitwarden-installation-id", "bitwarden-installation-key")

# Preflight BOTH names together — the ID and key must be stored as a matching pair.
# If either exists, abort unless -Force is passed (which overwrites both as a pair).
$existing = @()
foreach ($name in $names) {
    try {
        $null = Get-AzKeyVaultSecret -VaultName $vault -Name $name -ErrorAction Stop
        $existing += $name
    } catch {
        $missing = $_.Exception.Message -match 'SecretNotFound|not found'
        if (-not $missing -and $_.Exception.Response) {
            $missing = $_.Exception.Response.StatusCode.value__ -eq 404
        }
        if (-not $missing) { throw }
    }
}

if ($existing.Count -gt 0 -and -not $Force) {
    Write-Warning "Secret(s) already exist in '${vault}': $($existing -join ', ')."
    Write-Warning "The installation ID and key must be stored as a matching pair."
    Write-Warning "Re-run with -Force to overwrite BOTH, or remove the existing secret(s) first."
    exit 1
}

Write-Host "Enter the Bitwarden installation ID and key from https://bitwarden.com/host/ (input is masked)."
$securePairs = [ordered]@{
    "bitwarden-installation-id"  = Read-Host "Installation ID" -AsSecureString
    "bitwarden-installation-key" = Read-Host "Installation key" -AsSecureString
}

foreach ($name in $securePairs.Keys) {
    if ($existing -contains $name) {
        Write-Warning "Secret '${name}' already exists. Overwriting (pair mode)."
    }

    Set-AzKeyVaultSecret -VaultName $vault -Name $name `
        -SecretValue $securePairs[$name] `
        -ErrorAction Stop |
        Out-Null

    Write-Host "Secret '${name}' provisioned in '${vault}'."
}

Write-Host "Done. Both secrets stored as a pair. The bitwarden_stack role fetches them at deploy time and renders settings.env (0600)."
Write-Host "Rotation: re-run with -Force; input is masked again."
