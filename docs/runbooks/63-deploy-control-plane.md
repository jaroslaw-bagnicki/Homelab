# Provision the control plane guest — LXC `control` on `pve2` (Ansible control node)

> Provision the **common control plane guest** ([ADR 63](../decisions/63-common-control-plane-node.md))
> — hostname **`control`**, an unprivileged **LXC on `pve2`** co-hosting the Ansible
> host-state control node and (later) the Komodo workload control plane, with a
> **passwordless per-node JWK provisioner** for the SSH identity. Full analysis:
> [research 66](../research/66-ansible-control-node.md).
>
> ⚠ **Scope.** This runbook **implements [#281](https://github.com/jaroslaw-bagnicki/Homelab/issues/281)** —
> issue **phases 1–3 + 5** (provisioning of the Ansible control node only). **Komodo
> co-location is out of scope** — issue #281 phase 4, gated on
> [#265](https://github.com/jaroslaw-bagnicki/Homelab/issues/265) validation, future
> runbook. No real secret is stored in this runbook; the JWK private key is generated
> on the guest at execution and never committed.
>
> ⚠ **Status: ⏸ authored 2027-01-01, NOT executed.** Execution runs step-by-step with
> operator confirmation (the runbook 52/54/60/61 pattern); each executed § carries an
> **Execution record** blockquote, committed and pushed after every step. Commands
> marked ⚠ are verified against the live host/CLI at execution — this runbook is
> authored from repo evidence (runbooks 35/57/61, ADR 63, research 66), not from a
> live run.
>
> ⚠ **Open rulings are captured at execution, not here** — this runbook records no
> decisions (ADRs own those). Steps marked **⏸ RULING** pause for an operator ruling;
> the ruling is written into that step's Execution record and mirrored to #281.

## What

This runbook stands up `control` per [ADR 63](../decisions/63-common-control-plane-node.md):
an unprivileged Debian 13 LXC on `pve2` (CTID/address **219 / .219** — operator ruling
2027-01-01: the **25x block is VM-reserved**, LXC guests take 21x; ADR 31 amendment
pending) with `nesting=1` for the co-located Docker stack, host-TPM passthrough per the
proven `ca` pattern ([runbook 35](35-deploy-step-ca.md) §1–§2) onto pve2's discrete
Nuvoton TPM, base-provisioned by `playbook-control.yml`, tooled by the self-contained
`ansible/workloads/control-plane/` recipe, authenticated to the fleet by a per-node JWK
provisioner minting `automation`-principal certificates, with secrets from Vault AppRole
and the workstation retained as break-glass.

## Pre-flight

- [ ] PR #280 merged — ADR 63 and research 66 are on `main` (done 2027-01-01).
- [ ] Workstation ready per the `fleet-connect` skill: break-glass fleet key loadable
      (`Import-HomelabFleetKey.ps1`, 1 h), operator Authentik SSH certificate working
      (`step ssh login --provisioner authentik`, runbook 57).
- [ ] Workstation has Ansible + the fleet collections (the devcontainer image does).
- [ ] **⏸ RULING — §4 timing**: secrets land with/after #269 (recommended, LAN-only
      from day one) or interim Azure SP on `control` (ADR 63 consequence). Record the
      ruling in §4's Execution record and #281. **If interim Azure SP is chosen, the
      §5 drift timer stays disabled until #269 completes** (CR round 2 — the service
      loads only `vault.env`; no cloud-credential file on the crown jewel).
- [x] CTID/address ruled: **219 / .219** (operator ruling 2027-01-01 — the 25x block is
      VM-reserved, LXC guests take 21x; detection in §1 confirmed free slots via
      `pct list` on both nodes; ADR 31 amendment pending).

## 1. Detection + guest creation

**Detection (read-only, on `pve2` — `ssh fleetadm@192.168.2.202`, then `sudo -i`):**

```sh
pct list; qm list                       # re-detection; done 2027-01-01: 251–254 free but VM-reserved per operator ruling → CTID 219 / .219 (21x)
ls -l /dev/tpmrm0                       # present; read major:minor — do not assume (runbook 35 §1)
# ⚠ confirm the discrete Nuvoton NPCT TPM (research 52) — e.g. tpm2_getcap -c properties-fixed | grep TPM_PT_MANUFACTURER → NTC
pveam available --section system | grep debian-13
```

**Execution:**

```sh
pveam download local <debian-13-template-from-the-line-above>

# ⚠ CTID/address = the §1 ruling (ID = last octet, ADR 31). Pattern per runbook 35 §2.
pct create <CTID> local:vztmpl/<template> \
  --hostname control --unprivileged 1 \
  --features nesting=1,keyctl=1 \
  --cores 2 --memory 2048 --swap 512 \
  --rootfs local-lvm:8 \
  --net0 name=eth0,bridge=vmbr0,ip=192.168.2.<CTID>/24,gw=192.168.2.1 \
  --onboot 1
```

- `nesting=1` is **required** on Debian 13 unprivileged containers (systemd 257 tmpfs
  mounts; measured in runbook 35 §2) — and Docker needs it too. `keyctl=1` added for
  the Docker stack (⚠ confirm need at execution; drop if unused).
- `--onboot 1` — the control plane returns on its own after a host reboot.
- Keep the Proxmox network **Firewall** flag at `0` — the boundary is the in-guest UFW
  (runbook 35 §2 note).
- DNS comes from the `common` role via the host's resolvers (runbook 35 §2 note) — no flag.

**TPM passthrough** — append to `/etc/pve/lxc/<CTID>.conf` (pattern per runbook 35 §1–§2;
device numbers from the §1 `ls -l` reading, **not** copied blindly):

```ini
lxc.cgroup2.devices.allow: c <major>:<minor> rwm    # /dev/tpmrm0
lxc.mount.entry: /dev/tpmrm0 dev/tpmrm0 none bind,optional,create=file
```

Host-side ownership rule (reboot-durable, per runbook 35 §1 — the container root maps to
host subuid `100000`):

```sh
cat >/etc/udev/rules.d/60-tpm-lxc.rules <<'EOF'
SUBSYSTEM=="tpmrm", KERNEL=="tpm*", RUN+="/bin/chown 100000:100000 /dev/%k"
EOF
udevadm control --reload-rules
udevadm trigger --action=add --subsystem-match=tpmrm   # --action=add required (runbook 35 §1)
ls -l /dev/tpmrm0                                       # owner must be 100000:100000
```

```sh
pct start <CTID>
pct exec <CTID> -- ls -l /dev/tpmrm0     # present and owned by container root
```

**Bootstrap access** (first contact needs the break-glass fleet key — ADR 28/41; a fresh
guest does not trust the CA yet): create `fleetadm` per the ADR 28 migration snippet
(`useradd -m -s /bin/bash fleetadm` + sudo NOPASSWD + the committed public key from
`ansible/roles/common/files/ssh/fleetadm.pub`), then from the workstation with the fleet
key loaded: `ssh fleetadm@192.168.2.<CTID>` must work.

**Verify gate §1:** `pct exec <CTID> -- ls -l /dev/tpmrm0` shows container-root ownership;
workstation SSH as `fleetadm` succeeds; `systemctl --failed` inside the guest is empty
(nesting proof, runbook 35 §2).

> **Execution record — §1 (2027-01-01, operator + agent):** CTID/address ruling: **219 / .219**
> (operator ruling — the 25x block is VM-reserved, LXC guests take 21x; contradicts published
> ADR 31/ADR 63 wording, amendments drafted for review) · template: debian-13-standard_13.6-1_amd64
> (available; download state checked at creation) · TPM major:minor read: **252, 65536**
> (`/dev/tpmrm0` present, owner tss:tss on host) · Nuvoton ⚠: tpm2_getcap absent on host —
> manufacturer check pending (research 52 measured NPCT 2026-11-14) · udev rule fired: ___ ·
> gate result: ___ · deviations: address block changed from authored 251–254 to 219 per ruling

## 2. Base provisioning

**Execution (from the workstation):**

1. Activate the inventory entry: uncomment `control` in `ansible/inventory.ini`
   `[proxmox_guests]` with the §1 address, and activate `ansible/host_vars/control.yml`
   (both authored in this PR, commented/flagged until now — keep them in sync, ID =
   last octet).
2. Run bare, operator watching (AGENTS.md hard rule — no pipes, no redirects):

   ```powershell
   ansible-playbook ansible/playbooks/playbook-control.yml --diff
   ```

   Chain: `common → ca_trust → security → docker_host → netdata → fluentbit`
   (base roles only — no tooling, no workloads; the tooling is §3's recipe).
3. State docs in the same execution PR (AGENTS.md): `docs/overview.md` guests-on-pve2
   table row for `control` + `docs/hardware.md` per-node note.
4. `control.internal` via `edge` Caddy + step-ca leaf (runbook 37 pattern) — needed for
   the §3 CA URL and later the Komodo UI; ⚠ Caddy site config is an execution-PR change
   on `edge`.

**Verify gate §2:** `ansible control -m ping` from the workstation succeeds; SSH host
certificate issued (the `step_ca_ssh_hosts` allow-list picks up `[proxmox_guests]`
automatically — `ansible/host_vars/ca.yml`); `ssh fleetadm@control` works with the
operator Authentik certificate (runbook 57 mapping) once §3 exists, fleet key until then.

> **Execution record — §2 (date, operator):** inventory/host_vars activated at address: ___ ·
> playbook run clean (changed/failed counts): ___ · state-docs PR: ___ · gate result: ___

## 3. Identity — passwordless per-node JWK provisioner

⚠ This section is execution work verified against the **live CA** — the step_ca role
extension and every `step` command below carry ⚠ flags; smallstep docs are the
authority for exact CLI syntax. The role-code extension lands in the execution PR
after that verification (CR round 1 on PR #280: declarative lifecycle must be proven,
not asserted).

**Execution:**

1. **⏸ RULING — custody** (ADR 63 gate; CR round 2 split-custody model, operator ruling
   "Option C"): the **JWK private key** — the long-lived minting credential — stays
   **`0600 root`** at `/etc/control-plane/automation.jwk` (minting only via a `sudo`
   wrapper run — on demand, no standing timer). The **certificate derivatives**
   (≤ 8 h, minted on demand) are **group-readable `root:fleetadm`** (`/etc/control-plane/ssh/`, dir
   0750, key 0640, cert 0644) so daily runs as `fleetadm` authenticate via the
   ssh_config.d drop-in. ⚠ ADR 63's published wording ("0600 root file custody") is
   read as gating the JWK; if read as covering the cert files too, that is an ADR
   amendment — record the ruling here and in #281. Attempt a TPM-backed signer
   consumable by `step ca token` inside the LXC (TPM passthrough from §1) only if the
   operator wants it. Either way the private key never leaves the guest and never
   enters Git.
2. **step_ca role extension** (execution PR, ⚠ verify against live CLI): register
   externally-generated public JWKs — today's `ssh_ca_provisioners.yml` only knows
   `--create --password-file` (keys generated on `ca`). Add a default-empty
   `step_ca_ssh_external_provisioners` list (name, public JWK, template, durations) +
   registration tasks, so an empty list is a no-op on `ca` until populated.
3. **Generate the keypair on `control`** (⚠ exact `step crypto jwk` syntax verified at
   execution): private JWK → `/etc/control-plane/automation.jwk` (0600 root); public
   JWK exported for registration.
4. **Declare the provisioner metadata** in `step_ca_ssh_provisioners` defaults (or the
   new external list) — name ⚠ pinned (recipe default `control-node`), template fixing
   principals to `automation` (the `agent-ai` template mechanism, ADR 41), ≤ 8 h user
   lifetime. Public metadata only — Git-owned, so a CA rebuild recreates the
   provisioner; revocation/DR are PRs against this metadata (ADR 63 decision 3).
5. **Register on `ca`** via the extended role (run from the workstation:
   `ansible-playbook ansible/workloads/step-ca/step-ca-playbook.yml`) — ⚠ verify the
   registration command against the live CLI.
6. **Deploy the tooling recipe** (Layer 2, authored in this PR):

   ```powershell
   ansible-playbook ansible/workloads/control-plane/control-plane-playbook.yml --diff
   ```

   Installs the venv + collections (as the daily-run user `fleetadm`), symlinks the
   venv binaries into `/usr/local/bin` (bare `ansible-playbook` works — CR round 1),
   deploys `get-automation-cert.sh` and the outbound-SSH
   drop-in (`/etc/ssh/ssh_config.d/10-control-automation.conf`) — **no standing
   re-issue timer** (operator ruling after CR round 2: certificates are minted only
   when needed). Then place the
   private JWK per the §3.1 custody ruling (0600 root) — the one manual secret
   motion of this runbook. Certificate model (CR round 2 split custody + on-demand
   minting): the wrapper runs as **root** (`sudo` at operator session start — it
   refuses non-root because the JWK is 0600 root) and writes key+cert to
   `/etc/control-plane/ssh/` **group-readable root:fleetadm** (dir 0750, key 0640,
   cert 0644); outbound SSH — including daily runs as `fleetadm` and systemd
   services with no agent — uses them via the drop-in. The former `--agent` mode
   was removed (an interactive fleetadm shell cannot read the root-only JWK).
   A valid day-pass exists only after an explicit mint: operator session start
   (`sudo /usr/local/sbin/get-automation-cert.sh`, ≤ 8 h, re-mint if the session
   runs long) or a drift run (the service mints per run into its own root-only
   `/etc/control-plane/ssh-drift/` via `ExecStartPre` and deletes it via
   `ExecStopPost` — never colliding with a session day-pass). After expiry,
   outbound SSH fails closed until the next mint.
7. **⏸ RULING — DR recovery choice** (ADR 63: rotation-on-rebuild default vs optional
   encrypted Vault-held key backup for same-key restore): record here and in #281.
8. **Retire the shared password for this path**: `step-ca-ssh-automation-password`
   stops being fetched for `control` runs (the workstation loader keeps it until its
   own migration — #281 open question).

**Verify gate §3:** from `control`, run the wrapper as root (`sudo /usr/local/sbin/get-automation-cert.sh`)
→ `/etc/control-plane/ssh/id-cert.pub` exists (0644, group `fleetadm`) and
`ssh -G fleetadm@192.168.2.200 | grep -i identityfile` shows the drop-in path
(⚠ verify at execution); as `fleetadm` with a clean environment (no agent),
`ssh fleetadm@192.168.2.200` (lab) works with principal `automation` — proves the
group-readable on-disk model; with no minted cert, outbound SSH fails closed
(no standing timer keeps one warm — operator ruling); a non-root wrapper run
refuses loudly (JWK is 0600 root); **revocation drill**: PR removes the declarative
entry + `step ca provisioner remove` on `ca` (⚠ live CLI) → new mints fail, existing
cert dies within ≤ 8 h; **DR drill** (if ruled): rebuild rotation per the §3.7 ruling.

> **Execution record — §3 (date, operator):** custody ruling: ___ · provisioner name: ___ ·
> role-extension PR: ___ · DR recovery ruling: ___ · mint+SSH gate: ___ · revocation drill: ___ ·
> deviations: ___

## 4. Secrets — Vault AppRole

**Dependency:** lands with/after [#269](https://github.com/jaroslaw-bagnicki/Homelab/issues/269)
(recommended) — the playbook lookup swap (`azure.azcollection` → `community.hashi_vault`)
is #269 scope, not repeated here. Interim option per the §Pre-flight ruling: Azure SP on
`control` keeps AKV working (ADR 63 consequence: keeps the WAN dependency).

**Execution (after the ruling):**

1. Create the `control` Ansible AppRole + path-scoped policy in Vault (runbook 61 §pattern;
   operator OIDC login or break-glass root per runbook 61's custody table) — read scope:
   the host-state secret prefixes the base roles need.
2. Render `role_id`/`secret_id` to `0600 root` files on `control` at deploy time —
   never committed (runbook 61 / #269 pattern).
3. Point the tooling at Vault: `VAULT_ADDR=https://vault.internal:8200`,
   `VAULT_CACERT` = the fleet root `ca_trust` delivered (§2), role/secret IDs from the
   0600 files — ⚠ exact env/mechanism confirmed against `community.hashi_vault` docs at
   execution. Also write `/etc/control-plane/vault.env` (**0640 root:fleetadm**, same
   credentials — daily runs as fleetadm need it for lookups; the drift service reads
   it as root) for the drift timer's `EnvironmentFile` (§5).

**Verify gate §4:** a playbook lookup against Vault succeeds from `control` with no Azure
context and no WAN path (`Get-AzContext` absent / offline test); secret renders to a
`0600` file on the target as today.

> **Execution record — §4 (date, operator):** #269 timing ruling: ___ · AppRole/policy: ___ ·
> 0600 files placed: ___ · offline lookup gate: ___

## 5. Cutover + hardening

**Execution:**

1. **Daily runs move to `control`**: operator SSHes in with the Authentik certificate
   (runbook 57), `tmux`, runs `ansible-playbook … --diff` **bare** (AGENTS.md live-run
   rule preserved from the new terminal; bare commands resolve via the `/usr/local/bin`
   symlinks the recipe deploys — CR round 1). **Pull fresh code first** (operator
   ruling — session + drift auto-pull): `git -C /opt/homelab pull --ff-only` as
   `fleetadm` (the clone is fleetadm-owned; `--ff-only` fails loudly on local
   modifications instead of discarding them). Collection/venv changes are not in
   git — they come via a recipe re-run. **Mint the day-pass first** (on-demand
   model — no standing timer keeps one warm): `sudo /usr/local/sbin/get-automation-cert.sh`
   (the wrapper refuses non-root — the JWK is 0600 root) mints an ≤ 8 h pass into
   `/etc/control-plane/ssh/` (group-readable root:fleetadm); outbound SSH then uses
   it via the ssh_config.d drop-in. Re-mint if a session runs past 8 h; after
   expiry outbound SSH fails closed until the next mint. Workstation keeps
   break-glass — do not remove the fleet-key path.
2. **AI agent sessions — identity split, ruled 2027-01-01** (operator ruling during
   PR #282 authoring; mirrored to #281): **Ansible deployments use the `automation`
   identity** — planned, reviewed playbook runs from `control` via the §5.1 session
   ritual (the automation day-pass). **Manual inspection and urgent in-place fixes
   on nodes use the `agent-ai` identity** — an agent SSHes directly to the node with
   an `agent-ai` certificate (≤ 8 h, principal mapped to `fleetadm` per ADR 41;
   issuance per the `fleet-connect` skill), as ad-hoc shell work, not playbook runs.
   **The two identities are never mixed**: no ad-hoc shell work under the `automation`
   day-pass, no playbook deploys under `agent-ai`. Urgent in-place fixes create
   drift — fold them back into Ansible code via a PR (ADR 60: Ansible owns host
   state). Affects the AGENTS.md live-run workflow — the execution PR updates it.
3. **Narrow managed-node SSH origin**: `security_ufw_allow_ssh_from` on managed nodes →
   `control` address + break-glass workstation (execution-PR host_vars changes; the
   Red Hat AAP hardening guidance adapted per research 66 §3.5).
4. **fluentbit redaction rule** on `control`: unattended output must be `--check` with
   redaction — secret-bearing `--diff` output never reaches VictoriaLogs. Structural
   fix (CR round 1): the drift service writes to the root-only
   `/var/log/control-plane/drift.log`, **not journald**, so fluentbit never sees it.
5. **Enable the drift timer** (`control_plane_drift_timer_enabled: true` + re-run the
   recipe) — `--check` only; output to the group-readable root-only
   `/var/log/control-plane/drift.log` (never journald → fluentbit); the unit sets
   `WorkingDirectory` to the repo root (root-level `ansible.cfg` loads — CR round 1),
   `EnvironmentFile=-/etc/control-plane/vault.env` (placed at §4) for secret lookups,
   `ANSIBLE_COLLECTIONS_PATH` at fleetadm's collections tree (the service runs as
   root — CR round 2), and `ANSIBLE_LOG_PATH` overriding the cfg's `ansible/ansible.log`
   so sensitive output cannot land in the checkout. SSH auth is minted per run
   (on-demand model): `ExecStartPre` runs the wrapper into the service's own
   root-only `/etc/control-plane/ssh-drift/` (via `CONTROL_PLANE_SSH_DIR` override),
   `ANSIBLE_PRIVATE_KEY_FILE` points ansible at that key (OpenSSH offers the
   sibling `id-cert.pub` automatically), and `ExecStopPost` deletes the day-pass
   after the run — the cert exists only during the run and never collides with an
   operator session day-pass. The unit also **pulls `main` before each run**
   (`ExecStartPre=runuser -u fleetadm -- git -C /opt/homelab pull --ff-only`,
   operator ruling — session + drift auto-pull; run as `fleetadm` so root never
   writes into the fleetadm-owned repo): drift always evaluates the latest `main`;
   whatever merges to `main` auto-executes on `control` in `--check` mode within
   24 h — accepted because `main` is PR-protected. A failed pull fails the run
   loudly (fail closed — no silent stale-code reports). `--diff` stays operator-run. **If the Pre-flight ruling
   chose the interim Azure SP**: keep this timer disabled until #269 completes — the
   service loads only `vault.env`, and no cloud-credential file goes on the crown
   jewel (CR round 2).
6. **Docs**: `ansible/README.md` control-node note (updated in this PR — verify at
   execution), the `fleet-connect` + `ansible-deploy` skills (authored in this PR —
   **flip the `ansible-deploy` status banner at cutover**), affected runbooks;
   #281 checkboxes ticked with execution records.
7. **RAM watch**: Netdata child streaming (§2) — 2 GB is the tight end once Komodo
   arrives (Phase 4, future runbook); bump to 4 GB if pressure shows (ADR 63 consequence).

**Final gate:** a full fleet `--diff` run from `control` is clean; the workstation
break-glass drill (fleet key load → SSH → playbook `--check` against one host) passes;
#281 phases 1–3 + 5 checkboxes complete with execution records.

> **Execution record — §5 (date, operator):** agent-session ruling: ruled 2027-01-01
> (identity split — automation = deploys, agent-ai = ad-hoc/urgent fixes; §5.2) · confirm
> at execution: ___ · SSH origin narrowed on: ___ · drift timer: ___ · final gate: ___ ·
> break-glass drill: ___

## Checklist (mirrors #281 phases 1–3 + 5)

- [ ] §1 guest created, TPM passthrough proven, bootstrap SSH works
- [ ] §2 base provisioned, state docs updated, `control.internal` live
- [ ] §3 identity live: wrapper mints, revocation + DR drills done, rulings recorded
- [ ] §4 Vault AppRole working offline (or interim ruling recorded)
- [ ] §5 cutover done, hardening applied, final gate + break-glass drill passed
- [ ] Komodo co-location **not** done here — #281 phase 4, future runbook after #265

## References

[ADR 63](../decisions/63-common-control-plane-node.md) (decision) ·
[research 66](../research/66-ansible-control-node.md) (analysis) ·
[#281](https://github.com/jaroslaw-bagnicki/Homelab/issues/281) (tracker) ·
[runbook 35](35-deploy-step-ca.md) §1–§2 (TPM-LXC passthrough pattern) ·
[runbook 57](57-authentik-stepca.md) (operator SSH certificates) ·
[runbook 61](61-deploy-vault.md) (Vault/AppRole pattern) ·
[ADR 31](../decisions/31-static-address-scheme.md) · [ADR 41](../decisions/41-ssh-certificates-step-ca.md) ·
[ADR 60](../decisions/60-ansible-hosts-control-plane-workloads.md) · [ADR 61](../decisions/61-hashicorp-vault-secret-store.md) ·
[research 52](../research/52-optiplex7050-hardware-diagnostic.md) (pve2 Nuvoton TPM) ·
PR #280 (CR rounds 1–2 — the ⚠ flags and gates above)
