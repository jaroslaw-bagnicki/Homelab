# common

Base host identity and services applied to every managed host: sets the hostname to the inventory name, keeps `/etc/hosts`, the clock and the resolver sane, optionally enables mDNS, and installs the fleet SSH key for `fleetadm` ([ADR 28](../../../docs/decisions/28-fleet-admin-account-and-key.md)).

## Files

- `defaults/main.yml` — role parameters.
- `tasks/main.yml` — hostname, `/etc/hosts`, host resolver, UTC, NTP, Avahi, fleet key, OS patching (ADR 57), SMART disk health (smartd — run the block alone with `--tags smartd`).
- `handlers/main.yml` — restart the selected NTP service, restart the patch posture timer, restart smartd (tagged `smartd`).
- `templates/50unattended-upgrades.j2` — the role-owned UU policy (origins, blacklist, reboot window per class).
- `templates/patch-posture.{service,timer}.j2` — daily posture report into journald.
- `files/patch-posture.sh` — the posture reporter (one JSON line per run).
- `files/ssh/fleetadm.pub` — the committed fleet public key.

## Parameters

| Var | Default | Notes |
|---|---|---|
| `common_enable_avahi` | `false` | Install and enable `avahi-daemon` (`.local` mDNS); enabled in `host_vars` for the LAN nodes. |
| `common_dns_server` | `192.168.2.240` | Fleet resolver — Technitium on `edge` ([ADR 40](../../../docs/decisions/40-internal-dns-proxy-edge.md)). Empty disables the pin: `edge` (it *is* the resolver; the `technitium` role owns its file). Ignored on guests, which inherit the host's file. |
| `common_dns_search` | `internal` | Search suffix written next to the nameserver. |
| `common_ssh_fleet_key_options` | `no-port-forwarding,no-agent-forwarding,no-X11-forwarding` | `authorized_keys` restrictions for the fleet key. |
| `common_patch_enabled` | `true` | Master switch for the patching block (ADR 57). `false` on `nas` (until #187). |
| `common_patch_class` | `standard` | `standard` · `proxmox` · `edge` — selects the preset in `common_patch_class_presets`; set per host in `host_vars`. |
| `common_patch_origin_patterns` | preset | Effective UU `Origins-Pattern` — globs on the archive field (`archive=*-security` / `*-updates`); both distros carry the pocket suffix there (Debian `a=stable-security`, Ubuntu `a=noble-security`), which the previous literal archive names missed on Debian (ADR 57 amendment 2026-12-22); overridable per host. |
| `common_patch_package_blacklist` | preset | Effective UU `Package-Blacklist` (Proxmox stack on the `proxmox` class). |
| `common_patch_auto_reboot` | preset `true` | `Unattended-Upgrade::Automatic-Reboot`. |
| `common_patch_reboot_time` | preset | `Automatic-Reboot-Time` window — staggered on `pve1`/`pve2` so the cluster never reboots together. |
| `common_patch_reboot_with_users` | `true` | Reboot even with users logged in — the homelab leans in (ADR 57). |
| `common_smartd_enabled` | bare-metal only | Install `smartmontools` + run `smartd` (SMART disk health). Guests skip automatically (no visibility of host disks); `edge` opts out in `host_vars` — eMMC-only box, health via the EXT_CSD wear read (research 28). |

## Notes

- NTP is chosen from runtime state: `chrony` when `chrony.service` is running (e.g. Proxmox VE), otherwise `systemd-timesyncd`.
- The fleet key is written with `exclusive: true` — it is the only `authorized_keys` entry for `fleetadm`.
- Also writes `127.0.1.1 <hostname>` to `/etc/hosts` (sudo startup speed).
- **Resolver — hosts only, guests inherit.** The host's `/etc/resolv.conf` is written (replacing a `systemd-resolved` symlink rather than writing through it); containers skip the task, because PVE rewrites their `/etc/resolv.conf` from the host's own file at every start — the same host-vs-guest split as the clock ([#171](https://github.com/jaroslaw-bagnicki/Homelab/issues/171)).
- **An unreachable fleet resolver fails the run.** The probe (`wait_for` on `:53`, 3 s) stops the host before its file is replaced, so no host is ever pointed at a resolver that is not there. Raise the edge stack first ([runbook 37](../../../docs/runbooks/37-deploy-internal-access-stack.md) §1–§4), or pass `-e common_dns_server=` for a bootstrap before `edge` exists.
- **OS patching (ADR 57).** This role is the single owner of `unattended-upgrades` fleet-wide: `20auto-upgrades`, the role-owned `50unattended-upgrades` (per-class origins/blacklist/reboot window) and the timer. The daily `patch-posture` timer feeds VictoriaLogs via journald → Fluent Bit (ADR 36). `common_patch_enabled: false` is an active off-switch, not a skip: a `99homelab-patch-disabled` drop-in (lexically last in `apt.conf.d`) gates off the unattended run without modifying files the role does not own, the posture artifacts are removed, and `apt-daily.timer` index updates continue for other services.
- **Disk health (SMART).** Bare-metal hosts get `smartmontools` + `smartd` (`DEVICESCAN`, daily short self-test at 02:00 — ahead of the ADR 57 reboot windows — and `-m nomail`: the fleet has no local MTA, so alerts ride journald → Fluent Bit → VictoriaLogs, ADR 36). LXC guests skip automatically; `edge` opts out in `host_vars` because its only disk is eMMC, which SMART does not cover — its health path is the EXT_CSD wear read (research 28). Opting out is an active off-switch: a previously converged host gets smartd stopped and disabled. The systemd unit name is distro-dependent (`smartmontools.service` on Debian 13, `smartd.service` on Ubuntu — the daemon binary is `smartd` either way) and is detected at runtime from service facts after the package install, not hardcoded. The block's tasks and the restart handler are tagged `smartd` — iterate on it alone with `--tags smartd`.

---

[← Roles index](../README.md) · [← Ansible](../../README.md)
