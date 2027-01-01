# 66 — Dedicated Ansible Control Node

**Sources**: repo ADRs 10/28/31/33/38/41/52/57/60/61, [research 62](62-deployment-authority-split.md), `ansible/README.md`, `ansible/inventory.ini`, `ansible/host_vars/ca.yml`, [runbook 57](../runbooks/57-authentik-stepca.md) · official Ansible community docs, Red Hat AAP security/hardening guides, `community.hashi_vault` collection docs, Smallstep step-ca provisioner docs, AWX/Semaphore project pages (all read 2027-01-01; links in [§7](#7--sources)).

**Scope**: *where `ansible-playbook` runs from* — the machine that holds the fleet-root-equivalent SSH identity and executes host-state playbooks. Tool choice for the ADR 60 workload control plane (Komodo vs Arcane vs Portainer CE) is explicitly out of scope and stays deferred.

**Status**: 📝 Research — **proposal only**. No ADR, no implementation, no live changes. If the operator accepts the direction, the ADR is authored in the same PR per the co-authoring pattern.

---

## Decision summary

| Question | Research assessment |
|---|---|
| Is a dedicated control node practical for this fleet? | **Yes** — the fleet is ~10 SSH-managed nodes on one LAN; ansible-core needs nothing but Python + SSH |
| What should it be? | An **unprivileged LXC on `pve2`** (Debian 13, ~2 vCPU / 2 GB, no Docker), hostname `ansible` per ADR 33 — not dedicated hardware, not a UI platform |
| Which identity does it use? | The **`automation` principal already reserved by ADR 41** (mapped to `fleetadm` on every host, allowed by the CA's SSH policy) — the control node becomes the holder of the `automation` JWK provisioner credential and self-issues ≤ 8 h certificates |
| Where do deploy-time secrets come from? | **Vault AppRole** via the official `community.hashi_vault` collection — sequenced **after** the #269 per-workload AppRole migration so playbook runs are LAN-only per ADR 61's driver; AKV via Azure SP is the interim option |
| Does the workstation stop deploying? | **No — it keeps the break-glass path** (fleet key + operator Authentik principal). Daily runs move to the control node; the workstation remains the fallback, exactly as ADR 41 intends for the fleet key |
| Does a UI platform (AWX/Semaphore) fit? | **No** — UI-driven runs bypass the PR review gate that ADR 60 makes non-negotiable; scheduling needs are covered by systemd timers |
| What is the blast-radius win? | The fleet-root-equivalent credential stops living on a general-purpose workstation — the exact exposure ADR 41 was written to shrink |

## §1 — Context: the current model and its strains

Today the control node is **the operator's LAN workstation** (Windows + dev container/WSL): `ansible/README.md` states all nodes "are only reachable from a workstation on `192.168.2.0/24` — run their playbooks there", and ADR 28 records the same split (dev container for the VPS, LAN workstation for physical hosts). Every run loads a fleet-root-equivalent identity into that workstation's `ssh-agent` — the `automation` certificate (ADR 41) daily, the break-glass fleet key on demand.

Strains as the fleet grows:

- **Credential blast radius.** The workstation is a general-purpose machine (browser, email, AI agent sessions). ADR 41's entire premise is that one shared permanent root-equivalent key on such a machine is the fleet's biggest exposure; short-lived certs shrink the *time* window but the credential still transits the workstation on every run.
- **Environment drift.** Ansible version, collections and Python live in a dev container governed by ADR 52's dependency cadence — a moving target for the machine that defines fleet state.
- **No always-on path.** Scheduled drift detection (`--check`/`--diff` on a timer) is impossible while the control node sleeps.
- **Secrets path crosses the WAN.** Every playbook run today fetches secrets from Azure Key Vault via `azure.azcollection` (ADR 61 context) — a public-cloud dependency ADR 61 has already decided to remove.

What already exists and makes this cheap: ADR 41 reserved an **`automation` principal** mapped to `fleetadm` on every host and allowed by the CA's `authority.policy.ssh`; the `step_ca_ssh_hosts` allow-list in `host_vars/ca.yml` automatically covers any new `[proxmox_guests]` member; and the fleet already runs the LXC+Docker/base-role pattern this guest would reuse.

## §2 — Options compared

| Option | Credential containment | Review gate | Ops burden | Verdict |
|---|---|---|---|---|
| **A. Status quo** — workstation runs everything | Weak — fleet-root identity transits a general-purpose machine on every run | Live `--diff` (current) | None new | Rejected — the exposure ADR 41 exists to shrink; no scheduling; drift-prone environment |
| **B. Dedicated LXC control node, ansible-core CLI** | Strong — one hardened, minimal, always-on host holds the `automation` credential | Live `--diff` over SSH, unchanged | Low — one more guest in the existing pattern | **Recommended** |
| **C. AWX** (upstream of Red Hat AAP) | Strong | **At risk** — UI/job-template runs can bypass PR review | High — Kubernetes or compose stack, plus a database | Rejected — ops burden and review-gate conflict; project release cadence reported stalled since 2024 (vendor comparisons, unverified) |
| **D. Semaphore CE** (MIT, single binary) | Strong | **At risk** — same UI-driven concern as C | Low | Rejected for now — revisit only if scheduling/RBAC needs outgrow systemd timers |
| **E. Converge with the ADR 60 control plane** (one box for host state + workloads) | Strong | Preserved only if PR-gated | Couples two deferred decisions | Rejected — different layer (host state vs container lifecycle); ADR 60's tool choice stays independent |

Official guidance supports B's shape: the Ansible community docs define the control node as any UNIX-like machine with Python + SSH and recommend a dedicated machine when multiple people/processes are involved; Red Hat's AAP hardening guide recommends placing the control node in the same subnet as managed nodes, restricting managed-node logins to the controller's origin, centralizing logs, and hardening the OS (CIS/STIG) — all directly adaptable to option B at homelab scale.

## §3 — The proposal (option B)

**Placement.** Unprivileged LXC on **`pve2`** — `pve1`'s memory is committed to the Home Assistant guests (ADR 43 amendment, overview), while `pve2` already hosts `auth`, `pwdman` and `vault`. Debian 13 like the rest of the fleet, hostname **`ansible`** (ADR 33), ~2 vCPU / 2 GB RAM, **no Docker** (ansible-core needs none). Guest ID and address are an implementation choice pinned in the setup issue per ADR 31 — free slots include `.216`, `.219` (21x block), `.251–.254` (pve2's 25x block) and retired `.213`. Note: recent guests (`pwdman` LXC 217, `vault` LXC 218) sit on `pve2` with 21x addresses, so the block rule has bent in practice — the setup issue must pin ID + address explicitly rather than derive them.

**Identity.** The control node holds the **`automation` JWK provisioner credential** (in AKV today, Vault after #269) and self-issues short-lived SSH certificates under the `automation` principal — the path ADR 41 already defines ("routine automation runs under its own `automation` principal, mapped to `fleetadm` on every host"). Smallstep's docs confirm JWK provisioners sign SSH certificates for exactly this machine-automation case (Ansible named explicitly), with the caveat that SSH certs are **re-issued, not renewed** — which fits the ≤ 8 h lifetime + self-issue pattern. The workstation keeps the operator's Authentik principal (`step ssh login --provisioner authentik`, runbook 57) for interactive SSH *to* the control node, and the break-glass fleet key for emergencies. Open refinement: ADR 41's revocation is class-level, so consider splitting `automation` into per-consumer principals (control node vs ad-hoc workstation automation) when the ADR is authored.

**Inventory & provisioning.** Add the guest to `[proxmox_guests]` in `inventory.ini` — the `step_ca_ssh_hosts` allow-list (`physical + proxmox_guests + truenas`) then covers its host certificate automatically. Bootstrap once from the workstation with the break-glass fleet key (the ADR 28 first-contact path), then a new `playbook-ansible.yml` chaining `common` → `ca_trust` → `security` → `fluentbit` (no `docker_host`, no Arc). Thereafter the control node manages itself and the fleet.

**Secrets.** Recommend sequencing **after** the #269 per-workload AppRole migration: the control node gets its own AppRole and playbooks read Vault via the official `community.hashi_vault` lookup collection — playbook runs become LAN-only, fulfilling ADR 61's drop-the-public-cloud driver. Interim option (if the control node lands first): an Azure service principal on the control node keeps AKV working, at the cost of keeping the WAN dependency ADR 61 is removing.

**Operator workflow.** Unchanged in shape: SSH to the control node (Authentik principal), `tmux`, run `ansible-playbook … --diff` **bare** — the AGENTS.md live-run rule is preserved, just from a different terminal. AI agent sessions are an open question (§6): run on the control node under `agent-ai`, or keep running on the workstation and SSH in.

**Hardening** (Red Hat AAP guidance adapted): same subnet as managed nodes ✅ (it is LAN-only); narrow managed-node SSH origin — the `security` role's `security_ufw_allow_ssh_from` is currently `192.168.2.0/24` fleet-wide and could become *control-node IP + break-glass workstation*; centralized logging via the fleet's existing `fluentbit` → VictoriaLogs pattern; OS patching class per ADR 57; no internet exposure, minimal services. The control node becomes crown jewels — root-equivalent on every host — so it gets `ca`-grade treatment: no agent tooling with broad read access, no browsing, nothing but SSH in and HTTPS out to Vault/CA.

**Scheduling & drift.** systemd timers running periodic `--check`/`--diff` reports (mailed or logged to VictoriaLogs) replace the missing always-on path — no UI, so the PR stays the only review gate (ADR 60 non-negotiable).

**Fallback & DR.** The workstation **keeps** the break-glass fleet-key path — do not remove it. Control-node loss means no deploys until rebuilt; rebuild = fresh LXC + repo clone + certificate issuance, i.e. the same DR motion as any fleet guest.

## §4 — Implementation sketch (phases, each its own PR/issue)

1. **Setup issue** — create the LXC on `pve2`, pin ID/address per ADR 31, one-time bootstrap from the workstation, `inventory.ini` + `host_vars/ansible.yml` + `playbook-ansible.yml`, overview/hardware state-doc rows.
2. **Identity** — move the `automation` JWK credential to the control node (AKV today / Vault after #269); port the workstation's PowerShell identity loaders (`Get-HomelabSshAgentCert.ps1` pattern) to shell equivalents on the guest.
3. **Secrets** — AppRole + `community.hashi_vault` lookups replace `azure.azcollection` in the playbooks (lands with/after #269).
4. **Cutover** — daily runs move to the control node; workstation retains break-glass; update `ansible/README.md`'s control-node note, the `fleet-connect` skill, and affected runbooks.
5. **Hardening** — narrow SSH origin on managed nodes; confirm fluentbit streaming; optional systemd-timer drift reports.

## §5 — Sequencing against ADR 60 / ADR 61

ADR 60 moves *workload* deployments to a GitOps control plane and leaves Ansible owning **host state only** — so this control node's job is the narrower, infrequent host-config half. That is an argument for a lightweight LXC, not hardware, and for **not** converging the two systems (option E). ADR 61's Vault migration (#268 done, #269 AppRoles pending) is the natural predecessor: landing the control node after #269 means its first day already has a LAN-only secrets path.

## §6 — Open questions

- **Guest ID/address and node** — pinned in the setup issue (pve2 recommended; `.216`/`.219`/`.251–.254` candidates).
- **AI agent sessions** — move onto the control node under `agent-ai`, or keep on the workstation and SSH in? Affects the AGENTS.md live-run workflow.
- **`automation` principal split** — one class principal (ADR 41 status quo) vs per-consumer principals for class-level revocation granularity.
- **Timing vs #269** — after (recommended, LAN-only secrets from day one) or before (interim Azure SP)?
- **ADR 60 interaction** — confirm the workload control plane, whenever chosen, does not also expect to run host-state playbooks.

## §7 — Sources

Official / project documentation (read 2027-01-01):

- Ansible community docs — control-node installation & requirements: https://docs.ansible.com/projects/ansible/latest/installation_guide/intro_installation.html
- Ansible docs — basic concepts (control vs managed node): https://docs.ansible.com/ansible/latest/network/getting_started/basic_concepts.html
- Red Hat AAP 2.4 — automation controller security best practices: https://docs.redhat.com/en/documentation/red_hat_ansible_automation_platform/2.4/html/automation_controller_administration_guide/controller-security-best-practices
- Red Hat AAP 2.4 — hardening guide (subnet placement, origin restriction, logging, CIS/STIG): https://docs.redhat.com/en/documentation/red_hat_ansible_automation_platform/2.4/html/red_hat_ansible_automation_platform_hardening_guide/hardening-aap
- `community.hashi_vault` collection — `hashi_vault` lookup with AppRole auth: https://docs.ansible.com/projects/ansible/latest/collections/community/hashi_vault/hashi_vault_lookup.html
- Smallstep — step-ca provisioners (JWK signs SSH certs for machine automation; no SSH renew/rekey): https://smallstep.com/docs/step-ca/provisioners/
- AWX project: https://github.com/ansible/awx · Semaphore UI: https://semaphoreui.com (release-cadence and feature claims about both come from vendor comparison pages — **unverified**, treated as leads only)

Repo references: [ADR 10](../decisions/10-ansible-host-config.md) · [ADR 28](../decisions/28-fleet-admin-account-and-key.md) · [ADR 31](../decisions/31-static-address-scheme.md) · [ADR 41](../decisions/41-ssh-certificates-step-ca.md) · [ADR 60](../decisions/60-ansible-hosts-control-plane-workloads.md) · [ADR 61](../decisions/61-hashicorp-vault-secret-store.md) · [research 62](62-deployment-authority-split.md) · [runbook 57](../runbooks/57-authentik-stepca.md) · `ansible/README.md` · `ansible/inventory.ini` · `ansible/host_vars/ca.yml`
