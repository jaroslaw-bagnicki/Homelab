# Bitwarden Lite — LXC 217 `pwdman` on `pve2` (M1: initial setup, LAN-only)

> Deploy **official Bitwarden Lite** ([ADR 58](../decisions/58-bitwarden-lite-password-manager.md)) as a
> single Docker container on the `pwdman` guest (LXC 217, `192.168.2.217`) on the `pve2` node —
> `bitwarden.internal` through the `edge` Caddy with a short-lived `step-ca` leaf, **local SQLite**
> (`vault.db` under `/etc/bitwarden`). Analysis: [research 61](../research/61-bitwarden-self-hosted-password-vault.md).
>
> ⚠ **Scope.** M1 of [#254](https://github.com/jaroslaw-bagnicki/Homelab/issues/254) —
> **initial setup only, LAN-only, synthetic test accounts**. M2 (hardening: registration
> disabled, `/admin` LAN-only, MFA, Cloudflare Tunnel exposure + security tests), M3 (encrypted
> backups + restore drill) and M4 (tuning, state docs) are separate milestones tracked in the issue.
>
> ⚠ **Status: ▶ execution in progress — §1–§4 done 2026-12-26.** Each executed § carries an
> **Execution record** blockquote. **Live execution runs step-by-step with operator
> confirmation** (the runbook 52/54 pattern); execution records land in a separate PR per
> operator policy. Companion artifacts — [ADR 59](../decisions/59-bitwarden-lite-implementation.md),
> `ansible/playbooks/playbook-pwdman.yml`, `ansible/workloads/bitwarden/`,
> `ansible/host_vars/pwdman.yml` — are included in this PR.

## What

This runbook deploys official **Bitwarden Lite** password manager ([ADR 58](../decisions/58-bitwarden-lite-password-manager.md))
as a single container on a new `pve2` guest, using the fleet's standard LXC+Docker pattern. Clients
reach it on the LAN as `https://bitwarden.internal` via the existing edge reverse proxy; vault data
stays in local SQLite, and the installation secrets are pulled from Key Vault at deploy time. The
instance is LAN-only and holds synthetic test data only — hardening, public exposure, backups
and tuning follow in M2–M4.

## Prerequisites

- [x] ADR 58 merged — done ([PR #259](https://github.com/jaroslaw-bagnicki/Homelab/pull/259)).
- [x] `pve2` base-provisioned — Proxmox VE + `fleetadm` ([runbook 42](42-pve2-proxmox-node.md)).
- [x] A Debian 13 LXC template available on `pve2` (`pveam`).
- [x] Slot free — `pct list` / `qm list` on `pve2` show no `217`; `.217` unused.
- [x] Ansible collections installed (`ansible-galaxy collection install -r ansible/requirements.yml`).
- [x] Azure Key Vault `homelab-bysxdb-kv` reachable from the controller; `Az` module signed in;
      `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`, `AZURE_TENANT_ID` exported.
- [x] Bitwarden installation ID + key obtained from [bitwarden.com/host](https://bitwarden.com/host/)
      and stored in AKV (§4) — this is a **Bitwarden cloud dependency**, recorded per the issue scope.
- [x] An SSH identity loaded in `ssh-agent` (`ssh-add -l` is not empty).
- [x] Companion artifacts in this PR: [ADR 59](../decisions/59-bitwarden-lite-implementation.md),
      `playbook-pwdman.yml`, `ansible/workloads/bitwarden/`, `ansible/host_vars/pwdman.yml`.
- [ ] The PR carrying these artifacts is merged (CR) — **run only after CR**.

---

## 1. Create LXC 217 on `pve2` ✅ done 2026-12-26

On the `pve2` host (`ssh fleetadm@192.168.2.202`, then `sudo -i`):

```sh
pveam update
pveam download local debian-13-standard_13.6-1_amd64.tar.zst
pveam list local | grep debian-13

# detect first — confirm no 217 exists before creating
pct list; qm list

pct create 217 local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst \
  --hostname pwdman --unprivileged 1 --features nesting=1,keyctl=1,fuse=1 \
  --cores 1 --memory 1024 --swap 1024 \
  --rootfs local-lvm:8 \
  --net0 name=eth0,bridge=vmbr0,ip=192.168.2.217/24,gw=192.168.2.1 \
  --onboot 1
pct start 217
```

- **`--features nesting=1,keyctl=1,fuse=1`** — `nesting` lets Docker/systemd run in the
  unprivileged container, `keyctl` covers the Docker-in-LXC keyring operations, `fuse` provides
  the fuse-overlayfs fallback (runbook 54 §1 pattern).
- **Sizing** — right-sized per operator decision 2026-12-26: Lite documents ≥ 200 MB RAM /
  1 GB storage, and 1 GiB is 5× that minimum — consistent with the `ca` LXC precedent
  (runbook 35: 1 core / 512 MB). Raise later with `pct set 217 --memory …` if measurements
  ever demand it; the 8 GiB `pve2` budget also carries `auth` (3 GiB).
- **`--rootfs local-lvm:8`** — `pve2` is ext4/LVM-thin (runbook 42); the zfspool migration
  ([#191](https://github.com/jaroslaw-bagnicki/Homelab/issues/191)) moves the guest later like any other.
- **DNS is not passed here** — PVE writes the fleet resolver (`192.168.2.240`, `search internal`)
  into every container on start (runbook 33 §1 pattern).
- Proxmox network **Firewall** stays `0` — the LAN boundary is the in-container UFW (§3).

**Verify:** `pct status 217` → running; `pct config 217` shows the flags above;
`systemctl --failed` inside is empty; `192.168.2.217:22` reachable from the controller.

> **Execution record — 2026-12-26** · executed from the VS Code
> devcontainer on the LAN workstation (`docker exec -u vscode funny_goodall`), driving `pve2`
> over SSH (`fleetadm@192.168.2.202`) with a fresh step-ca `automation` certificate (pinned
> agent socket `/tmp/fleet-automation.sock`; first issuance attempt hit a transient
> `ca.internal:9000` timeout, retry succeeded):
>
> - Pre-flight detection on `pve2`: `pct list` shows only `250 auth` running, `qm list`
>   empty — no `217`; `.217` silent on ping; template
>   `debian-13-standard_13.6-1_amd64.tar.zst` (123.93 MB) already in `local:vztmpl`;
>   `local-lvm` 49,974,610 KiB (~47 GiB) available. **Deviation:** `pveam update` /
>   `pveam download` skipped — template already present.
> - `pct create 217 …` + `pct start 217` → `status: running`; `pct config 217` matches the
>   flags above exactly (1 core, 1024 MB RAM, 1024 MB swap, `nesting=1,keyctl=1,fuse=1`,
>   unprivileged, `local-lvm:8G`, `192.168.2.217/24` gw `192.168.2.1`, `onboot 1`);
>   `systemctl --failed` inside empty; SSH answers on `192.168.2.217:22`.
> - Guest created as `bitwarden`, renamed to `pwdman` the same day (operator decision —
>   ADR 33 role naming) before §3: `pct set 217 --hostname pwdman` + `pct reboot 217`;
>   verified `pwdman` inside the guest and in `pct config 217`; repo guest identifiers
>   (inventory, `host_vars/`, base playbook, `hosts:` lines) renamed in the same change.

## 2. `fleetadm` bootstrap ✅ done 2026-12-26

Mirrors [runbook 54 §2](54-deploy-authentik.md#2-fleetadm-bootstrap). From the `pve2` host
(fleet public key at `ansible/roles/common/files/ssh/fleetadm.pub`):

```sh
pct exec 217 -- bash -lc '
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

**Verify from the control node:** `ssh fleetadm@192.168.2.217 'sudo -n whoami'` → `root`.
First login uses the break-glass fleet key (1 h lifetime, operator-approved) — the guest has no
CA trust until §3 configures it; drop the key and return to certificates after §3.

> **Execution record — 2026-12-26** · executed via `pct exec 217`
> from `pve2` over SSH (same commands as above, piped via stdin — `bash -s` instead of
> inline `bash -lc '…'` quoting):
>
> - `sudo 1.9.16p2-3+deb13u9` installed; `fleetadm` uid=1000, groups `fleetadm,sudo`
> - `/etc/sudoers.d/fleetadm` mode `440` root:root; `visudo -cf` → parsed OK
> - `/home/fleetadm/.ssh` mode `700`, `authorized_keys` mode `600`, both
>   `fleetadm:fleetadm`; key matches `ansible/roles/common/files/ssh/fleetadm.pub` with the
>   `no-port-forwarding,no-agent-forwarding,no-X11-forwarding` options; password locked
>   (`passwd -S` → `L`)
> - SSH verify passed: first over the break-glass fleet key during §3 prep
>   (`sudo -n whoami` → `root`), then over the step-ca `automation` certificate once §3
>   configured CA trust (fleet key dropped)

## 3. Ansible base provision ✅ done 2026-12-26

Enroll the guest in `ansible/inventory.ini` (`[proxmox_guests]`, host `pwdman`,
`192.168.2.217`) with `ansible/host_vars/pwdman.yml`, then from the repo root on a LAN
workstation:

```powershell
ansible-playbook ansible/playbooks/playbook-pwdman.yml --diff
```

- **`common`** — hostname `pwdman`, `Etc/UTC`, NTP, fleet key on `fleetadm`.
- **`ca_trust`** — the fleet root, so the guest trusts the `step-ca` leaf chain.
- **`security`** — UFW default-deny with SSH `22` from `192.168.2.0/24`; fail2ban + sshd
  hardening; port `80` denied. Note: the Compose `8443` publish **bypasses in-LXC UFW**
  (Docker DNAT, runbook 33 §5 finding) — so the origin is restricted to the edge in the
  `DOCKER-USER` chain (§5), preserving the single-Caddy entry point (runbook 02 §2);
  see `host_vars/pwdman.yml` (the `host_vars/auth.yml` note pattern).
- **`docker_host`** — Docker Engine from Docker's official repository (distro-aware).
- **`fluentbit`** — journald + the Bitwarden container's JSON stdout → VictoriaLogs
  ([ADR 36](../decisions/36-log-collector-fluentbit.md)).

Pre-flight: if the dev-container workspace is world-writable, `chmod 755` the workspace and
`ansible/` first (Ansible refuses to read `ansible.cfg` otherwise).

**Verify:** playbook run clean; `ssh fleetadm@192.168.2.217 'docker --version'` answers;
`sudo ufw status` active inside the guest.

> **Execution record — 2026-12-26** · executed from the VS Code devcontainer
> (`docker exec -u vscode funny_goodall`), `ansible-playbook ansible/playbooks/playbook-pwdman.yml
> --diff` with the `AZURE_*` controller principal staged from AKV (values never printed):
>
> - **First run failed** at `security : Sign the host public key on the controller`
>   (`ok=68 changed=30 failed=1`): the live CA's SSH host allow-list predated the guest —
>   step-ca refused `dns name "pwdman" not allowed`. Same wall runbook 54 §3 hit for `auth`
>   (2026-12-20).
> - **Fix:** re-ran `ansible/workloads/step-ca/step-ca-playbook.yml`
>   (`ok=83 changed=9 failed=0`) — the allow-list is generated from inventory groups
>   (`step_ca_ssh_hosts` in `host_vars/ca.yml`), so the push added `pwdman` +
>   `192.168.2.217` and dropped the retired `nas`/`.209` (its inventory declaration is
>   commented out); one brief step-ca restart on `ca`.
> - **Re-run clean:** `ok=96 changed=28 failed=0` — host certificate signed (Key ID `pwdman`,
>   fleet host CA, valid to 2027-01-02), sshd `TrustedUserCAKeys` +
>   `AuthorizedPrincipalsFile` configured, Docker 29.10.2, UFW active (`22/tcp` ALLOW from
>   `192.168.2.0/24`, `80/tcp` DENY), fail2ban active, fluent-bit active and shipping to
>   VictoriaLogs (`192.168.2.214:9428`, HTTP 200).
> - **Identity returned to certificates:** the break-glass fleet key (1 h) was used for the
>   first connection and dropped after the run; `ssh fleetadm@192.168.2.217
>   'sudo -n whoami'` → `root` over the step-ca `automation` certificate; fleet-wide cert
>   path re-verified on `pve2` and `ca`.

## 4. Secrets in Key Vault ✅ done 2026-12-26

- Obtain the **installation ID and key** from [bitwarden.com/host](https://bitwarden.com/host/)
  (requires a Bitwarden cloud account — the cloud dependency the issue scope requires documenting).
- Store them in AKV `homelab-bysxdb-kv` as `bitwarden-installation-id` and
  `bitwarden-installation-key` via `scripts/New-HomelabBitwardenInstallationSecrets.ps1`
  (masked prompts — values never appear on screen, in the command line, or in shell history)
  — **never print values, never commit them**.
- The `bitwarden_stack` role reads both at playbook time via the `azure_keyvault_secret` lookup
  and renders `/opt/bitwarden/settings.env` mode `0600`.

**Verify:** `Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv | Select-Object Name` shows both
names (values never displayed); the rendered `settings.env` on the guest is `0600` and absent from Git.

> **Execution record — 2026-12-26** · performed by the operator before this execution session
> began: installation ID/key obtained from bitwarden.com/host (rotated after the earlier
> plaintext-parameter exposure) and stored in AKV `homelab-bysxdb-kv` via
> `scripts/New-HomelabBitwardenInstallationSecrets.ps1` (masked prompts). Verified during
> execution prep: `Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv` lists both
> `bitwarden-installation-id` and `bitwarden-installation-key` (names only, values never
> printed). The `settings.env` render check belongs to §5, which performs the render.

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
- **Ports** — publish `8443` only, **restricted to the edge**. No `8080` publish: plaintext HTTP
  is prohibited on the LAN ([ADR 34](../decisions/34-lan-tls-only.md)). Docker DNAT bypasses
  in-guest UFW (runbook 02 §2), so the source restriction lives in the `DOCKER-USER` chain — the
  same pattern the `docker_services` role uses for the `lab` origin (ADR 34 exception table):
  allow `8443/tcp` from `192.168.2.240` (edge) only, source-negated DROP for everything else,
  persisted via `iptables-persistent`. Enforcement lands in the `bitwarden_stack` role /
  `host_vars/pwdman.yml` (companion artifacts); executable form and verification below.
- **Deploy via `docker_compose_v2`** (the Docker CLI path — never the `community.docker` Python
  SDK, broken on Debian 13, runbook 33 §5 finding).

```sh
# edge-only origin (runbook 02 §2 single-Caddy strategy; ADR 34 exception-table pattern):
# allow 8443 from the edge, source-negated DROP for every other source, persisted
sudo iptables -I DOCKER-USER 1 -p tcp --dport 8443 -s 192.168.2.240 -j ACCEPT
sudo iptables -I DOCKER-USER 1 -p tcp --dport 8443 ! -s 192.168.2.240 -j DROP
sudo netfilter-persistent save
```

**Verify:** `ssh fleetadm@192.168.2.217 'cd /opt/bitwarden && sudo docker compose ps'` shows the
container running; `sudo docker compose logs --tail=50 bitwarden` free of errors;
`curl -k https://192.168.2.217:8443` answers **from the edge only** — from any other LAN host
the connection is dropped (`sudo iptables -L DOCKER-USER -n` shows the ACCEPT for
`192.168.2.240` and the source-negated DROP).

## 6. Name + TLS on `edge`

Add the site to `caddy_workload_sites` in `ansible/host_vars/edge.yml` (the workload-owned
extension list — the fleet `caddy_sites` list stays untouched):

```yaml
caddy_workload_sites:
  - name: bitwarden.internal
    upstream: "https://192.168.2.217:8443"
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

- [x] LXC 217 running with the exact flags of §1; `.217` answers SSH
- [x] `playbook-pwdman.yml` clean; Docker active; UFW active; logs flowing to VictoriaLogs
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
- **M3 — backup:** encrypted application-consistent backups of `/etc/bitwarden`
  (host side: `/opt/bitwarden/data`) to `nas` + encrypted off-site B2, then an isolated restore
  drill with synthetic data. Note: upstream `settings.env` now documents Lite backup variables
  (`BACKUP_DB`, `BACKUP_INTERVAL`, …) that postdate research 61 — verify against the pinned
  image version at implementation time.
- **M4 — operations & tuning:** resource / update / monitoring tuning, state docs + CHANGELOG,
  issue acceptance criteria.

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
