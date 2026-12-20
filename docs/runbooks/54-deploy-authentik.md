# Authentik IdP — LXC 250 `auth` on `pve2` (stage 3)

> Deploy the fleet **identity provider** — Authentik as a Docker Compose stack on the
> `auth` guest (LXC 250, `192.168.2.250`) on the `pve2` node — `auth.internal` through
> the `edge` Caddy with a short-lived `step-ca` leaf, **Authentik-local users** as the
> only source, a group-gated OIDC application for `step-ca`, and Netdata first behind
> forward auth. Decision: [ADR 44](../decisions/44-authentik-identity-provider.md)
> (amended 2026-12-19 and 2026-12-20); withdrawal context: [ADR 55](../decisions/55-withdraw-freeipa-domain.md).
>
> ⚠ **Scope.** Stage 3 of [plan 01](../plans/01-identity-and-access-stack.md) — tracked in
> [#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) (rescoped successor of
> #165, closed as not-planned 2026-12-20). Stage 4 (#166, human SSH certificates) consumes
> the OIDC application this runbook delivers (§8). The MIT KDC is stage 6 (ADR 56) — out
> of scope here.
>
> ⚠ **Status: executing — §1–§8 done (2026-12-20), §9–§10 pending.** Each executed § carries an
> **Execution record** blockquote; the rest remain procedures to run. **Live execution runs
> step-by-step with operator confirmation** (the runbook 52 pattern): §1–§2 are manual
> on the `pve2` host (`ssh fleetadm@192.168.2.202`); §3–§5, §10 are Ansible from a LAN
> workstation with the fleet key loaded; §6–§9 touch the live `edge`/Authentik and each
> destructive or gating step (first forward-auth target, management-plane gating) needs
> explicit confirmation before it runs.

## Why

Every LAN service repeats its own authentication work and only some have any at all —
Netdata has **no login**, VictoriaLogs has basic auth, Proxmox uses a local PAM realm.
MFA exists nowhere, and nobody can answer *"who logged in from where"* across the fleet.
Authentik is the fleet IdP ([ADR 44](../decisions/44-authentik-identity-provider.md)) and
the **only** way a human obtains an SSH user certificate from `step-ca` ([ADR 41](../decisions/41-ssh-certificates-step-ca.md),
stage 4 / #166). FreeIPA as the user source was withdrawn ([ADR 55](../decisions/55-withdraw-freeipa-domain.md));
[ADR 44's 2026-12-19 amendment](../decisions/44-authentik-identity-provider.md) makes
**Authentik-local users** the only source, with PostgreSQL as the primary identity store.

## What changes

- **LXC 250 `auth`** on `pve2` — unprivileged, Debian 13, `nesting=1,keyctl=1,fuse=1`,
  2 vCPU / 3 GiB / 20 GiB rootfs on `local-lvm`, static `192.168.2.250`, `onboot 1`.
  The CTID/address slot is the one freed by [runbook 52](52-retire-freeipa-domain.md)
  (VM 250 destroyed), inside the `25x` block ([ADR 31](../decisions/31-static-address-scheme.md)).
- **`fleetadm`** (key-only SSH, NOPASSWD sudo) + Ansible enrollment — `playbook-auth.yml`
  (`common` → `ca_trust` → `security` → `docker_host` → `fluentbit`), ADR 57 patch class.
- **Authentik** as a Compose stack in `/opt/authentik` — server + worker + PostgreSQL,
  **no Redis** (removed upstream in 2025.10), image tags pinned in the role defaults,
  container memory limits against the 8 GiB `pve2` budget, secrets from Key Vault only.
- **`auth.internal`** on the `edge` Caddy (`caddy_sites` entry, upstream
  `https://192.168.2.250:9443`, `tls_skip_verify`) with a short-lived `step-ca` leaf —
  the Technitium `*.internal` wildcard already points at `edge`, so **no DNS change**.
  The `edge` → `pve2` hop stays TLS ([ADR 34](../decisions/34-lan-tls-only.md) /
  ADR 44 item 9). Embedded proxy outpost.
- **Local identity** — operator user + `homelab-ssh` group + MFA enrolment created
  locally; `akadmin` stays break-glass in Key Vault; configuration as **blueprints in
  Git** (`ansible/workloads/authentik/blueprints/`, ADR 44 item 11).
- **OIDC application for `step-ca`** bound to the `homelab-ssh` group — the gate lives
  in Authentik because step-ca has no per-provisioner policy (stage 4 prerequisite).
- **First protected services** — Netdata behind forward auth, then Grafana (native
  OIDC); management planes only behind a rehearsed break-glass path (ADR 44 item 6 as
  corrected 2026-11-28). Authentik itself is never behind `forward_auth` (login loop).
- **Backup pair** — PostgreSQL dump **and** `AUTHENTIK_SECRET_KEY` together, interim
  target **restic → Backblaze B2** ([ADR 49](../decisions/49-backup-3-2-1-strategy.md) /
  [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md)) until the TrueNAS target
  exists (ADR 44 amendment 2026-12-20), restore rehearsed, rebuild gate proven.

## Prerequisites

- [ ] Phase 0 complete — runbook 52 executed and merged; VM 250 destroyed, `.250` free
      ([#224](https://github.com/jaroslaw-bagnicki/Homelab/pull/224)).
- [ ] `pve2` base-provisioned — Proxmox VE + `fleetadm` ([runbook 42](42-pve2-proxmox-node.md)).
- [ ] A Debian 13 LXC template available on `pve2` (`pveam`).
- [ ] Ansible collections installed (`ansible-galaxy collection install -r ansible/requirements.yml`).
- [ ] Azure Key Vault `homelab-bysxdb-kv` reachable from the controller; `Az` module signed in.
- [ ] Controller Python packages for the Key Vault lookup — `azure-identity`,
      `azure-keyvault-secrets`; `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`,
      `AZURE_TENANT_ID` exported on the controller.
- [ ] An SSH identity loaded in `ssh-agent` (`ssh-add -l` is not empty).
- [ ] The PR carrying these artifacts is merged (CR) — **run only after CR**.

---

## 1. Create LXC 250 on `pve2`

On the `pve2` host (`ssh fleetadm@192.168.2.202`, then `sudo -i`):

```sh
# template — pick the current Debian build, don't hardcode a point release
pveam update
pveam available --section system | grep debian-13
pveam download local <debian-13-template-from-the-line-above>
pveam list local

pct create 250 local:vztmpl/<template> \
  --hostname auth --unprivileged 1 --features nesting=1,keyctl=1,fuse=1 \
  --cores 2 --memory 3072 --swap 2048 \
  --rootfs local-lvm:20 \
  --net0 name=eth0,bridge=vmbr0,ip=192.168.2.250/24,gw=192.168.2.1 \
  --onboot 1
```

- **`--features nesting=1,keyctl=1,fuse=1`** — `nesting` lets Docker/systemd run in the
  unprivileged container, `keyctl` covers the Docker-in-LXC keyring operations
  ([#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) M1), `fuse` provides
  the fuse-overlayfs fallback (runbook 33 §1 pattern).
- **CTID 250 / `.250` reused** — the slot freed by runbook 52 (VM 250 `ipa` destroyed);
  confirm `pct list` / `qm list` show no 250 before creating.
- **`--rootfs local-lvm:20`** — `pve2` is ext4/LVM-thin ([runbook 42](42-pve2-proxmox-node.md));
  the zfspool migration (#191) will move the guest later like any other.
- **DNS is not passed here** — `playbook-pve2.yml` pins `pve2` at the fleet resolver
  (`192.168.2.240`, `search internal`) and PVE writes that into every container on
  start, so `auth` inherits it (runbook 33 §1 pattern).
- Proxmox network **Firewall** stays `0` — the LAN boundary is the in-container UFW (§3).

> **Execution record — 2026-12-20** · operator-confirmed, executed on `pve2` over SSH
> (`fleetadm@192.168.2.202`, fresh step-ca `agent-ai` certificate — not the break-glass fleet key):
>
> - Pre-flight detection: `pct list` / `qm list` on `pve2` **empty**, no `250.conf` in `lxc/`
>   or `qemu-server/` — slot 250 / `.250` free; template `debian-13-standard_13.6-1_amd64.tar.zst`
>   already in `local:vztmpl`; `local-lvm` 56.9 GB free. `playbook-auth.yml --syntax-check`
>   passed on the controller first.
> - `pct create 250 …` + `pct start 250` → `status: running`; `pct config 250` matches the
>   flags above exactly; `systemctl --failed` inside is empty; SSH banner answers on
>   `192.168.2.250:22`.
> - Controller housekeeping: stale `known_hosts` pin for `.250` (left by the destroyed
>   VM 250 `ipa`) removed.
>
> **Next:** §2 (`fleetadm` bootstrap) awaits operator confirmation.

**Verify:** `pct status 250` → running; `pct config 250` shows the flags above;
`systemctl --failed` inside is empty; `192.168.2.250:22` reachable from the controller.

## 2. `fleetadm` bootstrap

Mirrors [runbook 33 §2](33-deploy-victorialogs.md#2-fleetadm-bootstrap-unblock-ansible).
From the `pve2` host (fleet public key at `ansible/roles/common/files/ssh/fleetadm.pub`):

```sh
pct exec 250 -- bash -lc '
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

**Verify from the control node:** `ssh fleetadm@192.168.2.250 'sudo -n whoami'` → `root`.

> **Execution record — 2026-12-20** · operator-confirmed, executed via `pct exec 250` from
> `pve2`. First login used the break-glass fleet key (1 h lifetime, operator-approved — the
> guest has no CA trust until §3 configures it):
>
> - `sudo 1.9.16p2-3+deb13u5` installed; `fleetadm` uid=1000, groups `fleetadm,sudo`
> - `/etc/sudoers.d/fleetadm` mode `440`; `visudo -cf` → parsed OK
> - `authorized_keys` mode `0600`, owned `fleetadm:fleetadm`, fleet key installed; password
>   locked (`passwd -S` → `L`) — key-only
> - `ssh fleetadm@192.168.2.250 'sudo -n whoami'` (BatchMode, no password fallback) → **`root`**
>
> **Next:** §3 (Ansible base provision) — run inside the fleet key's 1 h window; once §3
> configures CA trust, drop the key and return to certificates.

## 3. Ansible base provision

The guest is enrolled in `ansible/inventory.ini` (`[proxmox_guests]`, host `auth`) and
base-provisioned by `ansible/playbooks/playbook-auth.yml`. From the repo root on a LAN
workstation:

```powershell
ansible-playbook ansible/playbooks/playbook-auth.yml --diff
```

- **`common`** — hostname `auth`, `Etc/UTC`, NTP, fleet key on `fleetadm`.
- **`ca_trust`** — the fleet root, so the guest trusts the `step-ca` leaf chain.
- **`security`** — UFW default-deny with SSH `22` from `192.168.2.0/24`
  (`host_vars/auth.yml`); fail2ban + sshd hardening. Note: the Compose `9443` publish
  bypasses in-LXC UFW (Docker DNAT, runbook 33 §5 finding) — acceptable because the
  listener is TLS (ADR 34); see `host_vars/auth.yml` for the host-networking follow-up.
- **`docker_host`** — Docker Engine from Docker's official repository (distro-aware).
- **`fluentbit`** — journald + the Authentik containers' JSON stdout → VictoriaLogs
  ([ADR 36](../decisions/36-log-collector-fluentbit.md)).

> **Execution record — 2026-12-20** · operator-confirmed. First run failed at
> `security : Sign the host public key on the controller` — the live CA's SSH host policy
> was stale (allow-list predated `auth`/`.250`, still carried the retired `ipa`), so step-ca
> refused `dns name "auth" not allowed`. Fix (commit `0d0ea57`): pinned `step_ca_ssh_hosts`
> in `ansible/host_vars/ca.yml` to `groups['physical'] + groups['proxmox_guests']` (excludes
> the REST-managed `router`), re-ran the step-ca workload — policy now lists `auth` +
> `192.168.2.250`, one brief step-ca restart — then re-ran this playbook.
>
> - Final run: `ok=96 changed=28 failed=0` (first run `ok=68 changed=30 failed=1`)
> - UFW active, default-deny incoming, `22/tcp` ALLOW from `192.168.2.0/24`
> - Docker 29.10.2 active; host certificate installed; sshd `passwordauthentication no`,
>   `TrustedUserCAKeys` + `AuthorizedPrincipalsFile` configured
> - fluent-bit active, shipping to VictoriaLogs (`192.168.2.214:9428`, HTTP 200)
> - Identity returned to the step-ca `agent-ai` certificate — break-glass fleet key dropped;
>   `ssh fleetadm@192.168.2.250 'sudo -n whoami'` → `root` over the certificate
>
> **Next:** §4 (Key Vault secrets) awaits operator confirmation.

**Verify:** `PLAY RECAP` failed=0; `ufw status verbose` inside shows `22` ALLOW from the
LAN; `docker --version` answers; Authentik container logs appear in VictoriaLogs once §5 runs.

## 4. Secrets in Key Vault

Three secrets, generated on a workstation and written to `homelab-bysxdb-kv` — values
never printed, never in the repo ([ADR 16](../decisions/16-agent-identity-pattern.md) pattern):

```powershell
# run on a workstation with Az PowerShell signed in; generate locally with a CSPRNG
# (pattern mirrors scripts/New-HomelabVictoriaLogsPassword.ps1) — values never printed
$alphabet = -join ([char[]](48..57) + [char[]](65..90) + [char[]](97..122))
function New-HomelabSecret([int]$length) {
  -join (1..$length | ForEach-Object { $alphabet[[Security.Cryptography.RandomNumberGenerator]::GetInt32(0, $alphabet.Length)] })
}

$secretKey = New-HomelabSecret 48
Set-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name authentik-secret-key `
  -SecretValue (ConvertTo-SecureString $secretKey -AsPlainText -Force)

$pgPassword = New-HomelabSecret 32
Set-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name authentik-postgres-password `
  -SecretValue (ConvertTo-SecureString $pgPassword -AsPlainText -Force)

$bootstrapToken = New-HomelabSecret 48
Set-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name authentik-bootstrap-token `
  -SecretValue (ConvertTo-SecureString $bootstrapToken -AsPlainText -Force)

Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name authentik-secret-key | Select-Object Name, Enabled, Created
# → names present, Enabled: True — values never displayed
```

**Verify:** all three secrets exist and are `Enabled`; the role's §5 run fetches them
without printing (`no_log`).

> **Execution record — 2026-12-20** · operator-confirmed, generated on the controller with
> a CSPRNG (the pattern above) and written to `homelab-bysxdb-kv`; a pre-check refused to
> overwrite anything already present:
>
> - `authentik-secret-key` (48), `authentik-postgres-password` (32),
>   `authentik-bootstrap-token` (48) — all `Enabled=True`, created 2026-12-20 15:18 UTC
> - Values never printed; metadata only verified
>
> **Next:** §5 (deploy the stack) — the workload role fetches all three with `no_log`.

**Rotation is per-secret — never blanket** (the three values have different lifecycles):
- **`authentik-secret-key`** — rotating it makes existing encrypted fields and MFA enrolments
  **unreadable**; rotate only as part of a restore from the backup pair (§10), never in place
  on a live stack.
- **`authentik-postgres-password`** — editing the env file does **not** change an
  already-initialized PostgreSQL role: rotation requires `ALTER ROLE authentik WITH PASSWORD ...`
  inside the database **and** the Key Vault + env update, then re-run §5.
- **`authentik-bootstrap-token`** — first-startup-only by design; after initialization it is
  not a rotation path. Break-glass access is the `akadmin` credential (§7); recovery is the
  backup pair (§10).

## 5. Deploy the stack

```powershell
ansible-playbook ansible/workloads/authentik/authentik-playbook.yml --diff
```

The workload role (`ansible/workloads/authentik/`) fetches the three secrets from Key
Vault on the controller, writes the root-only `authentik.env` (mode `0600`), templates
the Compose file, copies `blueprints/` into the guest, and brings the stack up via
`docker_compose_v2` (the Docker CLI path — no Python SDK on the guest, runbook 33 §5
finding). **Execution 2026-12-20:** the image pin was bumped `2025.10.1` → `2026.11.1`
before the first deploy (2025.10 left security support 2026-02-24); the bump added
`AUTHENTIK_WEB__BASE_URL` (required since 2026.11 — automated installs fail without it)
and dropped the `/geoip` mount (the image now bundles DB-IP databases). `TRUSTED_PROXY_CIDRS`
is deliberately unset — the default list already covers the edge. Remaining
verify-at-execution: env flag names, health paths, blueprint schema (workload README).

> **Execution record — 2026-12-20** · operator-confirmed. First deploy crash-looped:
> mounting the host blueprints dir over the whole `/blueprints` shadowed the image's
> `system/bootstrap.yaml` (applied when `AUTHENTIK_BOOTSTRAP_TOKEN` is set) →
> `BlueprintRetrievalFailed`, gunicorn worker exit 3. Fixes (commits `5b6f0f4`, `382b2be`):
> blueprints mounted at `/blueprints/custom`; `authentik-secret-key` rotated to 64 chars
> (Django W009 minimum is 50; the stack had never been healthy, nothing encrypted yet).
>
> - Runs: `ok=9 changed=6 failed=0`, then idempotent re-run `ok=8 changed=2 failed=0` —
>   server `StartedAt` unchanged (containers unrecreated; `changed` from `pull: always`
>   by design)
> - All three containers healthy; `/-/health/live/` + `/-/health/ready/` → 200 (paths
>   valid on 2026.11.1); `/` → 302 to the login flow
> - Plaintext 9000 refused from the LAN; 9443 answers 302 over TLS
> - No printed akadmin password on 2026.11.1 — the §4 bootstrap-token API flow is the
>   first-login path (§7); blueprint discovery running, no errors, W009 gone
>
> **Next:** §6 (name + TLS on `edge`) awaits operator confirmation.

**Verify:**

```sh
ssh fleetadm@192.168.2.250 'cd /opt/authentik && sudo docker compose ps'
# → authentik-server, authentik-worker, authentik-postgresql all Up; postgres (healthy)

# health endpoints (⚠ verify paths against the pinned release)
curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:9443/-/health/live/    # run inside the guest
curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:9443/-/health/ready/

# plaintext 9000 is loopback-only — from the LAN it must NOT answer:
curl -s --connect-timeout 5 -o /dev/null -w '%{http_code}\n' http://192.168.2.250:9000/   # → timeout/refused

# idempotency — second run leaves containers unrecreated; the deploy task reports
# `changed` by design (pull: always re-checks the pinned tag — workload README)
```

## 6. Name + TLS on `edge`

The `auth.internal` site is already declared in this PR (`caddy_sites` in
`ansible/roles/caddy/defaults/main.yml`, upstream `https://192.168.2.250:9443`,
`tls_skip_verify` — Authentik serves its own certificate on :9443). The Technitium
`*.internal` wildcard already points at `edge` — **no DNS change**. Apply and verify:

```powershell
ansible-playbook ansible/playbooks/playbook-caddy.yml --diff   # targets edge
```

```sh
# the leaf is served and chains to the fleet root
curl -s -o /dev/null -w '%{http_code}\n' https://auth.internal/          # → 200/302 to /if/admin/
curl -sv https://auth.internal/ 2>&1 | grep -E 'issuer|subject'          # → fleet intermediate

# WebAuthn prerequisite — the fleet root must be trusted on the workstation AND phone
# (runbook 39); passkeys refuse bare IPs and plain HTTP.
```

> **Execution record — 2026-12-20** · operator-confirmed. `playbook-caddy.yml` on `edge`:
> `ok=17 changed=3 failed=0` (Caddyfile + CA monitor script deployed).
>
> - `https://auth.internal/` → **302** to `/flows/-/default/authentication/?next=/`
>   (the Authentik login flow — the edge → `auth:9443` TLS hop works end-to-end)
> - Leaf issuer: **CN=Homelab Intermediate CA** (fleet step-ca chain, as designed)
> - WebAuthn prerequisite still open: the fleet root must be trusted on the operator's
>   workstation AND phone (runbook 39) before passkey enrolment in §7
>
> **Next:** §7 (local identity + MFA) awaits operator confirmation.

**Never put Authentik itself behind `forward_auth`** — a login page behind its own auth
check loops. The outpost hop (`edge` → `pve2`) is TLS per ADR 44 item 9; if the embedded
outpost's HTTPS listener proves unusable, the fallback is an external proxy outpost on
`edge` and earns an ADR 34 exception row — never a plaintext path.

## 7. Local identity + MFA — done 2026-12-20

Authentik-local users are the only source (ADR 44 amendment 2026-12-19) — no LDAPS bind,
no directory sync. **First login:** on first start Authentik prints a one-time initial `akadmin`
password in the server container logs (`ssh fleetadm@192.168.2.250 'sudo docker compose -f
/opt/authentik/docker-compose.yml logs server'` — ⚠ verify the exact log line against the
pinned release) — use it to log in at `https://auth.internal`, then **store the break-glass
password in Key Vault as `authentik-akadmin-password`**. (The §4 bootstrap token is an API
token, not a UI password; it can alternatively create the admin via the API — verify that flow
against the pinned release.) Then:

1. Apply the groups blueprint (`ansible/workloads/authentik/blueprints/00-groups.yml`)
   via the Authentik API/CLI against the pinned release — **validate the blueprint
   schema at execution** (it drifts between releases).
2. Create the **operator user** (`jarek`) locally; add it to **`homelab-ssh`** (the group
   that gates the step-ca OIDC application in §8) and to the admin group of your choice.
3. **Enrol MFA on the uTrust FIDO2 NFC+ token** — **WebAuthn (FIDO2/passkey), not TOTP.**
   The earlier requirement was a *fresh TOTP seed* because the FreeIPA OTP hex is
   compromised in git history (runbook 51/52); enrolling the token as a WebAuthn
   authenticator avoids that entirely — **no seed is created or stored anywhere**, the
   credential is generated on-device and never leaves it. (A TOTP slot would reintroduce
   the compromised-OTP lineage for no benefit; FIDO2 also gives phishing resistance.)
4. Keep **`akadmin` as break-glass** — credential in Key Vault (`authentik-akadmin-password`,
   stored above), documented and tested before any service is gated (ADR 44 item 6).
5. Declare further providers/flows/apps as **blueprints in Git**
   (`ansible/workloads/authentik/blueprints/`) — the UI is for exploring, the repository
   is the source (ADR 44 item 11).

> **Execution record — 2026-12-20 (steps 1–3 of 5)** · operator-confirmed, API-driven
> with the §4 bootstrap token (staged on tmpfs, shredded after; values never printed):
>
> - **First-login path verified on 2026.11.1:** no printed akadmin password exists on
>   this release; the one-time `/if/flow/initial-setup/` flow is live (200) and the
>   bootstrap token authenticates to the API. Chosen path: set the akadmin password via
>   `POST /api/v3/core/users/4/set_password/` (204) — generated and stored in KV as
>   `authentik-akadmin-password` **before** the API call.
> - **Blueprint applied explicitly** (auto-discovery did not pick up
>   `/blueprints/custom/`): schema validated on 2026.11.1 via
>   `POST /api/v3/managed/blueprints/validate/` (no drift), then imported via
>   `POST /api/v3/managed/blueprints/import/` — exactly one `homelab-ssh` group exists.
> - **Operator user `jarek` created** (pk 5) with a generated initial password stored in
>   KV as `authentik-jarek-initial-password` (addition beyond the authored runbook —
>   rotate at first login) and membership in `homelab-ssh`. **Admin group (operator
>   choice): added to `authentik Admins`** via API PATCH (200) — the 2026.2.7+ superuser
>   permission gate did not block the bootstrap token; effective superuser comes via the
>   group.
>
> **Execution record — 2026-12-20 (step 3 — MFA enrolled)** · operator confirmed the
> browser prompt; enrolment driven through the UI at `https://auth.internal/if/user/settings/credentials`
> → **MFA Devices → Enroll → WebAuthn device** (the `default-authenticator-webauthn-setup`
> flow), token attached and touched when prompted.
>
> - Device **`uTrust FIDO2 Security Key`** created, `type: WebAuthn Device`,
>   `confirmed: true`, no MFA devices existed before — this is the first.
> - **AAGUID `73402251-f2a8-4f03-873e-3cb6db604b03`** matches the uTrust FIDO2 family value
>   from [research 54 §3](../research/54-utrust-fido2-nfc-piv-root-diagnostic.md) — so this is
>   genuinely the hardware token, **not** Windows Hello / platform authenticator.
> - WebAuthn stage `default-authenticator-webauthn-setup` defaults confirmed on 2026.11.1:
>   `user_verification: preferred`, `resident_key_requirement: preferred`.
> - Token's FIDO2 PIN is set (from the earlier diagnostic); enrolment needs touch, not PIN.
> - **The token was exercised on the very next login** — device `last_used`
>   `2026-12-20T16:11:00Z`, matching jarek's `last_login` `16:11:00.617Z` — so the MFA stage
>   did prompt and the credential works end-to-end, not just at enrolment.
> - Device ownership verified: the WebAuthn device belongs to user **pk 5 (`jarek`)**;
>   **`akadmin` (pk 4) has no device** — relevant to the break-glass constraint below.
>
> **Execution record — 2026-12-20 (step 4 — `akadmin` break-glass verified)** · operator
> confirmed: logged in as **`akadmin`** at `https://auth.internal` with the KV-held
> password, **no MFA prompt** (the account owns no device — consistent with the stage's
> `skip`), and reached `/if/user/settings/sessions`.
>
> - Session shown: source `192.168.2.227`, Chrome on Windows, 24 h expiry — a normal
>   browser session, so the password alone is genuinely sufficient today.
> - ⚠ **`akadmin` still carries the placeholder email `root@example.com`** — the
>   `Set-AzKeyVaultSecret … akadmin` provisioning left the default. Cosmetic, but it is
>   the account that appears in every audit trail and consent screen, so set it to a real
>   address when convenient.
> - ⚠ **What this does *not* prove:** `akadmin` lives only inside Authentik. If the
>   `auth` guest or its PostgreSQL is down, this credential is unreachable — an
>   IdP-independent path (Proxmox PAM via `fleetadm`, or console) is still required and
>   untested ([ADR 44](../decisions/44-authentik-identity-provider.md) item 6).
>
> **§7 closed 2026-12-20:** `akadmin`'s email set to `jarek@bagnicki.net` via API PATCH
> (operator-directed — both accounts now share the operator address for notifications).
> jarek's initial password was rotated by the operator and the stale initial password
> removed from Key Vault (soft-deleted, auto-purges after the 7-day retention).
> MFA enforcement decision recorded in Follow-ups: never block `akadmin`.
>
> ⚠ **Gap found — MFA is not mandatory for group members.** Verified on the live instance
> (2026-12-20) with the API — note the correction to the first reading of this stage:
>
> - The MFA stage (`20460f26…`) at order 30 of `default-authentication-flow` carries
>   **one** policy binding, `default-authentication-flow-authenticator-validate-stage`
>   (`e221cf2a…`, order 10, `negate: false`). Its expression **evaluates to `true`** for
>   every normal password login, so the stage always runs — it exists only to *skip* MFA
>   for passwordless WebAuthn (`auth_webauthn_pwl`) logins. There is **no** group scoping
>   on it. (My earlier note said "no policy bindings" — that was a query error, not a fact.)
> - The real gap is `not_configured_action: skip`: the stage runs, finds no device, and
>   **waved the user through anyway**. A `homelab-ssh` member who never enrols gets an
>   SSH certificate on password alone.
>
> **What the settings mean** (`not_configured_action` on the Authenticator Validation Stage):
> - `skip` (current) — no device enrolled → log in with password only.
> - `configure` — no device enrolled → force an enrolment flow, then log in.
> - `deny` — no device enrolled → **refuse login outright**.
>
> **Break-glass impact — the decisive constraint.** `akadmin` (pk 4) has **no MFA device**
> (only jarek owns the token; the device's `user` is pk 5). So a global `deny` would lock
> `akadmin` out — exactly the account that must survive when everything else breaks. It is
> pinned at **user-level permission** — `is_superuser: true` and membership in
> `authentik Admins` — with no passwordless path, so that is a real lockout.
>
> **Recommended shape (deferred, not applied):** prefer per-stage scoping over a
> custom flow. Add a second policy binding to that stage: a group policy on `homelab-ssh`
> with **`negate: false`** at order 20 — bindings are ANDed with the built-in expression,
> so the stage then applies **only to members**: with `not_configured_action` set to
> `deny` (or `configure`) a member without a device is refused (or forced to enrol),
> while non-members — `akadmin` — keep the password-only break-glass path. Enforce
> strictly only once `akadmin` has a token or a tested break-glass route exists — and
> only after §8 makes the certificate gate real.

**Verify:** login as `jarek` with MFA works end-to-end (proven 2026-12-20 — device
`last_used` matches `last_login`); `akadmin` break-glass login documented and tested.
⚠ MFA enforcement is **deferred** (operator decision 2026-12-20): `not_configured_action:
skip` currently waves through users without a device, so an incognito login without MFA is
**not** refused yet — see the gap analysis above and Follow-ups.

## 8. OIDC application for `step-ca` — done 2026-12-20 (stage 3 exit gate passed)

1. Create an **OAuth2/OIDC provider + application** in Authentik, bound to the
   **`homelab-ssh` group** — non-members cannot complete the flow. The gate lives here
   because self-hosted `step-ca` applies policy only at authority level and has no
   per-provisioner policy.
2. Redirect URI: the `step-ca` OIDC provisioner's callback (see
   `ansible/workloads/step-ca/step_ca/tasks/ssh_ca_provisioners.yml` and #166) — record
   the exact URL here at execution.
3. Publish to Key Vault for the `step_ca` role (#166): discovery URL, client ID, client
   secret — **confirm the exact secret names against the `step_ca` role defaults at
   execution** before writing them (proposed: `authentik-stepca-discovery-url`,
   `authentik-stepca-client-id`, `authentik-stepca-client-secret`).
4. Agree the claim used as the SSH principal (`preferred_username` vs `email`) and
   confirm it matches the `authority.policy.ssh` rule — a mismatch is a silent denial.
5. Declare the provider/application as a blueprint in `blueprints/` (validated at
   execution), so the app is reproducible from Git.

> **Execution note — 2026-12-20 (pre-§8 policy audit, read-only):** the live CA authority
> policy allows user principals **only** `automation` + `agent-ai` and user emails **only**
> `@internal` — but the operator's address is `@bagnicki.net`. An OIDC-issued human
> certificate would be **silently denied** unless §8/stage 4 additively extends the policy
> (human principal + email domain) or maps the SSH principal to `preferred_username` and
> keeps email out of the certificate principals. Machine accounts (`automation`,
> `agent-ai`) are unaffected either way — their JWK provisioner path never touches
> Authentik.

**Verify — the stage 3 exit gate (plan 01):** a user **outside** `homelab-ssh` is
**refused** the OIDC flow (no token `step-ca` will accept); a member completes it.

> **Execution record — 2026-12-20 (§8 applied; refusal and member gates proven)** ·
> operator-confirmed ("go with step 8"), API-driven with the §4 bootstrap token (values
> never printed):
>
> - **Blueprint `01-stepca-oidc.yml` authored with the importer's canonical tags** —
>   `!Find [model, [field, value]]` for managed defaults and `!KeyOf <entry id>` for
>   cross-entry references, verified against the image's own
>   `/blueprints/testing/oidc-conformance.yaml`. Raw UUID/name string references are
>   rejected ("Expected pk value, received str") — the first draft's pinned-pk approach
>   failed validate/import on exactly that. Validated via
>   `POST /api/v3/managed/blueprints/validate/` (all 4 entries, no drift), then imported
>   via `/import/`.
> - **Objects created:** expression policy `stepca-homelab-ssh-members`
>   (`return request.user.groups.filter(name="homelab-ssh").exists()` — the 2026.11
>   relation, per the image's default profile scope mapping; no group-policy model exists
>   after the RBAC rewrite), OAuth2 provider `step-ca` (confidential, `authorization_code`
>   only, **strict redirect `http://127.0.0.1:10000`** — fixed loopback URI because the
>   step CLI binds a random port by default; stage 4 sets the provisioner
>   `listenAddress` to match, openid/profile/email scope mappings, claims in id_token),
>   application `step-ca` (slug `step-ca`), policy binding order 0 `failure_result: false`.
> - **Client secret auto-generated at import** (128 chars), read once via the API and
>   stored in Key Vault — `authentik-stepca-client-secret`, `authentik-stepca-client-id`
>   (`step-ca`), `authentik-stepca-discovery-url` — all `Enabled`, values never printed.
>   Discovery endpoint answers 200 (issuer `https://auth.internal/application/o/step-ca/`).
> - **Refusal gate PROVEN:** drove the flow end-to-end via curl as `akadmin` (non-member,
>   password-only — MFA stage skipped, no device) → the authorize endpoint returned
>   **"Permission denied … Policy binding 'Binding from step-ca SSH certificates #0 to
>   Policy stepca-homelab-ssh-members' returned result 'False'"**; no code issued.
> - **Member gate PROVEN (operator browser test):** `jarek` completed the flow in the
>   browser and landed on `http://127.0.0.1:10000/?code=…&state=gatetest` (connection
>   refused, as expected — nothing listens yet). The single-use code was then exchanged
>   server-side at the token endpoint (HTTP 200, Bearer, 1 h) — the signed `id_token`
>   claims are the authoritative proof: `preferred_username: jarek`,
>   `email: jarek@bagnicki.net`, `groups: ['authentik Admins', 'homelab-ssh']`,
>   `aud: step-ca`. (The browser reused the existing session, so `last_login` did not
>   change — the signed claims, not the login timestamp, prove the member path.) The
>   agreed SSH-principal claim `preferred_username` is present and correct for stage 4.
> - **Stage 3 exit gate PASSED both directions:** non-member refused (no code), member
>   completes (code → token → claims).

## 9. First protected services  ⏸ needs confirmation per service

1. **Netdata first** — it has no login today. Add `forward_auth` to the
   `netdata.internal` Caddy site pointing at the embedded outpost
   (`https://192.168.2.250:9443/outpost.goauthentik.io/auth/caddy` — ⚠ verify the exact
   Caddy snippet against the pinned release's docs at execution), with the authentik
   response headers copied. **Confirm with the operator before gating** — this is the
   first live SSO boundary.
2. **Grafana second** — native OIDC against the same provider (no forward auth stacked
   in front of an app that authenticates itself — ADR 44 item 5).
3. **Management planes** (Proxmox UI, Caddy admin, Portainer) join SSO **only behind a
   rehearsed break-glass path** (ADR 44 item 6 as corrected 2026-11-28): document the
   IdP-independent login first, test it, then gate — each plane is its own confirmation.

**Verify per service:** unauthenticated request to the service URL redirects to
Authentik; after login the service answers; the break-glass path still works with
Authentik stopped.

## 10. Backup pair, restore rehearsal, rebuild gate  ⏸ needs confirmation

The pair is **PostgreSQL dump + `AUTHENTIK_SECRET_KEY`** — MFA secrets and encrypted fields
are unreadable without the key (ADR 44 item 7). Interim target: **restic → Backblaze B2**
(ADR 49/50) until the TrueNAS target exists (ADR 44 amendment 2026-12-20); re-point when it
does. The repository follows ADR 50's shape — `s3:s3.eu-central-003.backblazeb2.com/homelab-restic`
over B2's S3-compatible endpoint (⚠ confirm the exact bucket, region and the Key Vault names of
the S3 credentials and the restic repo key at execution; runbook 07's Azure Blob path is
superseded by ADR 50).

**Backup — from a LAN workstation with restic installed and the B2 S3 credentials in the
environment (`AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` from Key Vault, never printed):**

```sh
export RESTIC_REPOSITORY="s3:s3.eu-central-003.backblazeb2.com/homelab-restic/authentik"
export RESTIC_PASSWORD=<restic repo key from Key Vault>   # ADR 50
restic init                                                # first use only

# 1. dump on the guest, streamed to the controller (no intermediate on the guest)
ssh fleetadm@192.168.2.250 'sudo docker compose -f /opt/authentik/docker-compose.yml exec -T postgresql \
  pg_dump -U authentik authentik' > /secure/tmp/authentik-pg.sql

# 2. place the secret key beside the dump in a root-only temp file (never printed)
umask 077
az keyvault secret show --vault-name homelab-bysxdb-kv --name authentik-secret-key \
  --query value -o tsv > /secure/tmp/authentik-secret-key.txt

# 3. back up the pair, apply retention, then shred the local copies
restic backup /secure/tmp/authentik-pg.sql /secure/tmp/authentik-secret-key.txt \
  --tag authentik --tag identity-pair
restic forget --tag authentik --keep-daily 7 --keep-weekly 4 --prune
shred -u /secure/tmp/authentik-pg.sql /secure/tmp/authentik-secret-key.txt
restic snapshots --tag authentik
```

**Restore rehearsal — the gate:**

```sh
restic restore latest --tag authentik --target /secure/tmp/authentik-restore
ls -l /secure/tmp/authentik-restore          # → authentik-pg.sql + authentik-secret-key.txt

# rebuild gate: stand a throwaway stack from the repo + the restored pair
# (fresh guest or container, /opt/authentik from git, env from the restored secret,
#  postgres seeded with the restored dump), then prove a login works — ADR 44 item 11.
# Record the RTO, then shred the restored secrets:
shred -u /secure/tmp/authentik-restore/authentik-secret-key.txt /secure/tmp/authentik-restore/authentik-pg.sql
```

Re-point the repository to the TrueNAS target when it exists (ADR 44 amendment 2026-12-20).

## Verification Checklist

Executed on: **2026-12-20** (§1–§8 done; §9–§10 pending — run step-by-step
with operator confirmation). Record each `ansible-playbook --diff` summary and result as you go.

- [x] §1 LXC 250 created — unprivileged, `auth`, `192.168.2.250`, `nesting=1,keyctl=1,fuse=1`, `onboot 1` (2026-12-20)
- [x] §2 `fleetadm` key-only SSH works; `sudo -n whoami` → root (2026-12-20)
- [x] §3 `playbook-auth.yml` clean; UFW active; Docker installed; logs flowing (2026-12-20)
- [x] §4 three Key Vault secrets present, values never printed (2026-12-20)
- [x] §5 stack up; health endpoints answer; plaintext 9000 unreachable from the LAN (2026-12-20)
- [x] §5 idempotent re-run (containers unrecreated; `changed` from `pull: always` by design) (2026-12-20)
- [x] §6 `https://auth.internal` serves a fleet-CA leaf (2026-12-20); WebAuthn trust on workstation + phone still operator-side (runbook 39)
- [x] §7 WebAuthn MFA enrolled on the uTrust FIDO2 token (AAGUID verified, no seed created) (2026-12-20)
- [x] §7 operator login with MFA works end-to-end (device `last_used` matches the login); `akadmin` break-glass login verified 2026-12-20
- [x] §7 jarek's initial password rotated (operator-confirmed 2026-12-20; stale copy removed from KV)
- [x] §7 `akadmin` email set to `jarek@bagnicki.net` (2026-12-20) — §7 complete
- [ ] §7 **MFA enforced** — deferred by operator decision (2026-12-20): enforcing MFA must
      never block `akadmin` (owns no device); `not_configured_action` stays `skip` until a
      scoped policy can exempt the break-glass account (§7 gap)
- [x] §8 exit gate passed 2026-12-20 — akadmin (non-member) denied, no code issued;
      jarek (member) received a code, exchanged server-side for an id_token with
      `preferred_username: jarek` + `homelab-ssh` group claim
- [ ] §9 Netdata behind forward auth; break-glass path tested with Authentik stopped
- [ ] §10 backup pair restored in a rehearsal; rebuild gate proven; RTO recorded

## Follow-ups

- **Make MFA mandatory** — not a global `deny`: `akadmin` owns no MFA device, so a global
  deny locks out break-glass. Use a per-stage binding (group policy on `homelab-ssh`,
  `negate: false`, order 20) so the stage applies **only to members**, with
  `not_configured_action: deny` — members without a device are refused, non-members
  (`akadmin`) keep the password-only path — once `akadmin` has a token or a tested
  break-glass route (§7 gap, 2026-12-20). Deliberately deferred until §8 makes the
  certificate gate real. **Operator decision 2026-12-20:** MFA enforcement must never
  block `akadmin` — it stays password-only break-glass until it has its own device or a
  tested IdP-independent route.
- **Stage 4 (#166)** — human SSH certificates consume the §8 OIDC application.
- **Backup re-point** — move the pair from interim B2 to the TrueNAS target when the
  cutover (idea 17 → superseding ADR 29) lands (ADR 44 amendment 2026-12-20).
- **9443 tightening** — if edge-only restriction of the Authentik HTTPS listener is
  wanted, move the stack to host networking and allow 9443 from `192.168.2.240` only
  (`host_vars/auth.yml` note; runbook 33 §5 UFW-bypass finding).
- **Guest monitoring** — Netdata already charts Proxmox guests; add Authentik-specific
  alerts (login latency, outpost health) once M5 lands.
- **ADR 56 status** — still *Proposed* on main; flip to Accepted when the operator
  confirms the direction (independent of this runbook).

## References

- [ADR 44](../decisions/44-authentik-identity-provider.md) — Authentik as the fleet IdP (amended 2026-12-19 local users; 2026-12-20 implementation shape)
- [ADR 55](../decisions/55-withdraw-freeipa-domain.md) · [runbook 52](52-retire-freeipa-domain.md) — the withdrawal that freed the LXC 250 / `.250` slot
- [ADR 40](../decisions/40-internal-dns-proxy-edge.md) · [runbook 37](37-deploy-internal-access-stack.md) — Technitium + edge Caddy + step-ca leaves
- [ADR 34](../decisions/34-lan-tls-only.md) — TLS-only LAN, UFW scope · [ADR 31](../decisions/31-static-address-scheme.md) — `25x` guest block
- [ADR 16](../decisions/16-agent-identity-pattern.md) — Key Vault credential pattern · [ADR 36](../decisions/36-log-collector-fluentbit.md) · [ADR 35](../decisions/35-log-store-victorialogs.md) — logging
- [ADR 49](../decisions/49-backup-3-2-1-strategy.md) · [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md) · [runbook 07](07-restic-backup.md) — interim backup target
- [Runbook 33](33-deploy-victorialogs.md) — the LXC + Compose + AKV + verification pattern this runbook mirrors
- [Runbook 39](39-trust-private-ca.md) — fleet root trust (WebAuthn prerequisite) · [runbook 42](42-pve2-proxmox-node.md) — `pve2` base
- [Issue #226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) (this stage) · [#166](https://github.com/jaroslaw-bagnicki/Homelab/issues/166) (stage 4) · [#165](https://github.com/jaroslaw-bagnicki/Homelab/issues/165) (closed as not-planned, superseded)
- [Plan 01](../plans/01-identity-and-access-stack.md) stage 3 · [ADR 41](../decisions/41-ssh-certificates-step-ca.md) (SSH certificates) · [ADR 57](../decisions/57-os-patching-policy.md) (patch class)
