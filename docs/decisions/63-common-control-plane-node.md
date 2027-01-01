# Common Control Plane Node — Ansible and Komodo Co-located on One Management Guest

**Date:** 2027-01-01  
**Status:** Accepted

---

## Context

Today the Ansible control node is the operator's LAN workstation: every playbook run loads a fleet-root-equivalent identity into a general-purpose machine — the exact exposure [ADR 41](41-ssh-certificates-step-ca.md) was written to shrink — and there is no always-on path for scheduled drift detection. [ADR 60](60-ansible-hosts-control-plane-workloads.md) split deployment authority (Ansible owns host state, a GitOps control plane owns container workloads) but deferred the control-plane tool choice; [ADR 61](61-hashicorp-vault-secret-store.md) moved automation secrets to fleet-local Vault, with per-workload AppRoles pending in #269.

Operator direction 2027-01-01: dedicate one always-on management guest, co-locate both control planes on it, select **Komodo** as the workload control plane, and authenticate the Ansible path with a **passwordless machine identity** instead of the shared provisioner password. Full analysis: [research 66](../research/66-ansible-control-node.md); CR remarks on PR #280 tightened the enforcement, custody, revocation, addressing and DR-recovery wording.

## Decision

1. **One common control plane guest, hostname `control`** ([ADR 33](33-fleet-node-hostnames.md)) — an unprivileged LXC on `pve2` (Debian 13, 2 vCPU / 2 GB, CTID/address **219 / .219** — the 25x block is VM-reserved, LXC guests take 21x; ID = last octet per [ADR 31](31-static-address-scheme.md)), co-hosting **both** control planes as separate services with separate credentials. This is **placement, not authority**: ADR 60's split is unchanged. LXC over VM because `ca` (LXC 215) proves host-TPM passthrough from inside a container (runbook 35 §1) — so LXC keeps the TPM-custody option on pve2's discrete Nuvoton TPM (research 52), fits 2 GB RAM, and matches the fleet pattern; the accepted tradeoff is shared-kernel isolation, consistent with `ca` itself.
2. **Komodo is the ADR 60 workload control plane** — settling the tool choice ADR 60 deferred. Core + database run on `control`, Periphery agents on the target hosts. Deploys remain **PR-gated GitOps** with compose-in-git as source of truth and a manual fallback; the gate is enforced by configuration (repo-watcher-only deploys, UI/API execute restricted to the operator as break-glass), and Komodo's RBAC must **prove** this at implementation — if it cannot, the tool choice reopens.
3. **Passwordless machine identity for the Ansible path, bound to `control`** — the single existing `automation` JWK provisioner on `ca` is **re-keyed** to a keypair generated on `control` (registered from `control`'s public key only; the private key never leaves the guest, unencrypted at rest under `0600 root`). **One Ansible provisioner exists — no per-node provisioners are created.** Certificates carry the shared `automation` principal (≤ 8 h), so managed hosts need no changes. All Ansible runs go through `control` by default; the workstation's AKV-password minting is retired at the re-key, and workstation emergency/agent sessions use the `agent-ai` provisioner. Revocation and DR recovery are **source-of-truth changes**: a PR removes or updates the declarative provisioner metadata (revocation deletes on `ca`; a rebuild rotates the keypair). Key custody is an **implementation gate** — `0600 root` file custody is the default until a TPM-backed signer consumable by `step ca token` is proven (TPM passthrough per the `ca` pattern is the target platform). The shared provisioner password is retired.
4. **Secrets per service from Vault, never shared** — separate AppRoles for the Ansible and Komodo paths with path-scoped policies (ADR 61); secret IDs rendered to `0600 root` files on the consuming guests, env rendering target-side, and secret values **never transit Komodo Core's API**. The concrete Komodo-supported mechanism is verified in #281.
5. **The workstation keeps break-glass** — the fleet key, the operator's Authentik principal, and the `agent-ai` provisioner (emergency agent sessions) remain the fallback; daily runs move to `control`. Drift timers run `--check` with redacted output (`--diff` stays operator-run, so no secret-bearing diffs reach the logs).

Implementation detail — provisioning phases, role extensions, verification gates, DR mechanics — lives in [research 66](../research/66-ansible-control-node.md) and setup issue #281. This ADR records the decisions and their conditions.

## Consequences

- **Positive.** The fleet-root credential no longer transits the workstation; revocation becomes node-bound and durable (≤ 8 h containment) instead of ADR 41's class-level revocation.
- **Positive.** Always-on control plane with a pinned environment — no workstation dependency, no dev-container drift (ADR 52).
- **Positive.** One hardened, monitored, backed-up guest instead of two; playbook secrets become LAN-only after #269 (ADR 61's driver).
- **Positive.** LXC matches the fleet pattern, fits 2 GB RAM, and preserves the TPM-custody option via the proven `ca` passthrough pattern (runbook 35 §1) on pve2's discrete Nuvoton TPM.
- **Positive.** Komodo selection unblocks ADR 60 implementation on a settled placement.
- **Negative.** Crown-jewel concentration and a coupled failure domain — `control` down or compromised takes out host-config *and* workload deploys. Accepted: both services are already fleet-root-equivalent; the workstation break-glass path is retained.
- **Negative.** LXC shares the pve2 host kernel — no own-kernel isolation. Accepted as consistent with the fleet's posture for `ca` itself; switching to a VM later would be a restore under a new ID (ADR 31).
- **Negative.** 2 GB RAM is the tight end for Core + database + Docker + ansible — watch via Netdata, bump to 4 GB if it pinches.
- **Negative.** Deploys depend on Vault being unsealed (Shamir, offline custody); SSH certificate issuance does not.
- **Negative.** Komodo is a younger tool — maturity risk hedged by compose-in-git replaceability (ADR 60).
- **Negative.** Two properties are unproven until implementation — key-custody signer and Komodo's PR-gate RBAC — and the step_ca role needs its re-key extension (tracked in #281).

### Alternatives Considered

- **Status quo — workstation runs Ansible** — rejected: fleet-root credential on a general-purpose machine, no always-on path, environment drift (research 66 §1).
- **Separate guests for Ansible and Komodo** — rejected: both services are already fleet-root-equivalent, so segmentation buys little while doubling operations chores (research 66 §3.4).
- **VM with vTPM instead of LXC** — rejected: `ca` (LXC 215) already uses the host TPM from inside the container (runbook 35 §1, gate #141), so a VM buys no custody advantage; its only remaining argument is own-kernel isolation, which the fleet already declines for `ca`. LXC wins on RAM fit, pattern consistency, and the preserved TPM option (research 52).
- **AWX / Semaphore UI platforms** — rejected: UI-driven runs bypass the PR review gate ADR 60 makes non-negotiable (research 66 §2).
- **Host-certificate-based passwordless issuance** — rejected: SSHPOP cannot sign user certificates (research 66 §3.2).
- **Shared-password JWK provisioner (today's pattern)** — rejected for this path: a shared secret in transit on every run; the passwordless key held only on `control` is strictly better (research 66 §3.2).
- **1 vCPU** — considered by the operator; 2 vCPU chosen for headroom with Core + database + Docker + ansible concurrent (operator direction 2027-01-01).

---

**References:** [research 66](../research/66-ansible-control-node.md) · issue #281 (setup) · [ADR 60](60-ansible-hosts-control-plane-workloads.md) · [ADR 61](61-hashicorp-vault-secret-store.md) · [ADR 41](41-ssh-certificates-step-ca.md) · [ADR 31](31-static-address-scheme.md) · [ADR 33](33-fleet-node-hostnames.md) · [ADR 38](38-private-ca-hierarchy-and-custody.md) · [runbook 35](../runbooks/35-deploy-step-ca.md) · [research 52](../research/52-optiplex7050-hardware-diagnostic.md)

---

> **Remember:** Register this ADR in `docs/decisions/README.md` (newest row at top)
