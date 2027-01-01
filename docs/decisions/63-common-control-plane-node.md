# Common Control Plane Node — Ansible and Komodo Co-located on One Management VM

**Date:** 2027-01-01  
**Status:** Accepted

---

## Context

Today the Ansible control node is the operator's LAN workstation: every playbook run loads a fleet-root-equivalent identity into a general-purpose machine — the exact exposure [ADR 41](41-ssh-certificates-step-ca.md) was written to shrink — and there is no always-on path for scheduled drift detection. [ADR 60](60-ansible-hosts-control-plane-workloads.md) split deployment authority (Ansible owns host state, a GitOps control plane owns container workloads) but deferred the control-plane tool choice; [ADR 61](61-hashicorp-vault-secret-store.md) moved automation secrets to fleet-local Vault, with per-workload AppRoles pending in #269.

Operator direction 2027-01-01: dedicate one always-on management VM, co-locate both control planes on it, select **Komodo** as the workload control plane, and authenticate the Ansible path with a **passwordless machine identity** instead of the shared provisioner password. Full analysis and trade-off detail: [research 66](../research/66-ansible-control-node.md).

## Decision

1. **One common control plane VM, hostname `control`** ([ADR 33](33-fleet-node-hostnames.md)) — a Proxmox **VM with vTPM on `pve2`**, Debian 13, **2 vCPU / 2 GB RAM**, static IP per [ADR 31](31-static-address-scheme.md) pinned in the setup issue, `control.internal` served via edge Caddy + step-ca leaf (the `vault.internal`/`auth.internal` pattern). It hosts **both** control planes as separate services. This is **placement, not authority**: ADR 60's split (Ansible = host state, control plane = container workloads) is unchanged.
2. **Komodo is the ADR 60 workload control plane** — this settles the tool choice ADR 60 deferred (operator direction 2027-01-01). Komodo Core + its database run on `control`; Periphery agents run on the target Docker hosts. Deploys remain **PR-gated GitOps only** — no UI-driven state changes (ADR 60 non-negotiable); compose files in git stay the source of truth with a manual `docker compose up` fallback.
3. **Passwordless per-node JWK provisioner for the Ansible SSH identity** — the keypair is generated on `control`; only the **public JWK** is registered on `ca` as a dedicated provisioner. The VM mints its own ≤ 8 h SSH certificates carrying the **shared `automation` principal** (fixed via the provisioner's certificate template, the `agent-ai` mechanism of ADR 41). The private key is **vTPM-sealed** (`0600 root` file custody as the documented fallback). Revocation is **per-node**: delete the provisioner and only this node loses minting ability (existing certs die within ≤ 8 h). The shared `step-ca-ssh-automation-password` is **retired for this path** — no shared secret transits the workstation, AKV or Vault. Host certificates cannot mint user certificates (the SSHPOP provisioner only renews/rekeys/revokes host certs), which is why JWK — not the host cert — carries machine identity (research 66 §3.2).
4. **Secrets per service from Vault, never shared** — `control` holds an Ansible AppRole for host-state secrets (playbooks read via `community.hashi_vault` after #269) and Komodo holds its own per-workload AppRoles for env rendering; path-scoped policies per ADR 61. Komodo's Periphery agents authenticate to targets with **their own per-host credentials — never the `automation` principal**.
5. **The workstation keeps break-glass** — the fleet key and the operator's Authentik principal remain the fallback path; daily runs move to `control`. Drift detection runs on systemd timers; both services log via the fleet `fluentbit` → VictoriaLogs pattern.

## Consequences

- **Positive.** The fleet-root credential no longer transits the workstation; revocation becomes per-node (≤ 8 h containment) instead of ADR 41's class-level `automation` revocation.
- **Positive.** Always-on control plane — scheduled drift checks and deploys no longer depend on the workstation being awake; environment pinned instead of dev-container drift (ADR 52).
- **Positive.** One hardened, monitored, backed-up box instead of two; playbook secrets become LAN-only after #269 (ADR 61's driver).
- **Positive.** Komodo selection unblocks ADR 60 implementation on a settled placement.
- **Negative.** Crown-jewel concentration and a coupled failure domain — `control` down or compromised takes out host-config *and* workload deploys. Accepted because both services are already fleet-root-equivalent; the workstation break-glass path is retained.
- **Negative.** 2 GB RAM is the tight end for Komodo Core + database + Docker + ansible concurrently — watch memory pressure via Netdata and bump to 4 GB if it pinches.
- **Negative.** Deploys depend on Vault being unsealed (Shamir, offline custody) for deploy-time secrets; SSH certificate issuance itself no longer depends on Vault.
- **Negative.** Komodo is a younger tool — maturity risk hedged by compose-in-git replaceability (ADR 60); the control plane remains replaceable without rebuilding the node's Ansible half.
- **Negative.** vTPM custody and Proxmox pass-through must be verified at implementation; the `0600 root` file-custody fallback is documented if vTPM proves unworkable.

### Alternatives Considered

- **Status quo — workstation runs Ansible** — rejected: fleet-root credential on a general-purpose machine, no always-on path, environment drift (research 66 §1).
- **Separate VMs for Ansible and Komodo** — rejected: both services are already fleet-root-equivalent, so segmentation buys little while doubling hardening, patching, backup and monitoring chores (research 66 §3.4).
- **AWX / Semaphore UI platforms** — rejected: UI-driven runs bypass the PR review gate ADR 60 makes non-negotiable; AWX additionally carries heavy ops burden (research 66 §2).
- **Host-certificate-based passwordless issuance** — rejected: SSHPOP cannot sign user certificates, only renew/rekey/revoke host certs (research 66 §3.2).
- **Shared-password JWK provisioner (today's pattern)** — rejected for this path: a shared secret transiting AKV/Vault on every run; the per-node passwordless key is strictly better and revocable per node (research 66 §3.2).
- **1 vCPU** — considered by the operator; 2 vCPU chosen for headroom with Core + database + Docker + ansible running concurrently (operator direction 2027-01-01).

---

**References:** [research 66](../research/66-ansible-control-node.md) · [ADR 60](60-ansible-hosts-control-plane-workloads.md) · [ADR 61](61-hashicorp-vault-secret-store.md) · [ADR 41](41-ssh-certificates-step-ca.md) · [ADR 31](31-static-address-scheme.md) · [ADR 33](33-fleet-node-hostnames.md)

---

> **Remember:** Register this ADR in `docs/decisions/README.md` (newest row at top)
