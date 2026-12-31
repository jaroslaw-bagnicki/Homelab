# HashiCorp Vault — LXC 218 `vault` on `pve2` (initial setup)

> Deploy **self-hosted HashiCorp Vault** ([ADR 61](../decisions/61-hashicorp-vault-secret-store.md))
> on the `vault` guest (LXC **218**, `192.168.2.218`) on the `pve2`
> node — the fleet secret store replacing Azure Key Vault for **automation secrets**. Operator
> access via **Authentik OIDC** ([ADR 44](../decisions/44-authentik-identity-provider.md)); machine
> access via **AppRole per workload** with path-scoped policies.
>
> ⚠ **Scope.** [#268](https://github.com/jaroslaw-bagnicki/Homelab/issues/268) — **initial setup
> only**. Moving the existing secrets off AKV is the migration issue
> [#269](https://github.com/jaroslaw-bagnicki/Homelab/issues/269) and is out of scope here; no real
> secret is stored in this runbook.
>
> ⚠ **Status: ⏸ execution in progress — §1–§7 done 2026-12-27; §8 in progress 2026-12-31 (backup done, drill pending); former §9/§10 moved to Follow-ups together (ruling 2026-12-31).** Each executed § carries an **Execution record** blockquote; live execution
> runs step-by-step with operator confirmation (the runbook 52/54/60 pattern).
> `docs/overview.md` / `docs/hardware.md` stay intentionally **not** updated until the
> execution PR (per AGENTS.md and this runbook's Follow-ups).
>
> ⚠ **Decisions settled 2026-12-27** — short summary per point in
> [Decisions recorded in this runbook](#decisions-recorded-in-this-runbook): **placement**
> LXC 218 (`.218`) on `pve2` · **provisioning** native systemd, Ansible-managed · **unseal**
> manual Shamir day 1, TPM auto-unseal layered on later without re-init.

## What

This runbook stands up the fleet's secret store per [ADR 61](../decisions/61-hashicorp-vault-secret-store.md):
an unprivileged Debian 13 LXC on `pve2` running **HashiCorp Vault** as a native systemd service with integrated
(Raft) storage, initialized with a Shamir unseal key held per the §5 custody table, fronted by
`vault.internal` through the `edge` Caddy with a `step-ca` leaf, operator login gated by Authentik OIDC,
backed up by Raft snapshot with a **rehearsed restore proven before any secret moves**, and per-workload AppRoles
with path-scoped policies arriving with the #269 migration (former §9, moved to Follow-ups).

## Decisions recorded in this runbook

All three choices the issue left open are settled (operator rulings 2026-12-27). Detailed
rationale: [issue #268 comment](https://github.com/jaroslaw-bagnicki/Homelab/issues/268#issuecomment-8123337633).

1. **Placement** — LXC 218 `vault` (`.218`) on `pve2`: `pve1` is committed to the smart-home
   guests; `25x` is reserved for VMs (operator ruling), so `.218` takes a free `21x` address.
2. **Provisioning** — native systemd service, Ansible-managed (step-ca pattern,
   [runbook 35](35-deploy-step-ca.md)): single static binary on a dedicated guest, per HashiCorp
   production hardening.
3. **Unseal** — manual Shamir day 1 (Vault CE has no native TPM
   auto-unseal); share custody per the §5 table (operator ruling 2026-12-27: one share,
   threshold 1, copied to CA kit + Bitwarden cloud); TPM auto-unseal layered on later without
   re-initializing Vault.

## Prerequisites

- [x] Slot free on `pve2` — no 218, `.218` unused; Debian 13 template present (`pct list`, `pveam`). ✅ verified 2026-12-27
- [x] Ansible collections installed; SSH identity loaded in `ssh-agent`. ✅ verified 2026-12-27 (fresh step-ca `automation` certificate, pinned socket)

---

## 1. Create LXC 218 `vault` on `pve2` ✅ done 2026-12-27

On the `pve2` host (`ssh fleetadm@192.168.2.202`, then `sudo -i`):

```sh
pveam update
pveam list local | grep debian-13

# detect first — confirm no 218 exists before creating
pct list; qm list

pct create 218 local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst \
  --hostname vault --unprivileged 1 --features nesting=1 \
  --cores 1 --memory 1024 --swap 0 \
  --rootfs local-lvm:8 \
  --net0 name=eth0,bridge=vmbr0,ip=192.168.2.218/24,gw=192.168.2.1 \
  --onboot 1
pct start 218
```

- **`--features nesting=1`** — required even for a native service: Debian 13's systemd (257) mounts
  its own `/tmp`, `/run/lock` and `/dev/mqueue`, and in an unprivileged container **without**
  nesting those units fail and `/tmp` stays a plain rootfs directory without `nosuid`/`nodev`
  (measured in [runbook 35 §2](35-deploy-step-ca.md)). No `keyctl`/`fuse` — those were Docker
  needs (runbook 60 §1).
- **Sizing** — 1 core / 1 GiB, consistent with the `pwdman` precedent (runbook 60 §1); Vault's
  Raft backend is small. Raise later with `pct set 218 --memory …` if measurements demand it.
- **No swap (`--swap 0`)** — HashiCorp's [production hardening](https://developer.hashicorp.com/vault/docs/concepts/production-hardening)
  requires that secret material never pages to disk; with `disable_mlock = true` (§4, required for
  integrated Raft storage) swap must stay off.
- **Address `.218`** — per the operator ruling in Decisions §1: `25x` (`.250–.254`) is reserved
  for VMs; `.218` is a free `21x` address, VMID = last octet (ADR 31).
- **`--rootfs local-lvm:8`** — `pve2` is ext4/LVM-thin (runbook 42); the zfspool migration (#191)
  moves the guest later like any other.
- **DNS is not passed here** — PVE writes the fleet resolver (`192.168.2.240`, `search internal`)
  into every container on start (runbook 33 §1 pattern).
- Proxmox network **Firewall** stays `0` — the LAN boundary is the in-container UFW (§3).

**Verify:** `pct status 218` → running; `pct config 218` shows the flags above;
`systemctl --failed` inside is empty; `192.168.2.218:22` reachable from the controller.

> **Execution record — 2026-12-27** · executed from the VS Code devcontainer on the LAN
> workstation (`docker exec -u vscode funny_goodall`), driving `pve2` over SSH
> (`fleetadm@192.168.2.202`) with a fresh step-ca `automation` certificate (pinned agent
> socket `/tmp/fleet-automation.sock`):
>
> - Pre-flight detection on `pve2` (re-run immediately before create): `pct list` shows only
>   `217 pwdman` + `250 auth` running, `qm list` empty, `pct config 218` →
>   "Configuration file 'nodes/pve2/lxc/218.conf' does not exist" — no `218`; `.218`
>   unreachable (ping/ARP, only router `.227` "host unreachable" replies); template
>   `debian-13-standard_13.6-1_amd64.tar.zst` (123.93 MB) already in `local:vztmpl`;
>   `local-lvm` ~42.7 GiB available. **Deviation:** `pveam update` skipped — template already
>   present (runbook 60 §1 precedent).
> - `pct create 218 …` + `pct start 218` → `status: running`; `pct config 218` matches the
>   flags above exactly (1 core, 1024 MB RAM, `swap: 0`, `features: nesting=1`,
>   `unprivileged: 1`, `rootfs: local-lvm:vm-218-disk-0,size=8G`,
>   `net0: …,bridge=vmbr0,gw=192.168.2.1,ip=192.168.2.218/24`, `onboot: 1`,
>   `hostname: vault`); `systemctl --failed` inside empty (0 units); hostname inside `vault`;
>   SSH banner `SSH-2.0-OpenSSH_10.0p2 Debian-7+deb13u4` answered on `192.168.2.218:22`
>   from the controller; `.218` answers ping from the LAN workstation (2/2, ~5 ms).

## 2. `fleetadm` bootstrap ✅ done 2026-12-27

Mirrors [runbook 54 §2](54-deploy-authentik.md#2-fleetadm-bootstrap) — from the `pve2` host, with
the fleet public key at `ansible/roles/common/files/ssh/fleetadm.pub`
([ADR 28](../decisions/28-fleet-admin-account-and-key.md)):

```sh
pct exec 218 -- bash -lc '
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

**Verify from the control node:** `ssh fleetadm@192.168.2.218 'sudo -n whoami'` → `root`.
First login uses the break-glass fleet key (1 h lifetime, operator-approved) — the guest has no
CA trust until §3 configures it; drop the key and return to certificates after §3.

> **Execution record — 2026-12-27** · executed via `pct exec 218` from `pve2` over SSH
> (commands piped via stdin — `bash -s`), driven from the VS Code devcontainer on the LAN
> workstation (`docker exec -u vscode funny_goodall`):
>
> - `sudo 1.9.16p2-3+deb13u9` installed; `fleetadm` uid=1000, groups `fleetadm,sudo`
> - `/etc/sudoers.d/fleetadm` mode `440` root:root; `visudo -cf` → parsed OK
> - `/home/fleetadm/.ssh` mode `700`, `authorized_keys` mode `600`, both `fleetadm:fleetadm`;
>   key matches `ansible/roles/common/files/ssh/fleetadm.pub` exactly, with the
>   `no-port-forwarding,no-agent-forwarding,no-X11-forwarding` restrictions; password locked
>   (`passwd -S fleetadm` → `L`)
> - Control-node verify with the break-glass fleet key (1 h lifetime, separate pinned agent
>   socket `/tmp/fleet-breakglass.sock` — the guest has no CA trust until §3):
>   `ssh fleetadm@192.168.2.218 'sudo -n whoami'` → `root`, hostname `vault`. The key stays
>   loaded for §3's first Ansible run and is dropped after §3 per the note above (re-import
>   if the 1 h lifetime expires first).

## 3. Ansible base provision ✅ done 2026-12-27

Enroll the guest in `ansible/inventory.ini` (`[proxmox_guests]`, host `vault`,
`192.168.2.218`) with `ansible/host_vars/vault.yml`, then from the repo root on a LAN
workstation:

```powershell
ansible-playbook ansible/playbooks/playbook-vault.yml --diff
```

`ansible/host_vars/vault.yml` (confirm exact role defaults at execution):

```yaml
security_ufw_allow_ssh_from: "192.168.2.0/24"
security_ufw_allow_tcp_from: "192.168.2.240"   # edge only — single-Caddy entry (runbook 02 §2)
security_ufw_allow_tcp_ports:
  - 8200
```

`ansible/playbooks/playbook-vault.yml` — generic base roles only ([ADR 60](../decisions/60-ansible-hosts-control-plane-workloads.md) §3):

```yaml
---
- name: Configure vault (secret store guest on pve2) base
  hosts: vault
  become: true
  roles:
    - common
    - ca_trust
    - security
    - fluentbit
```

- **`common`** — hostname `vault`, `Etc/UTC`, NTP, fleet key on `fleetadm`.
- **`ca_trust`** — the fleet root, so the guest trusts the `step-ca` leaf chain.
- **`security`** — UFW default-deny; SSH `22` from the LAN; **`8200` from the edge only**
  (`192.168.2.240`) — every consumer reaches Vault through `vault.internal` on the edge Caddy
  (single-Caddy strategy, runbook 02 §2; ADR 34 exception-table pattern). Unlike the Docker
  workloads, a native service honors in-LXC UFW directly — no `DOCKER-USER` chain needed.
  Fail2ban + sshd hardening; port `80` denied.
- **`fluentbit`** — journald (including Vault's audit log, §5) → VictoriaLogs
  ([ADR 36](../decisions/36-log-collector-fluentbit.md)).

Pre-flight: if the dev-container workspace is world-writable, `chmod 755` the workspace and
`ansible/` first (Ansible refuses to read `ansible.cfg` otherwise).

**Verify:** playbook run clean; `ssh fleetadm@192.168.2.218 'sudo ufw status'` shows `22/tcp`
ALLOW from `192.168.2.0/24` and `8200/tcp` ALLOW from `192.168.2.240` only; fluent-bit active.

> **Execution record — 2026-12-27** · executed from the VS Code devcontainer
> (`docker exec -u vscode funny_goodall`); the branch tree was staged at `/tmp/vault-exec`
> (the Vibe worktree is not bind-mounted into the container), `AZURE_*` controller principal
> staged from AKV (values never printed); `ansible-lint` on the new playbook passed
> (0 failures, production profile) before the run:
>
> - **First run hit the documented allow-list wall** at
>   `security : Sign the host public key on the controller` (`ok=69 changed=31 failed=1`):
>   step-ca refused `dns name "vault" not allowed` — the live CA SSH host allow-list
>   predated the guest (same wall runbook 54 §3 hit for `auth`, runbook 60 §3 for `pwdman`).
> - **Fix (operator-confirmed):** re-ran `ansible/workloads/step-ca/step-ca-playbook.yml`
>   on `ca` over the `automation` certificate (`ok=81 changed=3 failed=0`) — the allow-list
>   is generated from inventory groups (`step_ca_ssh_hosts` in `host_vars/ca.yml`), so the
>   live policy now lists `vault` + `192.168.2.218` (verified in
>   `/etc/step-ca/config/ca.json`; retired `nas`/`.209` correctly absent). No step-ca
>   restart was needed — the provisioner settings were already active.
> - **Re-run clean:** `ok=85 changed=22 failed=0` — host certificate signed and installed
>   (`/etc/ssh/ssh_host_ed25519_key-cert.pub`); sshd hardening drop-in
>   (`PasswordAuthentication no`, `TrustedUserCAKeys`, `AuthorizedPrincipalsFile`); UFW
>   active with `22/tcp` ALLOW from `192.168.2.0/24`, `8200/tcp` ALLOW from `192.168.2.240`
>   only, `80/tcp` DENY; fail2ban active (sshd jail); fluent-bit active.
> - **Identity returned to certificates:** the break-glass fleet key was used for the first
>   connections only and dropped after the run; `ssh fleetadm@192.168.2.218
>   'sudo -n whoami'` → `root` over the step-ca `automation` certificate (strict host key
>   checking); fleet-wide cert path re-verified on `pve2` and `ca`.

## 4. Install Vault — the `vault` workload recipe ✅ done 2026-12-27

The workload is implemented at `ansible/workloads/vault/` (self-contained recipe per the
[workload convention](../workloads.md), authored in the execution PR — see Prerequisites):

```powershell
ansible-playbook ansible/workloads/vault/vault-playbook.yml --diff
```

The role enforces:

- **Pinned version, checksum-verified install** — the Vault release zip from
  `releases.hashicorp.com`, verified against HashiCorp's `SHA256SUMS` + GPG signature (the
  step-ca role's checksum-verified pattern, runbook 35 §6). **License re-check at every
  upgrade** (ADR 61 §5): BUSL-1.1 terms are re-read before any version bump; a change that
  breaks lab use triggers re-evaluation — OpenBao remains the named fallback.
- **Dedicated system user `vault`**; layout `/opt/vault/{data,config,backup}` (data owned by
  `vault`, config root-owned) — HashiCorp production hardening: dedicated unprivileged service
  account, Vault the only main process on the guest. `disable_mlock = true` — required with
  integrated Raft storage (BoltDB mmap); paired with no swap (§1) so secret material never
  pages to disk.
- **`vault.hcl`** — integrated Raft storage, one TLS listener, UI enabled:

  ```hcl
  storage "raft" {
    path    = "/opt/vault/data"
    node_id = "vault"
  }
  listener "tcp" {
    address         = "0.0.0.0:8200"
    cluster_address = "127.0.0.1:8201"
    tls_cert_file   = "/opt/vault/config/vault.crt"
    tls_key_file    = "/opt/vault/config/vault.key"
  }
  api_addr     = "https://vault.internal"
  cluster_addr = "https://127.0.0.1:8201" # Vault 2.x requires top-level cluster_addr
                                          # for Raft (verified on 2.2.3 via
                                          # `vault operator diagnose`); loopback is
                                          # fine for a single-node lab
  disable_mlock = true
  ui           = true
  log_level    = "Info"
  ```

- **Guest certificate** — self-signed for `vault.internal` generated on the guest (the runbook 60
  §5 pattern); the client-facing leg is the `step-ca` leaf at the edge Caddy (§6) and the
  edge → guest hop stays TLS with `tls_skip_verify` ([ADR 34](../decisions/34-lan-tls-only.md),
  the `auth.internal` pattern). `api_addr` is the **external** name so OIDC redirects (§7)
  and UI links are correct.
- **systemd** — `vault.service` (enabled, `restart=on-failure`,
  `ExecStart=/opt/vault/bin/vault server -config=/opt/vault/config/vault.hcl`), running as the
  `vault` user. The service starts **sealed** after every boot — that is the manual-unseal
  operating reality (§5), not a fault.
- **Local CLI environment** — the guest certificate is self-signed for `vault.internal`, so
  guest-local commands (§5–§8) need explicit settings (loopback only):

  ```sh
  export VAULT_ADDR=https://127.0.0.1:8200
  export VAULT_SKIP_VERIFY=true   # loopback only — LAN clients use https://vault.internal
                                   # via edge, validated against the fleet root (§3 ca_trust)
  ```

  The binary is `/opt/vault/bin/vault` — **not on PATH** (especially under `sudo`'s
  `secure_path`), so every guest-local `vault …` command in this runbook (§5–§8) means the
  full working form:

  ```sh
  sudo -u vault env VAULT_ADDR=https://127.0.0.1:8200 VAULT_SKIP_VERIFY=true \
    /opt/vault/bin/vault <subcommand>     # add VAULT_TOKEN=<token> for authenticated calls
  ```

  Bare `vault …` in the command blocks below is shorthand for this prefix (verified during
  execution 2026-12-27: bare `sudo -u vault vault status` fails with
  `sudo: vault: command not found`, and dropping the env vars fails TLS — the guest
  certificate carries no IP SANs).

**Verify:** `ssh fleetadm@192.168.2.218 'systemctl is-active vault'` → active;
`sudo -u vault env VAULT_ADDR=https://127.0.0.1:8200 VAULT_SKIP_VERIFY=true /opt/vault/bin/vault status`
→ `Sealed: true` (expected before §5); `:8200` answers TLS from the edge only.

> **Execution record — 2026-12-27** · executed from the VS Code devcontainer
> (`docker exec -u vscode funny_goodall`), branch tree staged at `/tmp/vault-exec`, over
> the step-ca `automation` certificate (the guest trusts the fleet CA since §3);
> `ansible-lint` on the new role passed (0 failures, production profile) before each run:
>
> - **Recipe authored** at `ansible/workloads/vault/` (playbook + `vault` role + README;
>   `docs/workloads.md` index row): pinned Vault **2.2.3** (latest stable CE at execution),
>   dedicated `vault` system user, `/opt/vault/{bin,config,data,backup}` layout,
>   self-signed guest certificate for `vault.internal`, `vault.service` unit.
> - **Verification chain proven on the guest:** the release zip verified against
>   HashiCorp's `SHA256SUMS` **and** its GPG signature — good signature from the pinned
>   key (fingerprint `C874011F0AB405110D02105534365D9472D7468F`, cross-checked against
>   HashiCorp's published fingerprint; armored key committed in the role, no keyserver
>   dependency at run time). License re-check per ADR 61 §5: BUSL-1.1, licensor IBM,
>   additional-use grant permits internal production use.
> - **First run failed on a role bug** (`{{ role_path }}` is controller-side; the import
>   command runs on the guest) — fixed by staging the key with the `copy` module; lint
>   re-passed. Install then completed (`ok=24 changed=8 failed=0`).
> - **Deviation from the runbook HCL (operator-approved fix):** the service crash-looped
>   with `Cluster address must be set when using raft storage` — Vault 2.2.3 requires a
>   **top-level `cluster_addr`** for Raft; the 1.x listener-level `cluster_address` alone
>   no longer satisfies it. Proven with `vault operator diagnose` on throwaway configs
>   (control variant reproduces the failure; raft-stanza placement fails; top-level
>   passes). Runbook §4 HCL + role template amended with
>   `cluster_addr = "https://127.0.0.1:8201"` (loopback — single-node lab); re-run clean
>   (`ok=24 changed=2 failed=0`, restart handler applied).
> - **Final verified state:** `systemctl is-active vault` → `active`; `vault status`
>   (loopback env, as `vault`) → `Sealed: true`, `Initialized: false`, storage `raft`,
>   version 2.2.3 (expected pre-§5); `:8200` answers TLS from the edge
>   (`/v1/sys/health` JSON) and is dropped from other LAN hosts (UFW; curl timeout).

## 5. Init, unseal custody, and the seal/unseal rehearsal ✅ done 2026-12-27

> **Command form:** every `vault …` below is shorthand for the full working form defined in
> §4 — `sudo -u vault env VAULT_ADDR=https://127.0.0.1:8200 VAULT_SKIP_VERIFY=true /opt/vault/bin/vault …`
> (full path, not on PATH under sudo; add `VAULT_TOKEN=<token>` for authenticated calls).

**Custody first** (operator confirms at execution). Amended 2026-12-27 by operator ruling
during execution: **a single unseal share, threshold 1**, kept as **two copies of the same
share value** — one in the offline CA kit, one in the Bitwarden cloud vault (either copy
alone unseals; accepted for homelab scope; `vault operator rekey` can change the parameters
later). Have the destinations ready **before** init — its output is shown exactly once:

| Material | Custody |
|---|---|
| Unseal share 1 | Two copies of the same share value: offline — the ADR 38 CA kit (IronKey/stick), **and** Bitwarden **cloud** vault secure note (self-hosted `pwdman` not yet fully set up); either copy alone unseals (threshold 1, operator ruling 2026-12-27) |
| Initial root token | Used for §5–§8 configuration; **revocation postponed** (former §10, moved to Follow-ups); break-glass is `vault operator generate-root` with a §5 share |
| OIDC client secret (§7) | Written directly into Vault's encrypted storage at §7 — no intermediate store |
| AppRole SecretIDs (former §9, with #269) | Rendered to root-only `0600` files on the consuming guests at deploy time — never committed |

**Init** (on the guest, as the `vault` user, with the §4 local CLI environment set, once):

```sh
vault operator init -key-shares=1 -key-threshold=1
```

The output is **the unseal key share and the initial root token — the most sensitive material
in the lab. Never print it into a shared session, never commit it, never store it in AKV**
(AKV is being decommissioned). Placeholders in this repo: `[REDACTED]` / `YOUR_TOKEN_HERE`.

**Unseal first** (the standing operational run — the baseline below requires an unsealed
Vault; order corrected 2026-12-27 during execution: the authored order had the baseline
before the unseal and fails with `503 Vault is sealed`):

```sh
# after init, and after any guest/host reboot the service is up but SEALED — an operator
# unseals with the share (either copy — CA kit or Bitwarden cloud; both hold the same value):
vault operator unseal <share-1>
vault status                        # Sealed: false
```

**Post-init baseline** (with the initial root token, now that Vault is unsealed):

```sh
vault secrets enable -path=secret kv-v2        # the versioned K/V every workload reads
vault audit enable file file_path=stdout        # who read what → journald → fluentbit → VictoriaLogs
```

**Seal/unseal rehearsal (required before proceeding):**

```sh
vault operator seal                 # seal with the operator token
vault status                        # Sealed: true; reads refused
sudo systemctl restart vault        # service restarts — comes up sealed
vault operator unseal <share-1> …   # re-unseal with the share (either copy)
vault status                        # Sealed: false; reads work
```

**Verify:** seal → restart → unseal round-trip completed; `vault status` unsealed; audit log
lines visible in the guest's journald (`journalctl -u vault`).

> **Execution record — 2026-12-27** · init, unseal and rehearsal commands were run by the
> operator in their own terminal on the guest (Windows workstation → `ssh fleetadm@192.168.2.218`
> with an OIDC-issued `jarek` certificate — the runbook 57 human path, now also proven on
> `vault`); no share or token value transited the executing session — `[REDACTED]` throughout:
>
> - **Init** (`-key-shares=1 -key-threshold=1`, per the operator rulings recorded in §5):
>   `Initialized: true`, `Total Shares: 1`, `Threshold: 1`. The operator copied the share
>   value to both custody places (CA kit + Bitwarden cloud) immediately after init.
> - **Deviations fixed during §5** (all committed on this branch): custody ruling history
>   (the authored 5-shares/threshold-3 table contradicted its own prose → final ruling:
>   one share, threshold 1, two copies of the same value); Vault rejects `threshold 1` with
>   multiple shares (HTTP 400, nothing written — the 2-shares/threshold-1 attempt was refused
>   before any state change); step order corrected (unseal **before** the post-init baseline —
>   mounts/audit return `503 Vault is sealed` otherwise); CLI note: the binary is
>   `/opt/vault/bin/vault`, not on PATH under sudo — full path used throughout.
> - **Unseal**: `Sealed: false`, `HA Mode: active` (a single-node Raft cluster elects itself
>   seconds after unseal; `standby` in the first status output is that transient).
> - **Baseline**: `secret/` kv-v2 enabled; audit device `file/` (stdout) enabled — verified
>   read-only via journald: audit request entries present with paths `sys/mounts/secret`,
>   `sys/audit/file`, `sys/seal`, `sys/audit/test` (service stdout → journald → fluentbit).
> - **Rehearsal**: seal → `systemctl restart vault` (came up sealed) → unseal → `Sealed: false`;
>   cluster name/ID identical across the restart (Raft persistence proven); service `active`
>   + `enabled` at the end.

## 6. Name + TLS on `edge` ✅ done 2026-12-27

Add the site to `caddy_workload_sites` in `ansible/host_vars/edge.yml` (the workload-owned
extension list — the fleet `caddy_sites` list stays untouched):

```yaml
caddy_workload_sites:
  - name: vault.internal
    upstream: "https://192.168.2.218:8200"
    tls_skip_verify: true
```

Technitium's `*.internal` wildcard already points at `edge` — **no DNS change**. Then:

```powershell
ansible-playbook ansible/playbooks/playbook-caddy.yml --diff
```

**Verify:** from a fleet machine (trusts the fleet root): `curl -v https://vault.internal/v1/sys/health`
answers with a `step-ca`-issued leaf (check the issuer in `curl -v`); from any other path the
in-guest UFW drops `:8200` (§3).

> **Execution record — 2026-12-27** · executed from the VS Code devcontainer
> (`docker exec -u vscode funny_goodall`), `ansible-playbook ansible/playbooks/playbook-caddy.yml
> --diff` with the `AZURE_*` controller principal staged from AKV (`codespaces-sp-*` secrets —
> values never printed, removed from the environment after the run):
>
> - **Run clean:** `ok=17 changed=2 failed=0` — Caddyfile deployed with the `vault.internal`
>   block (step-ca ACME issuer, `tls_insecure_skip_verify` transport to
>   `https://192.168.2.218:8200`), Caddy reloaded. No DNS change (Technitium `*.internal`
>   wildcard).
> - **Verified:** `curl https://vault.internal/v1/sys/health` answers HTTP 200
>   `{"initialized":true,"sealed":false,...,"version":"2.2.3"}` over HTTP/2 with a step-ca
>   leaf — issuer `CN=Homelab Intermediate CA`, 24 h validity (notBefore 18:12 → notAfter next
>   day 18:13); direct `https://192.168.2.218:8200` from the LAN times out (in-guest UFW allows
>   `:8200` from the edge only, §3).

## 7. OIDC auth method against Authentik — operator login gate ✅ done 2026-12-27

Same SSO pattern as runbooks 55/56/57. **The gate lives at the IdP**: the Authentik application
is bound to a group, so non-members never receive a token Vault would accept.

1. **Authentik side** — create an OAuth2/OIDC **provider + application** `vault`:
   - Bound to the **`homelab-admins`** group (blueprint 00 — the shared admin-gate group,
     chosen per the 2026-12-22 one-group consolidation ruling, ADR 44 amendment; a dedicated
     `vault-admins` group was the rejected alternative).
   - **Confidential client**, `authorization_code` flow only, **strict redirect URIs**:
     `https://vault.internal/ui/vault/auth/oidc/oidc/callback` (UI — the edge Caddy serves
     `vault.internal` on 443, §6) and `http://localhost:8250/oidc/callback` (CLI
     `vault login -method=oidc`).
   - Signing key + scope mappings (openid + profile + email) so `groups` is in the id_token —
     **verified at execution against the image's shipped
     `/blueprints/system/providers-oauth2.yaml`: the `groups` claim is emitted by the
     `profile` scope mapping**, so the Vault role must request the `profile` scope
     (`oidc_scopes`, step 3) or the login fails with `"groups" claim not found in token`.
   - Declare the provider/application as a **blueprint** in `blueprints/` so the app is
     reproducible from Git (runbook 57 §1 pattern).
2. **Capture the client ID/secret and write them straight into Vault** — no intermediate
   store: AKV is being decommissioned and takes no new secrets (ADR 61). In the same
   session, create the provider, then write the config (step 3) with the secret transiting
   a root-only `0600` temp file, shredded after — never on a command line, never in shell
   history, never printed. Once written, the secret lives in Vault's own encrypted storage.
3. **Vault side** (operator token):

   ```sh
   vault auth enable oidc        # mount path must stay `oidc` — the UI callback URI depends on it

   vault write auth/oidc/config \
     oidc_discovery_url="https://auth.internal/application/o/vault/" \
     oidc_client_id="vault" \
     oidc_client_secret="$(sudo cat /root/vault-oidc-client-secret)" \
     default_role="operator"
   # oidc_discovery_url is the ISSUER, without the /.well-known suffix — Vault appends
   # /.well-known/openid-configuration itself (official API docs: "without any .well-known
   # component"). The full-URL form makes Vault fetch a doubled-suffix path and fail with
   # the IdP's 404 page. The trailing slash matches Authentik's issuer exactly.
   # The client secret transits the root-only 0600 file from step 2 — shred it after.

   # operator policy — broad read/write on the K/V, no root
   vault policy write operator - <<'EOF'
   path "secret/data/*" { capabilities = ["read", "list", "create", "update"] }
   path "secret/metadata/*" { capabilities = ["read", "list", "delete"] }
   path "auth/token/renew-self" { capabilities = ["update"] }
   path "auth/token/lookup-self" { capabilities = ["read"] }   # Vault UI calls this after OIDC login
   path "sys/mounts" { capabilities = ["read"] }
   EOF

   # role — whole payload as JSON on stdin: the CLI key=value form carries strings only and
   # bound_claims is a map (HTTP 400 "expected a map, got 'string'" otherwise) — this is the
   # official docs pattern (developer.hashicorp.com/vault/docs/auth/jwt). Role writes replace,
   # so every field must be present.
   vault write auth/oidc/role/operator - <<'EOF'
   {
     "bound_audiences": "vault",
     "allowed_redirect_uris": "https://vault.internal/ui/vault/auth/oidc/oidc/callback,http://localhost:8250/oidc/callback",
     "user_claim": "preferred_username",
     "groups_claim": "groups",
     "oidc_scopes": "openid,profile,email",
     "bound_claims": {"groups": ["homelab-admins"]},
     "policies": "operator"
   }
   EOF
   # user_claim=preferred_username: Authentik's sub is an opaque ID (cryptic UI display
   # name); preferred_username rides the profile scope. oidc_scopes must include profile —
   # see the step-1 note on the groups claim.
   ```

   (Confirm claim names/values and the UI endpoint paths against the live Authentik provider and
   the pinned Vault version at execution — a mismatch is a silent denial, the runbook 57 §1
   finding. `verbose_oidc_logging` stays **off** (default): enable only temporarily for
   diagnosis, then disable — journald ships to VictoriaLogs (§3), so OIDC claims must not
   linger in the log pipeline.)

**Verify — both directions, the runbook 55/56/57 gate pattern:**

- **Member:** operator login at `https://vault.internal` redirects to Authentik, completes
  MFA, returns with a working token; `vault login -method=oidc` works from the CLI.
- **Non-member:** a user outside `homelab-admins` is **refused at the IdP** — the Authentik flow
  denies the application, no token is issued, Vault never sees a login.

> **Execution record — 2026-12-27** · Authentik side API-driven from the devcontainer
> (bootstrap token from AKV, memory only, never printed); Vault side run by the operator in
> their `fleetadm@vault` session (root token never transited the session):
>
> - **Blueprint `04-vault-oidc.yml`** authored (homelab-admins expression-policy gate, the
>   02/03 pattern), validated + imported via `POST /api/v3/managed/blueprints/{validate,import}/`
>   as a multipart file upload (per the live OpenAPI schema — a JSON body is rejected with
>   415): `success=True, imported=True`. Provider `vault` (client_id `vault`, confidential,
>   `authorization_code` only, both strict redirects), application `HashiCorp Vault`, policy
>   binding order 0 `failure_result: false`.
> - **Client secret** (128 chars, auto-generated at import) read once via the API → root-only
>   `0600` file `/root/vault-oidc-client-secret` on the guest (verified `root 600 128`) →
>   consumed by the config write via `$(sudo cat …)` → shredded. Never printed, never on a
>   command line, not in AKV (ADR 61). Discovery endpoint 200, issuer
>   `https://auth.internal/application/o/vault/`.
> - **Three runbook corrections proven at execution** (text fixed above): (1) `oidc_discovery_url`
>   is the issuer without `/.well-known` — the authored full-URL form made Vault fetch a
>   doubled-suffix path → Authentik 404 (`error checking oidc discovery URL`; the server log
>   showed the IdP's themed 404 body); (2) `bound_claims` is a map — CLI key=value sends a
>   string → HTTP 400 `expected a map, got 'string'`, the JSON-stdin form works; (3) `oidc_scopes`
>   must include `profile` — with the default `openid`-only scope the login failed with
>   `"groups" claim not found in token`. Also `user_claim=preferred_username` (sub is an opaque
>   ID → cryptic UI display name).
> - **Member gate PROVEN:** operator browser login at `https://vault.internal` (jarek + uTrust
>   MFA) → Vault UI dashboard; Authentik events show `authorize_application` user=jarek
>   client=vault (18:38–18:40) with `scope: openid profile email` and the exact UI callback
>   redirect_uri.
> - **Non-member gate PROVEN:** akadmin at the IdP → "Permission denied … Policy binding
>   'Binding from HashiCorp Vault #0 to Policy vault-admins-members' returned result 'False'";
>   events show akadmin `login` client=vault (18:44:26) with **no** `authorize_application` —
>   denied at the policy stage, no code issued, Vault never saw the login.

## 8. Backup + rehearsed restore — the gate before any secret moves

**Backup (standing):**

```sh
# on the guest — application-consistent Raft snapshot (online, barrier-encrypted)
vault operator raft snapshot save /opt/vault/backup/vault-$(date +%F).snap
```

- The snapshot is gzip-compressed; secret **values** stay barrier-encrypted, but raft metadata
  and storage **path names are plaintext** (verified at execution 2026-12-31 by decompressing
  a snapshot: `meta.json`, mount UUIDs, role/path names readable) — **treat the file as
  sensitive everywhere**, it is not safe to store in the open. restic adds its own client-side
  encryption layer on the off-guest copy. Ship it off-guest with **restic to `nas` + B2** — the
  restic repository and credentials are owned by [runbook 58](58-b2-offsite-foundation.md)
  ([ADR 49](../decisions/49-backup-3-2-1-strategy.md) / [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md));
  re-use that repo and verify the copy landed off-guest:

  ```sh
  restic -r <repo-from-runbook-58> backup /opt/vault/backup --tag vault-raft
  restic -r <repo-from-runbook-58> snapshots --tag vault-raft    # must list the snapshot off-guest
  ```

  The unseal share is kept apart from the backups (§5 custody) — a backup without the share
  is useless, and the share without the backup is unrecoverable.
- Second leg: Proxmox `vzdump` of LXC 218 (the [runbook 48](48-freeipa-backup-restore.md)
  pattern) as the guest-level copy.

**Restore drill (the exit gate — prove BEFORE #269 moves any real secret):**

1. Create a **spare LXC** (temporary ID, e.g. 219 on `pve2` — destroyed after the drill).
2. Install the **same pinned Vault version** with the same `vault.hcl` shape (§4).
3. `vault operator init` the spare, unseal it, then
   `vault operator raft snapshot restore -force /path/to/vault-<date>.snap`
   (confirm exact flags against the pinned version's docs at execution).
4. Seal, then unseal with the **original** §5 share — the restored backend answers to the
   original key, which is what proves the custody chain end-to-end.
5. Verify: `vault status` healthy; OIDC login (§7) still works. (Machine-path proof moved with former §9 to Follow-ups / #269 — operator ruling 2026-12-31.)

**Verify:** the drill completed on the spare with the original share; the spare is destroyed;
the snapshot + restic copy exist off-guest. **#269 stays blocked until this gate has passed.**

> **Execution record — 2026-12-31 (backup part done; restore drill PENDING operator go-ahead)** ·
> interim topology approved by operator (direct-B2 restic client, the runbook 58 gate pattern,
> until the ADR 49 TrueNAS cutover lands — pve2 has no NAS storage configured yet):
>
> - **Snapshot** taken by the operator with the root token: `/opt/vault/backup/vault-2026-12-31.snap`
>   (35 937 B, mode 0600, vault:vault). Pulled to the devcontainer over SSH — md5 identical on
>   both sides (`c56fe050…f1`).
> - **Encryption finding (runbook text corrected above):** the file is gzip-wrapped; after
>   decompression the raft `meta.json` (peer address, index/term) and storage **path names**
>   (`/audit/<uuid>/salt`, `auth/<uuid>/role/operator`, …) are **plaintext** — only secret
>   *values* are barrier-encrypted. The earlier "safe to store anywhere" claim was wrong.
> - **restic leg:** restic 0.18.1 in the devcontainer; B2 repo prefix
>   `s3:s3.eu-central-003.backblazeb2.com/homelab-restic-bysxdb/vault` initialized (credentials
>   from AKV `b2-homelab-restic-bysxdb-*` + `restic-homelab-restic-bysxdb-repo-key`, staged in
>   env, never printed, removed after). `restic backup --tag vault-raft` → snapshot `065a037b`;
>   `restic snapshots --tag vault-raft` lists it off-guest; **restore test byte-identical**
>   (md5 match) — restic's client-side encryption covers the plaintext metadata on the B2 copy.
>   Transit copies shredded after verification.
> - **vzdump leg:** `vzdump 218 --storage local --mode snapshot --compress zstd` on pve2 —
>   `vzdump-lxc-218-2026_12_31-19_33_03.tar.zst` (580 MB) in `/var/lib/vz/dump/`, job finished
>   successfully (19 s, live container). `local` is the runbook 48 stand-in — pve2 has no NAS
>   storage configured; the NAS target is a follow-up once it exists.
>
> **Execution record — 2026-12-31 (drill attempt — ABORTED by operator, spare destroyed):**
> spare LXC 219 `vault-drill` created with the §1 flags (deviations: `onboot 0`, hostname
> `vault-drill`, `.219` detected free via ping/ARP) and built from 218's verification-chained
> artifacts (binary/HCL/unit via `pct pull`/`pct push`; self-signed drill cert; listener locked
> to `127.0.0.1:8200` — the fresh CT has no UFW and the HCL binds `0.0.0.0`). The snapshot was
> staged **from the B2 copy** (restic restore → md5 identical at every hop: guest → B2 → spare).
> The operator's spare init hit Vault's 5-share/3-threshold **default** — the handed command
> block omitted the `-key-shares=1 -key-threshold=1` flags (agent error). The drill was
> **aborted by the operator before any restore ran**; spare 219 was stopped and destroyed on
> explicit operator confirmation (volume `vm-219-disk-0` removed, pve2 drill artifacts cleaned,
> `pct list` clean). Production 218 verified untouched throughout and after (cluster ID
> `22a51a6e-7212-8d21-46d6-7b2258f653ec`, `Sealed: false`, health 200 via edge).
> **The restore drill remains PENDING** — to be rescheduled with a corrected, operator-driven
> procedure (no agent-handed command blocks for key-handling steps).

## Verification Checklist

Execution in progress — a box is ticked only when its § execution record lands (see the
per-§ **Execution record** blockquotes).

- [x] §1 LXC 218 `vault` running on `pve2` with the exact flags; `.218` answers SSH
- [x] §2 `fleetadm` key-only SSH works; `sudo -n whoami` → root
- [x] §3 `playbook-vault.yml` clean; UFW `22` LAN + `8200` edge-only; fluent-bit shipping
- [x] §4 Vault installed (pinned, checksum-verified); service active but sealed; `:8200` TLS from edge only
- [x] §5 init done; the share copied to both custody places per the table (CA kit + Bitwarden cloud); seal → restart → unseal rehearsal passed; kv-v2 + audit enabled
- [x] §6 `https://vault.internal` serves with a `step-ca` leaf via the edge Caddy
- [x] §7 OIDC login works for a `homelab-admins` member; **non-member refused at the IdP**
- [ ] §8 snapshot taken and shipped off-guest; **restore drill proven on a spare LXC with the original share** (gate for #269)
> Former §9/§10 moved to Follow-ups together (operator ruling 2026-12-31) — not execution steps of this runbook.
- [ ] No credential, key share or token value committed anywhere in this repo

## Follow-ups

- **Codify the §7 Vault side as an Ansible role** — operator ruling 2026-12-27: a role that
  gates on initialized+unsealed (unauthenticated status check), takes the privileged token
  from an env var at runtime (never committed), reads the OIDC client secret from the
  Authentik API, and writes config/policy/role idempotently; re-run proves idempotency.
  Day-1 bootstrap stayed manual for root-token custody; day-2 config becomes automatable
  once #269 creates the per-workload AppRoles and the postponed revocation (former §10) lands.
- **Migration off AKV** — [#269](https://github.com/jaroslaw-bagnicki/Homelab/issues/269):
  dual-read per workload, bootstrap secrets first (CA provisioner password, CA root certificate —
  copied and fingerprint-validated, not rotated, per ADR 61 §6), rotate moved credentials, AKV
  frozen read-only then decommissioned. Blocked on the §8 restore gate.
- **BUSL-1.1 license watch** — re-check terms at every Vault upgrade (ADR 61 §5); OpenBao is the
  named fallback.
- **TPM auto-unseal** — operator ruling 2026-12-27: manual day 1, TPM layered on later. When added:
  external helper only (Vault CE has no native TPM seal) — tpm2-tools + boot unit + TPM passthrough
  into the LXC (runbook 35 §1 measured pitfalls), the Shamir share retained as break-glass,
  both paths rehearsed; **no re-init needed** (it automates entry of the same shares);
  `pve2`'s discrete Nuvoton TPM is the anchor.
- **State docs** — `docs/overview.md` / `docs/hardware.md` rows for `vault` land in the execution
  PR (AGENTS.md: state docs update with the workload, not before).
- **HA / second node** — out of scope for the lab per ADR 61 (single node + rehearsed restore);
  revisit only if the store's hard-dependency blast radius (idea 14 risks) ever demands it.


### Moved out of the execution flow together (operator ruling 2026-12-31)

Both sections below were moved here as one unit — they are **not** part of the current execution flow. The AppRole work (former §9) happens with the #269 migration; the root revocation (former §10) executes last, after that migration. Content preserved verbatim:

#### Former §9. First AppRole + path-scoped policy — tested against a synthetic canary

One path prefix per workload (ADR 61 §4). The first AppRole proves the machine path with
**synthetic data only** — real secrets move at #269.

```sh
vault auth enable approle

# path-scoped policy — one prefix per workload
vault policy write canary-read - <<'EOF'
path "secret/data/canary/*" { capabilities = ["read"] }
EOF

vault write auth/approle/role/canary \
  token_policies="canary-read" \
  token_ttl="1h" \
  secret_id_ttl="24h" \
  secret_id_num_uses="10" \
  secret_id_bound_cidr_blocks="192.168.2.0/24"

# synthetic canary (operator token) — NO real credential
vault kv put secret/canary/smoke value="synthetic-canary-not-a-real-secret"

# machine read test — assert BOTH the allowed read and the cross-prefix denial
ROLE_ID=$(vault read -field=role_id auth/approle/role/canary/role-id)
SECRET_ID=$(vault write -f -field=secret_id auth/approle/role/canary/secret-id)
TOKEN=$(vault write -field=token auth/approle/login role_id="$ROLE_ID" secret_id="$SECRET_ID")

VAULT_TOKEN="$TOKEN" vault kv get secret/canary/smoke   # ✅ allowed — must succeed
VAULT_TOKEN="$TOKEN" vault kv get secret/other/x       # ❌ denied — must fail "permission denied"
```

- **Custody:** `ROLE_ID`/`SECRET_ID` are rendered to a root-only `0600` env file on the consuming
  guest at deploy time (the fleet's secrets-at-deploy-time pattern) — placeholders here,
  `[REDACTED]` in any record; never committed, never printed into shared sessions.
- The canary AppRole is the **template** for the per-workload AppRoles #269 creates (one prefix
  per workload: `secret/data/step-ca/*`, `secret/data/victorialogs/*`, …).

**Verify:** AppRole token reads the canary; the same token is denied on any other prefix;
role-id/secret-id exist only in the `0600` file and this repo carries placeholders only.

#### Former §10. Root token revocation + break-glass

Once §7 (OIDC operator login) and §9 (AppRole) are verified, the initial root token has done its
job:

```sh
vault token revoke -self     # run WITH the initial root token — revokes it
```

- **Day-to-day operator access is OIDC only** (§7). No root token exists on any online system.
- **Break-glass root recovery** — `vault operator generate-root` with a §5 share
  (plus the OTP dance), the ADR 38-style offline ceremony pattern. Documented here,
  exercised only in a drill — never stored.
- Re-verify after revocation: OIDC login still works; the §9 AppRole read still works; no
  automation depended on the root token.

**Verify:** `vault token lookup` with the old root token fails; OIDC operator login and the
canary AppRole read both still succeed.

## References

- [ADR 61 — HashiCorp Vault as the fleet secret store](../decisions/61-hashicorp-vault-secret-store.md) (decision authority) ·
  [issue #268](https://github.com/jaroslaw-bagnicki/Homelab/issues/268) (this setup) ·
  [issue #269](https://github.com/jaroslaw-bagnicki/Homelab/issues/269) (migration, follow-up)
- [ADR 31 — static address scheme](../decisions/31-static-address-scheme.md) (LXC 218 = `.218`; `25x` reserved for VMs per operator ruling 2026-12-27) ·
  [ADR 44 — Authentik IdP](../decisions/44-authentik-identity-provider.md) ·
  [ADR 38 — CA hierarchy and custody](../decisions/38-private-ca-hierarchy-and-custody.md) (offline custody pattern) ·
  [ADR 60 — deployment authority split](../decisions/60-ansible-hosts-control-plane-workloads.md) (native service stays Ansible-managed) ·
  [ADR 34 — LAN TLS-only](../decisions/34-lan-tls-only.md)
- [Research 46 §1.5](../research/46-identity-and-access-stack.md) (TPM unseal options and limits) ·
  [idea 14](../ideas/14-self-hosted-secret-store.md) (placement risk, unseal material custody, migration shape)
- [Runbook 35 — deploy step-ca](35-deploy-step-ca.md) (native systemd pattern, nesting finding) ·
  [runbook 54 — deploy Authentik](54-deploy-authentik.md) ·
  [runbook 57 — Authentik OIDC consumer pattern](57-authentik-stepca.md) ·
  [runbook 60 — deploy Bitwarden](60-deploy-bitwarden.md) (LXC on `pve2`, edge Caddy site pattern) ·
  [runbook 33 — deploy VictoriaLogs](33-deploy-victorialogs.md) (UFW/DNAT finding) ·
  [runbook 37 — internal access stack](37-deploy-internal-access-stack.md)
- Upstream: [Vault documentation](https://developer.hashicorp.com/vault/docs) ·
  [Vault install](https://developer.hashicorp.com/vault/install) ·
  [Production hardening](https://developer.hashicorp.com/vault/docs/concepts/production-hardening)
  (dedicated host, bare metal > VM > container, no swap, unprivileged service account) ·
  [OIDC auth method](https://developer.hashicorp.com/vault/docs/auth/jwt) ·
  [AppRole auth method](https://developer.hashicorp.com/vault/docs/auth/approle) ·
  [Integrated storage snapshots](https://developer.hashicorp.com/vault/docs/commands/operator/raft)
