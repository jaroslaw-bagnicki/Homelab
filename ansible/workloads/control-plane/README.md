# Control-plane tooling (workload recipe)

Ansible-side facts for the `control-plane` recipe — the Ansible deps on the `control`
guest (ADR 63 / #281, runbook 63 §3). **⏸ Authored 2027-01-01, NOT executed** — every
⚠ flag in the role is verified against the live guest at execution.

## What it is

Layer 2 of the three-layer layout on `control` (ADR 63):

1. **Layer 1 — base host state**: `ansible/playbooks/playbook-control.yml`
   (`common → ca_trust → security → docker_host → netdata → fluentbit`). Base roles
   only — no tooling, no workloads.
2. **Layer 2 — this recipe**: ansible-core in a venv, the fleet collections from
   `ansible/requirements.yml` with their Python requirements, the automation-certificate
   wrapper (`files/get-automation-cert.sh`) and its re-issue systemd timer, plus the
   optional drift-report timer (disabled until runbook 63 §5 cutover).
3. **Layer 3 — Komodo host prep**: a later PR after #265 validation (ADR 60); not part
   of this recipe.

The separation is deliberate: a base-setup re-run never touches the tooling, and a
tooling re-run never touches base state — so the CR-round verification gates (custody,
PR-gate enforcement) can never be silently changed by a routine re-apply.

## Layout

```
control-plane-playbook.yml          entrypoint (hosts: control)
control_plane/
  defaults/main.yml                 knobs: repo path, venv, pins, wrapper/key paths, timers
  tasks/main.yml                    packages, repo clone, venv, collections, wrapper, units
  handlers/main.yml                 systemd reload + timer enable
  files/get-automation-cert.sh      the wrapper (⚠ step CLI syntax verified at execution)
  templates/                        cert re-issue service+timer, drift-check service+timer,
                                    10-control-automation.conf (ssh_config.d drop-in)
```

## Identity flow (ADR 63 decision 3)

`control` holds the per-node JWK private key (`/etc/control-plane/automation.jwk`,
0600 root by default until a TPM-backed signer is proven — custody ruling in #281).
The wrapper mints a JWT with that key (`step ca token --ssh`) and signs an SSH key
into an `automation`-principal certificate (`step ssh certificate --token <JWT>`).
Two modes (CR round 1 redesign — systemd services have no ssh-agent):

- **default (on-disk)** — key+cert written to `/etc/control-plane/ssh/` (0700 root);
  outbound SSH (including systemd units) uses them via the deployed
  `/etc/ssh/ssh_config.d/10-control-automation.conf` drop-in. This is the timer mode.
- **`--agent`** — interactive operator mode: ephemeral key in `/dev/shm`, `ssh-add`
  into the caller's agent (the `Get-HomelabSshAutomationCert.ps1` pattern).

The public JWK is registered on `ca` as a dedicated provisioner whose metadata is
declared in the step_ca role defaults (Git-owned; private key never in Git) — the
role extension itself is runbook 63 §3 execution work, verified against the live CA.
Revocation and DR recovery are source-of-truth changes (PRs), per ADR 63.

## Run

```bash
# from the workstation at bootstrap, then self-applied from `control`:
ansible-playbook ansible/workloads/control-plane/control-plane-playbook.yml
```

Base state must be applied first (`playbook-control.yml`, runbook 63 §2).
