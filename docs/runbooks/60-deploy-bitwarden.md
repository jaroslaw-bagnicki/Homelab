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
> ⚠ **Status: ✅ M1 executed 2026-12-26 — §1–§7 done, verification checklist fully ticked.**
> Each executed § carries an **Execution record** blockquote. **Live execution ran
> step-by-step with operator confirmation** (the runbook 52/54 pattern); execution records
> land in a separate PR per operator policy. Companion artifacts — [ADR 59](../decisions/59-bitwarden-lite-implementation.md),
> `ansible/playbooks/playbook-pwdman.yml`, `ansible/workloads/bitwarden/`,
> `ansible/host_vars/pwdman.yml` — merged in #260.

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
- [x] The PR carrying these artifacts is merged (CR) — #260, before execution began.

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
  `DOCKER-USER` chain (the `security` role, from `security_docker_user_rules` in
  `host_vars/pwdman.yml` — host state, not workload-recipe scope), preserving the
  single-Caddy entry point (runbook 02 §2);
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

## 5. Deploy the stack ✅ done 2026-12-26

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
- **Ports** — publish `8443` only. No `8080` publish: plaintext HTTP is prohibited on the
  LAN ([ADR 34](../decisions/34-lan-tls-only.md)). The edge-only origin restriction is
  **host state** (firewall preparation to accept the workload), not workload scope
  (operator decision 2026-12-26, reconciled with ADR 60): the `security` role enforces it
  from `security_docker_user_rules` in `host_vars/pwdman.yml`, applied by
  `pwdman-docker-user.service` on every docker start — see §3.
- **Deploy via `docker_compose_v2`** (the Docker CLI path — never the `community.docker` Python
  SDK, broken on Debian 13, runbook 33 §5 finding).

**Verify:** `ssh fleetadm@192.168.2.217 'cd /opt/bitwarden && sudo docker compose ps'` shows the
container running; `sudo docker compose logs --tail=50 bitwarden` free of errors;
`curl -k https://192.168.2.217:8443` answers **from the edge only** — from any other LAN host
the connection is dropped (`sudo iptables -L DOCKER-USER -n` shows the ACCEPT for
`192.168.2.240` and the source-negated DROP).

> **Execution record — 2026-12-26** · executed from the VS Code devcontainer
> (`docker exec -u vscode funny_goodall`), `ansible-playbook
> ansible/workloads/bitwarden/bitwarden-playbook.yml --diff` with the `AZURE_*` controller
> principal staged from AKV (values never printed, shredded after each run):
>
> - **First deploy:** `ok=16 changed=10 failed=0` — container `ghcr.io/bitwarden/lite:2026.11.0`
>   running, `settings.env` `0600 root:root`, all Bitwarden services RUNNING.
> - **Finding (post-deploy verification):** the role's `iptables-persistent` install
>   **removed ufw** (Debian 13 package conflict) — INPUT policy fell to ACCEPT and
>   `ufw-user-input` was emptied, leaving SSH `:22` briefly reachable from any source. The
>   `:8443` edge-only restriction held throughout (separate DOCKER-USER chain).
> - **Operator decision:** network access control is host setup, not workload-recipe scope.
>   Refactor (commit `a46e366`): DOCKER-USER tasks + `iptables-persistent` removed from
>   `bitwarden_stack`; `playbook-pwdman.yml` gained `post_tasks` (idempotent rule insert +
>   `pwdman-docker-user.service` oneshot unit, `After=docker.service`, boot persistence
>   without the ufw conflict); values in `host_vars/pwdman.yml`; §3/§5 updated.
> - **Remediation:** re-ran the fixed base playbook (`ok=87 changed=5 failed=0`) — the
>   security role reinstalled ufw (apt dropped iptables-persistent), INPUT policy back to
>   DROP, SSH LAN-only again; post_tasks deployed the script + unit (active+enabled). Re-ran
>   the fixed workload playbook (`ok=9 changed=3 failed=0`) — clean with no network tasks.
> - **Final verified state:** ufw active (INPUT DROP, `22/tcp` ALLOW from `192.168.2.0/24`,
>   `80/tcp` DENY); DOCKER-USER ACCEPT from `192.168.2.240` / DROP others for 8443; `:8443`
>   answers **HTTP 200 from the edge**, blocked from the controller; container Up;
>   `pwdman-docker-user.service` active+enabled; ansible-lint clean on the changed role
>   (one pre-existing `docker_host` var-naming violation in an untouched role remains).
> - **ADR 60 reconciliation (operator ruling 2026-12-26):** the origin policy is host
>   preparation (host state), not workload scope. Refactor (commit `ae93df1`): moved from
>   `playbook-pwdman.yml` post_tasks into the `security` role as the optional
>   `security_docker_user_rules` parameter (host_vars-driven, empty by default = no-op for
>   other hosts) — per-host playbook back to generic base roles only (ADR 60 §3), Ansible
>   owns the firewall policy (ADR 60 §1). The unit is now `WantedBy=`+`After=docker.service`,
>   so every docker start/restart re-applies the rules — proven live by a docker restart
>   (unit auto stopped/started, rules present after, container back, `:8443` edge 200 /
>   controller blocked). Base re-run `ok=88 changed=3 failed=0`; security role lint clean
>   (production profile).

## 6. Name + TLS on `edge` ✅ done 2026-12-26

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

> **Execution record — 2026-12-26** · executed from the VS Code devcontainer
> (`docker exec -u vscode funny_goodall`), `ansible-playbook ansible/playbooks/playbook-caddy.yml
> --diff` with the `AZURE_*` controller principal staged from AKV (values never printed,
> shredded after):
>
> - **First run failed** at `caddy : Deploy the Caddyfile` validation — `unexpected EOF` at
>   line 254. Root cause: the CR-fix template restructure (e62fef5) placed closing braces
>   inside inline `{% if %}` tags; Ansible's `trim_blocks` ate the separating newlines,
>   gluing `}` onto upstream URLs and producing `}}` — every workload-site block rendered
>   malformed. Local render tests had passed because plain Jinja2 keeps `trim_blocks` off;
>   this was the template's first real deploy.
> - **Fix** (commit `943a7f3`): workload loop restructured with `if/else` on their own
>   lines so every brace renders on its own line under both engines; re-render via
>   `ansible localhost -m template` verified brace-clean; `ansible-lint ansible/roles/caddy`
>   clean (production profile).
> - **Re-run clean:** `ok=17 changed=2 failed=0` — Caddyfile deployed with the
>   `bitwarden.internal` block, Caddy reloaded.
> - **Verified:** `bitwarden.internal` resolves to the edge (`192.168.2.240`, Technitium
>   wildcard — no DNS change); `curl https://bitwarden.internal` answers HTTP/2 with
>   issuer `CN=Homelab Intermediate CA` — a 24 h step-ca leaf (notBefore 15:43 → notAfter
>   next day 15:44); the response is the web vault login page (~23 KB HTML).

## 7. Synthetic test account + smoke test ✅ done 2026-12-26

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

> **Execution record — 2026-12-26** · account created by the operator in the web vault;
> CLI side executed from the VS Code devcontainer:
>
> - **Account:** `jarek@homelab.internal` registered via the web vault (operator); web
>   vault login verified by the operator. An earlier login attempt with a bitwarden.com
>   cloud account failed as expected — self-hosted instances keep a separate account
>   database.
> - **Email verification:** the instance shows a "verify your email" banner demanding
>   verification to unlock all features — **observed, not blocking**: vault access, CLI
>   login and sync all work unverified. SMTP is not configured; per operator decision,
>   `globalSettings__mail__smtp__*` configuration is **deferred to M2**.
> - **CLI:** Bitwarden CLI 2026.11.2 installed in the devcontainer (`~/.local/bin/bw`);
>   Node does not use the system trust store, so the fleet root was staged from AKV and
>   passed via `NODE_EXTRA_CA_CERTS`. `bw config server https://bitwarden.internal`;
>   login rc=0 (operator-provided synthetic master password, transited chat, not recorded
>   here); `bw sync` → "Syncing complete".
> - **Round-trip passed:** vault listed empty → item `smoke-test` created
>   (id `1d970ada-dce1-48b4-b2de-b52c010d2a42`, synthetic credentials) → read back
>   intact via `bw get item` → present in `bw list items`. Note for future runs:
>   `bw create item` expects **base64-encoded** JSON (`bw encode < file`), plain JSON is
>   rejected with "Error parsing the encoded request data". The synthetic item was left
>   in the vault as evidence; CLI session logged out and temp files removed after.
> - **LAN-only confirmed:** no public DNS record created, no tunnel ingress change —
>   `caddy_public_sites` untouched, only the `caddy_workload_sites` entry was added (§6).

## Verification Checklist

- [x] LXC 217 running with the exact flags of §1; `.217` answers SSH
- [x] `playbook-pwdman.yml` clean; Docker active; UFW active; logs flowing to VictoriaLogs
- [x] `bitwarden-playbook.yml` clean; container running; `:8443` answers TLS; no `:8080` publish
- [x] `https://bitwarden.internal` serves the web vault with a `step-ca` leaf
- [x] Synthetic account login + CLI sync round-trip passed
- [x] **No public DNS record and no tunnel ingress change** — M1 is LAN-only
- [x] No real credential stored anywhere in the instance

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
