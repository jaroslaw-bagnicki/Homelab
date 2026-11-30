param(
    [string] $AppDisplayName = 'FreeIPA LAB.INTERNAL',
    [string] $VaultName = 'homelab-bysxdb-kv',
    [int] $SecretLifetimeMonths = 24
)

$ErrorActionPreference = 'Stop'

# Deploys the FreeIPA external-IdP app registration and provisions the three secrets
# the freeipa_idp role reads at run time (runbook 49 §2). Bicep owns the registration;
# the secret is minted here because no Bicep-visible Graph property returns secretText.
$template = Join-Path $PSScriptRoot 'entra/freeipa-idp.bicep'

$deployment = New-AzTenantDeployment `
    -Name "freeipa-idp-$(Get-Date -Format yyyyMMddHHmmss)" `
    -TemplateFile $template `
    -AppDisplayName $AppDisplayName `
    -Location 'polandcentral'

if ($deployment.ProvisioningState -ne 'Succeeded') {
    throw "Deployment failed: $($deployment.ProvisioningState)"
}

$appId = $deployment.Outputs['applicationId'].Value
$tenantId = (Get-AzContext).Tenant.Id
Write-Host "App registration '$AppDisplayName' ready (appId $appId)." -ForegroundColor Green

# Rotation is additive: a fresh secret is created and Key Vault updated; the old
# registration secret is then pruned to its newest one, so a rotation never leaves
# an unaccounted credential behind.
$password = New-AzADAppCredential -ApplicationId $appId -EndDate (Get-Date).AddMonths($SecretLifetimeMonths)

Write-Host "Client secret minted (keyId $($password.KeyId), expires $($password.EndDateTime))." -ForegroundColor Green

$old = Get-AzADAppCredential -ApplicationId $appId | Where-Object { $_.KeyId -ne $password.KeyId }
foreach ($credential in $old) {
    Remove-AzADAppCredential -ApplicationId $appId -KeyId $credential.KeyId
    Write-Host "Pruned superseded secret $($credential.KeyId)." -ForegroundColor DarkGray
}

$secrets = @(
    @{ Name = 'entra-idp-tenant-id'; Value = $tenantId }
    @{ Name = 'entra-idp-client-id'; Value = $appId }
    @{ Name = 'entra-idp-client-secret'; Value = $password.SecretText }
)

foreach ($s in $secrets) {
    $secure = ConvertTo-SecureString -String $s.Value -AsPlainText -Force
    Set-AzKeyVaultSecret -VaultName $VaultName -Name $s.Name -SecretValue $secure -Expires $password.EndDateTime | Out-Null
    Write-Host "Secret '$($s.Name)' written to '$VaultName'." -ForegroundColor Green
}

Remove-Variable password, secrets -Force
[System.GC]::Collect()

Write-Host ''
Write-Host "Tenant id : $tenantId"
Write-Host "Client id : $appId"
Write-Host "Secret    : stored in '$VaultName/entra-idp-client-secret' — never printed, never in the repo."
Write-Host 'Next: run freeipa-idp-playbook.yml (runbook 49 §5).' -ForegroundColor Cyan
