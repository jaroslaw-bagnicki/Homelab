# Common Control Plane Node — Ansible and Komodo Co-located on One Management Guest

**Date:** 2027-01-01  
**Status:** Accepted

---

## Context

Today the Ansible control node is the operator's LAN workstation: every playbook run loads a fleet-root-equivalent identity into a general-purpose machine — the exact exposure [ADR 41](41-ssh-certificates-step-ca.md) was written to shrink — and there is no always-on path for scheduled drift detection. [ADR 60](60-ansible-hosts-control-plane-workloads.md) split deployment authority (Ansible owns host state, a GitOps control plane owns container workloads) but deferred the control-plane tool choice; [ADR 61](61-hashicorp-vault-secret-store.md) moved automation secrets to fleet-local Vault, with per-workload AppRoles pending in #269.

Operator direction 2027-01-01: dedicate one always-on management guest, co-locate both control planes on it, select **Komodo** as the workload control plane, and authenticate the Ansible path with a **passwordless machine identity** instead of the shared provisioner password. Full analysis: [research 66](../research/66-ansible-control-node.md); CR remarks on PR #280 tightened the enforcement, custody, revocation, addressing and DR-recovery wording.

## Decision

1. **One common control plane guest, hostname `control`** ([ADR 33](33-fleet-node-hostnames.md)) — an unprivileged LXC on `pve2` (2 vCPU / 2 GB, addressing per [ADR 31](31-static-address-scheme.md)) co-hosting **both** control planes as separate services. This is **placement, not authority**: ADR 60's split is unchanged.
2. **Komodo is the ADR 60 workload control plane** — settling the tool choice ADR 60 deferred. Deploys remain **PR-gated GitOps** with compose-in-git as source of truth and a manual fallback; the gate is enforced by configuration (repo-watcher-only deploys, UI execute as operator break-glass) and must be **proven at implementation**, else the choice reopens.
3. **Passwordless per-node machine identity for the Ansible path** — a dedicated JWK provisioner on `ca` whose private key never leaves `control`; certificates carry the shared `automation` principal. Revocation and DR recovery are **source-of-truth changes** (PRs), not out-of-band deletes. Key custody is an **implementation gate** (file custody default until a TPM-backed signer is proven); the shared provisioner password is retired for this path.
4. **Secrets per service from Vault, never shared** — separate AppRoles for the Ansible and Komodo paths; secret values never transit Komodo Core's API.
5. **The workstation keeps break-glass** — the fleet key and the operator's Authentik principal remain the fallback; daily runs move to `control`.

Implementation detail — provisioning phases, role extensions, custody and enforcement verification gates, DR mechanics — lives in [research 66](../research/66-ansible-control-node.md) and setup issue #281. This ADR records only the decisions.

## Consequences

- **Positive.** The fleet-root credential no longer transits the workstation; revocation becomes per-node and durable (≤ 8 h containment) instead of ADR 41's class-level revocation.
- **Positive.** Always-on control plane with a pinned environment — no workstation dependency, no dev-container drift (ADR 52).
- **Positive.** One hardened, monitored, backed-up guest instead of two; playbook secrets become LAN-only after #269 (ADR 61's driver).
- **Positive.** LXC matches the fleet pattern, fits 2 GB RAM, and preserves the TPM-custody option via the proven `ca` passthrough pattern (runbook 35 §1) on pve2's discrete Nuvoton TPM.
- **Positive.** Komodo selection unblocks ADR 60 implementation on a settled placement.
- **Negative.** Crown-jewel concentration and a coupled failure domain — `control` down or compromised takes out host-config *and* workload deploys. Accepted: both services are already fleet-root-equivalent; the workstation break-glass path is retained.
- **Negative.** LXC shares the pve2 host kernel — no own-kernel isolation. Accepted as consistent with the fleet's posture for `ca` itself; switching to a VM later would be a restore under a new ID (ADR 31).
- **Negative.** 2 GB RAM is the tight end for Core + database + Docker + ansible — watch via Netdata, bump to 4 GB if it pinches.
- **Negative.** Deploys depend on Vault being unsealed (Shamir, offline custody); SSH certificate issuance does not.
- **Negative.** Komodo is a younger tool — maturity risk hedged by compose-in-git replaceability (ADR 60).
- **Negative.** Two properties are unproven until implementation — key-custody signer and Komodo's PR-gate RBAC — and the step_ca role needs its external-JWK extension (tracked in #281).

### Alternatives Considered

- **Status quo — workstation runs Ansible** — rejected: fleet-root credential on a general-purpose machine, no always-on path, environment drift (research 66 §1).
- **Separate guests for Ansible and Komodo** — rejected: both services are already fleet-root-equivalent, so segmentation buys little while doubling operations chores (research 66 §3.4).
- **VM with vTPM instead of LXC** — rejected: `ca` (LXC 215) already uses the host TPM from inside the container (runbook 35 §1, gate #141), so a VM buys no custody advantage; its only remaining argument is own-kernel isolation, which the fleet already declines for `ca`. LXC wins on RAM fit, pattern consistency, and the preserved TPM option (research 52).
- **AWX / Semaphore UI platforms** — rejected: UI-driven runs bypass the PR review gate ADR 60 makes non-negotiable (research 66 §2).
- **Host-certificate-based passwordless issuance** — rejected: SSHPOP cannot sign user certificates (research 66 §3.2).
- **Shared-password JWK provisioner (today's pattern)** — rejected for this path: a shared secret in transit on every run; the per-node passwordless key is strictly better and revocable per node (research 66 §3.2).
- **1 vCPU** — considered by the operator; 2 vCPU chosen for headroom with Core + database + Docker + ansible concurrent (operator direction 2027-01-01).

---

**References:** [research 66](../research/66-ansible-control-node.md) · issue #281 (setup) · [ADR 60](60-ansible-hosts-control-plane-workloads.md) · [ADR 61](61-hashicorp-vault-secret-store.md) · [ADR 41](41-ssh-certificates-step-ca.md) · [ADR 31](31-static-address-scheme.md) · [ADR 33](33-fleet-node-hostnames.md) · [ADR 38](38-private-ca-hierarchy-and-custody.md) · [runbook 35](../runbooks/35-deploy-step-ca.md) · [research 52](../research/52-optiplex7050-hardware-diagnostic.md)

---

> **Remember:** Register this ADR in `docs/decisions/README.md` (newest row at top)
