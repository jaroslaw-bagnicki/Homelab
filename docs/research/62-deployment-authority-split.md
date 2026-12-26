# 62 — Deployment Authority Split: Ansible Hosts, Control Plane Workloads

**Sources**: operator direction 2026-12-26 · fleet convention review (AGENTS.md "Workloads as
self-contained recipes", [runbook 33](../runbooks/33-deploy-victorialogs.md) §5, [idea 21](../ideas/21-arcane-as-portainer-replacement.md)) · Komodo/Arcane/Portainer vendor pages as recorded in idea 21 (read 2026-11-28).

**Scope**: *who deploys container workloads* — Ansible versus a dedicated control plane. Tool
selection (Komodo vs Arcane vs Portainer CE) is explicitly out of scope and deferred to a separate
decision. Host placement (the `monitor` guest) is covered by [ADR 46](../decisions/46-grafana-logs-ui-victorialogs.md).

> **Decision authority:** [ADR 60](../decisions/60-ansible-hosts-control-plane-workloads.md) records the
> proposed split. This document retains the analysis and trade-off detail; it is not the authority
> for the decision.

**Status**: 📝 Research — direction proposed in **ADR 60 (Proposed)**; control-plane tool choice open.

---

## Decision summary

| Question | Research assessment |
|---|---|
| Who owns host state? | **Ansible** — OS baseline, users, UFW, Docker install (`docker_host` role), device passthrough, mounts, secret-injection mechanism, `fluentbit`, `ca_trust` |
| Who owns container workload lifecycle? | A **dedicated control plane**, operated GitOps-style; compose files in git remain the source of truth |
| Does the review gate survive? | Only if deploys are **PR-gated** (control plane watches the repo); UI-driven deploys are rejected |
| What about host-integrated workloads (step-ca/TPM, ZigBee USB)? | Their **host prep stays in Ansible** — that is the design, not an exception |
| What happens to secrets? | Injection mechanism stays Ansible-side; per-workload env rendering moves toward the planned Vault — path settled during implementation |
| Which control plane? | **Deferred** — Komodo (deploy platform) vs Arcane (console) vs Portainer CE (status quo); see [idea 21](../ideas/21-arcane-as-portainer-replacement.md) |

## Context — the current model and its strains

The standing convention (AGENTS.md) makes Ansible the deploy authority for container workloads:
each workload is a self-contained recipe runnable via
`ansible-playbook ansible/workloads/<workload>/<workload>-playbook.yml`, deployed with
`docker_compose_v2`, secrets fetched from Key Vault at deploy time and rendered to root-only env
files. The review-gated loop is PR → CR → live `ansible-playbook --diff` → squash merge.

Strains showing as the fleet grows (monitor guest per ADR 46, planned Vault, Home Assistant +
ZigBee containers, Gitea on `lab`):

- **Ansible increasingly acts as a compose runner.** `community.docker` is broken on Debian 13
  (runbook 33 §5), so the CLI path `docker_compose_v2` is already a workaround layered on Ansible.
- **The host-config / workload-deploy boundary blurs.** Host preparation (Docker install, device
  passthrough, mounts, users) and container lifecycle (up/down/pull, image updates) live in the
  same playbooks, so a change to one risks touching the other.
- **Operator direction (2026-12-26):** Ansible should be responsible for host configuration, not
  workload deployments; host-integrated workloads such as step-ca (TPM) are host prep, not
  exceptions to the rule.

## Options compared

| Option | Single authority? | Review gate | Boundary clarity | Verdict |
|---|---|---|---|---|
| **A. Status quo** — Ansible deploys everything | Yes | Live `--diff` run | Blurred; Ansible as compose runner | Rejected — strain grows with every new workload; operator has directed otherwise |
| **B. Ansible host prep + GitOps control plane** | Split by layer | PR on compose change (GitOps) | Clean | **Proposed** — see ADR 60 |
| **C. UI-driven control plane** | Split by layer | **Lost** — dashboard clicks bypass PR review | Clean | Rejected — bypasses the review-gated deploy loop |

## The proposed split

| Stays in Ansible (host state) | Moves to the control plane (container state) |
|---|---|
| OS baseline, users, UFW, `common`/`security` roles | Compose stack lifecycle (up/down/pull) |
| Docker install via `docker_host` role | Image updates, rollbacks |
| Device passthrough (TPM, ZigBee USB), mounts, users | Per-workload env rendering (from Vault) |
| Secret-*injection mechanism* (Vault/AKV → host, root-only files) | Drift detection, deploy scheduling |
| `fluentbit`, `ca_trust` | |

## Exceptions register — host-integrated workloads

These are not exceptions to the split; their **host prep** simply stays in Ansible by design:

- **step-ca on `ca`** — TPM-sealed intermediate; TPM access, users and mounts are host prep.
- **ZigBee coordinator USB passthrough** — device passthrough is host prep; the ZigBee2MQTT /
  Mosquitto containers deploy via the control plane.
- **Netdata parent** — host-visibility question (child streaming vs host-native) belongs to
  ADR 27/ADR 46 territory, not to this split.

## Non-negotiables

1. **Compose files in git are the source of truth.** The control plane is a replaceable
   convenience layer — a manual `docker compose up` fallback always exists. This also hedges
   the maturity risk of a younger tool (Komodo).
2. **Deploys only via PR-gated GitOps.** No UI-driven state changes; the PR on a compose change
   is the review gate.
3. **The review gate is preserved.** The PR reviewing a compose change is the equivalent of
   today's live `--diff` run; how to keep a live-verification step is an open question below.

## Control-plane candidates (deferred decision)

| Tool | Model | Licence | Free OIDC / RBAC | Maturity note |
|---|---|---|---|---|
| **Komodo** | GitOps deploy platform — Core + lightweight Rust Periphery agents (~20 MB RAM), multi-server | GPL-3.0 | OIDC ✅, RBAC partial | Actively developed, younger; docs/stability less battle-tested than Portainer |
| **Arcane** | Container GUI — compose editor, update checker, GitOps support | BSD-3-Clause | OIDC ✅, RBAC ✅ (names Authentik in its docs) | Smaller scope, smaller risk surface |
| **Portainer CE** | Status quo console on `lab` | proprietary | OIDC ❌ (BE only) | Battle-tested but cannot federate to Authentik on the free tier (idea 21) |

The tool choice is a separate decision that this split intentionally does not pre-empt: the
boundary (ADR 60) can be accepted now and the tool picked later without reopening the architecture.

## Open questions

- **Tool choice** — Komodo vs Arcane vs staying on Portainer CE; needs its own ADR (extends idea 21's arc).
- **Secrets path** — Vault as the single plane (planned) versus AKV today; migration timing.
- **Migration order** — which workloads move first; `lab` (Portainer today) as the natural pilot.
- **Verification** — how to preserve a live-run check (today's `--diff`) for compose changes under GitOps.
- **Convention rewrite** — AGENTS.md "Workloads as self-contained recipes" and the
  `ansible/workloads/` restructuring happen only in implementation PRs, after ADR 60 is Accepted.
