# Control plane — LXC 219 `control` on `pve2` (Ansible control node; Komodo later)

> Implements [ADR 63](../decisions/63-common-control-plane-node.md) and
> [#281](https://github.com/jaroslaw-bagnicki/Homelab/issues/281) phases 1–3 + 5.
> Komodo co-location is phase 4 — future runbook after #265 validation.
> Analysis: [research 66](../research/66-ansible-control-node.md).
> No real secret in this runbook — the JWK private key is generated on the guest at
> execution and never committed. Status: ⏳ executing 2027-01-01, branch
> `docs/63-control-plane-execution`; §1 detection done, creation pending operator go.

## What

One unprivileged Debian 13 LXC on `pve2` — hostname `control`, CTID 219 / `192.168.2.219`
(operator ruling 2027-01-01: the 25x block is VM-reserved, LXC guests take 21x;
ID = last octet per [ADR 31](../decisions/31-static-address-scheme.md)) — co-hosting the
Ansible host-state control node and (later) the Komodo workload control plane, with a
passwordless per-node JWK SSH identity and Vault AppRole secrets. The workstation stays
break-glass.

## Prerequisites

- [x] Workstation fleet session loaded (`Initialize-HomelabFleetSession.ps1` — automation
      certificate + AKV principal; done 2027-01-01)
- [x] CTID/address ruled: **219 / .219** (operator ruling 2027-01-01; detection on both
      nodes confirmed free — `pct list`/`qm list`, 2027-01-01)
- [ ] ⏸ RULING — §4 timing: secrets with/after #269 (recommended, LAN-only from day one)
      or interim Azure SP on `control` — record in §4's execution record + #281

## 1. Detection + guest creation ⏳ 2027-01-01

On the `pve2` host (`ssh fleetadm@192.168.2.202`, then `sudo -i`):

```sh
# detect first — confirm no 219 exists before creating (done 2027-01-01: free)
pct list; qm list
ls -l /dev/tpmrm0        # present; read major:minor — do not assume (done: 252,65536)

# template already in local:vztmpl (checked 2027-01-01); else:
# pveam download local debian-13-standard_13.6-1_amd64.tar.zst

pct create 219 local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst \
  --hostname control --unprivileged 1 \
  --features nesting=1,keyctl=1 \
  --cores 2 --memory 2048 --swap 512 \
  --rootfs local-lvm:8 \
  --net0 name=eth0,bridge=vmbr0,ip=192.168.2.219/24,gw=192.168.2.1 \
  --onboot 1
```

`nesting=1` is required on Debian 13 unprivileged containers (systemd 257 tmpfs; measured
in runbook 35 §2) — and Docker needs it too. Keep the Proxmox network **Firewall** flag at
`0` — the boundary is the in-guest UFW.

**TPM passthrough** — append to `/etc/pve/lxc/219.conf`. Major:minor read 2027-01-01:
**252,65536** — re-read with `ls -l /dev/tpmrm0` before writing, do not assume
(runbook 35 §1 pattern, onto pve2's discrete Nuvoton TPM per research 52):

```ini
lxc.cgroup2.devices.allow: c 252:65536 rwm    # /dev/tpmrm0
lxc.mount.entry: /dev/tpmrm0 dev/tpmrm0 none bind,optional,create=file
```

Host-side ownership rule (reboot-durable; the container root maps to host subuid 100000):

```sh
cat >/etc/udev/rules.d/60-tpm-lxc.rules <<'EOF'
SUBSYSTEM=="tpmrm", KERNEL=="tpm*", RUN+="/bin/chown 100000:100000 /dev/%k"
EOF
udevadm control --reload-rules
udevadm trigger --action=add --subsystem-match=tpmrm   # --action=add required (runbook 35 §1)
ls -l /dev/tpmrm0                                       # owner must be 100000:100000
```

```sh
pct start 219
pct exec 219 -- ls -l /dev/tpmrm0     # present and owned by container root
```

**Bootstrap access** — mirrors [runbook 60 §2](60-deploy-bitwarden.md#2-fleetadm-bootstrap)
(runbook 54 §2 pattern; fleet public key at `ansible/roles/common/files/ssh/fleetadm.pub`):

```sh
pct exec 219 -- bash -lc '
apt-get update && apt-get install -y sudo
id -u fleetadm >/dev/null 2>&1 || useradd -m -s /bin/bash fleetadm
usermod -aG sudo fleetadm
echo "fleetadm ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/fleetadm
chmod 440 /etc/sudoers.d/fleetadm
mkdir -p /home/fleetadm/.ssh && chmod 700 /home/fleetadm/.ssh
printf "no-port-forwarding,no-agent-forwarding,no-X11-forwarding ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKAucOXvwvHvSn11uzG49QFvJPxodbOjPEWkvdS9vCVG fleetadm@homelab\n" > /home/fleetadm/.ssh/authorized_keys
chmod 600 /home/fleetadm/.ssh/authorized_keys
chown -R fleetadm:fleetadm /home/fleetadm/.ssh
passwd -l fleetadm
'
```

**Verify gate §1:** `pct exec 219 -- ls -l /dev/tpmrm0` shows container-root ownership;
`systemctl --failed` inside the guest is empty (nesting proof); from the workstation
`ssh fleetadm@192.168.2.219 'sudo -n whoami'` → `root` (first login over the break-glass
fleet key, 1 h, operator-approved — the guest has no CA trust until §3; drop the key and
return to certificates after §3).

> **Execution record — §1 (2027-01-01)** · CTID/address ruling: **219 / .219** (operator
> ruling — 25x block VM-reserved, LXC guests take 21x; contradicts published ADR 31/63
> wording, amendments drafted for review) · detection done read-only: `/dev/tpmrm0`
> present (252,65536, owner `tss:tss`), `debian-13-standard_13.6-1_amd64` already in
> `local:vztmpl`, `local-lvm` active · Nuvoton manufacturer check pending (`tpm2_getcap`
> absent on host; research 52 measured NPCT 2026-11-14) · creation, passthrough, udev,
> bootstrap: PENDING operator go · deviations: address block changed from authored
> 251–254 to 219 per ruling

## 2. Ansible base provision

Enroll the guest: uncomment `control ansible_host=192.168.2.219 ansible_user=fleetadm`
in `ansible/inventory.ini` (`[proxmox_guests]`) and activate `ansible/host_vars/control.yml`
(both authored, commented until now — same execution PR). Then from the repo root on a
LAN workstation:

```powershell
ansible-playbook ansible/playbooks/playbook-control.yml --diff
```

- **`common`** — hostname `control`, `Etc/UTC`, NTP, fleet key on `fleetadm`, patch class
  `standard` (ADR 57, automatic reboot 04:00).
- **`ca_trust`** — the fleet root from AKV, so the guest trusts the step-ca leaf chain.
- **`security`** — UFW default-deny, SSH `22` from `192.168.2.0/24` (narrowed at §5),
  fail2ban + sshd hardening; step CLI installed (`/usr/local/bin/step`).
- **`docker_host`** — Docker Engine from Docker's official repository (for the later
  Komodo stack).
- **`netdata`** — child streaming to the pve1 parent `192.168.2.201:19996` (RAM watch).
- **`fluentbit`** — journald + container logs → VictoriaLogs (ADR 36).

Pre-flight: if the workspace is world-writable, `chmod 755` it and `ansible/` first
(Ansible refuses to read `ansible.cfg` otherwise).

**Verify gate §2:** playbook run clean; `ansible control -m ping` answers;
`ssh fleetadm@192.168.2.219 'sudo ufw status'` active inside the guest.

> **Execution record — §2 (___)** · inventory/host_vars activated: ___ · playbook run
> (changed/failed): ___ · gate: ___

## 3. Identity — passwordless per-node JWK provisioner ⏸ live-CA work

Authenticate `control` to the fleet with its own JWK provisioner (ADR 63 decision 3):
no password file, no AKV/Vault read at mint time. Commands below are sourced from the
local `step 0.31.1 --help` (keypair creation tested locally), smallstep CLI reference
docs, the step_ca role's existing task argv, and the live `ca` (step 0.31.1, `--help`
checked on ca 2027-01-01).

**0. Code first** — extend the step-ca workload role before running this section (⚠ PR):
add a default-empty `step_ca_ssh_external_provisioners` list (name, public JWK,
template, durations) + registration tasks to `ansible/workloads/step-ca/` — today it only
knows `--create --password-file` (keys generated on `ca`). Empty list = no-op on `ca`.

**1. On `control` — generate the keypair** (`ssh fleetadm@192.168.2.219`, then `sudo -i`):

```sh
install -d -m 0700 /etc/control-plane
# Ed25519 JWK; private key UNENCRYPTED at rest (0600 root) — passwordless minting.
# Tested locally on step 0.31.1: --no-password --insecure writes the private JWK
# unencrypted (private material field "d", no JWE "ciphertext"). Public JWK is the
# FIRST output file (there is no separate `jwk public` subcommand).
step crypto jwk create /etc/control-plane/automation.pub.json /etc/control-plane/automation.jwk \
  --kty OKP --crv Ed25519 --no-password --insecure
chmod 0600 /etc/control-plane/automation.jwk
cat /etc/control-plane/automation.pub.json    # public JWK → step 2
```

**2. Declare the provisioner metadata** (Git, execution PR — public only, private key
never in Git); add to the step-ca role defaults (⚠ schema confirmed against the
extended role):

```yaml
# ansible/workloads/step-ca/step_ca/defaults/main.yml — new default-empty list,
# mirroring step_ca_ssh_provisioners entries (minus the AKV secret) + public_jwk:
step_ca_ssh_external_provisioners:
  - name: control-node                              # ⚠ pin at execution
    public_jwk: <contents of automation.pub.json>   # public only — private never in Git
    template: automation.tpl   # existing template: principals ["automation"], user certs only
    user_default: 8h
    user_max: 8h
```

**3. Register on `ca`** — from the workstation repo root:

```powershell
ansible-playbook ansible/workloads/step-ca/step-ca-playbook.yml --diff
```

The extended role's tasks run these on `ca` (`ssh fleetadm@192.168.2.215`, then `sudo -i`;
`STEPPATH=/etc/step-ca`) — argv mirrors the existing add/update tasks in
`tasks/ssh_ca_provisioners.yml`, minus `--create`/`--password-file` (key generated on
`control`), plus `--public-key`:

```sh
step ca provisioner add control-node --type JWK \
  --public-key /run/step-ca-ssh/control-node.pub.json \
  --ca-url https://ca.internal:9000 --root /etc/step-ca/certs/root_ca.crt \
  --admin-provisioner admin --admin-password-file /etc/step-ca/secrets/password

step ca provisioner update control-node --ssh \
  --ssh-user-default-dur 8h --ssh-user-max-dur 8h \
  --ssh-template /etc/step-ca/config/templates/ssh/automation.tpl \
  --ca-url https://ca.internal:9000 --root /etc/step-ca/certs/root_ca.crt \
  --admin-provisioner admin --admin-password-file /etc/step-ca/secrets/password
```

Confirmed 2027-01-01 — public-key-only registration is the documented pattern:
smallstep reference example `step ca provisioner add <name> --type JWK --public-key jwk.pub`;
the CA verifies tokens with the public key, the private key stays on the client and is
never shared with the CA. Live `ca` runs step CLI 0.31.1 (same version as local;
`provisioner add --help` checked on `ca` 2027-01-01) — the flags above match.

**4. Deploy the tooling recipe** — from the workstation, then self-applied from `control`:

```powershell
ansible-playbook ansible/workloads/control-plane/control-plane-playbook.yml --diff
```

Installs the venv + collections (as `fleetadm`), symlinks binaries into `/usr/local/bin`,
deploys the mint wrapper `/usr/local/sbin/get-automation-cert.sh` (root-only) and the
outbound-SSH drop-in `/etc/ssh/ssh_config.d/10-control-automation.conf`. The private JWK
from step 1 is already at `/etc/control-plane/automation.jwk` (0600 root) — the one
manual secret motion.

**5. Mint + verify** — on `control`:

```sh
sudo /usr/local/sbin/get-automation-cert.sh     # root mints ≤ 8 h day-pass
ls -l /etc/control-plane/ssh/                   # id 0640, id-cert.pub 0644, group fleetadm
sudo -u fleetadm ssh fleetadm@192.168.2.200 'hostname'   # principal `automation` via drop-in
```

**Session ritual** (operator ruling 2027-01-01 — on-demand mint, no standing timer;
code freshness: session + drift auto-pull):

```sh
git -C /opt/homelab pull --ff-only            # fresh code — fails loudly on local mods
sudo /usr/local/sbin/get-automation-cert.sh   # mint ≤ 8 h day-pass (root reads the JWK)
ansible-playbook … --diff                     # bare — operator watches live
```

After expiry outbound SSH fails closed until the next mint. The drift service mints per
run into its own root-only `/etc/control-plane/ssh-drift/` and deletes the pass after.

**Revocation drill** — PR removes the declarative entry (step 2), then on `ca`:

```sh
# on ca (STEPPATH=/etc/step-ca) — flags per local step 0.31.1 --help:
step ca provisioner remove control-node \
  --admin-provisioner admin --admin-password-file /etc/step-ca/secrets/password \
  --ca-url https://ca.internal:9000 --root /etc/step-ca/certs/root_ca.crt

sudo /usr/local/sbin/get-automation-cert.sh   # on control — must now FAIL
```

**Verify gate §3:** mint succeeds; `id-cert.pub` exists (0644, group `fleetadm`); fleetadm
SSH to lab works with principal `automation`; with no minted cert outbound SSH fails
closed; non-root wrapper run refuses loudly; after revocation new mints fail and the
existing cert dies within ≤ 8 h.

> **Execution record — §3 (___)** · role-extension PR: ___ · provisioner name: ___ ·
> custody ruling confirmed: ___ · DR recovery ruling (rotation-on-rebuild default vs
> optional encrypted Vault-held key backup): ___ · mint+SSH gate: ___ · revocation
> drill: ___ · deviations: ___

## 4. Secrets — Vault AppRole (with/after #269)

1. Create the `control` Ansible AppRole + path-scoped policy in Vault (runbook 61
   pattern; operator OIDC login or break-glass root per runbook 61's custody table).
2. Render `role_id`/`secret_id` to `0600 root` files on `control` at deploy time —
   never committed. Also write `/etc/control-plane/vault.env` (**0640 root:fleetadm** —
   daily runs as `fleetadm` need it; the drift service reads it as root via
   `EnvironmentFile`).
3. Point the tooling at Vault: `VAULT_ADDR=https://vault.internal:8200`, `VAULT_CACERT`
   = the fleet root from §2, lookups via `community.hashi_vault` (⚠ the playbook lookup
   swap from `azure.azcollection` is #269 scope, not repeated here). Interim option per
   the Prerequisites ruling: Azure SP on `control` keeps AKV working (keeps the WAN
   dependency — ADR 63 consequence).

**Verify gate §4:** a playbook lookup against Vault succeeds from `control` with no Azure
context and no WAN path; secret renders to a `0600` file on the target as today.

> **Execution record — §4 (___)** · #269 timing ruling: ___ · AppRole/policy: ___ ·
> 0600 files placed: ___ · vault.env placed: ___ · offline lookup gate: ___

## 5. Cutover + hardening

1. **Daily runs move to `control`** — operator SSHes in with the Authentik certificate
   (runbook 57), `tmux`, session ritual from §3, bare `ansible-playbook … --diff`
   (AGENTS.md live-run rule: operator watches, no pipes/redirects). Workstation keeps
   break-glass — do not remove the fleet-key path.
2. **AI agent sessions — ruled 2027-01-01** (identity split, §3): Ansible deployments use
   the `automation` identity from `control`; manual inspection + urgent in-place fixes on
   nodes use the `agent-ai` identity (direct SSH, ad-hoc shell) — never mixed; urgent
   fixes are folded back into code via a PR (ADR 60). Recorded here + #281; affects the
   AGENTS.md live-run workflow.
3. **Narrow managed-node SSH origin**: `security_ufw_allow_ssh_from` on managed nodes →
   `control`'s address + break-glass workstation (execution-PR host_vars changes).
4. **Enable the drift timer** (`control_plane_drift_timer_enabled: true` + re-run the
   recipe) — `--check` only; output to the root-only `/var/log/control-plane/drift.log`
   (never journald → fluentbit); the unit pulls `main` and mints its own day-pass per
   run (root-only dir, deleted after). `--diff` stays operator-run. If the Prerequisites
   ruling chose the interim Azure SP: keep this timer disabled until #269 completes.
5. **Docs**: `ansible/README.md` control-node note, the `fleet-connect` +
   `ansible-deploy` skills (**flip the `ansible-deploy` status banner at cutover**),
   affected runbooks; #281 checkboxes ticked with execution records.
6. **RAM watch**: Netdata child streaming (§2) — 2 GB is the tight end once Komodo
   arrives (phase 4); bump to 4 GB if pressure shows.

**Final gate:** a full fleet `--diff` run from `control` is clean; the workstation
break-glass drill (fleet key load → SSH → playbook `--check` against one host) passes;
#281 phases 1–3 + 5 checkboxes complete with execution records.

> **Execution record — §5 (___)** · agent-session ruling: ruled 2027-01-01 (§5.2 identity
> split) · SSH origin narrowed on: ___ · drift timer: ___ · final gate: ___ ·
> break-glass drill: ___

## Verification Checklist (mirrors #281 phases 1–3 + 5)

- [ ] §1 guest created (CTID 219), TPM passthrough proven, bootstrap SSH works
- [ ] §2 base provision clean, verify gate passed
- [ ] §3 JWK provisioner registered, mint+SSH gate passed, revocation drill done
- [ ] §4 Vault AppRole live, offline lookup gate passed
- [ ] §5 cutover done, SSH origin narrowed, drift timer enabled, final gate passed
