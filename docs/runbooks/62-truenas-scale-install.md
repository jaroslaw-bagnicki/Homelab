# Beetle M-III NAS — TrueNAS SCALE M1: Initial Install & Base Configuration

> **Implementation runbook for [issue #187 — Replace Beetle NAS OS: OMV to TrueNAS Scale](https://github.com/jaroslaw-bagnicki/Homelab/issues/187)** (milestone M1). Installs TrueNAS SCALE on the SanDisk SSD and brings `nas` (`192.168.2.209`) to integrated fleet state. The hardware picture is [research 32](../research/32-wincor-beetle-m3-hardware-diagnostic.md); the OMV install this replaces is [runbook 32](32-beetle-m3-omv-setup.md) (not rewritten here — separate work); the decision authority is [ADR 62](../decisions/62-truenas-scale-on-beetle.md) (Accepted), informed by [idea 17](../ideas/17-truenas-vs-omv-nas-os.md). Runs at the **direct console** — the Beetle has no out-of-band management.
>
> **Pinned release: TrueNAS SCALE 25.10.10** (operator decision 2026-12-31). All UI paths and API method names below follow the official 25.10 docs (see [References](#references)); the middleware methods are live-verifiable at the console with `midclt call core.get_methods` and in the versioned API docs at `https://api.truenas.com/v25.10/`.
>
> **Scope — M1 only.** No pool, dataset, share, export or identity configuration — all M2 / [#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278). The 2× Seagate stay **disconnected** for the whole of M1.
>
> **Status: ⏸ authored 2026-12-31, NOT executed.** Execute one step at a time under operator supervision, stop-and-prompt after each; every § fills in its **Execution record** blockquote as it runs (the runbook 52/54/61 pattern).

## Goals

- Install **TrueNAS SCALE 25.10.10** on the **SanDisk X600 128 GB SSD** — non-destructive (Seagates disconnected).
- Base configuration: static IP **`192.168.2.209`** ([ADR 31](../decisions/31-static-address-scheme.md)), hostname **`nas`** / FQDN **`nas.internal`** ([ADR 33](../decisions/33-fleet-node-hostnames.md), [ADR 37](../decisions/37-lan-name-space-internal.md)), pending updates applied.
- **ADR 34 gate** ([ADR 34](../decisions/34-lan-tls-only.md)): the UI certificate (IP SAN `192.168.2.209` + DNS SAN `nas.internal`) and the HTTP→HTTPS redirect are in place **before any network login** — no credential ever crosses the LAN in plaintext.
- **API convergence** (§5): DB-tracked state declared in Git and converged via `ansible/workloads/truenas/` — re-runnable to correct drift. Includes the native **UPS secondary** of the `pve1` NUT server ([ADR 39](../decisions/39-nut-host-native.md)).
- **Fleet integration** (§6): step-ca SSH host certificate + fleet user-CA trust, Netdata child → `pve1` parent, Fluent Bit → VictoriaLogs, `nas.internal` direct access.
- **DR baseline** (§7): config backup (with secret seed) stored offline after integration.

## Status

Authored 2026-12-31, before execution — the checklist fills in as the install runs.

- [x] Superseding [ADR 62](../decisions/62-truenas-scale-on-beetle.md) **Accepted** (PR #279 review, 2026-12-31)
- [ ] §1 TrueNAS SCALE 25.10.10 installed on the SanDisk SSD; Seagates untouched
- [ ] §2 UI certificate (IP+DNS SANs) + HTTPS redirect active — set at the console, before any network login
- [ ] §3 Static `192.168.2.209` + hostname `nas`/`nas.internal` set at the console, verified from the LAN
- [ ] §4 First network login over valid HTTPS; pending updates applied; API key created
- [ ] §5 API convergence run clean; immediate re-run performs no PUTs
- [ ] §6 Fleet integration verified (SSH cert login, Netdata child on `pve1`, logs in VictoriaLogs, `nas.internal` answers)
- [ ] §7 Config backup (with secret seed) stored offline, dated
- [ ] No pool/share/export/identity configured (M2 / #278)

---

## Prerequisites

### Access

No out-of-band management — keyboard + monitor on the Beetle for §1–§3; a LAN workstation + the repo controller for §4–§7.

### Hardware state (from research 32 — confirm on the unit)

| Device | Model | Serial | Role |
|---|---|---|---|
| (letter rotates) | SanDisk X600 `SD9SB8W-128G` 128 GB SSD | `191702804011` | **TrueNAS OS target** (SMART PASSED) |
| — | Seagate ST1000VT001-1RE172 1 TB 2.5" | `WDES3KB7` | `md0` member — **stays disconnected in M1** |
| — | Seagate ST1000VT001-1RE172 1 TB 2.5" | `WL10C3NG` | `md0` mirror — **stays disconnected in M1** |
| — | HP ProLiant ML110 G5 | — | powered-off **standby** (OMV retained; Goodram OS SSD pulled — below) |

> **Device letters are a snapshot, not an identity** — they rotate between boots on unchanged hardware ([runbook 32 §5](32-beetle-m3-omv-setup.md#5-create-the-mdadm-raid1-array)); the **serial** is the only stable handle.

- NIC — Intel I219-V `enp0s31f6`, MAC `00:01:2e:8e:14:0d`.
- CPU — Pentium G4400 (2C/2T); RAM — **8 GB DDR4** (one free slot, CHA1) — the 16 GB upgrade is deferred (operator decision 2026-12-31); 8 GB is the documented floor, the install proceeds as-is.
- SATA — **5 ports**: 0 *white* = SanDisk SSD, 1 *blue* / 2 *black* = the Seagates, plus empty **mSATA (3)** and **M.2 (4)**.
- Boot — **`LEGACY`**; Secure Boot absent. Do not change the boot mode. BIOS settings (`Restore AC Power Loss = Last State`, Wake-on-LAN `Enabled`) already set per [runbook 32 §1](32-beetle-m3-omv-setup.md#1-phase-0-close-out--bios-configuration--memtest86); re-apply after any CMOS clear.

### Media & tools

- **TrueNAS SCALE 25.10.10 ISO** — from [truenas.com/download](https://www.truenas.com/download/); **verify the SHA256** against the published value before writing the stick. Do not substitute another train without re-checking legacy-BIOS boot support and the RAM floor.
- **Ventoy USB** — the Kingston DataTraveler 3.0 stick; copy the ISO onto it. LEGACY boot: if the ISO fails under Ventoy's default mode, retry its *normal* (safe) mode, or `dd` a dedicated stick.
- **Controller** — the repo (this branch), `openssl` (alternative cert path, §2), secret-store access (AKV) and the fleet password manager ([runbook 60](60-deploy-bitwarden.md)) for every credential below.

### ML110 standby

Pull the **Goodram SSD** (the ML110's OS drive) before starting — operator prerequisite (2026-12-31). The ML110 stays powered off with its OS disk removed.

> ⚠ **Disconnect the 2 Seagates before the install and leave them disconnected for all of M1.** The install is non-destructive only because the data disks are physically absent. Reconnect them in M2.

---

## 1. Install TrueNAS SCALE on the SanDisk SSD

> ⚠ **Detection before destruction — confirm the target disk by SERIAL.** With the Seagates disconnected, the only disk present must be the SanDisk X600 (serial `191702804011`). If any second disk appears, stop — power off, re-check the cabling.

With **only the SanDisk SSD attached**:

1. Boot the Ventoy stick with the pinned **25.10.10** ISO → the console installer.
2. **Install/Upgrade** → confirm the target is the **SanDisk X600 128 GB** (model + capacity on the disk-selection screen).
3. Set the **root password** when prompted — record it in the fleet password manager ([runbook 60](60-deploy-bitwarden.md)); never commit it.
4. Install in the board's **`LEGACY`** boot mode; do not change the board's boot-mode setting.
5. On completion the machine reboots — **remove the USB stick**.
6. The **console setup menu** appears and shows the DHCP-assigned address. Note it — **do not log in over the network yet**: §2 puts the TLS certificate in place first ([ADR 34](../decisions/34-lan-tls-only.md)).

**Verify:** the console menu shows a lease; the Seagates are still disconnected (power off, visual check, power on).

> **Execution record — §1** · _date · operator · evidence (installer screens, disk confirmed by serial)_

## 2. Console-local bootstrap — the TLS gate

> ⚠ **[ADR 34](../decisions/34-lan-tls-only.md): no credential crosses the LAN in plaintext, and no network login happens before this section completes.** The certificate is generated on the controller and imported at the console via `midclt` (which talks to the middleware locally over its unix socket) — nothing touches the network. Note: 25.10 (Goldeye) **removed the internal CA** — self-signed certificates can no longer be created on the appliance; they are generated externally and imported (`CERTIFICATE_CREATE_IMPORTED`, per the 25.10 API docs).

1. **Generate the certificate on the controller** — CN `nas.internal`, SANs covering both access names (an IP address must be an `iPAddress` SAN — a DNS SAN alone does **not** cover `https://192.168.2.209`):
   ```sh
   openssl req -x509 -newkey rsa:4096 -nodes -keyout nas-ui.key -out nas-ui.crt -days 825 -subj '/CN=nas.internal' -addext 'subjectAltName=IP:192.168.2.209,DNS:nas.internal'
   ```
2. **Import it at the console** — console setup menu → **Open Shell**; paste both PEM files (console-local, nothing crosses the network), import, then shred the copies:
   ```sh
   cat > /tmp/nas-ui.crt <<'EOF'
   -----BEGIN CERTIFICATE-----
   <paste nas-ui.crt content>
   -----END CERTIFICATE-----
   EOF
   cat > /tmp/nas-ui.key <<'EOF'
   -----BEGIN PRIVATE KEY-----
   <paste nas-ui.key content>
   -----END PRIVATE KEY-----
   EOF
   python3 -c 'import json; print(json.dumps({"create_type": "CERTIFICATE_CREATE_IMPORTED", "name": "nas-ui", "certificate": open("/tmp/nas-ui.crt").read(), "privatekey": open("/tmp/nas-ui.key").read()}))' | midclt call certificate.create -
   shred -u /tmp/nas-ui.crt /tmp/nas-ui.key
   ```
3. **Read back the new certificate's id:**
   ```sh
   midclt call certificate.query '[["name", "=", "nas-ui"]]'
   ```
4. **Activate it for the UI and force the HTTP→HTTPS redirect:**
   ```sh
   midclt call system.general.update '{"ui_certificate": <id>, "ui_httpsredirect": true}'
   ```
5. **Confirm the change inside the rollback window** — unconfirmed UI changes revert automatically:
   ```sh
   midclt call system.general.checkin
   ```
   The UI service restarts; the console shell is unaffected.

**Verify:**
```sh
midclt call system.general.config                                  # ui_httpsredirect: true, ui_certificate: <id>
midclt call certificate.query '[["name", "=", "nas-ui"]]'          # SANs list 192.168.2.209 + nas.internal
```

> **If a method name or field differs on the pinned build** — the shell returns the error immediately and nothing has touched the network. List the live methods with `midclt call core.get_methods` and check field shapes in the versioned API docs (`https://api.truenas.com/v25.10/`); record any deviation in the execution record.

> **Re-issue after expiry:** the §5 workload opt-in `truenas_manage_ui_certificate` automates import + activation from the controller files — deliberate replacement only (it fails loud on content mismatch rather than silently swapping a certificate).

> **Execution record — §2** · _date · operator · evidence (midclt output)_

## 3. Console network — static IP, hostname, DNS

Still at the console setup menu (no network login yet):

1. **Option 1 — Configure Network Interfaces** → select the LAN interface (Intel I219-V, MAC `00:01:2e:8e:14:0d`) → set **static `192.168.2.209/24`** (remove the DHCP address).
2. **Option 2 — Configure general network settings** → **IPv4 gateway `192.168.2.1`**, **hostname `nas`**, **domain `internal`** (FQDN `nas.internal` — [ADR 37](../decisions/37-lan-name-space-internal.md)), **DNS `192.168.2.240`** (the fleet resolver on `edge` — [ADR 40](../decisions/40-internal-dns-proxy-edge.md)).

**Verify from a LAN workstation** (still no login):
```sh
ping 192.168.2.209
nslookup nas.internal    # the Technitium A record from the OMV era already points at .209 — confirm it still does
```

> **Execution record — §3** · _date · operator · evidence (ping/nslookup output)_

## 4. First network login, updates, API key

1. **First network login** — browse to **`https://192.168.2.209`**. The §2 certificate is valid for this address (IP SAN present); the issuer warning is expected (self-signed — the fleet-facing `step-ca` leaf comes with the edge re-point, #278). Log in as **root** with the §1 install password. Never over `http://` — the §2 redirect should already force HTTPS.
2. **Apply pending updates** — **System → Update** → **Download Updates** / **Apply Pending Update**. When prompted, **save the configuration with the secret seed included** (this first file is the pre-integration baseline; §7 takes the post-integration one). The appliance reboots — reconnect at `https://192.168.2.209`.
3. **Create a temporary bootstrap API key** — top toolbar **Settings → My API Keys → Add** (name it `bootstrap-m1`; you are logged in as root, so this key is root-scoped). Store it in the secret store of record **marked temporary** — it exists only to run §5 once and is revoked there. TrueNAS API keys are user-linked: the steady-state key must belong to `netadmin`, keeping root break-glass with no stored credential (PR #279 review round 3).

**Verify:** the update screen reports no pending updates; the browser shows the §2 certificate (IP SAN `192.168.2.209`) on every UI page; `http://192.168.2.209` redirects to HTTPS and serves no plaintext content.

> **Execution record — §4** · _date · operator · evidence (update result, certificate inspection)_

## 5. API convergence — DB-tracked state via `ansible/workloads/truenas`

> **Writer rule (binding for this runbook):** state the middleware tracks in its DB is written **only through the middleware API** — `midclt` at the console (§2) before the first network login, the **§5 workload** after it. The UI is for reading, verifying, and the few things the workload deliberately does not automate (updates, API key creation, config download). Manual UI edits to workload-managed keys are drift: re-running §5 reverts them. File-level fleet integration (§6) sits outside middleware tracking — accepted risk, re-verified after every update.

From the **controller**, repo root:

1. **Re-enroll `nas` under a dedicated `[truenas]` inventory group** — **not** `[physical]`: the base-role playbooks target `all`/`physical` (`playbook-ca-trust.yml`, `playbook-security.yml`, `playbook-netdata.yml`) and would SSH to the appliance and apply Debian roles it must never receive. This PR already excludes `!truenas` from the `all`-targeting playbooks. Add to `ansible/inventory.ini` (uncomment the prepared block):
   ```ini
   [truenas]
   nas ansible_host=192.168.2.209 ansible_user=fleetadm
   ```
   The step-ca host allow-list picks the group up automatically (`host_vars/ca.yml`: `step_ca_ssh_hosts` includes `groups.get('truenas', [])`).
2. **Inject secrets and run:**
   ```powershell
   $env:TRUENAS_API_KEY = "<bootstrap key from §4 — temporary, root-scoped>"
   $env:TRUENAS_ADMIN_PASSWORD = "<only needed on first create>"
   $env:TRUENAS_UPS_MONITOR_USER = "<upsmon monitor account — runbook 30>"
   $env:TRUENAS_UPS_MONITOR_PASSWORD = "<from the secret store of record>"
   ansible-playbook ansible/workloads/truenas/truenas-playbook.yml --diff
   ```
3. **What the run converges** (desired state declared in `truenas/defaults/main.yml`): hostname `nas`, domain `internal`, gateway `192.168.2.1`, timezone `Etc/UTC`; the admin user **`netadmin`** (create-if-missing, password `no_log`); the **SSH service** enabled + started; the **UPS secondary** of the `pve1` NUT server (mode slave, identifier `ups`, remote host `192.168.2.201`, port `3493`, monitor credentials from the secret store — [ADR 39](../decisions/39-nut-host-native.md), [runbook 30](30-deploy-nut-clients.md) pattern); a read-back report as evidence.
4. **Opt-in flags** (default off — verify payload shapes against the live `/api/docs` before enabling): static interface IP (`truenas_manage_interface`), nameservers, additional admin groups, UI certificate re-issue (`truenas_manage_ui_certificate`, the §2 re-issue path). Until enabled, the manual procedures above remain the way.
5. **Replace the bootstrap key with the steady-state one** — log in as **`netadmin`** (created by the run), create the steady-state key (**Settings → My API Keys → Add**, name `ansible-convergence`), update the secret store of record, then **revoke the root bootstrap key** (`bootstrap-m1`) and re-run the playbook with the `netadmin` key to confirm convergence still works. Root stays break-glass with no stored API credential.
6. **Day-to-day access is `netadmin`** — root stays break-glass. If not running the workload, create the admin user manually instead: **Credentials → Users → Add** → TrueNAS Access → **Full Admin** role.

**Verify:** the first run converges; an **immediate re-run performs no PUTs** (idempotent); the report tasks show hostname/domain/gateway/timezone as declared; `https://192.168.2.209` login as `netadmin` works; the UI **Services → UPS** status shows the secondary connected and `OL` — verified from the Beetle itself (`upsc ups@192.168.2.201` run from the LAN only proves the server answers, not that the Beetle is connected as a secondary).

> **Execution record — §5** · _date · operator · evidence (playbook recap, re-run changed=0, report output)_

## 6. Fleet integration — SSH CA, Netdata, Fluent Bit, `nas.internal`

> ⚠ **Appliance caveat — accepted risk (ADR 62).** TrueNAS middleware owns `/etc` and regenerates it on UI changes and updates. Everything in this section is applied **on top of** the appliance and must be **re-verified after every TrueNAS update** and after any UI change to the affected service. apt-installed packages (Netdata, Fluent Bit) are unsupported by iXsystems. The shared base roles (`common`/`security`/`nut_client`/`netdata`/`fluentbit` via the base playbooks) **must not run against TrueNAS** — this section applies only their SSH/monitoring/logging pieces manually.

### 6.1 SSH + step-ca host certificate

1. **SSH service** — already enabled by §5 (`truenas_ssh_enabled`). If §5 was skipped: **Services → SSH** → enable.
2. **Rebuild the CA allow-list** — `nas` was re-enabled in inventory at §5 step 1, so the step-ca `hosts` provisioner policy derives it; from the controller, with `AZURE_*` exported:
   ```powershell
   ansible-playbook ansible/workloads/step-ca/step-ca-playbook.yml --diff
   ```
3. **Issue the host certificate** per [runbook 40](40-deploy-ssh-certificates.md) — sign the Beetle's `/etc/ssh/ssh_host_ed25519_key.pub` with the step-ca **`hosts` provisioner** (password from the AKV secret `step-ca-ssh-hosts-password`), principals **`nas`, `nas.internal`, `192.168.2.209`**; install the result as `/etc/ssh/ssh_host_ed25519_key-cert.pub` on the Beetle.
4. **Trust the fleet user CA for operator logins** — drop-in `/etc/ssh/sshd_config.d/99-homelab-hardening.conf` mirroring the `security` role template (`ansible/roles/security/templates/99-homelab-hardening.conf.j2`): `TrustedUserCAKeys <fleet user CA public key>`, `AuthorizedPrincipalsFile /etc/ssh/auth_principals/%u`, `HostCertificate /etc/ssh/ssh_host_ed25519_key-cert.pub`, `PermitRootLogin prohibit-password`; plus `/etc/ssh/auth_principals/netadmin` containing the operator principal (`jarek`, [runbook 57](57-authentik-stepca.md) pattern).
5. **Renewal** — the fleet SSHPOP renewal timer (`homelab-ssh-host-cert-renew`, runbook 40): install the same unit/timer, or re-issue before expiry.

**Verify:**
```sh
ssh-keygen -L -f /etc/ssh/ssh_host_ed25519_key-cert.pub    # principals: nas, nas.internal, 192.168.2.209
sshd -T | grep -E 'hostcertificate|trustedusercakeys|authorizedprincipalsfile'    # the drop-in is active
ssh netadmin@192.168.2.209                                 # operator certificate login works
```
> If the `sshd -T` directives do not appear, 25.10.10's sshd does not honor `sshd_config.d` — **stop, record it in the execution record**, and use the SSH service's own settings screen (**Services → SSH → Edit**) for the hardening instead; do not hand-edit middleware-generated files.

### 6.2 Netdata child

1. **Install the agent** (accepted risk, above) — the standard kickstart on the appliance shell:
   ```sh
   wget -O /tmp/netdata-kickstart.sh https://get.netdata.cloud/kickstart.sh && sh /tmp/netdata-kickstart.sh
   ```
2. **Stream to the `pve1` parent** — `/etc/netdata/stream.conf` per the shared role's contract (`ansible/roles/netdata/defaults/main.yml`): `enabled = yes`, `destination = 192.168.2.201:19996:SSL`, `api key = <from the AKV secret netdata-stream-api-key>`. Restart netdata.
3. **Verify** — the `pve1` parent dashboard (`https://192.168.2.201:19999`) lists **`nas` at hops=1** ([runbook 31](31-deploy-netdata.md) pattern).

### 6.3 Fluent Bit

1. **Install** — add the Fluent Bit apt repo for the appliance's Debian codename (`lsb_release -cs`) per the shared role's tasks (`ansible/roles/fluentbit/tasks/`), then `apt install fluent-bit` (accepted risk, above).
2. **Configure the store output** per the fleet contract (`ansible/roles/fluentbit/defaults/main.yml`): journald input → VictoriaLogs HTTP output at **`192.168.2.214:9428`** (vtstack), **TLS**, basic auth from the AKV secret `victorialogs-basic-auth-password`, filesystem buffering per the role's contract.
3. **Verify** — `nas` journald lines arrive in VictoriaLogs ([runbooks 33/34](33-deploy-victorialogs.md) pattern).

### 6.4 Internal domain — `nas.internal` (direct)

**Decided for M1:** `nas.internal` stays **direct** (the OMV-era pattern: host record direct, edge-proxied name separate). The edge re-point is fleet propagation — #278, not this runbook.

1. The Technitium **`nas.internal` A record already points at `192.168.2.209`** (OMV era) and the §2 certificate carries DNS SAN `nas.internal`.
2. **Verify from a LAN machine:** `curl -k https://nas.internal` — answers. (`-k` skips certificate verification: the §2 certificate is self-signed at this stage, so plain `curl` fails verification instead of warning like a browser. Drop `-k` once the UI serves a step-ca leaf — #278.)

**Verify (section):** `nas` on the `pve1` Netdata dashboard; `nas` logs in VictoriaLogs; operator SSH certificate login works; `https://nas.internal` answers.

> **Execution record — §6** · _date · operator · evidence (per-subsection verifies)_

## 7. Config backup — the DR baseline

**Purpose:** a disaster-recovery artifact, **not a data backup** — pools and data are not in it. It captures users, network, certificates and service configuration, so a boot-SSD failure or a bad update is a minutes-long restore. Taken **after** §5/§6: the baseline worth keeping is the integrated state.

1. **System → General Settings → Manage Configuration → Download File** — **include the secret seed** (without it, encrypted fields restore empty).
2. Store it **offline** (CA kit / password manager) with a **date in the filename** — never only on the NAS itself.
3. **Retake after every change** — §5 convergence runs, §6 integrations, updates, M2 shares. An out-of-date config backup is a false sense of safety.

**Verify:** the file downloads; the offline copy exists, dated, and is not stored on the NAS.

> **Execution record — §7** · _date · operator · evidence (filename, storage location)_

---

## Verification Checklist

- [x] [ADR 62](../decisions/62-truenas-scale-on-beetle.md) **Accepted** (PR #279 review, 2026-12-31)
- [ ] §1 25.10.10 installed on the SanDisk SSD (serial `191702804011`); Seagates disconnected throughout
- [ ] §2 UI certificate (IP SAN `192.168.2.209` + DNS SAN `nas.internal`) + HTTPS redirect active — set at the console before any network login
- [ ] §3 Static `192.168.2.209` + `nas`/`nas.internal` verified from the LAN (ping, nslookup)
- [ ] §4 First network login over valid HTTPS; no pending updates; API key stored in the secret store
- [ ] §5 Convergence clean; immediate re-run no-op; `netadmin` login works; UPS secondary `OL` from the Beetle
- [ ] §6 Host cert principals correct; operator cert login works; Netdata child on `pve1`; logs in VictoriaLogs; `nas.internal` answers
- [ ] §7 Config backup (secret seed included) stored offline, dated
- [ ] **No pool/share/export/identity configured** — M2 and #278 remain out of scope
- [ ] No credential or secret committed anywhere in this repo

## Wrap-up

- Confirm [issue #187](https://github.com/jaroslaw-bagnicki/Homelab/issues/187) M1 acceptance criteria: TrueNAS installed and bootable on the SanDisk SSD; static `.209` + `nas.internal`; admin access hardened (HTTPS-only, dedicated `netadmin`, root break-glass); updates applied; fleet integration live; config backup offline.
- **State docs** — update `docs/overview.md` and `docs/hardware.md` (node OS, status) and add the `CHANGELOG.md` entry in the PR that **executes** this runbook, not before.
- **ML110** — remains the powered-off standby with its Goodram OS SSD pulled (Prerequisites); it is the OS/service fallback only, not a data rollback (ADR 62 decision 3).
- Report execution evidence on issue #187.

## Follow-ups

- **M2 — backup pool + first workload backup** ([issue #187](https://github.com/jaroslaw-bagnicki/Homelab/issues/187)): the destructive re-pool of the 2× Seagate as a **ZFS mirror** + scrub schedule + restic landing-zone re-point. **After the re-pool, data previously on `md0` is unrecoverable** (operator-accepted risk, 2026-12-31). A separate runbook (next free number) authors that procedure.
- **Fleet-wide propagation** — [#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278): consumer re-point (Longhorn NFS, restic SMB landing), the optional edge-proxied `nas.internal` (the `omv.internal` site was pruned with the OMV era — PR #279, recorded in runbook 32 §10), and the identity leg — [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md) bare MIT KDC vs interim plain share (**undecided**). FreeIPA stays withdrawn ([ADR 55](../decisions/55-withdraw-freeipa-domain.md)).
- **RAM 8 → 16 GB** — deferred (operator decision 2026-12-31); one free DDR4 SODIMM slot (CHA1); schedule once the cutover is stable.
- **UI SSO** — 25.10.10 (and 27.0, checked 2026-12-31) have **no native OIDC login** for the web UI (upstream feature request: [forums.truenas.com #66149](https://forums.truenas.com/t/native-oidc-openid-connect-azure-entra-id-authentication-for-web-ui-login/66149)). Interim: local `netadmin` + TOTP 2FA where offered. Re-check at every upgrade; an edge-side gate (Authentik proxy outpost / Caddy forward-auth) is a #278 candidate.
- **Modified-sine UPS re-test** — [#117](https://github.com/jaroslaw-bagnicki/Homelab/issues/117) against the TrueNAS native UPS service once M2 has the NAS under real load.

## References

- [Issue #187 — Replace Beetle NAS OS: OMV to TrueNAS Scale](https://github.com/jaroslaw-bagnicki/Homelab/issues/187) (this runbook = M1) · [#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278) (fleet propagation + identity leg) · [#117](https://github.com/jaroslaw-bagnicki/Homelab/issues/117) (UPS re-test)
- [ADR 62 — TrueNAS SCALE on the Beetle](../decisions/62-truenas-scale-on-beetle.md) (decision authority) · [idea 17](../ideas/17-truenas-vs-omv-nas-os.md) (the analysis) · [research 32](../research/32-wincor-beetle-m3-hardware-diagnostic.md) (hardware)
- [ADR 31](../decisions/31-static-address-scheme.md) · [ADR 33](../decisions/33-fleet-node-hostnames.md) · [ADR 34](../decisions/34-lan-tls-only.md) · [ADR 37](../decisions/37-lan-name-space-internal.md) · [ADR 39](../decisions/39-nut-host-native.md) · [ADR 40](../decisions/40-internal-dns-proxy-edge.md) · [ADR 55](../decisions/55-withdraw-freeipa-domain.md) · [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md)
- [Runbook 32 — Beetle OMV setup](32-beetle-m3-omv-setup.md) (the install this replaces) · [runbook 30 — NUT clients](30-deploy-nut-clients.md) · [runbook 31 — Netdata](31-deploy-netdata.md) · [runbooks 33/34 — VictoriaLogs + Fluent Bit](33-deploy-victorialogs.md) · [runbook 40 — SSH certificates](40-deploy-ssh-certificates.md) · [runbook 57 — operator principals](57-authentik-stepca.md) · [runbook 60 — Bitwarden](60-deploy-bitwarden.md)
- Official 25.10 docs: [Console Setup Menu](https://www.truenas.com/docs/scale/25.10/gettingstarted/install/consolesetupmenuscale/) · [General Settings](https://www.truenas.com/docs/scale/25.10/scaletutorials/systemsettings/general/) (GUI certificate, HTTPS redirect, Manage Configuration) · [Managing Users](https://www.truenas.com/docs/scale/25.10/scaletutorials/credentials/manageusers/) · [Update screens](https://cdn.truenas.com/docs/scale/scaleuireference/systemsettings/updatescreensscale/) · [Managing Certificates](https://www.truenas.com/docs/scale/25.10/scaletutorials/credentials/certificates/certificatesscale/) · [versioned API docs](https://api.truenas.com/v25.10/) · [download](https://www.truenas.com/download/)
