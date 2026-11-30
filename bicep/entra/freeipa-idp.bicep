// FreeIPA external IdP — Entra ID app registration (issue #164 M3, runbook 49 §2).
// Tenant-scoped: an app registration is a directory object, not an Azure resource.
//
// CONFIDENTIAL client — `isFallbackPublicClient: false` is the declarative form of
// "do not allow public client flows" (owner decision 2026-11-28). The OAuth2 device
// authorization grant still works: `ipa-otpd` sends the client_id to the devicecode
// endpoint and authenticates the token request with the secret.
//
// The client SECRET is deliberately absent — the Graph schema exposes no writable
// secretText, so a secret cannot be minted from Bicep. `bicep/Deploy-HomelabFreeIpaIdpApp.ps1`
// creates it and writes it straight to Key Vault, where it is only ever read.

targetScope = 'tenant'

extension microsoftGraphV1_0

param appDisplayName string = 'FreeIPA LAB.INTERNAL'

// Microsoft Graph OIDC scopes the FreeIPA `microsoft` IdP template requests
// (openid email; profile supplies the name claims). Delegated scopes only.
var graphAppId = '00000003-0000-0000-c000-000000000000'
var graphOidcDelegatedScopes = [
  '37f7f235-527c-4136-accd-4a02d197296e' // openid
  '64a6cdd6-aab1-4aaf-94b8-3cc8405e90d0' // email
  '14dad69e-099b-42c9-810b-d99d92d6a8c4' // profile
]

resource freeIpaIdpApp 'Microsoft.Graph/applications@v1.0' = {
  uniqueName: 'freeipa-lab-internal-idp'
  displayName: appDisplayName
  signInAudience: 'AzureADMyOrg'
  isFallbackPublicClient: false
  tags: [
    'homelab'
    'freeipa'
  ]
  requiredResourceAccess: [
    {
      resourceAppId: graphAppId
      resourceAccess: [for scope in graphOidcDelegatedScopes: {
        id: scope
        type: 'Scope'
      }]
    }
  ]
}

// Created explicitly so the app's presence in the tenant is deterministic — otherwise
// the service principal appears on first use, which is neither reviewable nor repeatable.
resource freeIpaIdpSp 'Microsoft.Graph/servicePrincipals@v1.0' = {
  appId: freeIpaIdpApp.appId
  appRoleAssignmentRequired: false
  tags: [
    'homelab'
    'freeipa'
  ]
}

output applicationId string = freeIpaIdpApp.appId
output servicePrincipalId string = freeIpaIdpSp.id
