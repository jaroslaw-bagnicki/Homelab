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
   wrapper (`files/get-automation-cert.sh`, **on-demand mint — no standing re-issue
   timer**, operator ruling after CR round 2 on PR #282), plus the optional
   drift-report timer (disabled until runbook 63 §5 cutover; the service mints its
   own day-pass per run).
3. **Layer 3 — Komodo host prep**: a later PR after #265 validation (ADR 60); not part
   of this recipe.

The separation is deliberate: a base-setup re-run never touches the tooling, and a
tooling re-run never touches base state — so the CR-round verification gates (custody,
PR-gate enforcement) can never be silently changed by a routine re-apply.

## Layout

```
control-plane-playbook.yml          entrypoint (hosts: control)
control_plane/
  defaults/main.yml                 knobs: repo path, venv, pins, wrapper/key paths, drift dir
  tasks/main.yml                    packages, repo clone, venv, collections, wrapper, drop-in, drift units
  handlers/main.yml                 systemd reload + drift timer enable
  files/get-automation-cert.sh      the wrapper (⚠ step CLI syntax verified at execution)
  templates/                        drift-check service+timer (per-run mint via ExecStartPre,
                                    cleanup via ExecStopPost), 10-control-automation.conf
                                    (ssh_config.d drop-in)
```

## Identity flow (ADR 63 decision 3)

`control` holds the per-node JWK private key (`/etc/control-plane/automation.jwk`,
**0600 root** — the long-lived minting credential ADR 63's custody gate covers;
custody ruling in #281). The wrapper — which **must run as root** (manual mints via
`sudo`; the drift unit runs as root; it refuses non-root) — mints a JWT with that key
(`step ca token --ssh`) and signs an SSH key into an `automation`-principal
certificate (`step ssh certificate --token <JWT>`).

**On-demand minting** (operator ruling after CR round 2 on PR #282): there is **no
standing re-issue timer** — a valid certificate exists only when needed:

- **Operator session**: `sudo /usr/local/sbin/get-automation-cert.sh` at session
  start mints an ≤ 8 h day-pass into `/etc/control-plane/ssh/`; re-mint if a session
  runs past the lifetime. After expiry, outbound SSH fails closed until the next mint.
- **Drift service**: mints per run into its own root-only dir
  (`/etc/control-plane/ssh-drift/`, via `ExecStartPre` + `CONTROL_PLANE_SSH_DIR`
  override) and deletes the day-pass via `ExecStopPost` — the cert exists only
  during the run and never collides with a session day-pass.

**Split-custody model** (CR round 2 on PR #282, operator ruling "Option C"): the
certificate **derivatives** (≤ 8 h, minted on demand) are **group-readable
root:fleetadm** — `/etc/control-plane/ssh/` dir 0750, key 0640, cert 0644 — so daily
Ansible runs as `fleetadm` and systemd units (no ssh-agent) authenticate via the
deployed `/etc/ssh/ssh_config.d/10-control-automation.conf` drop-in. The former
`--agent` mode was removed: an interactive fleetadm shell cannot read the root-only
JWK, and interactive use does not need to mint — it uses the drop-in certificate.
⚠ ADR 63's published "0600 root file custody" wording is read as gating the JWK; a
stricter reading is an ADR amendment (runbook 63 §3 records the ruling in #281).

The public JWK is registered on `ca` as a dedicated provisioner whose metadata is
declared in the step_ca role defaults (Git-owned; private key never in Git) — the
role extension itself is runbook 63 §3 execution work, verified against the live CA.
Revocation and DR recovery are source-of-truth changes (PRs), per ADR 63.

## Code freshness (operator ruling: session + drift auto-pull)

The recipe clones GitHub `main` to `/opt/homelab` (fleetadm-owned) at deploy time;
freshness afterwards is explicit:

- **Operator session start**: `git -C /opt/homelab pull --ff-only` (next to the cert
  mint) — `--ff-only` fails loudly on local modifications instead of discarding them.
- **Drift service**: `ExecStartPre` pulls `main` as `fleetadm` (`runuser -u fleetadm
  -- git -C /opt/homelab pull --ff-only`) before minting and checking — drift always
  evaluates the latest `main`; whatever merges to `main` auto-executes on `control`
  in `--check` mode within 24 h (accepted: `main` is PR-protected). A failed pull
  fails the run loudly — no silent stale-code reports. Root never writes into the
  fleetadm-owned repo (ownership poisoning).
- **Collection/venv changes are not in git** — they come via a recipe re-run.

## Run

```bash
# from the workstation at bootstrap, then self-applied from `control`:
ansible-playbook ansible/workloads/control-plane/control-plane-playbook.yml
```

Base state must be applied first (`playbook-control.yml`, runbook 63 §2).
