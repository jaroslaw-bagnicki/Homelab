# Deployment Authority Split — Ansible Owns Host State, a Control Plane Owns Container Workloads

**Date:** 2026-12-26  
**Status:** Accepted

---

## Context

The fleet is growing (observability `monitor` guest per [ADR 46](46-grafana-logs-ui-victorialogs.md),
planned Vault, Home Assistant + ZigBee containers, Gitea on `lab`), and the standing convention
(AGENTS.md "Workloads as self-contained recipes") makes Ansible the deploy authority for container
workloads. In practice Ansible increasingly acts as a compose runner — `community.docker` is broken
on Debian 13 ([runbook 33](../runbooks/33-deploy-victorialogs.md) §5), so deploys already go
through the `docker_compose_v2` CLI path — blurring the host-configuration / workload-deployment
boundary. Operator direction (2026-12-26): Ansible should own host configuration, not workload
deployments. Full analysis: [research 62](../research/62-deployment-authority-split.md).
Related: [idea 21](../ideas/21-arcane-as-portainer-replacement.md) (console SSO).

## Decision

1. **Ansible owns host state only** — OS baseline, users, UFW, Docker install (`docker_host`
   role), device passthrough, mounts, the secret-injection mechanism, `fluentbit`, `ca_trust`.
2. **Container workload lifecycle moves to a dedicated control plane**, operated GitOps-style:
   compose files live in git as the source of truth, the control plane watches the repo, and
   changes land only via pull request.
3. **Host-integrated workloads are not exceptions** — their host prep stays in Ansible by
   design. step-ca runs as a native systemd service
   ([runbook 35](../runbooks/35-deploy-step-ca.md)), so its whole lifecycle remains
   Ansible-managed; for ZigBee, USB passthrough is host prep while the ZigBee2MQTT/Mosquitto
   containers deploy via the control plane. Host prep follows the standing two-playbook
   organization: per-host playbooks (`ansible/playbooks/playbook-<host>.yml`) apply generic
   base roles only, and workload-specific prep lives in the workload's own self-contained
   recipe (`ansible/workloads/<name>/`), as step-ca does today.
4. **Tool choice is deferred** to a separate decision (Komodo vs Arcane vs Portainer CE). The
   control plane must remain replaceable: compose-in-git plus a manual `docker compose up`
   fallback always exists.
5. **Convention changes wait for implementation** — the AGENTS.md "self-contained recipes" rule
   and the `ansible/workloads/` restructuring happen only in PRs after this ADR is Accepted.

## Consequences

- Clean boundary: Ansible stops being a compose runner; host config and workload deploys no
  longer blur into each other.
- The review gate is preserved **only** under GitOps — UI-driven deploys would bypass PR review
  and are rejected.
- Two systems to operate during the transition; a migration order is required.
- The secrets path must be redesigned (Vault planned, AKV today) — a forcing function, not a
  side effect.
- Today's live `--diff` verification needs a PR-review equivalent for compose changes.
- Control-plane maturity risk (younger tools like Komodo) is hedged by compose-in-git
  replaceability.

### Alternatives Considered

- **Status quo — Ansible deploys everything.** Single authority and live `--diff` verification,
  but the boundary blur and module pain grow with every new workload; the operator has directed
  otherwise.
- **UI-driven control plane.** Clean layering but dashboard clicks bypass the review-gated
  deploy loop — rejected outright.
- **Full hand-off including host prep.** Rejected — host-integrated workloads (TPM, USB
  passthrough) need Ansible-side preparation regardless of who deploys the containers.

---

> **Remember:** Register this ADR in `docs/decisions/README.md` (newest row at top)
