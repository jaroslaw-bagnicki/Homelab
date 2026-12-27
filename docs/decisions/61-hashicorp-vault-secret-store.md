# HashiCorp Vault as the Fleet Secret Store — Azure Key Vault Replacement

**Date:** 2026-12-27  
**Status:** Accepted

---

## Context

Azure Key Vault `homelab-bysxdb-kv` is load-bearing: the consumer inventory in
[idea 14](../ideas/14-self-hosted-secret-store.md) lists ten-plus readers — step-ca provisioner
password, VictoriaLogs basic auth, zot `htpasswd`, OpenCode instance passwords, Netdata stream key,
fluentbit/technitium service passwords, the CA root certificate, the fleet SSH key
([ADR 28](28-fleet-admin-account-and-key.md)) — fetched at playbook time via `azure.azcollection`
lookups and created by the `New-Homelab*` PowerShell scripts. Every playbook run therefore depends
on an Azure subscription, a service principal and a network path out of the LAN.
[ADR 60](60-ansible-hosts-control-plane-workloads.md) already records the secrets-path redesign as
a forcing function of the deployment-authority split ("Vault planned, AKV today").

[Idea 14](../ideas/14-self-hosted-secret-store.md) opened the replacement workstream;
[research 46 §1.4](../research/46-identity-and-access-stack.md) compared Vault, Infisical and
Bitwarden Secrets Manager, and [research 22](../research/22-infisical-for-homelab-secret-management.md)
evaluated Infisical in depth. Operator requirements set on 2026-12-27: free or under $20/year,
secret scopes, OIDC for operator access; workload identities nice-to-have. The primary
driver predates them — [idea 14](../ideas/14-self-hosted-secret-store.md) (2026-10-25) was
triggered by the goal of **dropping the public-cloud dependency**: self-hosted is
preferred wherever it can be. Scope is
machine/automation secrets only — the human password manager is settled separately
([ADR 58](58-bitwarden-lite-password-manager.md), [ADR 59](59-bitwarden-lite-implementation.md)).

## Decision

1. **Adopt self-hosted HashiCorp Vault** as the fleet secret store replacing Azure Key Vault for
   automation secrets — driven by the goal of removing the lab's public-cloud dependency.
2. **Run it on the fleet** — unprivileged LXC on a Proxmox node, static IP per
   [ADR 31](31-static-address-scheme.md); a single node plus a rehearsed restore is acceptable for
   the lab. Exact placement is an implementation choice for the setup issue (#268).
3. **Operator access via OIDC** against Authentik ([ADR 44](44-authentik-identity-provider.md))
   using Vault's native JWT/OIDC auth method — the same SSO pattern as fleet SSH certificates
   (runbook 57) and the Proxmox/Technitium consoles (runbooks 55/56).
4. **Machine access via AppRole** per workload; **secret scopes via path-based policies**, one path
   prefix per workload.
5. **BUSL-1.1 is accepted knowingly**: internal, non-commercial lab use is permitted by the
   Additional Use Grant, and each release converts to MPL-2.0 four years after publication. License
   terms are re-checked at every Vault upgrade; a change that breaks lab use triggers
   re-evaluation — OpenBao remains the named fallback.
6. **Migration follows idea 14's shape** — dual-read per workload, bootstrap secrets first (CA
   provisioner password, CA root), rotate moved credentials and keys, AKV frozen read-only then
   decommissioned. The CA root **certificate** is copied into Vault and fingerprint-validated, not
   rotated — it is public and [ADR 38](38-private-ca-hierarchy-and-custody.md) keeps the same
   certificate while only key custody changes. Tracked in #268 (setup) and #269 (migration).

## Consequences

- Playbook runs no longer depend on Azure, a service principal or a WAN path; secrets are readable
  on the LAN alone.
- Self-hostability becomes a standing filter for future candidates — SaaS-only secret stores are
  excluded by this driver. BUSL-1.1 itself adds no cloud dependency: Vault runs entirely on the
  fleet; the license watch concerns terms, not connectivity.
- The store becomes a hard dependency of every playbook — unseal, backup and a rehearsed restore
  are mandatory, not optional (idea 14 risks).
- A BUSL-1.1 license watch becomes a standing chore at upgrades; the four-year MPL-2.0 conversion
  limits exposure per release.
- Vault's UI (React rewrite in the 2.x line) is currently ahead of OpenBao's, which eases
  occasional operator work.
- AKV decommission removes the Bicep vault resource, the service principal and the `AZURE_*`
  gates — only after every consumer has moved.
- The CA root certificate moves to Vault with the other bootstrap secrets (settled 2026-12-27
  during review of this ADR), so full AKV decommission stands; the root key remains offline per
  [ADR 38](38-private-ca-hierarchy-and-custody.md).

### Alternatives Considered

- **OpenBao (MPL-2.0)** — same API, auth methods and policy model with no license risk, but its UI
  still runs the legacy Ember codebase (React rewrite in progress, not landed) and development
  pace is community-driven. Rejected on operator experience and pace; remains the named fallback
  if Vault's license terms change.
- **Infisical** — good UI and machine identities, but OIDC SSO and granular folder access are
  gated behind a vendor-issued license key (free "homelab" tier, ≤10 identities), its
  project/environment model is application-team-oriented, and self-hosting adds Postgres + Redis
  to operate. Rejected on the vendor-license dependency and ops footprint.
- **Bitwarden Secrets Manager** — fallback only in research 46 §1.4; no Transit, no dynamic
  credentials, no cheap OIDC for operators. Rejected.
- **Stay on Azure Key Vault** — zero migration and off-site durability, but keeps the cloud
  dependency this workstream exists to remove. Rejected.
