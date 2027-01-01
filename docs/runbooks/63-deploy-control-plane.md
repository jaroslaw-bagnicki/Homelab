# Control plane — LXC 219 `control` on `pve2` (Ansible control node; Komodo later)

> Implements [ADR 63](../decisions/63-common-control-plane-node.md) and
> [#281](https://github.com/jaroslaw-bagnicki/Homelab/issues/281) phases 1–3 + 5.
> Komodo co-location is phase 4 — future runbook after #265 validation.
> Analysis: [research 66](../research/66-ansible-control-node.md).
> No real secret in this runbook — the JWK private key is generated on the guest at
> execution and never committed. Status: ⏸ paused 2027-01-01 after §3 + `control.internal`
> registration — next: revocation drill (planned maintenance), §4 (with/after #269), §5 cutover.

## What

One unprivileged Debian 13 LXC on `pve2` — hostname `control`, CTID 219 / `192.168.2.219`
(LXC guests take `210–229`, VM guests `250–254`; ID = last octet per
[ADR 31](../decisions/31-static-address-scheme.md)) — co-hosting the Ansible host-state
control node and (later) the Komodo workload control plane, with a passwordless machine
identity — the single `automation` provisioner re-keyed to a JWK generated on `control` —
and Vault AppRole secrets. The workstation stays break-glass.

## Prerequisites

- [x] Access model current (2027-01-01): routine Ansible runs from `control` (session
      ritual, §3); workstation `automation` minting was retired at the §3 re-key —
      workstation emergency/agent sessions use `agent-ai`
      (`Get-HomelabSshAgentCert.ps1 -Agent <name>`), human login uses the `jarek` OIDC
      certificate, break-glass = fleet key
- [x] CTID/address: **219 / .219** — free per `pct list` on both nodes
- [ ] ⏸ RULING — §4 timing: secrets with/after #269 (recommended, LAN-only from day one)
      or interim Azure SP on `control` — record in §4's execution record + #281

## 1. Detection + guest creation ✅ done 2027-01-01

On the `pve2` host (`ssh fleetadm@192.168.2.202`, then `sudo -i`):

```sh
# detect first — confirm no 219 exists before creating
pct list; qm list
ls -l /dev/tpmrm0        # read major:minor — do not assume (runbook 35 §1)

pveam update
pveam download local debian-13-standard_13.6-1_amd64.tar.zst
pveam list local | grep debian-13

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

**TPM passthrough** — append to `/etc/pve/lxc/219.conf` (major:minor from
`ls -l /dev/tpmrm0` — re-read before writing, do not assume; runbook 35 §1 pattern, onto
pve2's discrete Nuvoton TPM per research 52):

```ini
lxc.cgroup2.devices.allow: c 252:65536 rwm    # /dev/tpmrm0 on pve2
lxc.mount.entry: /dev/tpmrm0 dev/tpmrm0 none bind,optional,create=file
```

Host-side ownership rule (reboot-durable; the container root maps to host subuid 100000).
Rule name `99-` on pve2: the system `60-tpm-udev.rules` there resets tpmrm owner to `tss`
and sorts after `60-` names (pve1 lacks that file, which is why the `60-` pattern works there):

```sh
cat >/etc/udev/rules.d/99-tpm-lxc.rules <<'EOF'
SUBSYSTEM=="tpmrm", KERNEL=="tpm*", RUN+="/bin/chown 100000:100000 /dev/%k", MODE="0600"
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
`ssh fleetadm@192.168.2.219 'sudo -n whoami'` → `root` (verified via `pct exec` at §1 —
the guest has no CA trust until §2 configures it; workstation SSH with the automation
certificate works after §2).

> **Execution record — §1 (2027-01-01)** · CTID/address: **219 / .219** (LXC pool 210–229
> per ADR 31) · created: `pct create 219` clean (disk, template extract, SSH host keys) ·
> TPM passthrough: conf appended (`c 252:65536` + bind mount); device inside container
> `root:root` 0600, host owner `100000:100000` 0600 · udev deviation: rule deployed as
> `99-tpm-lxc.rules` with `MODE="0600"` — pve2's system `60-tpm-udev.rules` resets tpmrm
> owner to `tss` and sorts after `60-` names; pve1 lacks that file, hence the `60-` pattern
> works there · bootstrap: sudo 1.9.16p2-3+deb13u9, fleetadm uid=1000 groups
> `fleetadm,sudo`, NOPASSWD → `root`, `.ssh` 700 / `authorized_keys` 600 `fleetadm:fleetadm`,
> password locked · nesting: `systemctl --failed` empty · Nuvoton manufacturer check still
> pending (`tpm2_getcap` absent on host) · workstation SSH verify deferred to §2 (no CA
> trust in the guest yet)

## 2. Ansible base provision ✅ done 2027-01-01

Verify the guest is enrolled (activated at execution 2027-01-01 — verify, do not
duplicate): `control ansible_host=192.168.2.219 ansible_user=fleetadm` active in
`ansible/inventory.ini` (`[proxmox_guests]`) and `ansible/host_vars/control.yml` present.
Then from the repo root on a LAN workstation:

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

The first run stops at `security : Sign the host public key on the controller`
(`dns name "control" not allowed`): the CA SSH host allow-list is generated from
inventory when the step-ca workload runs, and predates this guest. Converge it, then
re-run the base playbook:

```powershell
ansible-playbook ansible/workloads/step-ca/step-ca-playbook.yml --diff
ansible-playbook ansible/playbooks/playbook-control.yml --diff
```

The workload re-run rewrites the allow-list from `host_vars/ca.yml`
(`physical` + `proxmox_guests` + `truenas`; `control` is in `[proxmox_guests]`),
restarts step-ca once — existing certificates unaffected — and changes no versions.

**Name registration** — explicit A record in Technitium (runbook 37 pattern: the
record lives in code, the run is the targeted DNS play, not the whole edge play).
Add `{ name: "control.internal", ip: "192.168.2.219" }` to `technitium_records`
in `ansible/roles/technitium/defaults/main.yml`, then:

```powershell
ansible-playbook ansible/playbooks/playbook-technitium.yml --diff
```

Verify: `dig @192.168.2.240 control.internal +short` → `192.168.2.219`. Without the
explicit record the wildcard points the name at `edge` (`.240`) — wrong host for a
name the host certificate already carries as a principal.

**Verify gate §2:** playbook run clean; `ansible control -m ping` answers;
`ssh fleetadm@192.168.2.219 'sudo ufw status'` active inside the guest.

> **Execution record — §2 (2027-01-01)** · inventory/host_vars activated: yes ·
> playbook run: first pass stopped at host-cert signing (allow-list predated the
> guest); step-ca workload re-run `ok=81 changed=3 failed=0`; base re-run
> `ok=115 changed=38 failed=0` · gate: ping OK, automation-cert SSH OK
> (`sudo -n whoami` → root), UFW active (22/tcp from 192.168.2.0/24), host
> certificate valid to 2027-01-08 · name registration: `control.internal → .219`
> explicit A record via the `technitium` role + `playbook-technitium.yml`, dig OK

## 3. Identity — `automation` provisioner tightened to `control` ✅ done 2027-01-01 (revocation drill scheduled separately)

One Ansible provisioner only: the existing **`automation`** provisioner, re-keyed to a
JWK generated on `control` (operator ruling 2027-01-01). No password file, no AKV/Vault
read at mint time. At the re-key (step 3) the workstation's old AKV-password minting
stops working — workstation emergency access uses `agent-ai` (§5.2), human login uses
the `jarek` OIDC certificate, break-glass fleet key remains.

**0. Code first** — extend the step-ca workload role before running this section (⚠ PR):
add a re-key path for existing provisioners (name + public_jwk) whose tasks re-key via
`step ca provisioner remove <name>` + `step ca provisioner add <name> --type JWK --public-key …`
(a JWK provisioner's identity is name+kid — kid is the key thumbprint — so a new key is
remove+add, not `update`) — today the role only knows `--create --password-file` (keys
generated on `ca`, password from AKV).

**1. On `control` — generate the keypair** (`ssh fleetadm@192.168.2.219`, then `sudo -i`):

```sh
install -d -m 0700 /etc/control-plane
# Ed25519 JWK; private key unencrypted at rest (0600 root) — passwordless minting.
# Public JWK is the FIRST output file.
step crypto jwk create /etc/control-plane/automation.pub.json /etc/control-plane/automation.jwk \
  --kty OKP --crv Ed25519 --no-password --insecure
chmod 0600 /etc/control-plane/automation.jwk
cat /etc/control-plane/automation.pub.json    # public JWK → step 2
```

**2. Retire the AKV password on the `automation` entry** (Git — public only, private key
never in Git); in the step-ca role defaults the existing entry loses its `secret:`:

```yaml
# ansible/workloads/step-ca/step_ca/defaults/main.yml — existing entry, re-keyed:
step_ca_ssh_provisioners:
  - name: automation
    # secret: step-ca-ssh-automation-password    # RETIRED at this re-key (AKV freeze per #269)
    public_jwk: <contents of automation.pub.json> # re-key input for the step-0 path
    template: automation.tpl   # unchanged: principals ["automation"], user certs only
    user_default: 8h
    user_max: 8h
```

**3. Re-key `automation` on `ca`** — from the workstation repo root:

```powershell
ansible-playbook ansible/workloads/step-ca/step-ca-playbook.yml --diff
```

The extended role's tasks run this on `ca` (`ssh fleetadm@192.168.2.215`, then `sudo -i`;
`STEPPATH=/etc/step-ca`) — remove the old-key provisioner, add it back with the external
public key (the private key never leaves `control`), then the enforce task re-applies the
SSH durations/template and step-ca restarts once. Existing certificates stay valid — the
provisioner is only consulted at mint time:

```sh
step ca provisioner remove automation \
  --ca-url https://ca.internal:9000 --root /etc/step-ca/certs/root_ca.crt \
  --admin-provisioner admin --admin-password-file /etc/step-ca/secrets/password
step ca provisioner add automation --type JWK --public-key /run/step-ca-ssh/automation.pub.json \
  --ca-url https://ca.internal:9000 --root /etc/step-ca/certs/root_ca.crt \
  --admin-provisioner admin --admin-password-file /etc/step-ca/secrets/password
```

From this moment the old key is invalid: workstation `automation` minting is dead
(already-issued certs die ≤ 8 h); AKV secret `step-ca-ssh-automation-password` retires.

**4. Deploy the tooling recipe** — from the workstation, then self-applied from `control`:

```powershell
ansible-playbook ansible/workloads/control-plane/control-plane-playbook.yml --diff
```

Installs the venv + collections (as `fleetadm`), symlinks binaries into `/usr/local/bin`,
deploys the mint wrapper `/usr/local/sbin/get-automation-cert.sh` (root-only; default
provisioner `automation`) and the drop-in `/etc/ssh/ssh_config.d/10-control-automation.conf`.
The private JWK from step 1 is already at `/etc/control-plane/automation.jwk` (0600 root).

**5. Mint + verify** — on `control`:

```sh
sudo /usr/local/sbin/get-automation-cert.sh     # root mints ≤ 8 h day-pass
ls -l /etc/control-plane/ssh/                   # id 0640, id-cert.pub 0644, group fleetadm
sudo -u fleetadm ssh fleetadm@192.168.2.200 'hostname'   # principal `automation` via drop-in
```

**Session ritual** (on-demand mint — no standing timer; code freshness: session + drift
auto-pull):

```sh
git -C /opt/homelab pull --ff-only            # fresh code — fails loudly on local mods
sudo /usr/local/sbin/get-automation-cert.sh   # mint ≤ 8 h day-pass (root reads the JWK)
ansible-playbook … --diff                     # bare — operator watches live
```

After expiry the `automation` identity fails closed until the next mint (other explicitly
loaded identities — e.g. an `agent-ai` break-glass cert — remain usable per the identity
split; separation is procedural, not ssh-config-enforced). The drift service mints per
run into its own root-only `/etc/control-plane/ssh-drift/` and deletes the pass after.

**Revocation drill** — with one provisioner, removal stops ALL Ansible minting
fleet-wide: run as planned maintenance with the break-glass fleet key ready. PR retires
the `automation` entry (step 2), then on `ca`:

```sh
# on ca (STEPPATH=/etc/step-ca):
step ca provisioner remove automation \
  --admin-provisioner admin --admin-password-file /etc/step-ca/secrets/password \
  --ca-url https://ca.internal:9000 --root /etc/step-ca/certs/root_ca.crt

sudo /usr/local/sbin/get-automation-cert.sh   # on control — must now FAIL
```

**Verify gate §3:** mint succeeds; `id-cert.pub` exists (0644, group `fleetadm`); fleetadm
SSH to lab works with principal `automation`; with no minted cert the `automation`
identity fails closed (other explicitly loaded identities — e.g. an `agent-ai`
break-glass cert — remain usable per the identity split; the separation is procedural:
which cert is minted and loaded, not enforced by the ssh config); non-root wrapper run
refuses loudly; `step ca provisioner list` on `ca` shows exactly one Ansible provisioner
(`automation`); after the drill, new mints fail and existing certs die within ≤ 8 h.

> **Execution record — §3 (2027-01-01)** · re-key PR: this branch (PR pending) ·
> custody ruling confirmed: split custody — JWK 0600 root on `control`, cert
> derivatives group-readable root:fleetadm · DR recovery ruling: **OPEN** (operator
> pick: rotation-on-rebuild default vs optional encrypted Vault-held key backup) ·
> mint+SSH gate: **PASS** (mint ok with the new kid; `id` 0640 / `id-cert.pub` 0644
> root:fleetadm; cert +8 h principal `automation`; fleetadm SSH to lab ok via the
> drop-in; fail-closed without cert; non-root wrapper refuses) · workstation minting
> retired: **yes at the re-key** (old key removed from the CA; AKV secret
> `step-ca-ssh-automation-password` orphaned — deletion pending operator) ·
> revocation drill: **PENDING** (planned maintenance, break-glass fleet key ready) ·
> deviations: re-key via remove+add (`provisioner update --public-key` targets
> name+new-kid — rejected by the CA; a JWK provisioner's identity is name+kid);
> wrapper `--root` fixed to the single-PEM fleet root
> (`/usr/local/share/ca-certificates/homelab-root-ca.crt`); azure pins file is
> `requirements-azure.txt`; ansible-core pin aligned to `==2.22.*` (fleet controller
> standard); collection install got an idempotency guard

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
   (operator watches live — no pipes, no redirects). Workstation `automation`-cert
   minting (AKV password path) is retired at the §3 re-key. Workstation keeps
   break-glass — do not remove the fleet-key path.
2. **AI agent sessions** (identity split): all Ansible deployments go through `control`
   by default, using the `automation` provisioner tightened to that node (its JWK lives
   only on `control`). Workstation emergency/agent sessions use the `agent-ai`
   provisioner (direct SSH, ad-hoc shell); human operator login uses the `jarek` OIDC
   certificate; break-glass fleet key remains. Never mixed: no ad-hoc shell under
   `automation`, no playbook deploys under `agent-ai`; urgent fixes are folded back
   into code via a PR (ADR 60).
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

> **Execution record — §5 (___)** · agent-session ruling: identity split (§3) ·
> SSH origin narrowed on: ___ · drift timer: ___ · final gate: ___ · break-glass drill: ___

## Verification Checklist (mirrors #281 phases 1–3 + 5)

- [x] §1 guest created (CTID 219), TPM passthrough proven, bootstrap done ✅ 2027-01-01
- [x] §2 base provision clean, verify gate passed ✅ 2027-01-01
- [x] §3 re-key + mint/SSH gate passed ✅ 2027-01-01
- [ ] §3 revocation drill (planned maintenance, break-glass fleet key ready)
- [ ] §4 Vault AppRole live, offline lookup gate passed
- [ ] §5 cutover done, SSH origin narrowed, drift timer enabled, final gate passed
