---
name: ansible-deploy
description: >-
  How Ansible deployments are executed in the Homelab — from the dedicated
  control node `control` (ADR 63) after runbook 63 §5 cutover, with the
  workstation retained as break-glass only. Defines the session ritual
  (pull fresh code → mint the day-pass → run bare), the hard live-run rules
  inherited from AGENTS.md, drift-report reading, and the never-list.
  USE FOR: running ansible-playbook, deploying Ansible changes to fleet nodes,
  where and how playbooks are run, working on the control node, reading drift
  reports, break-glass deployments.
  DO NOT USE FOR: SSH connectivity mechanics — certificates, keys, agents,
  reachability (use fleet-connect); authoring playbooks or roles; executing
  runbooks (use runbook-execution); ADR work (use adr-authoring).
when:
  - "ansible-playbook"
  - "run a playbook"
  - "run playbook against a fleet node"
  - "deploy ansible changes"
  - "deploy to a fleet node"
  - "run ansible from control"
  - "control node session"
  - "work on the control node"
  - "drift report"
  - "break-glass deploy"
  - "where do I run playbooks from"
---

# Ansible deployment workflow

> ⏸ **Status: `control` exists and its `automation` path is proven (runbook 63
> §1–§3 executed 2027-01-01); the §5 cutover (drift timer, SSH origin narrowing,
> default flip) is still open.** Until §5 completes, the workstation remains a
> valid entry point via break-glass — fleet key, `agent-ai` (agent sessions,
> `Get-HomelabSshAgentCert.ps1 -Agent <name>`) or `jarek` OIDC (human login);
> workstation `automation` minting is retired. This skill describes the target
> workflow; the §5 execution flips this banner. (Authored with PR #282, tracks #281.)

**AGENTS.md remains the authority** — this skill must never contradict it; where
they overlap, AGENTS.md wins (bare live runs, operator watching,
deploy-after-CR-before-merge, the agent never merges).

## Default path — from `control` (post-cutover)

1. **Connect**: SSH to `control` as `fleetadm` with the operator Authentik
   certificate — connectivity mechanics per the `fleet-connect` skill.
2. **Session ritual, in order** (from `/opt/homelab`):

   ```bash
   git -C /opt/homelab pull --ff-only           # 1. fresh code — fails loudly on local mods
   sudo /usr/local/sbin/get-automation-cert.sh  # 2. mint ≤ 8 h day-pass (root-only JWK)
   ansible-playbook … --diff                    # 3. run bare — operator watches live
   ```

   - The pull is `--ff-only`: local modifications fail loudly instead of being
     discarded. Collection/venv changes are not in git — they come via a recipe
     re-run.
   - The mint runs as root via `sudo` (the JWK is `0600 root`; `fleetadm` never
     mints). Re-mint if a session runs past 8 h; after expiry outbound SSH fails
     closed until the next mint. **No standing timer keeps a certificate warm.**
   - Run bare from the repo root so the root-level `ansible.cfg` loads; the venv
     binaries are symlinked into `/usr/local/bin`.
3. **Hard rules (AGENTS.md, unchanged)**: never pipe or redirect the playbook —
   the operator watches the run live in their own terminal; deploy only after CR,
   before merge; lint changed roles before commit; the agent never merges.

## Break-glass — exception only

When `control` is down, unreachable, or its CA path is broken: run from the
workstation with the fleet key loaded (`Import-HomelabFleetKey.ps1`, 1 h) per
`fleet-connect`. Break-glass is not the routine path — flag to the operator
whenever it is used.

## Drift reports

- Read `/var/log/control-plane/drift.log` on `control` (root-only file, group
  `fleetadm` readable) — **never journald** (fluentbit ships journald to
  VictoriaLogs).
- The drift service is `--check` only; it pulls `main` and mints its own day-pass
  per run (root-only dir, deleted after the run). `--diff` stays operator-run.
- A failed pull or mint fails the run loudly — no silent stale-code reports.

## Identity split — ruled 2027-01-01 (runbook 63 §5.2)

- **Ansible deployments → `automation` identity**: all Ansible runs go through `control`
  via the session ritual above — the default from §5 cutover; until then run from
  `control` explicitly or use the workstation break-glass paths in the banner above.
  The `automation` provisioner is tightened to `control` — its JWK exists only on that
  node (operator ruling 2027-01-01: one Ansible provisioner). Workstation `automation`
  minting is retired.
- **Manual inspection + urgent in-place fixes on nodes → `agent-ai` identity**: an
  agent SSHes directly to the node with an `agent-ai` certificate (≤ 8 h, principal
  mapped to `fleetadm` per ADR 41; issuance per `fleet-connect`) — ad-hoc shell
  work, not playbook runs. This includes emergency agent sessions on the workstation.
- **Never mix the two**: no ad-hoc shell work under the `automation` day-pass; no
  playbook deploys under `agent-ai`. Urgent in-place fixes create drift — fold them
  back into Ansible code via a PR (ADR 60: Ansible owns host state).

## Never

- No standing certificate re-issue timers; no keeping day-passes warm.
- `fleetadm` never mints certificates (the JWK is `0600 root`).
- No secrets in git; no cloud-credential files on `control` before #269 completes.
- No routine playbook runs from the workstation post-cutover.
- Never merge PRs; never rebase pushed `main`.

## References

| Item | Link |
|---|---|
| Control plane design | [ADR 63](../../../docs/decisions/63-common-control-plane-node.md) |
| Provisioning + cutover | [runbook 63](../../../docs/runbooks/63-deploy-control-plane.md) |
| Tracking issue | #281 (PR #282 authors this skill) |
| Connectivity mechanics | `fleet-connect` skill |
| Hard rules | AGENTS.md — Ansible verification + live-run rules |
