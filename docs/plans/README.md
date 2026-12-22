# Plans

[← Back to docs](../README.md)

Multi-milestone rollout plans — the **order** in which workstreams are built, and the exit gate of each
milestone. A plan is sequencing only: design authority stays with the [ADRs](../decisions/README.md), and
where a plan and an ADR disagree the ADR wins.

| Plan | Scope | Status |
|---|---|---|
| [01 — Identity and access stack](01-identity-and-access-stack.md) | SSH host and agent certificates ([#161](https://github.com/jaroslaw-bagnicki/Homelab/issues/161)) → FreeIPA ([#164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164)) → Authentik ([#165](https://github.com/jaroslaw-bagnicki/Homelab/issues/165)) → human certificates ([#166](https://github.com/jaroslaw-bagnicki/Homelab/issues/166)) → workload identity ([#168](https://github.com/jaroslaw-bagnicki/Homelab/issues/168)) | 🔨 Active |
| [02 — 3-2-1 backup rollout](02-backup-3-2-1-rollout.md) | Off-site B2 foundation ([#241](https://github.com/jaroslaw-bagnicki/Homelab/issues/241)) → Authentik pair (runbook 59) → TrueNAS cutover ([#187](https://github.com/jaroslaw-bagnicki/Homelab/issues/187)) → local copy leg → fleet backup jobs → automation ([#13](https://github.com/jaroslaw-bagnicki/Homelab/issues/13)) → deferred consumers ([#199](https://github.com/jaroslaw-bagnicki/Homelab/issues/199)/[#62](https://github.com/jaroslaw-bagnicki/Homelab/issues/62)) | 🧠 Authored, pending review |
