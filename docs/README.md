# Docs

[← Back to Home](../README.md)

---

| Area | Description |
|---|---|
| [Overview](overview.md) | Homelab at a glance — nodes, workloads, observability, topology |
| [Hardware](hardware.md) | Per-node hardware inventory + network appliances |
| [Decisions](decisions/README.md) | Architecture Decision Records (ADRs) — settled design rationale in MADR format |
| [Ideas](ideas/README.md) | Pre-decision brainstorming — ideas, possibilities, and early-stage exploration |
| [Research](research/README.md) | Exploratory research — topic investigations, comparisons, trade-off analyses |
| [Runbooks](runbooks/README.md) | Step-by-step implementation and operational guides |
| [Plans](plans/README.md) | Multi-stage rollout plans — the order workstreams are built in, and each stage's exit gate |
| [Reports](reports/README.md) | Project quality assessments — point-in-time reviews of process, docs, and IaC |
| [Workloads](workloads.md) | Self-contained Ansible workload recipes — index, conventions, and deployment references |
| [Identity & auth model](identity.md) | Who is who and how each principal proves it — PKI, FreeIPA, Authentik, SSH certs, workload identity; the ADRs are the authority |
| [Private CA signing kit](ca-signing-kit/README.md) | Two kits: **v1 IronKey** (active, air-gapped) and **v2 token** (dormant, needs an NFC+) — create the root once, sign the CAs under it |
