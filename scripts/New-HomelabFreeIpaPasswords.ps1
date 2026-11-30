#!/usr/bin/env pwsh

$vault = "homelab-bysxdb-kv"
$secrets = @(
    "freeipa-directory-manager-password",
    "freeipa-admin-password",
    "freeipa-test-user-password",
    "freeipa-operator-password"
)

# Alphanumeric generator, matching the other password scripts — no +/ or = punctuation.
$alphabet = [char[]]((48..57) + (65..90) + (97..122))
# Base32 alphabet (RFC 4648) — what `ipa otptoken-add --otpkey` accepts; hex is rejected.
$base32Alphabet = [char[]]"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"

function Test-SecretExists([string]$Name) {
    try {
        Get-AzKeyVaultSecret -VaultName $vault -Name $Name -ErrorAction Stop | Out-Null
        return $true
    } catch {
        $missing = $_.Exception.Message -match 'SecretNotFound|not found'
        if (-not $missing -and $_.Exception.Response) {
            $missing = $_.Exception.Response.StatusCode.value__ -eq 404
        }
        if (-not $missing) { throw }
        return $false
    }
}

function New-RandomString([char[]]$Chars, [int]$Length) {
    -join (1..$Length | ForEach-Object { $Chars[[Security.Cryptography.RandomNumberGenerator]::GetInt32(0, $Chars.Length)] })
}

foreach ($secretName in $secrets) {
    if (Test-SecretExists $secretName) {
        Write-Warning "Secret '${secretName}' already exists - nothing written."
        continue
    }

    [string]$pw = New-RandomString $alphabet 32

    Set-AzKeyVaultSecret -VaultName $vault -Name $secretName `
        -SecretValue (ConvertTo-SecureString $pw -AsPlainText -Force) `
        -ErrorAction Stop |
        Out-Null

    Write-Host "Secret '${secretName}' provisioned in '${vault}'."
}

# TOTP seed for the operator's uTrust FIDO2 NFC+ token (runbook 49 §2): 32
# base32 chars = 160 bits, the FreeIPA default TOTP key size. Programmed into
# the token with the uTrust Key Manager, then registered via
# `ipa otptoken-add --otpkey`. Never overwritten.
$seedSecret = "freeipa-operator-totp-seed"
if (Test-SecretExists $seedSecret) {
    Write-Warning "Secret '${seedSecret}' already exists - nothing written."
} else {
    [string]$seed = New-RandomString $base32Alphabet 32
    Set-AzKeyVaultSecret -VaultName $vault -Name $seedSecret `
        -SecretValue (ConvertTo-SecureString $seed -AsPlainText -Force) `
        -ErrorAction Stop |
        Out-Null
    Write-Host "Secret '${seedSecret}' provisioned in '${vault}'."
}

Write-Host "The freeipa_server role fetches the Directory Manager and admin passwords at install time."
Write-Host "The test-user password is used interactively for 'ipa passwd m1test' in runbook 41."
Write-Host "The operator password and TOTP seed feed the freeipa_operator role (runbook 49)."
Write-Host "Rotating the IPA admin or Directory Manager password is a coordinated ipa/kadmin operation; this script never overwrites existing secrets."
