# TrueNAS SCALE on the Beetle — OMV Superseded, ML110 Decommissioned

**Date:** 2026-12-31  
**Status:** Accepted (operator acceptance at PR #279 review, 2026-12-31)  
**Supersedes:** [ADR 29](29-nas-backup-target-beetle-m3-omv.md) (the OS choice only — its ML110-retirement consequence is restored by the 2027-01-02 amendment below)  
**Amends:** [ADR 31](31-static-address-scheme.md) (the ML110's `.210` occupancy)  
**Amended:** 2026-12-31 — decision 5 **reversed at operator direction**: fleet integration
(SSH CA host certificate + user-CA trust, Netdata child, Fluent Bit, `nas.internal`) **is**
performed per runbook 62 §6; the shared base roles stay excluded; the update-overwrite risk is
accepted and recorded in Consequences.
**Amended:** 2026-12-31 — DB-tracked state is converged via the API-driven recipe
`ansible/workloads/truenas/` (runbook 62 §5): the API is the single writer for middleware state,
re-runnable to correct manual drift; REST transport on the 25.10 pin, WebSocket migration
required before any 27.x upgrade.
**Amended:** 2027-01-02 — decision 2 **reversed at operator direction** (ruling dated
2026-12-29): the ML110 is **decommissioned**, not retained as standby — the emergency-fallback
role is withdrawn (Beetle `nas` is the successor) and its Goodram C40 OS disk is reused as the
Z440 LLM node boot disk ([research 67](../research/67-z440-hardware-diagnostic.md)); the
ADR 23 / idea 17 amendment remains a follow-up.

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
automation posture. The rescopes recorded in #187 are reflected below:
RAM 8 → 16 GB **deferred** (operator decision 2026-12-31); OMV treated as **dead** (2026-12-22);
FreeIPA withdrawn ([ADR 55](55-withdraw-freeipa-domain.md)) with the identity leg **deferred**;
[ADR 50](50-backblaze-b2-offsite-backup.md)'s B2 off-site covers the backup streams only, not
`md0` — after the M2 re-pool, `md0` data is unrecoverable (operator-accepted risk, 2026-12-31).

## Decision

1. **TrueNAS SCALE is the Beetle's NAS OS**, superseding
   [ADR 29](29-nas-backup-target-beetle-m3-omv.md)'s OMV choice. Addressing and hostname are
   unchanged ([ADR 31](31-static-address-scheme.md) /
   [ADR 33](33-fleet-node-hostnames.md)); the M1 procedure is
   [runbook 62](../runbooks/62-truenas-scale-install.md).
2. **The ML110 is decommissioned** (operator ruling 2026-12-29, reversing the standby retention
   originally recorded here on 2026-12-31): the emergency-fallback role is withdrawn — the Beetle
   `nas` is the successor — and its Goodram C40 OS disk is reused as the Z440 LLM node boot disk
   ([research 67](../research/67-z440-hardware-diagnostic.md)). This restores ADR 29's
   retirement consequence; the `.210` handling stays as recorded in
   [ADR 31](31-static-address-scheme.md)'s own amendment log; the ADR 23 / idea 17 amendment
   remains a follow-up.
3. **Delivery is milestone-gated**: M1 is non-destructive; M2 is the destructive re-pool plus the
   first workload backup. **After the re-pool, data previously on `md0` is unrecoverable** —
   operator-accepted risk (2026-12-31); no rollback copy is staged.
4. **The cutover proceeds on 8 GB**; the 16 GB upgrade is a post-cutover follow-up.
5. **Fleet integration is performed** per runbook 62 §6: step-ca SSH host certificate + fleet
   user-CA trust, Netdata child streaming to the `pve1` parent, Fluent Bit shipping to
   VictoriaLogs, and `nas.internal` exposure. The shared base roles still must not run against
   TrueNAS (middleware owns `/etc`); the integrations are applied on top of the appliance and
   **re-verified after every TrueNAS update** — sshd drop-ins and apt packages may be overwritten;
   that risk is accepted (2026-12-31 reversal of the earlier exclusion). NUT rides TrueNAS's
   native UPS service ([ADR 39](39-nut-host-native.md) unaffected).
6. **No identity configuration at cutover** — the identity leg stays with #278;
   [ADR 34](34-lan-tls-only.md)'s encrypted-storage requirement still binds consumers when they
   re-point.

## Consequences

- **ZFS on the mirror** — checksums, scrub, snapshots and `send`/`recv` become available on the
  backup target; ADR 34's encrypted-storage requirement becomes a supported product feature once
  the identity leg lands.
- **Appliance upgrades are whole-system events** — a failed TrueNAS upgrade takes the backup
  target with it; config backups (runbook 62 §7) are the mitigation, and the §6 integrations
  (sshd drop-in, apt-installed Netdata/Fluent Bit) must be **re-verified after every update** —
  middleware may overwrite them; that risk is accepted (2026-12-31).
- **Base roles stay excluded for `nas`** — the shared roles manage middleware-owned config, so
  they must not run against TrueNAS; the §6 integrations are applied manually on top. A role that
  "sort of runs" against an appliance is worse than a documented exclusion.
- **8 GB sits at the documented floor** — performance risk accepted; the 16 GB upgrade is
  scheduled once the cutover is stable.
- **After M2, data previously on `md0` is unrecoverable** — operator-accepted risk (2026-12-31);
  with the ML110 decommissioned (2026-12-29 ruling) there is no second-NAS fallback — recovery
  relies on the [ADR 50](50-backblaze-b2-offsite-backup.md) off-site copies.
- **ADR 29 is superseded** on the OS choice only (its hardware findings stand; its
  ML110-retirement consequence is restored by the 2027-01-02 amendment) and **ADR 31 is
  amended** (decision 2) — no two NAS truths remain in the docs.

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

- [Issue #187](https://github.com/jaroslaw-bagnicki/Homelab/issues/187) (milestones M1/M2, rescopes) · [#278](https://github.com/jaroslaw-bagnicki/Homelab/issues/278) (fleet propagation + identity leg)
- [Idea 17 — TrueNAS vs OMV](../ideas/17-truenas-vs-omv-nas-os.md) (the analysis that fed this decision) · [research 32](../research/32-wincor-beetle-m3-hardware-diagnostic.md) (hardware)
- [ADR 29](29-nas-backup-target-beetle-m3-omv.md) (superseded) · [ADR 31](31-static-address-scheme.md) (amended) · [ADR 34](34-lan-tls-only.md) · [ADR 55](55-withdraw-freeipa-domain.md) · [ADR 56](56-mit-kdc-kerberized-smb.md) · [ADR 39](39-nut-host-native.md) · [ADR 49](49-backup-3-2-1-strategy.md) · [ADR 50](50-backblaze-b2-offsite-backup.md)
- [Runbook 62 — TrueNAS SCALE M1 install](../runbooks/62-truenas-scale-install.md) · [runbook 32 — Beetle OMV setup](../runbooks/32-beetle-m3-omv-setup.md) (to be rewritten, separate work)
