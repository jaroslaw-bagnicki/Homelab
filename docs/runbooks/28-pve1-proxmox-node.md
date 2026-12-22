# pve1 Node — Proxmox VE Install

> Install **Proxmox VE** on the Dell Wyse 5070 (`pve1`, `192.168.2.201`)
> — the fleet's virtualisation host and the dedicated smart-home hypervisor
> ([ADR 25](../decisions/25-home-assistant-thin-client.md), [ADR 33](../decisions/33-fleet-node-hostnames.md)).
> Tracked in [issue #103](https://github.com/jaroslaw-bagnicki/Homelab/issues/103) (child of
> [#68](https://github.com/jaroslaw-bagnicki/Homelab/issues/68)). The hardware diagnostic is
> already done ([research 29](../research/29-wyse5070-hardware-diagnostic.md), [issue #82](https://github.com/jaroslaw-bagnicki/Homelab/issues/82)).
>
> ⚠ **Netdata is applied by this runbook's own playbook** — `playbook-pve1.yml` ends with the shared
> `netdata` role (§4). The stream key, deployment and validation are in [runbook 31](31-deploy-netdata.md).

## Why

ADR 25 needs Home Assistant on a **dedicated thin-client node** (good Zigbee mesh location, and
MQTT/Zigbee2MQTT as LXCs so HA restarts don't drop the mesh). Proxmox VE is that hypervisor. It is
also the home of the **Netdata Parent** ([ADR 27](../decisions/27-monitoring-strategy.md) / [#104](https://github.com/jaroslaw-bagnicki/Homelab/issues/104)) — a central Tier B monitoring plane
independent of the M910q, deployed by [runbook 31](31-deploy-netdata.md).

## What changes

- **Proxmox VE** installed on the Wyse 5070; static IP **`192.168.2.201`** — the `20x` **server**
  block of [research 24](../research/24-network-topology-design.md) (this is a compute/virtualisation
  host, not an edge/ingress device).
- **`pve1`** added to the Ansible inventory; base provisioned via `ansible/playbooks/playbook-pve1.yml`
  (`common` → `ca_trust` → `security` → `proxmox_cluster` → `nut_server` → `nut_client` → `netdata` → `fluentbit`).
- **Agent account — `fleetadm`** — key-only SSH ([ADR 28](../decisions/28-fleet-admin-account-and-key.md)), installed at bootstrap (full pattern in the
  [ansible README](../../ansible/README.md)).
- **Breaking-glass account — `root`** — the Proxmox admin (web UI `:8006` + console), password stored
  in **Keeper**; it is reached via the **console / Proxmox web UI** (SSH for `root` is key-only — the
  shared sshd uses `PermitRootLogin prohibit-password`).
- **Firewall** — the fleet `security` role (**UFW**), default-deny with LAN allow: SSH `22` + Proxmox
  web UI `8006`. UFW is host-management-plane only; bridged VM traffic is unaffected (LAN-trusted).

> **Execution note.** Run this runbook **interactively from the repo's dev container** (any
> interactive session — e.g. VSCode with the GitHub Copilot extension), like runbooks 24/25. This is a
> **physical/console install** — it cannot be delegated to a headless agent. The `pve1` node is LAN-only;
> run its playbook from a machine on `192.168.2.0/24` per the `fleet-connect` skill.

## Prerequisites

- Wyse 5070 (Celeron J4105, 8 GB, M.2 SATA 128 GB — **no NVMe**, research 26/29) · monitor + keyboard · power
- **Proxmox VE ISO (x86_64/amd64)** added to the YUMI multiboot USB stick ([runbook 01 §0](01-init.md) / [research 12](../research/12-first-boot-setup.md)) — F12 one-time boot · ⚠ do **not** add the **ARM64** (`*-arm64`) build — the Wyse 5070 is an Intel J4105 (x86_64)
- Console or SSH reachability during setup
- Refs: [research 29](../research/29-wyse5070-hardware-diagnostic.md) (diagnostic) · [research 26](../research/26-home-assistant-thin-client.md) · [ADR 25](../decisions/25-home-assistant-thin-client.md) · [ADR 28](../decisions/28-fleet-admin-account-and-key.md) · [research 24](../research/24-network-topology-design.md) (IP scheme)

---

## 0. Hardware — Diagnostic (already done)

The Phase 0 pre-boot audit is **complete** — see research 29 / [issue #82](https://github.com/jaroslaw-bagnicki/Homelab/issues/82): Celeron J4105, **2× 4 GB** Micron
DDR4 (both slots full — 16 GB means replacing both), M.2 **SATA** 128 GB (SK hynix SC311, used/SMART-verified
— **B+M key only, no NVMe**), eMMC 14.7 GiB present/unused, Realtek GbE + Intel WiFi + Sonoff ZBDongle-P
(Zigbee coordinator).

## 1. Install Proxmox VE

1. Boot the Wyse 5070 from the **YUMI** USB stick → select the **Proxmox VE** entry (F12 → USB).
2. Select **Install Proxmox VE**; accept defaults, **manual partitioning** to the M.2 SATA SSD (the
   128 GB SK hynix) — single ext4 root; Proxmox defaults are fine here.
3. **Network config:**

   | Field | Value |
   |---|---|
   | Management interface | `enp1s0` (Realtek GbE) |
   | IP | `192.168.2.201/24` |
   | Gateway | `192.168.2.1` |
   | DNS | `1.1.1.1` — the Proxmox installer exposes a **single** DNS Server field (not two); the secondary `8.8.8.8` is added later via the node's **System → DNS** (or by the `common` role) |
   | Hostname (FQDN) | `pve1.local` — Proxmox sets OS `hostname` to `pve1` (FQDN recorded in `/etc/hosts`); the `common` role keeps `pve1` |
   | Timezone | `Etc/UTC` (the `common` role enforces it) |

   > **Single DNS field.** The installer's network screen accepts **one** DNS server only — don't try to enter `1.1.1.1, 8.8.8.8` (it will reject the value as invalid). Enter just `1.1.1.1`; add `8.8.8.8` as a secondary via **Node `pve1` → System → DNS**. A single resolver is fine for this host.

   > `pve1.local` resolves via Avahi mDNS; `pve1.internal` resolves through Technitium on `edge` ([ADR 40](../decisions/40-internal-dns-proxy-edge.md)).

4. Set a **strong root password** → **Keeper**. This is the breaking-glass account (Proxmox web UI
   admin + console).
   > ⚠ **2026-12-22 amendment (runbook 55 §2):** the break-glass root credential is now a
   > **shared password on both nodes**, stored in KV as **`proxmox-root-password`**
   > (aligned on pve1 + pve2 via `chpasswd`; the install-time passwords are invalid
   > since). For any future node install, set `root` from this KV secret instead of
   > creating a new one — the break-glass login must work on every node.
5. Finish the install, reboot (remove the USB).
6. **Verify:**
   ```sh
   ip addr show enp1s0 | grep 'inet '
   # Expected: 192.168.2.201/24
   ping -c1 192.168.2.1
   ```
7. Proxmox web UI: **https://192.168.2.201:8006** → log in as `root` (Keeper).

> **Portless UI (optional):** Edge Caddy publishes `https://proxmox.internal` → `https://192.168.2.201:8006`
> — HTTPS on both hops, per [ADR 34](../decisions/34-lan-tls-only.md) / [ADR 40](../decisions/40-internal-dns-proxy-edge.md).
> Direct `:8006` access remains available.

> **Proxmox reality vs runbook 25:** Proxmox VE has **no "create user" step** — `root` is the only
> built-in admin (console + web UI). There is no separate personal account like the Ubuntu installer's.
> `root` is the breaking-glass identity, reached via the **console / Proxmox web UI**; `fleetadm` is
> created in §3 for Ansible.

## 2. Repositories & OS updates (no subscription)

Proxmox VE is free and fully functional **without a licence** — a subscription only unlocks the
`pve-enterprise` APT repo and commercial support. A fresh install enables the **enterprise** repos by
default, which error on `apt update` without a key, so switch to the free **no-subscription** repo:

1. Node `pve1` → **Updates → Repositories**.
2. **Disable** `pve-enterprise` — and `ceph-squid` too (the enterprise Ceph repo; unused on this
   single-node host, and it will otherwise throw the same subscription error on `apt update`).
3. **Add → No-Subscription** — it auto-selects the correct Debian codename (Proxmox VE 9 = Debian 13 *trixie*).
4. **Refresh** the package lists.

Then bring the OS + Proxmox packages up to date — either from the web UI (**Updates → Refresh**, then
**Upgrade**) or at the console (a reboot may be needed if a kernel updates):

```sh
apt update && apt dist-upgrade
```

> The **"No valid subscription"** popup is **cosmetic** — you can dismiss it; it has no effect on
> functionality. You do **not** need a licence for a homelab.

## 3. `fleetadm` Bootstrap (ADR 28) — unblock Ansible

Mirrors [runbook 25 §2](25-m910q-os-refresh.md) / [ADR 28](../decisions/28-fleet-admin-account-and-key.md). On the box (console or SSH as `root`), create
the key-only `fleetadm` agent account + NOPASSWD sudo + install the fleet key. **Proxmox VE does not
ship `sudo` by default** — install it first, otherwise Ansible's `become` (which uses `sudo`) will
fail. Paste the following at the **root console / Proxmox Shell** (the fleet key is inlined; it lives
at `ansible/roles/common/files/ssh/fleetadm.pub`, ADR 28):

```bash
# Proxmox VE does not ship sudo by default — install it first (Ansible become needs it)
apt update && apt install -y sudo

id -u fleetadm >/dev/null 2>&1 || useradd -m -s /bin/bash fleetadm
usermod -aG sudo fleetadm
echo 'fleetadm ALL=(ALL) NOPASSWD: ALL' | tee /etc/sudoers.d/fleetadm
chmod 440 /etc/sudoers.d/fleetadm

mkdir -p /home/fleetadm/.ssh && chmod 700 /home/fleetadm/.ssh
printf 'no-port-forwarding,no-agent-forwarding,no-X11-forwarding ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKAucOXvwvHvSn11uzG49QFvJPxodbOjPEWkvdS9vCVG fleetadm@homelab\n' | tee /home/fleetadm/.ssh/authorized_keys
chmod 600 /home/fleetadm/.ssh/authorized_keys
chown -R fleetadm:fleetadm /home/fleetadm/.ssh

passwd -l fleetadm
```

> `sudo` is a no-op if you're already `root` (console/Shell). The `common` role re-arms the same
> `key_options` line on every run, so bootstrap and rotation stay on one identical line.

**Verify from the control node** (LAN workstation with the fleet key in the agent):

```sh
ssh fleetadm@192.168.2.201
sudo -n whoami      # → root
```

## 4. Ansible Base Provision

From the **LAN workstation** (per `fleet-connect`), with the fleet key loaded:

```powershell
chmod 755 /workspaces/Homelab /workspaces/Homelab/ansible   # world-writable fix
ansible-playbook ansible/playbooks/playbook-pve1.yml --diff
```

`playbook-pve1.yml` runs `common → ca_trust → security → proxmox_cluster → nut_server → nut_client → netdata → fluentbit` — the roles after `ca_trust` read Azure Key Vault, so the controller needs `AZURE_CLIENT_ID` / `AZURE_CLIENT_SECRET` / `AZURE_TENANT_ID` (see the [runbook 31](31-deploy-netdata.md) prerequisites).
- **`common`** — hostname `pve1`, `Etc/UTC`, Avahi (`pve1.local`, `common_enable_avahi: true`), and re-arms
  the fleet key on `fleetadm` ([ADR 28](../decisions/28-fleet-admin-account-and-key.md)). Time sync is left to Proxmox's **`chrony`**.
- **Fleet resolver** — `common` probes `192.168.2.240:53` and then points `/etc/resolv.conf` at it, so
  the run **fails** while `edge`/Technitium is unreachable. Deploy the edge stack first
  ([runbook 37](37-deploy-internal-access-stack.md) §1–§4), or pass `-e common_dns_server=` for a
  bootstrap before `edge` exists.
- **`security`** — UFW default-deny + allow from `192.168.2.0/24`: SSH `22` and Proxmox UI **`8006`**
  (`security_ufw_allow_tcp_ports`), fail2ban, sshd key-only hardening (LAN password auth applies to
  **non-root** accounts only — `root` SSH stays key-only via `PermitRootLogin prohibit-password`).

> **Proxmox node name.** The `common` role manages the **OS** hostname (`/etc/hostname`, `/etc/hosts`),
> and Proxmox derives its **node name** from that hostname. The rename is **not** complete until pmxcfs
> (`pve-cluster`) restarts — it caches the node name at start-up and derives the per-node symlinks
> (`local`, `lxc`, `openvz`, `qemu-server` → `nodes/<name>`) from it, so after an OS rename
> `/etc/pve/.members` and those symlinks keep pointing at `nodes/<old>`:
>
> ```sh
> mv /etc/pve/nodes/<old> /etc/pve/nodes/<new>      # if it still exists — preserves guest configs
> systemctl stop pve-cluster && systemctl start pve-cluster   # pmxcfs re-reads the hostname
> systemctl restart pveproxy pvedaemon pvestatd
> ```
>
> **The failure is latent, and it bites the UI — not `pct`/`qm`.** Nothing looks wrong until
> `pveproxy` next restarts (package upgrade or reboot); the `ha` → `pve` rename (2026-09-19) surfaced a
> day later as a dead **`:8006`** UI/API — `pveproxy` workers exit with
> `failed to load local private key (/etc/pve/local/pve-ssl.key)` (the dangling `local` symlink) and TLS
> handshakes hang. `pct`/`qm`/`pvesh` keep working throughout — pmxcfs resolves guests by hostname, so
> they are **not** a valid health check here. `pvecm updatecerts -f` is likewise not the repair: it is
> only needed if the node certificate itself is wrong — check with
> `openssl x509 -noout -subject -ext subjectAltName -in /etc/pve/local/pve-ssl.pem` (expected
> `CN=<name>.local`, SANs `DNS:<name>`, `DNS:<name>.local` and the node IP).
>
> **Verify** the rename took effect:
>
> ```sh
> grep nodename /etc/pve/.members                      # → "nodename": "pve1"
> ls -l /etc/pve/local /etc/pve/lxc                    # → nodes/pve1, not nodes/<old>
> pct list && qm list
> curl -sk -o /dev/null -w '%{http_code}\n' https://192.168.2.201:8006/   # → 200
> ```
>
> A from-scratch install (this runbook) picks up `pve1` directly.

> **Time sync.** The `common` role gathers `service_facts` and, if `chrony.service` is **running**,
> manages `chrony`; otherwise it manages the standard `systemd-timesyncd`. This reads the **actual
> runtime state**, not what's installed — so a host running `chrony` (e.g. Proxmox VE) is handled
> correctly, while Debian/Ubuntu hosts stay on `systemd-timesyncd`.

> **Netdata** is applied by the `netdata` role at the end of this playbook — stream key and
> validation are in [runbook 31](31-deploy-netdata.md).

## 5. Storage — reclaim the free VG space (optional)

The Proxmox installer does **not** use the whole disk — it leaves ~15 GB free in the LVM VG `pve` as
headroom beyond `root` (`local`, ~39 GiB), `swap` (~7.6 GiB) and the `data` thin pool (`local-lvm`,
~54 GiB, where VM/CT disks live). That free VG space is a **deliberate reserve**, not lost space — you
can grow any LV into it later without repartitioning.

**Keep vs reclaim it.** Keeping the headroom is the recommended Proxmox pattern for a **production or
many-VM** host (a safety margin so an overcommitted thin pool or a full `/` never bites). For a
**single-purpose homelab** node like this one (one HA VM + a couple of LXCs), reclaiming it into
`local-lvm` maximises usable capacity. If you reclaim, note you give up easy room to grow `root` later
(you'd have to shrink a thin pool or add a disk instead). To reclaim, at the console (no reboot needed):

```sh
lvextend -l +100%FREE /dev/pve/data   # local-lvm → ~68 GiB; `vgs` VFree → 0
```

## 6. Rename `pve` → `pve1` (existing node, before any cluster)

Use this section only on the **existing** `pve` node. A from-scratch install already uses `pve1`.
Proxmox freezes hostnames and IPs at cluster creation, so the rename must land before the cluster in
[runbook 43](43-proxmox-cluster-qdevice.md). Do it in a maintenance window with console access.

1. **Back up the configuration** (guest configs are the thing to preserve):

   ```sh
   cp -a /etc/pve /root/pve-config-backup-$(date +%F)
   ```

2. **Change the OS hostname and the LAN `/etc/hosts` line** — the `common` role enforces the short
   name, but the `192.168.2.201` line still carries the old FQDN:

   ```sh
   hostnamectl set-hostname pve1
   # edit /etc/hosts so the address line reads:
   # 192.168.2.201 pve1.local pve1
   getent hosts pve1        # must return 192.168.2.201, not 127.0.1.1
   ```

3. **Make pmxcfs adopt the new hostname, then move the guest configs** — the order matters: restart
   the cluster filesystem first so it creates `nodes/pve1`, then move the guest configs into it.

   ```sh
   # 1. restart pmxcfs first so it adopts the new hostname
   systemctl stop pve-cluster && systemctl start pve-cluster
   cat /etc/pve/.members          # "nodename": "pve1"
   ls -l /etc/pve/local           # -> nodes/pve1
   # 2. then move the guest configs into the new node directory
   mv /etc/pve/nodes/pve/lxc/*.conf /etc/pve/nodes/pve1/lxc/
   mv /etc/pve/nodes/pve/qemu-server/*.conf /etc/pve/nodes/pve1/qemu-server/ 2>/dev/null
   systemctl restart pveproxy pvedaemon pvestatd
   pvecm updatecerts -f
   ```

   > **Do not move the node directory itself.** `hostnamectl set-hostname` (step 2) makes pmxcfs
   > create an **empty** `/etc/pve/nodes/pve1` on its next write, so
   > `mv /etc/pve/nodes/pve /etc/pve/nodes/pve1` aborts with
   > `cannot overwrite '/etc/pve/nodes/pve1': Directory not empty` — and because that command is
   > chained with `&&`, `pve-cluster` never restarts, leaving `nodename` on the old name. Executed
   > 2026-11-07 and hit exactly this, which is why the sequence above restarts pmxcfs first and moves
   > only the guest configs.
   >
   > The old `/etc/pve/nodes/pve` directory is left behind empty; it is harmless and disappears from
   > the UI once pmxcfs settles.

4. **Verify the node, the guests and the UI** — the UI check is mandatory: `pct`/`qm` keep working
   even when the `local` symlink is stale, so they are not a valid health check.

   ```sh
   grep nodename /etc/pve/.members          # "pve1"
   ls -l /etc/pve/local /etc/pve/lxc        # nodes/pve1
   pct list && qm list
   pct config 214 && pct config 215         # vtstack + ca preserved
   openssl x509 -noout -subject -ext subjectAltName -in /etc/pve/local/pve-ssl.pem
   curl -sk -o /dev/null -w '%{http_code}\n' https://192.168.2.201:8006/   # 200
   ```

   > **Restart Netdata on the node.** Netdata caches the hostname at startup, so the Netdata Parent
   > keeps reporting the node under its old name until the service restarts — the UI shows `pve`
   > while the host is already `pve1`. `systemctl restart netdata` fixes it; the other nodes
   > reconnect on their own. Verify with
   > `curl -sk https://192.168.2.201:19999/api/v1/info` → `mirrored_hosts` must list `pve1`, not
   > `pve`. (Observed 2026-11-07.)

5. **Re-run the base playbook with the SSH host certificate forced** — the `security` role only
   checks expiry/CA, not principals, so the old `pve` certificate would otherwise survive:

   ```powershell
   ansible-playbook ansible/playbooks/playbook-pve1.yml --diff -e security_ssh_host_cert_force_reissue=true
   ssh-keygen -L -f /etc/ssh/ssh_host_ed25519_key-cert.pub   # principals: pve1, pve1.internal, .201
   ```

6. **Update the DNS records** — the `technitium` role adds `pve1.internal` and `pve2.internal`; delete
   the stale **`pve.internal`** A record in the Technitium console (the role adds but does not prune).
   `proxmox.internal` stays the UI alias to `.201:8006`. Verify:

   ```sh
   dig @192.168.2.240 pve1.internal +short   # 192.168.2.201
   dig @192.168.2.240 pve2.internal +short   # 192.168.2.202 (after runbook 42)
   dig @192.168.2.240 pve.internal +short    # empty / NXDOMAIN
   ```

## Verification Checklist

- [x] §1 Proxmox VE installed; static IP `192.168.2.201`; web UI reachable at `:8006`
- [x] §2 `no-subscription` repo enabled; `apt update && apt dist-upgrade` succeeds
- [x] §3 `fleetadm` key-only SSH works; `sudo -n whoami` → root
- [x] §4 `common` + `security` applied cleanly (idempotent — second run = 0 changed)
- [x] UFW active; SSH + 8006 allowed from LAN; `pve1.local` resolves
- [x] §5 storage: free VG space reclaimed into `local-lvm` (optional)
- [ ] §6 rename applied: `/etc/pve/nodes/pve1`, node cert SAN, SSH host cert principal, `pve1.internal` resolves, UI `200`

## References

- [ADR 25](../decisions/25-home-assistant-thin-client.md) · [research 26](../research/26-home-assistant-thin-client.md) · [idea 05](../ideas/05-home-assistant-thin-client.md)
- [research 29](../research/29-wyse5070-hardware-diagnostic.md) (diagnostic) · [issue #82](https://github.com/jaroslaw-bagnicki/Homelab/issues/82) (diagnostic, closed)
- [ADR 28](../decisions/28-fleet-admin-account-and-key.md) (fleetadm) · [research 24 §Option A](../research/24-network-topology-design.md) (IP scheme)
- [Runbook 25 §2](25-m910q-os-refresh.md) (fleetadm bootstrap pattern)
- [Runbook 42](42-pve2-proxmox-node.md) (the second node) · [runbook 43](43-proxmox-cluster-qdevice.md) (cluster + QDevice) · [ADR 47](../decisions/47-second-proxmox-node-cluster-qdevice.md)
- [runbook 01 §0](01-init.md) / [research 12](../research/12-first-boot-setup.md) (YUMI multiboot stick)
- [Issue #103](https://github.com/jaroslaw-bagnicki/Homelab/issues/103) · parent [#68](https://github.com/jaroslaw-bagnicki/Homelab/issues/68) · Netdata [#104](https://github.com/jaroslaw-bagnicki/Homelab/issues/104)
