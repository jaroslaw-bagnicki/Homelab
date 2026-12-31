# TrueNAS SCALE on the Beetle — OMV Superseded, ML110 Retained as Standby

**Date:** 2026-12-31  
**Status:** Accepted (operator acceptance at PR #279 review, 2026-12-31)  
**Supersedes:** [ADR 29](29-nas-backup-target-beetle-m3-omv.md) (the OS choice and the ML110-retirement consequence)  
**Amends:** [ADR 31](31-static-address-scheme.md) (the ML110's `.210` occupancy)

---

## Context

[Idea 17](../ideas/17-truenas-vs-omv-nas-os.md) (2026-11-07) is the **analysis that informed this
decision** — it weighed the options (C: a full TrueNAS cutover on the Beetle; A: the ML110 held
as a powered-off standby; A2: a rehearsal before the cutover) and leaned to C, but took no
decision itself; **this ADR is the decision authority**. The driver is **experience with an
enterprise-grade NAS appliance**, not a bug report: OMV works. [Issue #187](https://github.com/jaroslaw-bagnicki/Homelab/issues/187)
structured the delivery into milestones (2026-12-31): M1 initial install, M2 destructive re-pool +
first workload backup, fleet-wide propagation split into
[#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278).

This ADR supersedes [ADR 29](29-nas-backup-target-beetle-m3-omv.md)'s OS choice. Its hardware and
backup-target-role findings stand; what changes is the OS, the ML110's retirement, and the
automation posture. The rescopes recorded in #187's banners are binding and reflected below:
RAM 8 → 16 GB **deferred** (operator decision 2026-12-31); OMV treated as **dead** (2026-12-22);
FreeIPA withdrawn ([ADR 55](55-withdraw-freeipa-domain.md)) with the identity leg **deferred**;
the `md0` working-set disposition plus a staged, **verified** rollback copy required **before**
the destructive re-pool; [ADR 50](50-backblaze-b2-offsite-backup.md)'s B2 off-site covers the
backup streams only, not `md0`.

## Decision

1. **TrueNAS SCALE is the Beetle's NAS OS**, superseding ADR 29's OMV choice. The M1 install
   procedure is [runbook 62](../runbooks/62-truenas-scale-install.md); the static `192.168.2.209`
   and hostname `nas` are unchanged ([ADR 31](31-static-address-scheme.md),
   [ADR 33](33-fleet-node-hostnames.md) untouched in that respect).
2. **The ML110 is retained as a powered-off standby**, amending ADR 29's "ML110 retires"
   consequence and ADR 31's "`.210` occupied until retirement": the standby re-addresses to a
   free `20x` (`.203`–`.208`) at the console with the NIC unplugged **before its next boot**,
   freeing `.210` for VM 210, and is boot-tested (boot-and-serve-one-file) before the cutover.
3. **Milestone delivery with hard gates.** M1 (runbook 62) is non-destructive — the Seagates stay
   disconnected. M2 (the destructive ZFS mirror re-pool of the 2× Seagate ST1000VT001 + first
   workload backup) is gated on **this ADR being Accepted** and on the **`md0` working-set
   disposition resolved with a staged, verified rollback copy** (a restore proof, not a copy exit
   code). After the re-pool the rollback is the staged copy only. The M2 procedure takes the next
   free runbook number.
4. **The cutover proceeds on the current 8 GB** — the 8 → 16 GB DDR4 upgrade is deferred
   (operator decision 2026-12-31) to a post-cutover follow-up; 8 GB is TrueNAS's documented
   floor and the risk is accepted knowingly.
5. **The appliance tax is accepted explicitly.** `nas` leaves uniform Ansible management —
   `playbook-nas.yml` must not run against TrueNAS; console + UI are the management plane until
   [#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278) defines the supported access
   path. The **Ansible exclusion is decided here**; the **monitoring/log-shipping exception for
   the TrueNAS appliance remains DEFERRED to #278 (its owner)** —
   [ADR 27](27-monitoring-strategy.md) and [ADR 36](36-log-collector-fluentbit.md) are **not
   amended** by this ADR. NUT survives natively — TrueNAS ships a UPS service, so
   [ADR 39](39-nut-host-native.md) is unaffected.
6. **No identity configuration at cutover.** FreeIPA stays withdrawn (ADR 55); the identity leg —
   [ADR 56](56-mit-kdc-kerberized-smb.md)'s bare MIT KDC POC vs an interim plain share with an
   [ADR 34](34-lan-tls-only.md) exception row — is **undecided** and tracked in #278. ADR 34's
   storage requirement (NFSv4 `krb5p` / encrypted SMB) still binds consumers when they re-point.
7. **Backup coverage is unchanged in shape**: restic + B2 off-site
   ([ADR 49](49-backup-3-2-1-strategy.md)/[ADR 50](50-backblaze-b2-offsite-backup.md)) cover the
   backup streams, not `md0`; the `md0` rollback is the staged copy from gate 3.
8. **Record**: runbook 62 (M1) ships with this ADR; the runbook 32 rewrite and the
   `docs/overview.md` / `docs/hardware.md` updates are separate #187 Record work, done when the
   cutover executes.

## Consequences

- **ZFS on the mirror** — checksums, scrub, snapshots and `send`/`recv` become available on the
  backup target; ADR 34's encrypted-storage requirement becomes a supported product feature once
  the identity leg lands.
- **Appliance upgrades are whole-system events** — a failed TrueNAS upgrade takes the backup
  target with it; config backups (runbook 62 §8) are the mitigation.
- **An explicit automation exception for `nas`** — a role that "sort of runs" against an appliance
  is worse than a documented exclusion; this ADR is that record.
- **8 GB sits at the documented floor** — performance risk accepted; the 16 GB upgrade is
  scheduled once the cutover is stable.
- **After M2 the way back is the staged copy only** — which is why gate 3 demands a verified
  restore proof before any pool destruction.
- **The standby rots silently unless exercised** — the boot-and-serve-one-file test is scheduled
  before the cutover and periodically after.
- **ADR 29 is superseded** (OS choice + ML110 retirement only; its hardware findings stand) and
  **ADR 31 is amended** (decision 2) — no two NAS truths remain in the docs.

### Alternatives Considered

- **Keep OMV, tightened (idea 17 option D)** — rejected: nothing is broken; the driver is
  appliance experience, which option D cannot deliver.
- **ZFS under the existing management (idea 17 option B)** — kept as the fallback if the
  appliance tax proves more obstacle than product.
- **Unraid** — rejected in ADR 29 (licence cost); unchanged.
- **Defer the cutover until 16 GB or until identity is settled** — rejected by the operator
  decisions of 2026-12-22/31: OMV is dead, the RAM upgrade is deferred, and the identity leg is
  tracked separately in #278.

## References

- [Issue #187](https://github.com/jaroslaw-bagnicki/Homelab/issues/187) (milestones M1/M2, binding rescopes) · [#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278) (fleet propagation + identity leg)
- [Idea 17 — TrueNAS vs OMV](../ideas/17-truenas-vs-omv-nas-os.md) (the analysis that fed this decision) · [research 32](../research/32-wincor-beetle-m3-hardware-diagnostic.md) (hardware)
- [ADR 29](29-nas-backup-target-beetle-m3-omv.md) (superseded) · [ADR 31](31-static-address-scheme.md) (amended) · [ADR 34](34-lan-tls-only.md) · [ADR 55](55-withdraw-freeipa-domain.md) · [ADR 56](56-mit-kdc-kerberized-smb.md) · [ADR 39](39-nut-host-native.md) · [ADR 49](49-backup-3-2-1-strategy.md) · [ADR 50](50-backblaze-b2-offsite-backup.md)
- [Runbook 62 — TrueNAS SCALE M1 install](../runbooks/62-truenas-scale-install.md) · [runbook 32 — Beetle OMV setup](../runbooks/32-beetle-m3-omv-setup.md) (to be rewritten, separate work)
