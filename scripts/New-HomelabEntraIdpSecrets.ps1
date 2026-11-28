#!/usr/bin/env pwsh
# Provisions the Entra ID / FreeIPA external-IdP secrets in Key Vault (issue #164 M3,
# runbook 49 §2). Unlike New-HomelabFreeIpaPasswords.ps1 the values are NOT generated:
# they come from the Entra tenant (app registration, operator object) and are pasted
# interactively. The script never overwrites an existing secret.
#
# Sanitization: the public repo carries only the secret NAMES and example.com
# placeholders. Real values (tenant ID, client ID, operator mail/oid) live only here
# and in the tenant.

$vault = "homelab-bysxdb-kv"

$secrets = @(
    @{ Name = "entra-idp-tenant-id";        Hint = "Entra tenant ID (Directory ID) from the tenant Overview page" },
    @{ Name = "entra-idp-client-id";        Hint = "Application (client) ID of the FreeIPA app registration (runbook 49 §2)" },
    @{ Name = "entra-idp-client-secret";    Hint = "Client secret VALUE - only for a confidential client; leave empty for a public (device-code) client" },
    @{ Name = "freeipa-operator-mail";      Hint = "The operator's Entra account address (mail), e.g. the real domain - NOT example.com" },
    @{ Name = "freeipa-operator-entra-oid"; Hint = "Object ID (oid) of the operator's user object in Entra" }
)

foreach ($s in $secrets) {
    $exists = $null
    try {
        $exists = Get-AzKeyVaultSecret -VaultName $vault -Name $s.Name -ErrorAction Stop
    } catch {
        $missing = $_.Exception.Message -match 'SecretNotFound|not found'
        if (-not $missing -and $_.Exception.Response) {
            $missing = $_.Exception.Response.StatusCode.value__ -eq 404
        }
        if (-not $missing) { throw }
    }

    if ($exists) {
        Write-Warning "Secret '$($s.Name)' already exists - nothing written."
        continue
    }

    Write-Host "Paste $($s.Hint):"
    $value = Read-Host -AsSecureString
    if ([Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($value)).Length -eq 0) {
        Write-Host "Empty value - skipping '$($s.Name)'. Re-run to set it."
        continue
    }

    Set-AzKeyVaultSecret -VaultName $vault -Name $s.Name -SecretValue $value -ErrorAction Stop | Out-Null
    Write-Host "Secret '$($s.Name)' provisioned in '$vault'."
}

Write-Host "The freeipa_idp role fetches these at run time; nothing is written to the repo."
Write-Host "The per-host enrolment OTP (freeipa-client-otp-<host>) is stored separately in runbook 49 §6 after 'ipa host-add --random'."
