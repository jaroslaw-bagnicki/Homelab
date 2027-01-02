# netdata

Installs the **Netdata** agent fleet-wide from the official kickstart script and wires the streaming
topology: one **parent** aggregates the per-node **children**. Parent vs child is data, not code —
the same task list runs everywhere, parameterized per host. Decision: [ADR 27](../../../docs/decisions/27-monitoring-strategy.md),
deployed by [runbook 31](../../../docs/runbooks/31-deploy-netdata.md); tracked in [issue #104](https://github.com/jaroslaw-bagnicki/Homelab/issues/104).

## Files

- `defaults/main.yml` — role parameters (child defaults).
- `tasks/main.yml` — install, Key Vault stream-key fetch, storage/retention/web config, `stream.conf`, Proxmox name resolution, service (imports `upsd.yml` + `smartctl.yml`).
- `tasks/upsd.yml` — the UPS (NUT) feature: collector job + power-state alarms, gated by `netdata_upsd_address`; run it alone with `--tags upsd`.
- `tasks/smartctl.yml` — the SMART disk-metrics feature: go.d `smartctl` collector job + disk-health alarms, gated by `netdata_smartctl_enabled`; run it alone with `--tags smartctl`.
- `handlers/main.yml` — restart `netdata`.
- `templates/stream.conf.j2` — parent (`[<key>] enabled = yes`) or child (`[stream]` destination + key).
- `templates/upsd.conf.j2` — optional go.d `upsd` job (NUT daemon address + job name).
- `files/health-upsd-power.conf` — optional `upsd` power-state alarms (on battery / low battery).
- `files/health-smartctl.conf` — optional `smartctl` disk-health alarms (status failed / ATA error log / temperature / SSD endurance).

## Roles

| Hosts | `netdata_role` | Storage | Listeners | Streaming |
|---|---|---|---|---|
| `pve1` | `parent` | `dbengine` | `:19999=dashboard^SSL=force` · `:19996=streaming^SSL=force` (LAN-bound) | accepts **TLS** streams on the shared key |
| `pve2`, `lab`, `edge` | `child` | `dbengine` (`pve2`, Lab) · `ram` (Edge) | `127.0.0.1:19999` (loopback, plain HTTP) | streams to `192.168.2.201:19996:SSL` |

- **The Parent runs host-native on the `pve1` Proxmox host** — not an LXC/VM — so it can read VM/CT cgroups and `/etc/pve` names; the overrides live in [`host_vars/pve1.yml`](../../host_vars/pve1.yml).
- **Edge uses `netdata_storage: ram`** — no `dbengine` on the eMMC (ADR 24/27).
- **History is per-tier and disk-capped** — the policy is **role-owned, not host-owned**: `netdata_retention_tiers_by_role` keys it by `netdata_role` and `netdata_retention_tiers` is the effective list ([Retention](#retention)).
- **Standalone-first** — a child with no reachable parent is still useful locally; re-pointing it is a config change, not a reinstall.

## Retention

`netdata_retention_tiers_by_role` in [`defaults/main.yml`](defaults/main.yml) holds the policy for each
role; `netdata_retention_tiers` is the effective list for the node. `time` and `size` are **combined**
limits — data is dropped when either is reached — so a `size` must be able to carry its `time`, and the
DB ceiling is the **sum** of the caps.

| Tier | Granularity | Parent | Child |
|---|---|---|---|
| 0 | 1 s | 14 d / 5 GiB | 7 d / 256 MiB |
| 1 | 1 m | 30 d / 2 GiB | 7 d / 256 MiB |
| 2 | 1 h | 365 d / 2 GiB | 7 d / 256 MiB |
| **DB ceiling** | | **≈9 GiB** | **≈768 MiB** |

- Sized from measured growth — the live Parent (2026-10-10, ~15.8k metrics) filled tier 0 to
  **2.97 GB in 9.2 days** (≈0.32 GB/day), so the **5 GiB** cap now carries the full **14 d** at 1 s and
  the rest is headroom for growth (k3s); tier 1 runs ≈59 MB/day and tier 2 ≈5 MB/day, both far under
  their 2 GiB caps. The Parent's DB sits on its own root LV, which the guests do not share.
- A `ram` node (Edge) keeps no `dbengine` history, so the retention tasks are skipped there.
- Override `netdata_retention_tiers` on a host only if its disk cannot carry its role's caps.

## UPS (NUT) telemetry

The parent charts UPS state straight from NUT's network protocol: the bundled go.d `upsd` module
(no auto-detection — a job has to be declared) polls `netdata_upsd_address` and publishes the upstream
charts `upsd.ups_battery_charge`, `upsd.ups_battery_voltage`, `upsd.ups_load` (%),
`upsd.ups_load_usage` (W), `upsd.ups_input_voltage` / `upsd.ups_output_voltage` and `upsd.ups_status`
(`on_line` / `on_battery` / `low_battery` dimensions).

Reads are **anonymous** (`upsd` is open on the LAN, [ADR 30](../../../docs/decisions/30-ups-nut-graceful-shutdown.md)),
so there is **no NUT account and no Key Vault secret** — only [`host_vars/pve1.yml`](../../host_vars/pve1.yml)
sets an address. A node with the variable empty converges with **no job** (`/etc/netdata/go.d/upsd.conf`
is removed). The module polls a **remote** `upsd`, so no agent goes inside a guest — one agent per node
(ADR 27) still holds. `upsd.ups_battery_estimated_runtime` stays empty on this unit: `nutdrv_qx` reports
no `battery.runtime` (issue #115).

**Power-state alarms.** The stock `upsd` alarms watch charge, load and collection staleness only, so
losing mains raises nothing. The role therefore installs `/etc/netdata/health.d/upsd-power.conf`:
`upsd_ups_on_battery` (warning while the `on_battery` dimension is set) and `upsd_ups_low_battery`
(critical on `low_battery` — the same signal that drives the fleet shutdown). Both are **evaluation
only**: `to: sitemgr` has no delivery path on an unclaimed, LAN-only Parent, so they surface in the
Alerts view and the API ([ADR 27](../../../docs/decisions/27-monitoring-strategy.md)).

## SMART disk metrics

Bare-metal nodes chart per-disk SMART health through the bundled go.d `smartctl` collector
(`jobs: - name: smartctl` in `/etc/netdata/go.d/smartctl.conf`): overall self-assessment
status, temperature, power-on time, power cycles, ATA error-log count, per-attribute values
and SSD endurance used — contexts `smartctl.device_*` per the collector README. The
collector runs `smartctl` **as root via Netdata's setuid `ndsudo` helper**, so no sudoers
rule is needed; the feature installs `smartmontools` itself (idempotent with the `common`
role's smartd package — first writer wins). Polls run every 5 min by default and never wake
a sleeping disk. LXC guests skip (no visibility of host disks); `edge` opts out in
`host_vars` — eMMC has no SMART (health path: EXT_CSD wear read, research 28).

**Disk-health alarms.** The collector ships no alerts of its own, so the role installs
`/etc/netdata/health.d/smartctl.conf`: critical on a failed SMART self-assessment, warning
on ATA error-log entries (cumulative count), temperature (warn 55 C / crit 65 C) and SSD
endurance used (warn 80% / crit 95%). Like the UPS alarms they are **evaluation only**
(`to: sitemgr` — no delivery path on an unclaimed, LAN-only Parent); they surface in the
Alerts view, the API, and stream to the Parent. smartd (common role) remains the
daemon-side logger → journald → VictoriaLogs (ADR 36).

## Parameters

| Var | Default | Notes |
|---|---|---|
| `netdata_role` | `child` | `parent` accepts streams; `child` streams to `netdata_stream_target`. |
| `netdata_stream_target` | `""` | Parent `host:port`; empty on a `child` = standalone (no streaming). |
| `netdata_storage` | `dbengine` | `ram` on eMMC-only nodes. |
| `netdata_cpu_idle_states` | `true` | Per-core C-state residency charts (`cpu idle states` in `[plugin:proc:/proc/stat]`); the agent default is off and `auto` never creates them — only `yes` does ([research 40](../../../docs/research/40-netdata-cpu-cstates.md)). |
| `netdata_retention_tiers` | selected from `netdata_role` | The effective per-tier list (`time` + `size`, combined limits — the ceiling is the sum of the caps); `dbengine` only. Defaults to `netdata_retention_tiers_by_role[netdata_role]`; override only if a host's disk cannot carry its role's caps. |
| `netdata_retention_tiers_by_role` | `parent` → 14d/5GiB, 30d/2GiB, 365d/2GiB · `child` → 7d/256MiB per tier | The retention **policy**, keyed by role — the parent is the long-term store, a child a short-term forwarder. |
| `netdata_bind` | `127.0.0.1` | `[web] bind to` — a plain address, or Netdata's per-listener spec (`<ip>:<port>=<service>^SSL=force`); the parent lists two TLS-only listeners. |
| `netdata_port` | `19999` | Default web port. |
| `netdata_hostname` | `inventory_hostname` | `[global] hostname` — the dashboard label and the name the parent registers. Only written when it differs from the system hostname. Override on a host whose hostname is deliberately an FQDN (the FreeIPA server: `ipa`). |
| `netdata_tls` | `false` | Serve listeners over TLS and write the `[web] ssl` paths; the parent sets `true`. |
| `netdata_tls_cert` / `netdata_tls_key` | `/etc/netdata/ssl/{cert,key}.pem` | Self-signed certificate, generated once on the node when absent. |
| `netdata_stream_ssl` | `false` | Child only: append `:SSL` to the stream destination. |
| `netdata_proxmox_host` | `false` | Grants the `netdata` user `/etc/pve` read (parent on Proxmox). |
| `netdata_upgrade` | `false` | `true` re-runs the kickstart installer (`--reinstall`) for one run. |
| `netdata_upsd_address` | `""` | NUT daemon `host:port` to poll for UPS telemetry (`go.d/upsd.conf`); empty = no job. The parent sets `192.168.2.201:3493`. |
| `netdata_upsd_name` | `nut` | Job name in the rendered `go.d/upsd.conf`. **Use `local` when the node also runs `upsd`**: Netdata's go.d service discovery (`sd:net_listeners`) already configures a `local` job for any listener on port 3493, and a different name charts the same UPS twice. The parent sets `local`. |
| `netdata_smartctl_enabled` | bare-metal only | go.d `smartctl` collector job + disk-health alarms (`tasks/smartctl.yml`). Guests skip automatically (no visibility of host disks); `edge` opts out in `host_vars` — eMMC-only box, health via the EXT_CSD wear read (research 28). |

## Secrets

A single shared **stream API key** authenticates every child against the parent. It lives in
`homelab-bysxdb-kv` as `netdata-stream-api-key` (provisioned by
`scripts/New-HomelabNetdataStreamKey.ps1`) and is fetched at run time via
`azure.azcollection.azure_keyvault_secret` (`delegate_to: localhost`, `no_log`) on the parent and on
every streaming child — so the controller needs `AZURE_CLIENT_ID` / `AZURE_CLIENT_SECRET` /
`AZURE_TENANT_ID` set. **Rotation** = re-run the script with `-Force`, then re-run the playbooks.

## Idempotency

- The kickstart install is guarded by `stat /usr/sbin/netdata` — a converged node skips it.
- `ini_file` and `template` write only on change and notify a `netdata` restart.
- A child with an empty `netdata_stream_target` has any stale `stream.conf` removed, so leaving
  streaming really converges to standalone.
- A converged fleet re-runs with `changed=0` — except when `netdata_upgrade: true` is passed
  deliberately, which re-installs on purpose.

## Transport security

- **Dashboard — HTTPS only.** The parent's `19999` listener carries `^SSL=force`, so plain HTTP gets
  Netdata's `399` redirect to `https://` and never serves content in cleartext. The certificate is
  self-signed and generated on the node, so browsers warn.
- **Streaming — TLS only.** A dedicated `19996` listener also forces TLS; children append `:SSL` to
  the destination. The parent refuses plaintext streams.
- **Accepted residual (ADR 27):** the certificate is self-signed and children do **not** verify it
  (`ssl skip certificate verification = yes`), so the hop is encrypted against passive capture but
  not against an active MITM — pinning the parent certificate via `CAfile` is the tracked follow-up.
  The dashboard itself is still **unauthenticated**; UFW limits it to the LAN.

## Hosts

Applied by `playbook-pve1.yml` (parent), `playbook-pve2.yml` / `playbook-lab.yml` / `playbook-edge.yml`
(children). **The LAN fleet only** — `cloudlab` is never targeted (it sits outside the LAN and Tier A
already covers it, [ADR 27](../../../docs/decisions/27-monitoring-strategy.md)). The `nas` node (Beetle
M-III) joins as a child per [runbook 62](../../../docs/runbooks/62-truenas-scale-install.md) §6.2 after
the TrueNAS cutover (#187); the OPNsense router runs FreeBSD and needs its own path.

## Updating

To update an existing agent, opt in for one run:

```powershell
ansible-playbook ansible/playbooks/playbook-pve1.yml -e netdata_upgrade=true
```

That re-runs the official kickstart script with `--reinstall` (stable channel, telemetry off);
existing config is preserved and the task reports `changed` by design. Roll the parent first, then the
children.

## Alarms

Alarm **evaluation** is local; alarm **delivery** is not configured — every alarm carries
`to: sitemgr`, which has no destination on an unclaimed, LAN-only Parent, so results appear in the
console's Alerts view and through the API only. The notification path is deferred until the Home
Assistant VM exists ([#68](https://github.com/jaroslaw-bagnicki/Homelab/issues/68)) — don't wire a
mailer here. Six alarm templates apply to the UPS job: the agent's stock `upsd` set (battery charge,
10-minute load, collection staleness), the go.d collection-status alarm, and the role's two
power-state alarms (`upsd_ups_on_battery`, `upsd_ups_low_battery`).
