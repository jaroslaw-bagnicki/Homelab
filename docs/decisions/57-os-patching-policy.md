# OS Patching Policy — Unattended-Upgrades Fleet-Wide, Reboots Enabled, Posture Visible

**Date:** 2026-12-13  
**Status:** Accepted

> Renumbered 55 → 57 on 2026-12-20: `main` took ADR 55 (FreeIPA withdrawal) and ADR 56 (MIT KDC) while this was in review. The decision date is unchanged.
>
> Amended 2026-12-20: the `rhel`/`ipa` alert-only class below is **moot** — FreeIPA was withdrawn before this landed ([ADR 55](55-withdraw-freeipa-domain.md), teardown per [runbook 52](../runbooks/52-retire-freeipa-domain.md)) and no `ipa_host` follow-up will come. The table row and the exceptions list stay as the record of the 2026-12-13 decision; the patched fleet is now the six Debian/Ubuntu hosts plus `nas` (manual, until #187).
>
> Amended 2026-12-20 (PR #219 review): the opt-out is an **active off-switch**, not a skip — `common_patch_enabled: false` gates off the unattended run via a lexically-last override drop-in (`99homelab-patch-disabled`) and removes the posture reporter, without modifying files the role does not own; APT index maintenance continues.
>
> Amended 2026-12-22: origins are matched with `Unattended-Upgrade::Origins-Pattern` globs on the archive field — `origin=${distro_id},archive=*-security` / `*-updates` — replacing the first landing's `Allowed-Origins` literal archive names. Both fleet distros carry the pocket suffix in the archive field but under different names (Debian `a=stable-security`, Ubuntu `a=noble-security`), so the literal `${distro_codename}-security` name never existed on Debian and **nothing auto-installed on Debian hosts** while posture kept reporting the pending counts (found by the #215 nightly follow-up check: pve1/pve2 13 security pending each, `auth` 43). Ubuntu was unaffected. The class table below states the intent — `${distro_id}` `-security` + `-updates` — which is unchanged; only the matching mechanism was wrong. Verified against live `apt-cache policy` metadata on pve1 (Debian) and lab (Ubuntu) using UU's own fnmatch semantics: the globs match exactly the security+updates repos on both distros and nothing else.

---

## Context

The fleet had **no patching policy** ([issue #215](https://github.com/jaroslaw-bagnicki/Homelab/issues/215)):
patching appeared only as one-off runbook steps, and `unattended-upgrades` existed on just two
nodes — `lab` (hand-built from [runbook 01](../runbooks/01-init.md) §6.3, invisible to Ansible) and
`edge` (six lines in the `edge_host` role). The other four Debian/Ubuntu hosts (`pve1`, `pve2`,
`vtstack`, `ca`) had no package and a **zero-byte `/etc/apt/apt.conf.d/20auto-upgrades`** — a file
that looks configured and does nothing — and on the LXCs even the package index went stale because
nothing set `APT::Periodic::Update-Package-Lists`.

Measured 2026-12-13, before a manual sweep: `ipa` 312 pending / 259 security (Critical: `389-ds-base`),
`pve1`/`pve2` 93/91 pending (40 security each), `vtstack`/`ca` 70/69 (36 security, index 28/20 days
stale), `lab` 87 with kernel drift (`6.8.0-155` installed, `-151` running), `edge` 3 with kernel
drift. All patched by hand that day; without a policy the same drift returns within weeks.
Discovery also depended on someone asking — no pending-patch signal reached Netdata or
VictoriaLogs ([ADR 27](27-monitoring-strategy.md) defers alarm delivery), so a Critical advisory sat
unseen.

## Decision

**One owner, per-class policy, reboots in, visibility out.** The `common` Ansible role owns
`unattended-upgrades` on every Debian/Ubuntu host — the package, `20auto-upgrades`, the role-owned
`50unattended-upgrades`, the timer, and a daily posture report. `host_vars` pick the class
(`common_patch_class`); `common_patch_enabled: false` opts a host out. A freshly rebuilt host
converges with zero manual patching steps.

| Class | Hosts | Auto-installed origins | Reboot | Settled exceptions |
|---|---|---|---|---|
| `standard` | `lab`, `vtstack`, `ca` | `${distro_id}` `-security` + `-updates` | automatic, window `04:00`, even with users logged in | — |
| `proxmox` | `pve1` `03:00` · `pve2` `05:00` | Debian `-security` + `-updates` only | automatic, staggered windows | Proxmox-origin packages stay out of the auto set (`pve-manager`, `proxmox-kernel-helper`, `corosync-qdevice` blacklisted) so the cluster never half-upgrades; staggered windows reboot one node at a time — quorum 2/3 holds through the edge QDevice ([ADR 47](47-second-proxmox-node-cluster-qdevice.md)) |
| `edge` | `edge` | Debian `-security` + `-updates` | automatic, window `04:30` | sole fleet resolver and QDevice arbitrator: its ~72 s reboot blackholes DNS for every host, so a deep-night window only |
| `rhel` | `ipa` | none — alert-only | `dnf-automatic` security mode + `needs-restarting`-driven reboot | `ipa-server` is never auto-installed — it can leave the CA schema behind without a following `ipa-server-upgrade`; lands with the `ipa_host` role follow-up |
| `omv` | `nas` | stable/security only; the backports kernel stays blacklisted ([runbook 32](../runbooks/32-beetle-m3-omv-setup.md)) | manual | out of scope until the OMV → TrueNAS replacement ([#187](https://github.com/jaroslaw-bagnicki/Homelab/issues/187)) |
| excluded | `router` (OPNsense, FreeBSD, REST-managed), `cloudlab` (decommissioning) | — | — | — |

**Visibility.** A daily `patch-posture.timer` on each patched host emits one JSON line — pending
total, security count, reboot-required, running vs installed kernel, apt index age — to journald
under `SyslogIdentifier=patch-posture`, which Fluent Bit ships to VictoriaLogs
([ADR 36](36-log-collector-fluentbit.md)). Posture is queryable from the log store, and
`Unattended-Upgrade::SyslogEnable "true"` puts every UU run line there too.

**Retired duplication.** `lab`'s hand-built config (runbook 01 §6.3) and the six UU lines in
`edge_host` are removed; the class toggle in `host_vars` is the single switch.

**Deferred.** The weekly agentic review loop (item 5 of #215) cannot start until the
OpenClaw / Hermes Agent runtime exists in the homelab ([ADR 15](15-copilot-desktop-agentic.md),
[research 19](../research/19-copilot-desktop-agentic.md), parked in Not Scheduled) — split into its
own issue when that runtime lands.

## Consequences

- A patched fleet with a signal: pending counts, reboot-required flags, kernel drift and stale
  indices are queryable in VictoriaLogs daily instead of discovered by hand.
- Automatic reboots mean security updates actually take effect instead of ageing in `/boot`; the
  per-class windows keep cluster quorum (ADR 47) and the fleet resolver out of unplanned outages.
- One role owns the policy — a rebuilt host converges with no manual step, and the zero-byte
  `20auto-upgrades` trap is gone.
- `ipa` stays alert-only until the `ipa_host` follow-up lands, `nas` until #187 — recorded here so
  the gap is deliberate, not drift.
- Cost: unattended runs and reboots on a schedule the homelab accepts; Proxmox-stack updates become
  a conscious maintenance act rather than silent.

### Alternatives considered

- **Stock per-node UU configs** (what `lab`/`edge` ran blind): rejected — two divergent stock files,
  no reboot policy, no fleet signal, invisible to Ansible.
- **Alert-only everywhere**: rejected — the measured drift (259 security pending on `ipa`, kernel
  drift on `lab`/`edge`) is exactly what automatic installs prevent; the homelab leans in.
- **Netdata custom collector for the posture**: considered, deferred — the journald → Fluent Bit →
  VictoriaLogs path (ADR 36) already ships the line with zero new machinery, and Netdata can chart
  it from the same source later.

---

## References

- [Issue #215](https://github.com/jaroslaw-bagnicki/Homelab/issues/215) — the originating record with the 2026-12-13 measurements
- [ADR 27](27-monitoring-strategy.md) — two-tier monitoring; alarm delivery deferred
- [ADR 36](36-log-collector-fluentbit.md) — Fluent Bit → VictoriaLogs, the posture path
- [ADR 47](47-second-proxmox-node-cluster-qdevice.md) — QDevice quorum 2/3, why the pve reboots stagger
- [ADR 15](15-copilot-desktop-agentic.md) · [research 19](../research/19-copilot-desktop-agentic.md) — the parked agent runtime the weekly review loop waits on
- [Runbook 01](../runbooks/01-init.md) §6.3 (retired hand-built UU) · [runbook 32](../runbooks/32-beetle-m3-omv-setup.md) (OMV backports trap)
