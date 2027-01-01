# Beetle M-III NAS — TrueNAS SCALE M1: Initial Install & Base Configuration

> **Implementation runbook for [issue #187 — Replace Beetle NAS OS: OMV to TrueNAS Scale](https://github.com/jaroslaw-bagnicki/Homelab/issues/187), milestone M1 (initial TrueNAS setup).**
> Covers the TrueNAS SCALE install to the SanDisk SSD and base configuration (static IP,
> admin access, updates, first-login hardening). The hardware and
> BIOS picture is [research 32](../research/32-wincor-beetle-m3-hardware-diagnostic.md); the
> OMV install this replaces is [runbook 32](32-beetle-m3-omv-setup.md); the direction is
> [idea 17](../ideas/17-truenas-vs-omv-nas-os.md) option C. Runs at the **direct console** —
> the Beetle has no out-of-band management.
>
> ⚠ **Status: ⏸ authored 2026-12-31, NOT executed.** Written to be executed later under
> operator supervision, one step at a time with a stop-and-prompt after each (the runbook
> 52/54/60/61 execution pattern); each executed § fills in an **Execution record** blockquote
> and the checkboxes below.
>
> ⚠ **Scope — M1 only.** The destructive ZFS re-pool of the 2× Seagate (`md0` → ZFS mirror)
> and the first workload backup are **M2**, a follow-up — see [Follow-ups](#follow-ups).
> Nothing in this runbook may destroy, repartition or create a pool on the Seagates.
>
> ⚠ **Rescopes recorded in #187 (binding):**
> - **RAM upgrade 8 → 16 GB DEFERRED** (operator decision 2026-12-31) — the install proceeds
>   on the current **8 GB** (TrueNAS's documented floor); the upgrade is a post-cutover
>   follow-up, not a prerequisite.
> - **OMV is treated as dead** (operator decision 2026-12-22) — no interim backup leg on OMV;
>   the NAS serves nothing between M1 and M2.
> - **Identity / realm join DEFERRED** — FreeIPA was withdrawn ([ADR 55](../decisions/55-withdraw-freeipa-domain.md));
>   the identity leg is [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md)'s bare MIT KDC vs an
>   interim plain share (undecided). **No Kerberos, realm-join or share-ACL identity
>   configuration in this runbook** — fleet-wide propagation and the identity leg are tracked
>   in [#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278).
> - **Runbook 32 is NOT rewritten here** — that is separate work (#187 Record item).

## Goals

- Install **TrueNAS SCALE** on the **SanDisk X600 128 GB SSD** — non-destructive: the
  Seagates stay **disconnected** for the whole of M1.
- Base configuration: static IP **`192.168.2.209`** ([ADR 31](../decisions/31-static-address-scheme.md)),
  hostname **`nas`**, admin access, pending updates applied, first-login hardening
  (HTTPS-only UI per [ADR 34](../decisions/34-lan-tls-only.md), dedicated admin account,
  native UPS secondary per [ADR 39](../decisions/39-nut-host-native.md)).
- **Fleet integration** (§5): step-ca SSH host certificate + fleet user-CA trust, Netdata child
  streaming to the `pve1` parent, Fluent Bit shipping to VictoriaLogs, `nas.internal` exposure.
- **API convergence** (§6): DB-tracked state converged via `ansible/workloads/truenas/` — the
  API as single writer, re-runnable to correct manual drift.
- **DR baseline** (§7): config backup taken offline after integration, retaken after every change.
- **No pool, no share, no export, no identity configuration** — all M2 / #278.

## Status

Authored 2026-12-31, before execution — the checklist fills in as the install runs.

- [x] Superseding TrueNAS ADR 62 **Accepted** at PR #279 review (2026-12-31)
- [ ] §1 TrueNAS SCALE 25.10.10 installed on the SanDisk SSD; Seagates untouched
- [ ] §2 Console-local first login done; TLS certificate issued before any network login; admin access hardened; pending updates applied
- [ ] §3 Static IP `192.168.2.209` + hostname `nas` set and verified from the LAN
- [ ] §4 First-login hardening complete (HTTPS-only UI, UPS secondary)
- [ ] §7 Config backup taken offline after integration (post-§5/§6 baseline)
- [ ] §5 Fleet integration done — SSH CA host cert + user-CA trust, Netdata child on the pve1 dashboard, Fluent Bit logs in VictoriaLogs, `nas.internal` answers
- [ ] §6 API convergence run clean (`truenas-playbook.yml`); immediate re-run performs no PUTs
- [ ] No pool created on the Seagates; no share/export/identity configured (M2 / #278)

---

## Prerequisites

### Access

No out-of-band management — all steps run from a **keyboard + monitor** attached to the Beetle.

### Hardware state (from research 32 — confirm on the unit)

| Device | Model | Serial | Role |
|---|---|---|---|
| `sda` (letter rotates) | SanDisk X600 `SD9SB8W-128G` 128 GB SSD | `191702804011` | **TrueNAS OS target** (SMART PASSED) |
| — | Seagate ST1000VT001-1RE172 1 TB 2.5" | `WDES3KB7` | `md0` member — **stays disconnected in M1** |
| — | Seagate ST1000VT001-1RE172 1 TB 2.5" | `WL10C3NG` | `md0` mirror — **stays disconnected in M1** |
| — | HP ProLiant ML110 G5 | — | powered-off **standby** (OMV retained) |

> **Device letters are a snapshot, not an identity.** They rotate between boots on unchanged
> hardware (measured in [runbook 32 §5](32-beetle-m3-omv-setup.md#5-create-the-mdadm-raid1-array));
> the **serial** is the only stable handle. Never trust `/dev/sdX`.

- NIC — Intel I219-V `enp0s31f6`, MAC `00:01:2e:8e:14:0d` (confirm the interface name at the console).
- CPU — Pentium G4400 (2C/2T); RAM — **8 GB DDR4, one free slot (CHA1)** — the 16 GB upgrade is
  deferred (operator decision 2026-12-31); 8 GB is TrueNAS's documented floor, so the install
  proceeds as-is.
- SATA — **5 ports**: 0 *white* = SanDisk SSD, 1 *blue* / 2 *black* = the two Seagates, plus empty
  **mSATA (3) and M.2 (4)**.
- Boot — **`LEGACY`**; Secure Boot is absent on this board. Do not change the boot mode.
- BIOS settings (`Restore AC Power Loss = Last State`, Wake-on-LAN `Enabled`) — already set per
  [runbook 32 §1](32-beetle-m3-omv-setup.md#1-phase-0-close-out--bios-configuration--memtest86);
  re-apply after any battery swap or CMOS clear.

### Media & tools

- **TrueNAS SCALE ISO — pinned: 25.10.10** (operator decision 2026-12-31: the mature 25.10
  train, Debian 13 base). Download from [truenas.com/download](https://www.truenas.com/download/)
  and **verify the SHA256 checksum** against the published value before writing the stick. Do
  not substitute a newer train (27.x) without re-checking its release notes for legacy-BIOS boot
  support and the RAM floor — the Beetle's video path is legacy-only (research 32) and RAM is
  8 GB. Confirm the installer/UI menu paths against 25.10.10 — appliance screens move between
  versions.
- **Ventoy USB** — reuse the Kingston DataTraveler 3.0 stick; copy the ISO onto it. The board is
  in **`LEGACY`** boot mode; if the ISO fails to boot under Ventoy's default mode, retry Ventoy's
  *normal* (safe) mode for that ISO, or write a dedicated stick with `dd`.

### ML110 standby

Pull the **Goodram SSD** (the ML110's OS drive) from the ML110 before starting — operator
prerequisite (2026-12-31). The ML110 stays powered off with its OS disk removed.

> ⚠ **Disconnect the 2 Seagates before the install and leave them disconnected for all of M1.**
> The install is non-destructive only because the data disks are physically absent. Reconnect
> them in M2.

---

## 1. Install TrueNAS SCALE on the SanDisk SSD

> ⚠ **Detection before destruction — confirm the target disk by SERIAL.** The installer lists
> disks by model; both Seagates share one identical model string and the SSD has rotated through
> `sda`/`sdb`/`sdc` on unchanged hardware ([runbook 32 §5](32-beetle-m3-omv-setup.md#5-create-the-mdadm-raid1-array)).
> With the Seagates **disconnected**, the only disk present must be the SanDisk X600
> (serial `191702804011`). If any second disk appears, stop — power off, re-check the cabling.

With **only the SanDisk SSD attached**:

1. Boot the Ventoy stick with the pinned **25.10.10** ISO → the TrueNAS SCALE installer (console UI).
2. Select **Install/Upgrade** → confirm the target is the **SanDisk X600 128 GB** (verify model
   and capacity on the disk-selection screen; serial where shown).
3. Set the **root password** when prompted — record it in the fleet password manager
   ([runbook 60](60-deploy-bitwarden.md)); never commit it.
4. Boot mode: the board is **`LEGACY`** — install in the mode the installer offers for a BIOS
   boot; do not change the board's boot-mode setting.
5. On completion the machine reboots — **remove the USB stick**.
6. The console setup menu shows the **DHCP-assigned IP** and the URL for the web UI. Note it —
   but **do not log in over the network yet**: §2 requires a console-local first login and the
   TLS certificate in place before any network login ([ADR 34](../decisions/34-lan-tls-only.md)).

**Verify:** the console menu shows a lease; **the Seagates are still disconnected** (power off,
visual check, power on) before continuing. The UI is not logged into from the network at this
point — §2 comes first.

## 2. Console-local first login, TLS before any network login, admin access, updates

> ⚠ **[ADR 34](../decisions/34-lan-tls-only.md): no credential ever crosses the LAN in
> plaintext.** The first login is **console-local** (keyboard + monitor on the Beetle), and the
> UI certificate is in place **before any network login**. Do not browse to `http://<dhcp-ip>`
> and submit the admin credential — that submits it in plaintext.

Confirm the exact console-menu options and menu paths against the **pinned release** at
execution — appliance screens move between versions.

1. **Console-local first login** — at the Beetle's console, open the console setup menu's local
   shell (confirm the exact option on the pinned release) and authenticate **locally** with the
   install credential (root password from §1). No credential crosses the LAN.
2. **Issue the UI certificate before any network login** — from the console-local session where
   the pinned release allows; if certificate management is UI-only, reach the UI once over the
   release's **default HTTPS** (encrypted — never HTTP) solely to issue the certificate:
   - issue a certificate with an **IP SAN `192.168.2.209`** — an IP address must be an
     `iPAddress` SAN; a DNS SAN alone does **not** cover `https://192.168.2.209` — plus a
     **DNS SAN `nas.internal`** for name-based access;
   - enable **HTTPS with HTTP → HTTPS redirect** on the UI.
3. **First network login — HTTPS only** — at `https://<dhcp-ip>` (a certificate name-mismatch
   warning is expected until §3 sets the static IP; the credential still travels encrypted) or,
   after §3, at **`https://192.168.2.209`** / `https://nas.internal`. Log in with the install
   credential; **change the password immediately** if the flow used a default. Never over
   `http://`.
4. **Dedicated admin account** — create a named administrator user for day-to-day UI access
   (root stays break-glass), store the credential in the fleet password manager
   ([runbook 60](60-deploy-bitwarden.md)); enable MFA for the admin user if the pinned release
   offers it for local users. API alternative: §6 (`truenas_admin_user`, password injected at
   run time).
5. **Updates** — apply all pending updates for the pinned release train (System → Update in the
   UI). **Appliance upgrades are whole-system events** ([idea 17](../ideas/17-truenas-vs-omv-nas-os.md)
   risks): take a config backup first (§7), and prefer staying on the release the ISO installed
   unless a fix is needed.
6. **Timezone + NTP** — set the timezone and confirm time sync (the fleet standard is `Etc/UTC`;
   Kerberos later will need <5 min skew — [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md)).

**Verify:** no login was ever submitted over plaintext HTTP; the UI certificate carries the
`192.168.2.209` IP SAN (inspect it in the browser); admin login works over HTTPS; the update
page reports no pending updates; time synchronized.

## 3. Static IP `192.168.2.209` and hostname `nas`

Per [ADR 31](../decisions/31-static-address-scheme.md), the NAS owns `192.168.2.209`
(physical-server block):

- **Network → Interfaces** (confirm exact path on the pinned release) → edit the LAN interface
  (Intel I219-V, MAC `00:01:2e:8e:14:0d`; confirm the interface name at the console):
  - Address: **static `192.168.2.209/24`**, gateway `192.168.2.1`, DNS **`192.168.2.240`**
    (the fleet resolver on `edge` — [ADR 40](../decisions/40-internal-dns-proxy-edge.md)).
- **Hostname `nas`, domain `internal`** — the LAN name space ([ADR 37](../decisions/37-lan-name-space-internal.md)),
  so the FQDN is **`nas.internal`** ([ADR 33](../decisions/33-fleet-node-hostnames.md) — the node
  is named for its fleet role; `omv` names the ML110's workload and is not reused).
- Apply. The UI session drops — reconnect at **`https://192.168.2.209`**.

> **API alternative:** hostname, domain and gateway converge via §6
> (`ansible/workloads/truenas/`); the static interface IP stays manual until
> `truenas_manage_interface` is verified against the live `/api/docs`.

**Verify from a LAN workstation:** `ping 192.168.2.209`; `nslookup nas.internal` resolves via the
fleet resolver (the Technitium `nas.internal` A record already points at `.209` from the OMV era —
confirm it still does; the `omv.internal` Caddy site re-point/rename is fleet propagation,
[#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278), not this runbook).

## 4. First-login hardening

1. **HTTPS-only UI** — mandated by [ADR 34](../decisions/34-lan-tls-only.md): no plaintext
   management. The certificate was issued in §2 with an **IP SAN `192.168.2.209`** (an IP address
   must be an `iPAddress` SAN — a DNS SAN for `nas.local` does **not** cover
   `https://192.168.2.209`) and a **DNS SAN `nas.internal`** — `nas.internal` is the name to use
   for name-based access, and the fleet-facing name is served by the `edge` Caddy with a
   `step-ca` leaf (that re-point is #278). Verify the **HTTP → HTTPS redirect** is enabled and
   nothing serves plaintext content; inspect the served certificate in the browser (IP SAN
   present). API alternative: §6 opt-in `truenas_manage_ui_certificate` automates import +
   activation; cert generation stays a controller step:
   `openssl req -x509 -newkey rsa:4096 -nodes -keyout nas-ui.key -out nas-ui.crt -days 825 -subj '/CN=nas.internal' -addext 'subjectAltName=IP:192.168.2.209,DNS:nas.internal'`.
2. **UPS (NUT) secondary** — TrueNAS ships a **native UPS service**, so [ADR 39](../decisions/39-nut-host-native.md)
   is unaffected: configure it (Services → UPS; confirm field names on the pinned release) as a
   **secondary** of the host-native NUT server on `pve1` — the [runbook 30](30-deploy-nut-clients.md)
   secondary pattern, natively. Fields: **remote host** `192.168.2.201`, **port** `3493`,
   **UPS name** `ups` (the `pve1` server's UPS name, per `upsc ups@192.168.2.201`), **mode**
   secondary/slave, **shutdown on low battery** enabled, and the **upsmon monitor account +
   password** — the existing fleet NUT credentials from runbook 30, retrieved at execution from
   the secret store of record (AKV today; the Vault migration is #269) or the fleet password
   manager ([runbook 60](60-deploy-bitwarden.md)) — **never embedded in this runbook**. The
   modified-sine pull-the-plug test for the Beetle's active-PFC
   supply ([runbook 29 §7](29-nut-ups-shutdown.md), [#117](https://github.com/jaroslaw-bagnicki/Homelab/issues/117))
   stays a follow-up — now testable against the TrueNAS UPS service. API alternative: §6
   (`truenas_ups.*`) — this item is already converged by the workload when
   `truenas_ups_enabled` is true (the default).
3. **Leave the Seagates disconnected.** No pool, no dataset, no share, no export, no directory
   service, no Kerberos — all of that is M2 / #278.

**Verify:** UI serves HTTPS only (plaintext port redirects, no content); SSH not enabled yet
(§5.1 enables it with certificate trust); **UPS verified from the Beetle itself** — the UI's UPS status
shows the secondary connected and `OL`, and the UPS service log (UI → Services → UPS, or
`journalctl` in the console shell) shows it polling `ups@192.168.2.201:3493`. (Running
`upsc ups@192.168.2.201` **on the Beetle**, if the pinned release ships it, proves reachability
from the Beetle; running it from the LAN only proves the server answers, not that the Beetle is
connected as a secondary client.)

## 5. Fleet integration — SSH CA, Netdata, Fluent Bit, internal domain

> ⚠ **Appliance caveat — accepted risk (ADR 62 decision 5, amended 2026-12-31).** TrueNAS
> middleware owns `/etc` and regenerates it on UI changes and updates. Everything in this section
> is applied **on top of** the appliance: re-verify each subsection after every TrueNAS update
> and after any UI change to the affected service. apt-installed packages (Netdata, Fluent Bit)
> are unsupported by iXsystems and may break on updates. The shared base roles
> (`common`/`security`/`nut_client`/`netdata`/`fluentbit` via `playbook-nas.yml`) still must not
> run against TrueNAS — this section applies only their SSH/monitoring/logging pieces manually.
> Confirm exact UI paths and file locations on the pinned 25.10.10 at execution.

### 5.1 SSH + step-ca host certificate

1. **Enable the SSH service** — UI → Services → SSH (confirm the path on 25.10.10).
   API alternative: §6 (`truenas_ssh_enabled`).
2. **Re-enable `nas` in `ansible/inventory.ini`** (uncomment the `nas` line under `[physical]`) —
   this restores the step-ca SSH host allow-list derivation
   (`ansible/host_vars/ca.yml`: `step_ca_ssh_hosts = groups['physical'] + groups['proxmox_guests']`).
   **Caution first:** check that no fleet playbook targets `groups['all']`/`['physical']` with the
   base roles before re-enabling; if one does, use a dedicated inventory group and extend
   `step_ca_ssh_hosts` in `host_vars/ca.yml` instead.
3. **Rebuild the CA allow-list** — from the controller, with `AZURE_*` exported:
   ```powershell
   ansible-playbook ansible/workloads/step-ca/step-ca-playbook.yml --diff
   ```
4. **Issue the host certificate** — the fleet pattern ([runbook 40](40-deploy-ssh-certificates.md));
   normally done by the `security` role's issuance tasks, applied manually here: on the controller,
   sign the Beetle's `/etc/ssh/ssh_host_ed25519_key.pub` with the step-ca **`hosts` provisioner**
   (password from the AKV secret `step-ca-ssh-hosts-password`), principals **`nas`, `nas.internal`,
   `192.168.2.209`**; install the result as `/etc/ssh/ssh_host_ed25519_key-cert.pub` on the Beetle.
   Confirm the exact `step ca sign` flags against runbook 40 at execution.
5. **Trust the fleet user CA for operator logins** — drop-in
   `/etc/ssh/sshd_config.d/99-homelab-hardening.conf` mirroring the `security` role template
   (`ansible/roles/security/templates/99-homelab-hardening.conf.j2`): `TrustedUserCAKeys <fleet
   user CA public key>`, `AuthorizedPrincipalsFile /etc/ssh/auth_principals/%u`, `HostCertificate
   /etc/ssh/ssh_host_ed25519_key-cert.pub`, `PermitRootLogin prohibit-password`; plus
   `/etc/ssh/auth_principals/<admin-user>` containing the operator principal (`jarek`, runbook 57
   pattern) mapping to the §2 admin account. **Caveat:** middleware regenerates sshd config —
   re-apply the drop-in after UI SSH changes and after every update; confirm 25.10.10 honors
   `sshd_config.d`.
6. **Renewal** — the fleet uses a SSHPOP renewal timer (`homelab-ssh-host-cert-renew`, runbook 40);
   install the same unit/timer manually, or re-issue before expiry. Confirm at execution.

**Verify:** `ssh-keygen -L -f /etc/ssh/ssh_host_ed25519_key-cert.pub` lists `nas`, `nas.internal`,
`192.168.2.209`; an operator certificate (runbook 57 path) logs in as the §2 admin account;
`sshd -T | grep -E 'hostcertificate|trustedusercakeys|authorizedprincipalsfile'` shows the drop-in
active.

### 5.2 Netdata child

1. **Install the Netdata agent** on TrueNAS (apt; unsupported on the appliance — accepted risk;
   confirm the install method on 25.10.10).
2. **Configure streaming to the `pve1` parent** — `/etc/netdata/stream.conf` per the shared role's
   contract (`ansible/roles/netdata/defaults/main.yml`): `enabled = yes`,
   `destination = 192.168.2.201:19996:SSL` (the parent forces TLS), `api key = <from AKV secret
   netdata-stream-api-key>`. Restart netdata.
3. **Verify** — the `pve1` parent dashboard (`https://192.168.2.201:19999`) lists **`nas` at
   hops=1** (runbook 31 pattern).

### 5.3 Fluent Bit

1. **Install Fluent Bit** (apt repo per the Debian codename, the shared role's pattern;
   unsupported on the appliance — accepted risk).
2. **Configure the store output** per the fleet contract (`ansible/roles/fluentbit/defaults/main.yml`,
   ADR 35/36): journald input → VictoriaLogs HTTP output at **`192.168.2.214:9428`** (vtstack),
   **TLS**, basic auth from the AKV secret `victorialogs-basic-auth-password`, filesystem buffering
   per the role's contract.
3. **Verify** — `nas` journald lines appear in VictoriaLogs (runbook 33/34 pattern).

### 5.4 Internal domain — `nas.internal`

1. **Direct access (primary)** — the Technitium `nas.internal` A record already points at
   `192.168.2.209` (host record from the OMV era) and the §2 UI certificate carries DNS SAN
   `nas.internal`: verify `curl https://nas.internal` from a LAN machine (expect the
   self-signed-issuer warning only).
2. **Edge-proxied access (fleet single-Caddy pattern, optional)** — add to `caddy_workload_sites`
   in `ansible/host_vars/edge.yml`:
   ```yaml
   - name: nas.internal
     upstream: "https://192.168.2.209:443"
     tls_skip_verify: true
   ```
   and repoint the Technitium `nas.internal` A record from `.209` to `.240` (edge) so the name
   resolves to the proxy; then run `ansible-playbook ansible/playbooks/playbook-caddy.yml --diff`
   and verify `curl https://nas.internal` serves a **step-ca leaf**. (The OMV era used
   `omv.internal` via edge + `nas.internal` direct; picking one name per path avoids DNS
   ambiguity — decide at execution, rename under #278 if wanted.)

**Verify:** `nas` appears on the `pve1` Netdata dashboard; `nas` logs arrive in VictoriaLogs; an
operator SSH certificate logs in; `https://nas.internal` answers.

## 6. API convergence — DB-tracked state via `ansible/workloads/truenas`

The manual steps above are the fallback. The primary path for everything the
middleware tracks in its **internal DB** is the API-driven workload recipe
[`ansible/workloads/truenas/`](../../ansible/workloads/truenas/README.md) —
the API is the same writer the UI uses, so it is the **single writer** for
DB-tracked state and manual UI edits cannot silently drift from the
repo-declared desired state:

```powershell
# Controller, repo root; nas un-commented in inventory (§5.1 step 2).
$env:TRUENAS_API_KEY = "<from the secret store of record>"
ansible-playbook ansible/workloads/truenas/truenas-playbook.yml
```

- **Converges unconditionally:** hostname `nas`, domain `internal`, gateway
  `192.168.2.1`, timezone `Etc/UTC` (§3); admin user create-if-missing (§2);
  SSH service enable (§5.1); UPS secondary config + service (§4 item 2).
- **Opt-in flags** (verify payload shapes against the live `/api/docs` first):
  static interface IP (§3), nameservers, admin group membership — see the
  workload README.
- **Drift check:** re-run after any manual UI edit — drift in DB-tracked state
  appears as a PUT; the report tasks read the state back as evidence.
- **Transport:** REST `/api/v2.0` on the pinned 25.10.10 (deprecated upstream,
  removed in 27.0 — WebSocket migration required before any 27.x upgrade);
  preflight fails loud if REST is not served or the key is rejected.
- **Status:** `ansible-lint` passed (26.11.1, production profile, 0 failures,
  0 warnings) and `--syntax-check` passed in the dev container on 2026-12-31;
  **not yet executed against a live appliance** — the first live run happens
  at M1 execution (see the workload README).

**Verify:** first run converges; an immediate re-run performs no PUTs; the
report tasks show hostname/domain/gateway/timezone as declared.

## 7. Config backup — the DR baseline (taken after integration)

**Purpose, stated honestly:** this is a disaster-recovery artifact, **not a data
backup** — pools and data are not in it. It captures users, shares, network,
certificates and service configuration, so a boot-SSD failure or a bad appliance
update is a minutes-long restore instead of a hand rebuild. On a fresh install
it protects almost nothing, which is why it sits **after** §5/§6: the baseline
worth keeping is the *integrated* state.

1. Save the system configuration file (System → General → Save Config on
   recent releases; confirm the path on the pinned version).
2. Store it **offline** (CA kit / password manager) — never only on the NAS
   itself.
3. **Retake after every change** (§5 integrations, §6 convergence runs, M2
   shares) — an out-of-date config backup is a false sense of safety.

**Verify:** the config file downloads, and the offline copy exists with a date
in its name and is not stored on the NAS itself.

---

## Verification Checklist

- [x] Superseding TrueNAS ADR 62 **Accepted** (PR #279 review, 2026-12-31)
- [ ] §1 TrueNAS SCALE 25.10.10 installed on the SanDisk SSD (serial `191702804011` confirmed); Seagates disconnected throughout
- [ ] §2 Console-local first login; TLS certificate (IP SAN `192.168.2.209` + DNS SAN `nas.internal`) issued before any network login; dedicated admin account created; pending updates applied; time synced
- [ ] §3 Static `192.168.2.209` + hostname `nas`/`nas.internal` verified from the LAN
- [ ] §4 HTTPS-only UI; UPS secondary live
- [ ] §7 config backup stored offline (post-integration baseline, dated)
- [ ] §5 Fleet integration verified — host cert lists nas/nas.internal/.209, operator cert login works, Netdata child visible on pve1, logs in VictoriaLogs, `nas.internal` answers
- [ ] §6 API convergence verified — report tasks show the declared hostname/domain/gateway/timezone; re-run is a no-op
- [ ] **No pool created on the Seagates; no share/export/identity configured** — M2 and #278 remain out of scope
- [ ] No credential or secret committed anywhere in this repo

## Follow-ups

- **M2 — backup pool creation + first workload backup** ([issue #187](https://github.com/jaroslaw-bagnicki/Homelab/issues/187)):
  the destructive re-pool of the 2× Seagate ST1000VT001 as a **ZFS mirror** (no in-place
  mdadm/XFS → ZFS conversion) + scrub schedule + re-pointing the restic landing zone. **After the
  re-pool, data previously on `md0` is unrecoverable** (operator-accepted risk, 2026-12-31). A
  separate runbook (next free number) authors that procedure; this runbook deliberately contains
  none of it.
- **Fleet-wide propagation** — [#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278):
  consumer re-point (Longhorn NFS, restic SMB landing), the `omv.internal` Caddy site
  re-point/rename, DNS records, and the identity leg — [ADR 56](../decisions/56-mit-kdc-kerberized-smb.md)'s
  bare MIT KDC POC on TrueNAS (dedicated keytab + `sec=krb5`) vs an interim plain share with an
  ADR 34 exception row (**undecided** — no identity configuration until it is settled).
  FreeIPA stays withdrawn ([ADR 55](../decisions/55-withdraw-freeipa-domain.md)).
- **RAM upgrade 8 → 16 GB** — deferred (operator decision 2026-12-31); one free DDR4 SODIMM slot
  (CHA1); schedule once the cutover is stable. Re-check the TrueNAS hardware guide's RAM
  guidance at that point.
- **Base roles stay excluded for `nas`** — decided by [ADR 62](../decisions/62-truenas-scale-on-beetle.md)
  (decision 5, amended 2026-12-31): `playbook-nas.yml` must never run against TrueNAS; the §5
  integrations are applied manually and **re-verified after every TrueNAS update** (middleware may
  overwrite sshd drop-ins and apt packages — accepted risk). A silent exception is the one outcome
  to avoid (idea 17).
- **Runbook 32 rewrite + state docs** — #187 Record item (separate work, not this PR):
  rewritten runbook 32, `docs/overview.md` / `docs/hardware.md` updated when the cutover
  actually executes.
- **Modified-sine UPS re-test** — [#117](https://github.com/jaroslaw-bagnicki/Homelab/issues/117)
  against the TrueNAS native UPS service once M2 has the NAS under real load.
- **UI SSO (Authentik OIDC)** — TrueNAS SCALE 25.10.10 has **no native OIDC login for the web
  UI** (open upstream feature request:
  [forums.truenas.com #66149](https://forums.truenas.com/t/native-oidc-openid-connect-azure-entra-id-authentication-for-web-ui-login/66149));
  the fleet SSO pattern ([ADR 44](../decisions/44-authentik-identity-provider.md), runbooks
  55/56/61) is native-OIDC-per-service, which this release cannot do. Options: re-check at every
  TrueNAS upgrade for upstream OIDC support and then wire it to Authentik like runbooks 55/56/61
  (27.0 checked 2026-12-31: still no native OIDC — its auth changes are API-key SCRAM-SHA-512,
  REST API replaced by JSON-RPC 2.0 WebSocket, and 2FA intervals; any API-driven automation
  written against 25.10 REST would need rework if the pin ever moves);
  or gate the UI at the edge (Authentik proxy outpost / Caddy forward-auth — new infrastructure,
  candidate for #278). Interim: local admin + TOTP 2FA (§2 step 4).

## Troubleshooting

- **Installer sees a second disk** — the Seagates are still attached. Stop, power off, disconnect
  them (ports 1 *blue* / 2 *black*), restart the install. Never proceed on an ambiguous disk list.
- **Ventoy won't boot the TrueNAS ISO in LEGACY mode** — retry Ventoy's *normal* (safe) mode for
  that ISO, or write a dedicated stick with `dd`.
- **UI unreachable after the static IP change** — use the console: the console setup menu can
  re-set the address; confirm the interface name (`enp0s31f6` per research 32, but verify).
- **Wrong disk letter assumptions** — letters rotate between boots on unchanged hardware; match
  every disk by **serial** (`191702804011` = the OS SSD), never by `/dev/sdX` or connector colour.
- **`playbook-nas.yml` was run against TrueNAS by mistake** — stop; the appliance tax is real
  (idea 17): roles install Debian packages and manage systemd/UFW that TrueNAS replaces on
  update. Assess the damage at the console, retake the config backup, and record the incident in
  the execution record; the supported path is console + UI until ADR 62 and #278 define
  otherwise.
- **No playbook/installer output visible** — execution runs step-by-step in a visible foreground
  terminal with operator confirmation after each step; a detached run reads as a hung step.

## References

- [Issue #187 — Replace Beetle NAS OS: OMV to TrueNAS Scale](https://github.com/jaroslaw-bagnicki/Homelab/issues/187) (this runbook = M1) · [#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278) (fleet-wide propagation + identity leg) · [#117](https://github.com/jaroslaw-bagnicki/Homelab/issues/117) (UPS re-test)
- [Idea 17 — TrueNAS as the NAS OS (vs OMV)](../ideas/17-truenas-vs-omv-nas-os.md) (option C; the appliance-tax analysis) · [research 32 — Beetle hardware diagnostic](../research/32-wincor-beetle-m3-hardware-diagnostic.md)
- [ADR 29 — NAS backup target, Beetle M-III (OMV)](../decisions/29-nas-backup-target-beetle-m3-omv.md) (the OS choice this supersedes) · [ADR 31 — static address scheme](../decisions/31-static-address-scheme.md) · [ADR 33 — fleet node hostnames](../decisions/33-fleet-node-hostnames.md) · [ADR 34 — LAN TLS-only](../decisions/34-lan-tls-only.md) · [ADR 37 — `.internal` name space](../decisions/37-lan-name-space-internal.md)
- [ADR 55 — withdraw FreeIPA](../decisions/55-withdraw-freeipa-domain.md) · [ADR 56 — bare MIT KDC for Kerberized SMB](../decisions/56-mit-kdc-kerberized-smb.md) (identity leg, deferred) · [ADR 02 — backup strategy](../decisions/02-backup-strategy-restic-blob.md) (restic/B2 do not cover the Beetle's `md0`)
- [ADR 39 — NUT host-native](../decisions/39-nut-host-native.md) · [runbook 29 — UPS graceful shutdown](29-nut-ups-shutdown.md) · [runbook 30 — NUT clients](30-deploy-nut-clients.md)
- [Runbook 40 — SSH certificates](40-deploy-ssh-certificates.md) (host-cert issuance, renewal, sshd drop-in pattern) · [runbook 57 — Authentik SSH certs](57-authentik-stepca.md) (operator principal path) · [runbook 31 — Netdata](31-deploy-netdata.md) · [runbooks 33/34 — VictoriaLogs + Fluent Bit](33-deploy-victorialogs.md)
- [Runbook 32 — Beetle OMV setup](32-beetle-m3-omv-setup.md) (the install this replaces; serial-not-letter discipline; §4d TLS pattern) · [runbook 38 — NAS disk replacement](38-nas-disk-replacement.md) · [runbook 23 — ML110 OMV setup](23-ml110-omv-setup.md) · [runbook 60 — Bitwarden](60-deploy-bitwarden.md) (credential custody)
- Upstream: [TrueNAS SCALE documentation](https://www.truenas.com/docs/scale/) · [TrueNAS hardware guide](https://www.truenas.com/docs/scale/25.10/gettingstarted/scalehardwareguide/) (RAM floor) · [download](https://www.truenas.com/download/)
