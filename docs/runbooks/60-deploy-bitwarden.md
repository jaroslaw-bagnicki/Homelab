# Bitwarden Lite — LXC 251 `bitwarden` on `pve2` (milestone 1: initial setup, LAN-only)

> Deploy **official Bitwarden Lite** ([ADR 58](../decisions/58-bitwarden-lite-password-manager.md)) as a
> single Docker container on the `bitwarden` guest (LXC 251, `192.168.2.251`) on the `pve2` node —
> `bitwarden.internal` through the `edge` Caddy with a short-lived `step-ca` leaf, **local SQLite**
> (`vault.db` under `/etc/bitwarden`). Analysis: [research 61](../research/61-bitwarden-self-hosted-password-vault.md).
>
> ⚠ **Scope.** Milestone 1 of [#254](https://github.com/jaroslaw-bagnicki/Homelab/issues/254) —
> **initial setup only, LAN-only, synthetic test accounts**. Milestone 2 (hardening: registration
> disabled, `/admin` LAN-only, MFA, Cloudflare Tunnel exposure + security tests) and milestone 3
> (encrypted backups, restore drill, tuning, state docs) are separate milestones tracked in the issue.
>
> ⚠ **Status: ⏸ authored 2026-12-26, NOT executed.** Run only after CR, step-by-step with operator
> confirmation (the runbook 52/54 pattern). Companion artifacts — the implementation ADR,
> `ansible/playbooks/playbook-bitwarden.yml`, `ansible/workloads/bitwarden/`,
> `ansible/host_vars/bitwarden.yml` — land in follow-up commits on this branch before CR.

## Why

The fleet needs a self-hosted password manager with mobile clients and MFA — the Keeper Vault
alternative evaluated in research 61. [ADR 58](../decisions/58-bitwarden-lite-password-manager.md)
settled the product: **official Bitwarden, Lite edition, never Vaultwarden**. This runbook delivers
milestone 1: a running, LAN-reachable instance holding **synthetic data only**, so that milestone 2
can harden it and milestone 3 can put backups underneath it before any real credential is stored.

## What changes

- **LXC 251 `bitwarden`** on `pve2` — unprivileged, Debian 13, `nesting=1,keyctl=1,fuse=1`,
  1 vCPU / 1 GiB / 8 GiB rootfs on `local-lvm`, static `192.168.2.251`, `onboot 1`.
  The `25x` block ([ADR 31](../decisions/31-static-address-scheme.md)) holds `auth` on `.250`;
  `.251`–`.254` are free.
- **`fleetadm`** (key-only SSH, NOPASSWD sudo) + Ansible enrollment —
  `playbook-bitwarden.yml` (`common` → `ca_trust` → `security` → `docker_host` → `fluentbit`),
  inventory `[proxmox_guests]` host `bitwarden`, `host_vars/bitwarden.yml`.
- **Bitwarden Lite** as a single container (`ghcr.io/bitwarden/lite`, tag pinned in the role
  defaults) in `/opt/bitwarden` via the `ansible/workloads/bitwarden/` self-contained recipe —
  the standardized LXC+Docker pattern (runbooks 33/54). **SQLite** (`BW_DB_PROVIDER=sqlite`).
- **TLS on both legs** ([ADR 34](../decisions/34-lan-tls-only.md)): the guest serves HTTPS on
  `:8443` with its own certificate (`BW_ENABLE_SSL=true`); the client-facing leg is a short-lived
  `step-ca` leaf on the `edge` Caddy, upstream `https://192.168.2.251:8443` with
  `tls_skip_verify` — the `auth.internal` pattern. Only `8443` is published; no plaintext listener.
- **`bitwarden.internal`** on the `edge` Caddy (`caddy_workload_sites` entry) — Technitium's
  `*.internal` wildcard already points at `edge`, so **no DNS change**. `BW_DOMAIN=bitwarden.internal`.
- **Secrets from Key Vault only** — `BW_INSTALLATION_ID` / `BW_INSTALLATION_KEY` obtained from
  [bitwarden.com/host](https://bitwarden.com/host/), stored in AKV `homelab-bysxdb-kv`, injected by
  the workload role at playbook time. Never committed, never printed.
- **No public exposure in M1** — no `cloudflared` ingress change, no public DNS record. Upstream
  defaults (registration enabled, admin portal on LAN) deliberately remain until M2 hardens them;
  the instance holds synthetic data only until then.

## Prerequisites

- [ ] ADR 58 merged — done ([PR #259](https://github.com/jaroslaw-bagnicki/Homelab/pull/259)).
- [ ] `pve2` base-provisioned — Proxmox VE + `fleetadm` ([runbook 42](42-pve2-proxmox-node.md)).
- [ ] A Debian 13 LXC template available on `pve2` (`pveam`).
- [ ] Slot free — `pct list` / `qm list` on `pve2` show no `251`; `.251` unused.
- [ ] Ansible collections installed (`ansible-galaxy collection install -r ansible/requirements.yml`).
- [ ] Azure Key Vault `homelab-bysxdb-kv` reachable from the controller; `Az` module signed in;
      `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`, `AZURE_TENANT_ID` exported.
- [ ] Bitwarden installation ID + key obtained from [bitwarden.com/host](https://bitwarden.com/host/)
      and stored in AKV (§4) — this is a **Bitwarden cloud dependency**, recorded per the issue scope.
- [ ] An SSH identity loaded in `ssh-agent` (`ssh-add -l` is not empty).
- [ ] Companion artifacts on this branch: implementation ADR, `playbook-bitwarden.yml`,
      `ansible/workloads/bitwarden/`, `ansible/host_vars/bitwarden.yml`.
- [ ] The PR carrying these artifacts is merged (CR) — **run only after CR**.

---

## 1. Create LXC 251 on `pve2`

On the `pve2` host (`ssh fleetadm@192.168.2.202`, then `sudo -i`):

```sh
# template — pick the current Debian build, don't hardcode a point release
pveam update
pveam available --section system | grep debian-13
pveam download local <debian-13-template-from-the-line-above>
pveam list local

# detect first — confirm no 251 exists before creating
pct list; qm list

pct create 251 local:vztmpl/<template> \
  --hostname bitwarden --unprivileged 1 --features nesting=1,keyctl=1,fuse=1 \
  --cores 1 --memory 1024 --swap 1024 \
  --rootfs local-lvm:8 \
  --net0 name=eth0,bridge=vmbr0,ip=192.168.2.251/24,gw=192.168.2.1 \
  --onboot 1
pct start 251
```

- **`--features nesting=1,keyctl=1,fuse=1`** — `nesting` lets Docker/systemd run in the
  unprivileged container, `keyctl` covers the Docker-in-LXC keyring operations, `fuse` provides
  the fuse-overlayfs fallback (runbook 54 §1 pattern).
- **Sizing** — right-sized per operator decision 2026-12-26: Lite documents ≥ 200 MB RAM /
  1 GB storage, and 1 GiB is 5× that minimum — consistent with the `ca` LXC precedent
  (runbook 35: 1 core / 512 MB). Raise later with `pct set 251 --memory …` if measurements
  ever demand it; the 8 GiB `pve2` budget also carries `auth` (3 GiB).
- **`--rootfs local-lvm:8`** — `pve2` is ext4/LVM-thin (runbook 42); the zfspool migration
  ([#191](https://github.com/jaroslaw-bagnicki/Homelab/issues/191)) moves the guest later like any other.
- **DNS is not passed here** — PVE writes the fleet resolver (`192.168.2.240`, `search internal`)
  into every container on start (runbook 33 §1 pattern).
- Proxmox network **Firewall** stays `0` — the LAN boundary is the in-container UFW (§3).

**Verify:** `pct status 251` → running; `pct config 251` shows the flags above;
`systemctl --failed` inside is empty; `192.168.2.251:22` reachable from the controller.

## 2. `fleetadm` bootstrap

Mirrors [runbook 54 §2](54-deploy-authentik.md#2-fleetadm-bootstrap). From the `pve2` host
(fleet public key at `ansible/roles/common/files/ssh/fleetadm.pub`):

```sh
pct exec 251 -- bash -lc '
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

**Verify from the control node:** `ssh fleetadm@192.168.2.251 'sudo -n whoami'` → `root`.
First login uses the break-glass fleet key (1 h lifetime, operator-approved) — the guest has no
CA trust until §3 configures it; drop the key and return to certificates after §3.

## 3. Ansible base provision

Enroll the guest in `ansible/inventory.ini` (`[proxmox_guests]`, host `bitwarden`,
`192.168.2.251`) with `ansible/host_vars/bitwarden.yml`, then from the repo root on a LAN
workstation:

```powershell
ansible-playbook ansible/playbooks/playbook-bitwarden.yml --diff
```

- **`common`** — hostname `bitwarden`, `Etc/UTC`, NTP, fleet key on `fleetadm`.
- **`ca_trust`** — the fleet root, so the guest trusts the `step-ca` leaf chain.
- **`security`** — UFW default-deny with SSH `22` from `192.168.2.0/24`; fail2ban + sshd
  hardening; port `80` denied. Note: the Compose `8443` publish **bypasses in-LXC UFW**
  (Docker DNAT, runbook 33 §5 finding) — accepted because the listener is TLS-only
  ([ADR 34](../decisions/34-lan-tls-only.md)) and the guest is LAN-only until M2; see
  `host_vars/bitwarden.yml` for the reasoning (the `host_vars/auth.yml` note pattern).
- **`docker_host`** — Docker Engine from Docker's official repository (distro-aware).
- **`fluentbit`** — journald + the Bitwarden container's JSON stdout → VictoriaLogs
  ([ADR 36](../decisions/36-log-collector-fluentbit.md)).

Pre-flight: if the dev-container workspace is world-writable, `chmod 755` the workspace and
`ansible/` first (Ansible refuses to read `ansible.cfg` otherwise).

**Verify:** playbook run clean; `ssh fleetadm@192.168.2.251 'docker --version'` answers;
`sudo ufw status` active inside the guest.

## 4. Secrets in Key Vault

- Obtain the **installation ID and key** from [bitwarden.com/host](https://bitwarden.com/host/)
  (requires a Bitwarden cloud account — the cloud dependency the issue scope requires documenting).
- Store them in AKV `homelab-bysxdb-kv` as `bitwarden-installation-id` and
  `bitwarden-installation-key` via the `New-Homelab*` script pattern (the script lands with the
  workload role) — **never print values, never commit them**.
- The `bitwarden_stack` role reads both at playbook time via the `azure_keyvault_secret` lookup
  and renders `/opt/bitwarden/settings.env` mode `0600`.

**Verify:** `az keyvault secret list --vault-name homelab-bysxdb-kv` shows both names (values
never displayed); the rendered `settings.env` on the guest is `0600` and absent from Git.

## 5. Deploy the stack

```powershell
ansible-playbook ansible/workloads/bitwarden/bitwarden-playbook.yml --diff
```

- **Compose project in `/opt/bitwarden`** — single container `ghcr.io/bitwarden/lite` (tag pinned
  in the role defaults), the container's `/etc/bitwarden` (where `vault.db`, `identity.pfx`,
  SSL material and settings live) persisted on the host under `/opt/bitwarden/data`.
- **`settings.env`** (rendered from AKV + role defaults):
  `BW_DOMAIN=bitwarden.internal` · `BW_DB_PROVIDER=sqlite` · `BW_INSTALLATION_ID`/`KEY` from AKV ·
  `BW_ENABLE_SSL=true` · `BW_PORT_HTTPS=8443` · `BW_SSL_CERT=ssl.crt` / `BW_SSL_KEY=ssl.key` ·
  `BW_ENABLE_ADMIN=true` (upstream default — **do not disable**, per upstream guidance).
  `globalSettings__disableUserRegistration` and `adminSettings__admins` stay at upstream defaults
  in M1 — **M2 flips them** (hardening milestone).
- **Guest certificate** — a self-signed cert for `bitwarden.internal` generated on the guest into
  the data dir (`ssl.crt`/`ssl.key`); the client-facing leg is the `step-ca` leaf at the edge
  Caddy and the edge → guest hop stays TLS with `tls_skip_verify` ([ADR 34](../decisions/34-lan-tls-only.md),
  the `auth.internal` pattern).
- **Ports** — publish `8443` only. No `8080` publish: plaintext HTTP is prohibited on the LAN
  ([ADR 34](../decisions/34-lan-tls-only.md)).
- **Deploy via `docker_compose_v2`** (the Docker CLI path — never the `community.docker` Python
  SDK, broken on Debian 13, runbook 33 §5 finding).

**Verify:** `ssh fleetadm@192.168.2.251 'cd /opt/bitwarden && sudo docker compose ps'` shows the
container running; `sudo docker compose logs --tail=50 bitwarden` free of errors;
`curl -k https://192.168.2.251:8443` answers.

## 6. Name + TLS on `edge`

Add the site to `caddy_workload_sites` in `ansible/host_vars/edge.yml` (the workload-owned
extension list — the fleet `caddy_sites` list stays untouched):

```yaml
caddy_workload_sites:
  - name: bitwarden.internal
    upstream: "https://192.168.2.251:8443"
    tls_skip_verify: true
```

Technitium's `*.internal` wildcard already points at `edge` — **no DNS change**. Then:

```powershell
ansible-playbook ansible/playbooks/playbook-caddy.yml --diff
```

**Verify:** from a fleet machine (trusts the fleet root): `curl -v https://bitwarden.internal`
serves the web vault login page with a `step-ca`-issued leaf (check the issuer in `curl -v`).

## 7. Synthetic test account + smoke test

- Create a **synthetic** account through the web vault (e.g. `bw-test@example.com` with a
  generated master passphrase — synthetic data only, per the issue scope).
- **SMTP:** upstream may require email verification for new accounts. If the flow demands it,
  configure `globalSettings__mail__smtp__*` in `settings.env` and record what was needed in the
  execution record — do not assume.
- Smoke test from a fleet machine: web vault login; CLI login against
  `https://bitwarden.internal` and a sync round-trip (create → read an item).
- **Out of scope for M1:** mobile/browser clients, MFA enrollment, biometric unlock — M2 (phones
  trusting the fleet root is the known gate, tracked in
  [#126](https://github.com/jaroslaw-bagnicki/Homelab/issues/126)).

**Verify:** synthetic login + sync round-trip succeeds; no real credential has been stored.

## Verification Checklist

- [ ] LXC 251 running with the exact flags of §1; `.251` answers SSH
- [ ] `playbook-bitwarden.yml` clean; Docker active; UFW active; logs flowing to VictoriaLogs
- [ ] `bitwarden-playbook.yml` clean; container running; `:8443` answers TLS; no `:8080` publish
- [ ] `https://bitwarden.internal` serves the web vault with a `step-ca` leaf
- [ ] Synthetic account login + CLI sync round-trip passed
- [ ] **No public DNS record and no tunnel ingress change** — M1 is LAN-only
- [ ] No real credential stored anywhere in the instance

## Follow-ups (next milestones)

- **M2 — hardening** ([#254](https://github.com/jaroslaw-bagnicki/Homelab/issues/254)):
  `globalSettings__disableUserRegistration=true`, `adminSettings__admins` named admins, `/admin`
  LAN-only via the edge Caddy ACL, MFA enrollment + testing (recovery code + WebAuthn/FIDO2),
  client matrix incl. phones, then Cloudflare Tunnel ingress + public DNS + the mandated security
  tests (session revocation, captured-token rejection, device deauthorization, credential/key
  rotation). Revisit `BW_DOMAIN` if the public name differs from `bitwarden.internal` — identity
  URLs and email links derive from it.
- **M3 — operations & tuning:** encrypted application-consistent backups of `/etc/bitwarden`
  (host side: `/opt/bitwarden/data`) to `nas` + off-site B2, isolated restore drill, resource /
  update / monitoring tuning, state docs + CHANGELOG, issue acceptance criteria. Note: upstream
  `settings.env` now documents Lite backup variables (`BACKUP_DB`, `BACKUP_INTERVAL`, …) that
  postdate research 61 — verify against the pinned image version at implementation time.

## References

- [ADR 58 — official Bitwarden Lite decision](../decisions/58-bitwarden-lite-password-manager.md) ·
  [research 61](../research/61-bitwarden-self-hosted-password-vault.md) ·
  [issue #254](https://github.com/jaroslaw-bagnicki/Homelab/issues/254)
- [ADR 34 — LAN TLS-only](../decisions/34-lan-tls-only.md) ·
  [ADR 40 — internal DNS/proxy on edge](../decisions/40-internal-dns-proxy-edge.md) ·
  [ADR 31 — static address scheme](../decisions/31-static-address-scheme.md)
- [Runbook 54 — deploy Authentik](54-deploy-authentik.md) (LXC+Docker pattern on `pve2`) ·
  [runbook 33 — deploy VictoriaLogs](33-deploy-victorialogs.md) (UFW/DNAT finding) ·
  [runbook 37 — internal access stack](37-deploy-internal-access-stack.md)
- [Bitwarden Lite deployment](https://bitwarden.com/help/install-and-deploy-lite/) ·
  [upstream `settings.env`](https://github.com/bitwarden/self-host/blob/main/bitwarden-lite/settings.env) ·
  [bitwarden.com/host](https://bitwarden.com/host/) (installation ID/key)
