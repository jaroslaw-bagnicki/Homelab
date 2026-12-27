# HashiCorp Vault — LXC 218 `vault` on `pve2` (initial setup)

> Deploy **self-hosted HashiCorp Vault** ([ADR 61](../decisions/61-hashicorp-vault-secret-store.md))
> on the `vault` guest (LXC **218**, `192.168.2.218`) on the `pve2`
> node — the fleet secret store replacing Azure Key Vault for **automation secrets**. Operator
> access via **Authentik OIDC** ([ADR 44](../decisions/44-authentik-identity-provider.md)); machine
> access via **AppRole per workload** with path-scoped policies.
>
> ⚠ **Scope.** [#268](https://github.com/jaroslaw-bagnicki/Homelab/issues/268) — **initial setup
> only**. Moving the existing secrets off AKV is the migration issue
> [#269](https://github.com/jaroslaw-bagnicki/Homelab/issues/269) and is out of scope here; no real
> secret is stored in this runbook — §9 uses a synthetic canary only.
>
> ⚠ **Status: ⏸ authored, NOT executed.** No step has been run against live hosts; deployment
> happens after CR per AGENTS.md. Nothing below is marked done, and `docs/overview.md` /
> `docs/hardware.md` are intentionally **not** updated — the workload does not exist yet (they are
> updated in the execution PR per AGENTS.md).
>
> ⚠ **Decisions for operator review at CR** — short summary per point in
> [Decisions recorded in this runbook](#decisions-recorded-in-this-runbook): **placement**
> (LXC 218 on `pve2` — node agreed, address corrected per operator ruling), **provisioning style**
> (⚠ OPEN — native systemd vs Docker container, comparison in point 2 of that section), **unseal**
> (manual Shamir shares in offline custody — operator ruling 2026-12-27: manual day 1, TPM
> auto-unseal layered on later without re-init, per
> [research 46 §1.5](../research/46-identity-and-access-stack.md)).

## What

This runbook stands up the fleet's secret store per [ADR 61](../decisions/61-hashicorp-vault-secret-store.md):
an unprivileged Debian 13 LXC on `pve2` running **HashiCorp Vault** with integrated
(Raft) storage, initialized with Shamir unseal shares held in offline custody, backed up by Raft
snapshot with a **rehearsed restore proven before any secret moves**, fronted by `vault.internal`
through the `edge` Caddy with a `step-ca` leaf, operator login gated by Authentik OIDC, and the
first AppRole + path-scoped policy created and tested against a synthetic canary secret.

## Decisions recorded in this runbook

The issue left three implementation choices open — short summary per point, **flagged for
operator review at CR**.

### 1. Placement — LXC 218 `vault` (`.218`) on `pve2` — node agreed, address corrected

- **Node `pve2`** (operator agreed): `pve1`'s 8 GB is committed to the smart-home guests
  (VM 210 / LXC 211 / 212, pinned by the Zigbee coordinator) plus `vtstack`/`ca`.
- **Address `.218`** per operator ruling 2026-12-27: the `25x` block (`.250–.254`) is **reserved
  for VMs** — Authentik LXC 250 taking `.250` was a mistake. `.218` is a free `21x` address,
  VMID = last octet per [ADR 31](../decisions/31-static-address-scheme.md); the `pwdman`
  precedent (LXC 217 on `pve2` at `.217`) matches.
- **Concentration risk accepted:** IdP (`auth`), secret store (`vault`) and password manager
  (`pwdman`) all on `pve2` — mitigated by §5 offline custody, §10 break-glass, §6 restore gate.
- Record correction: ADR 55's FreeIPA withdrawal freed `pve2` capacity (VM 250 ran on `pve2`),
  not `pve1` as the issue stated.

### 2. Provisioning style — ⚠ OPEN, operator picks at CR

| | Native systemd (step-ca pattern, runbook 35) | Docker container (runbooks 33/54/60 pattern) |
|---|---|---|
| Shape | single static binary as a systemd unit; base chain `common → ca_trust → security → fluentbit` (no `docker_host`) | `nesting=1,keyctl=1,fuse=1` + `docker_host` role; compose stack in `/opt/vault` via `docker_compose_v2` |
| Firewall | in-LXC UFW is the real boundary — `:8200` edge-only | Docker publish bypasses in-LXC UFW via DNAT (runbook 33 §5) — needs the `DOCKER-USER` edge-restriction chain |
| Deploy authority | Ansible-managed host service per ADR 60 §3 | Ansible as compose runner today; ADR 60's GitOps control plane not yet deployed |
| Logs | journald → fluentbit natively | container json-file via fluentbit |

§1–§4 below are written for the **native-systemd variant** and are adjusted to the operator's
pick before execution.

### 3. Unseal — manual Shamir in offline custody; TPM auto-unseal later (operator ruling 2026-12-27)

- **The decision is how Vault is unsealed after every boot/restart:** manual — an operator enters
  3 of 5 Shamir shares from offline custody each time; automatic — TPM-bound unattended unseal.
- **Manual picked for day 1** (operator ruling 2026-12-27): Vault CE has no native TPM/KMS
  auto-unseal ([research 46 §1.5](../research/46-identity-and-access-stack.md) — Enterprise-only;
  CE's native options are cloud KMS or Transit, both rejected here); TPM unseal on CE means an
  external helper (tpm2-tools + boot unit + LXC TPM passthrough) on the most sensitive guest, and
  both unseal paths would need rehearsing from day 1. ADR 61 accepts single node + rehearsed
  restore; idea 14 mandates offline custody of the unseal material.
- **TPM auto-unseal stays a named follow-up, layerable later WITHOUT re-initializing Vault** — it
  only automates entry of the same Shamir shares; `pve2`'s discrete Nuvoton TPM would be the anchor.

## Prerequisites

- [x] ADR 61 merged — [PR #270](https://github.com/jaroslaw-bagnicki/Homelab/pull/270).
- [x] `pve2` base-provisioned — Proxmox VE + `fleetadm` ([runbook 42](42-pve2-proxmox-node.md)).
- [x] Authentik IdP live on LXC 250 `auth` ([runbook 54](54-deploy-authentik.md)) — the OIDC
      provider §8 binds to.
- [x] Edge internal access stack live — Technitium `*.internal` wildcard + Caddy
      ([runbook 37](37-deploy-internal-access-stack.md)).
- [x] `homelab-admins` group exists in Authentik (runbook 56) — the proposed §8 binding group.
- [ ] Slot free — `pct list` / `qm list` on `pve2` show no `218`; `.218` unused (detect first,
      §1). A Debian 13 LXC template available on `pve2` (`pveam`).
- [ ] Ansible collections installed (`ansible-galaxy collection install -r ansible/requirements.yml`).
- [ ] An SSH identity loaded in `ssh-agent` (`ssh-add -l` is not empty).
- [ ] Companion Ansible artifacts authored and merged **before execution** (operator policy — the
      runbook 60 / #260 pattern): `ansible/playbooks/playbook-vault.yml`,
      `ansible/host_vars/vault.yml`, `ansible/workloads/vault/`. This runbook describes them; the
      artifacts land in the execution PR.
- [ ] AKV `homelab-bysxdb-kv` reachable from the controller with `Az` signed in — §8 stages the
      OIDC client secret from AKV (AKV stays live until #269 completes).
- [ ] Offline custody media ready for §5 — the ADR 38 CA kit (IronKey/stick) and Bitwarden
      `pwdman` ([ADR 58](../decisions/58-bitwarden-lite-password-manager.md)).
- [ ] Spare LXC capacity identified for the §6 restore drill (a temporary guest, destroyed after).

---

## 1. Create LXC 218 `vault` on `pve2`

On the `pve2` host (`ssh fleetadm@192.168.2.202`, then `sudo -i`):

```sh
pveam update
pveam list local | grep debian-13

# detect first — confirm no 218 exists before creating
pct list; qm list

pct create 218 local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst \
  --hostname vault --unprivileged 1 --features nesting=1 \
  --cores 1 --memory 1024 --swap 0 \
  --rootfs local-lvm:8 \
  --net0 name=eth0,bridge=vmbr0,ip=192.168.2.218/24,gw=192.168.2.1 \
  --onboot 1
pct start 218
```

- **`--features nesting=1`** — required even for a native service: Debian 13's systemd (257) mounts
  its own `/tmp`, `/run/lock` and `/dev/mqueue`, and in an unprivileged container **without**
  nesting those units fail and `/tmp` stays a plain rootfs directory without `nosuid`/`nodev`
  (measured in [runbook 35 §2](35-deploy-step-ca.md)). No `keyctl`/`fuse` — those were Docker
  needs (runbook 60 §1).
- **Sizing** — 1 core / 1 GiB, consistent with the `pwdman` precedent (runbook 60 §1); Vault's
  Raft backend is small. Raise later with `pct set 218 --memory …` if measurements demand it.
- **No swap (`--swap 0`)** — HashiCorp's [production hardening](https://developer.hashicorp.com/vault/docs/concepts/production-hardening)
  requires that secret material never pages to disk; with `disable_mlock = true` (§4, required for
  integrated Raft storage) swap must stay off.
- **Address `.218`** — per the operator ruling in Decisions §1: `25x` (`.250–.254`) is reserved
  for VMs; `.218` is a free `21x` address, VMID = last octet (ADR 31).
- **`--rootfs local-lvm:8`** — `pve2` is ext4/LVM-thin (runbook 42); the zfspool migration (#191)
  moves the guest later like any other.
- **DNS is not passed here** — PVE writes the fleet resolver (`192.168.2.240`, `search internal`)
  into every container on start (runbook 33 §1 pattern).
- Proxmox network **Firewall** stays `0` — the LAN boundary is the in-container UFW (§3).

**Verify:** `pct status 218` → running; `pct config 218` shows the flags above;
`systemctl --failed` inside is empty; `192.168.2.218:22` reachable from the controller.

## 2. `fleetadm` bootstrap

Mirrors [runbook 54 §2](54-deploy-authentik.md#2-fleetadm-bootstrap) — from the `pve2` host, with
the fleet public key at `ansible/roles/common/files/ssh/fleetadm.pub`
([ADR 28](../decisions/28-fleet-admin-account-and-key.md)):

```sh
pct exec 218 -- bash -lc '
apt-get update && apt-get install -y sudo
id -u fleetadm >/dev/null 2>&1 || useradd -m -s /bin/bash fleetadm
usermod -aG sudo fleetadm
echo "fleetadm ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/fleetadm
chmod 440 /etc/sudoers.d/fleetadm
mkdir -p /home/fleetadm/.ssh && chmod 700 /home/fleetadm/.ssh
# install the fleet public key from ansible/roles/common/files/ssh/fleetadm.pub
# with the no-port-forwarding,no-agent-forwarding,no-X11-forwarding options
chmod 600 /home/fleetadm/.ssh/authorized_keys
chown -R fleetadm:fleetadm /home/fleetadm/.ssh
passwd -l fleetadm
'
```

**Verify from the control node:** `ssh fleetadm@192.168.2.218 'sudo -n whoami'` → `root`.
First login uses the break-glass fleet key (1 h lifetime, operator-approved) — the guest has no
CA trust until §3 configures it; drop the key and return to certificates after §3.

## 3. Ansible base provision

Enroll the guest in `ansible/inventory.ini` (`[proxmox_guests]`, host `vault`,
`192.168.2.218`) with `ansible/host_vars/vault.yml`, then from the repo root on a LAN
workstation:

```powershell
ansible-playbook ansible/playbooks/playbook-vault.yml --diff
```

`ansible/host_vars/vault.yml` (confirm exact role defaults at execution):

```yaml
security_ufw_allow_ssh_from: "192.168.2.0/24"
security_ufw_allow_tcp_from: "192.168.2.240"   # edge only — single-Caddy entry (runbook 02 §2)
security_ufw_allow_tcp_ports:
  - 8200
```

`ansible/playbooks/playbook-vault.yml` — generic base roles only ([ADR 60](../decisions/60-ansible-hosts-control-plane-workloads.md) §3):

```yaml
---
- name: Configure vault (secret store guest on pve2) base
  hosts: vault
  become: true
  roles:
    - common
    - ca_trust
    - security
    - fluentbit
```

- **`common`** — hostname `vault`, `Etc/UTC`, NTP, fleet key on `fleetadm`.
- **`ca_trust`** — the fleet root, so the guest trusts the `step-ca` leaf chain.
- **`security`** — UFW default-deny; SSH `22` from the LAN; **`8200` from the edge only**
  (`192.168.2.240`) — every consumer reaches Vault through `vault.internal` on the edge Caddy
  (single-Caddy strategy, runbook 02 §2; ADR 34 exception-table pattern). Unlike the Docker
  workloads, a native service honors in-LXC UFW directly — no `DOCKER-USER` chain needed.
  Fail2ban + sshd hardening; port `80` denied.
- **`fluentbit`** — journald (including Vault's audit log, §5) → VictoriaLogs
  ([ADR 36](../decisions/36-log-collector-fluentbit.md)).

Pre-flight: if the dev-container workspace is world-writable, `chmod 755` the workspace and
`ansible/` first (Ansible refuses to read `ansible.cfg` otherwise).

**Verify:** playbook run clean; `ssh fleetadm@192.168.2.218 'sudo ufw status'` shows `22/tcp`
ALLOW from `192.168.2.0/24` and `8200/tcp` ALLOW from `192.168.2.240` only; fluent-bit active.

## 4. Install Vault — the `vault` workload recipe (native-systemd variant, Decisions §2)

The workload is implemented at `ansible/workloads/vault/` (self-contained recipe per the
[workload convention](../workloads.md), authored in the execution PR — see Prerequisites):

```powershell
ansible-playbook ansible/workloads/vault/vault-playbook.yml --diff
```

The role enforces:

- **Pinned version, checksum-verified install** — the Vault release zip from
  `releases.hashicorp.com`, verified against HashiCorp's `SHA256SUMS` + GPG signature (the
  step-ca role's checksum-verified pattern, runbook 35 §6). **License re-check at every
  upgrade** (ADR 61 §5): BUSL-1.1 terms are re-read before any version bump; a change that
  breaks lab use triggers re-evaluation — OpenBao remains the named fallback.
- **Dedicated system user `vault`**; layout `/opt/vault/{data,config,backup}` (data owned by
  `vault`, config root-owned) — HashiCorp production hardening: dedicated unprivileged service
  account, Vault the only main process on the guest. `disable_mlock = true` — required with
  integrated Raft storage (BoltDB mmap); paired with no swap (§1) so secret material never
  pages to disk.
- **`vault.hcl`** — integrated Raft storage, one TLS listener, UI enabled:

  ```hcl
  storage "raft" {
    path    = "/opt/vault/data"
    node_id = "vault"
  }
  listener "tcp" {
    address         = "0.0.0.0:8200"
    cluster_address = "127.0.0.1:8201"
    tls_cert_file   = "/opt/vault/config/vault.crt"
    tls_key_file    = "/opt/vault/config/vault.key"
  }
  api_addr     = "https://vault.internal:8200"
  disable_mlock = true
  ui           = true
  log_level    = "Info"
  ```

- **Guest certificate** — self-signed for `vault.internal` generated on the guest (the runbook 60
  §5 pattern); the client-facing leg is the `step-ca` leaf at the edge Caddy (§7) and the
  edge → guest hop stays TLS with `tls_skip_verify` ([ADR 34](../decisions/34-lan-tls-only.md),
  the `auth.internal` pattern). `api_addr` is the **external** name so OIDC redirects (§8)
  and UI links are correct.
- **systemd** — `vault.service` (enabled, `restart=on-failure`,
  `ExecStart=/opt/vault/bin/vault server -config=/opt/vault/config/vault.hcl`), running as the
  `vault` user. The service starts **sealed** after every boot — that is the manual-unseal
  operating reality (§5), not a fault.

**Verify:** `ssh fleetadm@192.168.2.218 'systemctl is-active vault'` → active;
`sudo -u vault vault status` → `Sealed: true` (expected before §5); `:8200` answers TLS from the
edge only.

## 5. Init, unseal custody, and the seal/unseal rehearsal

**Init** (on the guest, as the `vault` user, once):

```sh
vault operator init -key-shares=5 -key-threshold=3
```

The output is **five unseal key shares and the initial root token — the most sensitive material
in the lab. Never print it into a shared session, never commit it, never store it in AKV**
(AKV is being decommissioned). Placeholders in this repo: `[REDACTED]` / `YOUR_TOKEN_HERE`.

**Custody proposal (operator confirms at execution)** — no two shares in the same place, and the
quorum (3 of 5) must survive the loss of `pve2`:

| Material | Custody |
|---|---|
| Unseal shares 1–2 | Offline — the ADR 38 CA kit (IronKey/stick), beside the root-key custody |
| Unseal shares 3–4 | Bitwarden `pwdman` secure notes ([ADR 58](../decisions/58-bitwarden-lite-password-manager.md)) |
| Unseal share 5 | Sealed envelope, off-site |
| Initial root token | Used for §5–§9 configuration, then **revoked** (§10); break-glass is `vault operator generate-root` with the offline shares |
| OIDC client secret (§8) | AKV during setup (existing pattern); moves into Vault under a bootstrap prefix at #269 |
| AppRole SecretIDs (§9) | Rendered to root-only `0600` files on the consuming guests at deploy time — never committed |

**Post-init baseline** (with the initial root token):

```sh
vault secrets enable -path=secret kv-v2        # the versioned K/V every workload reads
vault audit enable file file_path=stdout        # who read what → journald → fluentbit → VictoriaLogs
```

**Unseal procedure (the standing operational run):**

```sh
# after any guest/host reboot the service is up but SEALED — an operator unseals:
vault operator unseal <share-1>     # enter shares one at a time, threshold 3
vault operator unseal <share-2>
vault operator unseal <share-3>
vault status                        # Sealed: false
```

**Seal/unseal rehearsal (required before proceeding):**

```sh
vault operator seal                 # seal with the operator token
vault status                        # Sealed: true; reads refused
sudo systemctl restart vault        # service restarts — comes up sealed
vault operator unseal <share-1> …   # re-unseal with 3 shares
vault status                        # Sealed: false; a canary read works
```

**Verify:** seal → restart → unseal round-trip completed; `vault status` unsealed; audit log
lines visible in the guest's journald (`journalctl -u vault`).

## 6. Backup + rehearsed restore — the gate before any secret moves

**Backup (standing):**

```sh
# on the guest — application-consistent Raft snapshot (online, barrier-encrypted)
vault operator raft snapshot save /opt/vault/backup/vault-$(date +%F).snap
```

- The snapshot file is encrypted with Vault's barrier key — safe to store anywhere, still treated
  as sensitive. Ship it off-guest with **restic to `nas` + B2** per
  [ADR 49](../decisions/49-backup-3-2-1-strategy.md) / [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md)
  (foundation: [runbook 58](58-b2-offsite-foundation.md)); unseal shares travel separately
  (offline custody, §5) — a backup without the shares is useless, and the shares without the
  backup are unrecoverable.
- Second leg: Proxmox `vzdump` of LXC 218 (the [runbook 48](48-freeipa-backup-restore.md)
  pattern) as the guest-level copy.

**Restore drill (the exit gate — prove BEFORE #269 moves any real secret):**

1. Create a **spare LXC** (temporary ID, e.g. 219 on `pve2` — destroyed after the drill).
2. Install the **same pinned Vault version** with the same `vault.hcl` shape (§4).
3. `vault operator init` the spare, unseal it, then
   `vault operator raft snapshot restore -force /path/to/vault-<date>.snap`
   (confirm exact flags against the pinned version's docs at execution).
4. Seal, then unseal with the **original** §5 shares — the restored backend answers to the
   original key shares, which is what proves the custody chain end-to-end.
5. Verify: the §9 canary secret reads back; `vault status` healthy; OIDC login (§8) still works.

**Verify:** the drill completed on the spare with the original shares; the spare is destroyed;
the snapshot + restic copy exist off-guest. **#269 stays blocked until this gate has passed.**

## 7. Name + TLS on `edge`

Add the site to `caddy_workload_sites` in `ansible/host_vars/edge.yml` (the workload-owned
extension list — the fleet `caddy_sites` list stays untouched):

```yaml
caddy_workload_sites:
  - name: vault.internal
    upstream: "https://192.168.2.218:8200"
    tls_skip_verify: true
```

Technitium's `*.internal` wildcard already points at `edge` — **no DNS change**. Then:

```powershell
ansible-playbook ansible/playbooks/playbook-caddy.yml --diff
```

**Verify:** from a fleet machine (trusts the fleet root): `curl -v https://vault.internal:8200/v1/sys/health`
answers with a `step-ca`-issued leaf (check the issuer in `curl -v`); from any other path the
in-guest UFW drops `:8200` (§3).

## 8. OIDC auth method against Authentik — operator login gate

Same SSO pattern as runbooks 55/56/57. **The gate lives at the IdP**: the Authentik application
is bound to a group, so non-members never receive a token Vault would accept.

1. **Authentik side** — create an OAuth2/OIDC **provider + application** `vault`:
   - Bound to the **`homelab-admins`** group (exists since runbook 56; a dedicated `vault-admins`
     group is the alternative if the operator wants separation — pick one at execution).
   - **Confidential client**, `authorization_code` flow only, **strict redirect URIs**:
     `https://vault.internal:8200/ui/vault/auth/oidc/oidc/callback` (UI) and
     `http://localhost:8250/oidc/callback` (CLI `vault login -method=oidc`).
   - Signing key + scope mappings so `groups` is in the id_token (the runbook 57 §1 pattern —
     verify the exact claim shape against the live provider at execution).
   - Declare the provider/application as a **blueprint** in `blueprints/` so the app is
     reproducible from Git (runbook 57 §1 pattern).
2. **Stage the client ID/secret** in AKV `homelab-bysxdb-kv` (proposed names:
   `authentik-vault-client-id`, `authentik-vault-client-secret`) via masked prompts — values
   never printed, never committed. They move into Vault itself at #269.
3. **Vault side** (operator token):

   ```sh
   vault auth enable oidc
   vault write auth/oidc/config \
     oidc_discovery_url="https://auth.internal/application/o/vault/.well-known/openid-configuration" \
     oidc_client_id="[REDACTED]" \
     oidc_client_secret="[REDACTED]" \
     default_role="operator"

   # operator policy — broad read/write on the K/V, no root
   vault policy write operator - <<'EOF'
   path "secret/data/*" { capabilities = ["read", "list", "create", "update"] }
   path "secret/metadata/*" { capabilities = ["read", "list", "delete"] }
   path "auth/token/renew-self" { capabilities = ["update"] }
   path "sys/mounts" { capabilities = ["read"] }
   EOF

   vault write auth/oidc/role/operator \
     bound_audiences="[REDACTED-client-id]" \
     allowed_redirect_uris="https://vault.internal:8200/ui/vault/auth/oidc/oidc/callback,http://localhost:8250/oidc/callback" \
     user_claim="sub" \
     groups_claim="groups" \
     bound_claims='{"groups":"homelab-admins"}' \
     policies="operator" \
     verbose_oidc_logging="true"
   ```

   (Confirm claim names/values against the live Authentik provider at execution — a mismatch is
   a silent denial, the runbook 57 §1 finding.)

**Verify — both directions, the runbook 55/56/57 gate pattern:**

- **Member:** operator login at `https://vault.internal:8200` redirects to Authentik, completes
  MFA, returns with a working token; `vault login -method=oidc` works from the CLI.
- **Non-member:** a user outside `homelab-admins` is **refused at the IdP** — the Authentik flow
  denies the application, no token is issued, Vault never sees a login.

## 9. First AppRole + path-scoped policy — tested against a synthetic canary

One path prefix per workload (ADR 61 §4). The first AppRole proves the machine path with
**synthetic data only** — real secrets move at #269.

```sh
vault auth enable approle

# path-scoped policy — one prefix per workload
vault policy write canary-read - <<'EOF'
path "secret/data/canary/*" { capabilities = ["read"] }
EOF

vault write auth/approle/role/canary \
  token_policies="canary-read" \
  token_ttl="1h" \
  secret_id_ttl="24h" \
  secret_id_num_uses="10" \
  secret_id_bound_cidr_blocks="192.168.2.0/24"

# synthetic canary (operator token) — NO real credential
vault kv put secret/canary/smoke value="synthetic-canary-not-a-real-secret"

# machine read test
ROLE_ID=$(vault read -field=role_id auth/approle/role/canary/role-id)
SECRET_ID=$(vault write -f -field=secret_id auth/approle/role/canary/secret-id)
vault write auth/approle/login role_id="$ROLE_ID" secret_id="$SECRET_ID"
# → token reads secret/data/canary/smoke ✅ and is DENIED on secret/data/other/* ✅
```

- **Custody:** `ROLE_ID`/`SECRET_ID` are rendered to a root-only `0600` env file on the consuming
  guest at deploy time (the fleet's secrets-at-deploy-time pattern) — placeholders here,
  `[REDACTED]` in any record; never committed, never printed into shared sessions.
- The canary AppRole is the **template** for the per-workload AppRoles #269 creates (one prefix
  per workload: `secret/data/step-ca/*`, `secret/data/victorialogs/*`, …).

**Verify:** AppRole token reads the canary; the same token is denied on any other prefix;
role-id/secret-id exist only in the `0600` file and this repo carries placeholders only.

## 10. Root token revocation + break-glass

Once §8 (OIDC operator login) and §9 (AppRole) are verified, the initial root token has done its
job:

```sh
vault token revoke -self     # run WITH the initial root token — revokes it
```

- **Day-to-day operator access is OIDC only** (§8). No root token exists on any online system.
- **Break-glass root recovery** — `vault operator generate-root` with a quorum of the offline
  §5 shares (plus the OTP dance), the ADR 38-style offline ceremony pattern. Documented here,
  exercised only in a drill — never stored.
- Re-verify after revocation: OIDC login still works; the §9 AppRole read still works; no
  automation depended on the root token.

**Verify:** `vault token lookup` with the old root token fails; OIDC operator login and the
canary AppRole read both still succeed.

---

## Verification Checklist

Authored, NOT executed — every box stays unchecked until the execution run records it.

- [ ] §1 LXC 218 `vault` running on `pve2` with the exact flags; `.218` answers SSH
- [ ] §2 `fleetadm` key-only SSH works; `sudo -n whoami` → root
- [ ] §3 `playbook-vault.yml` clean; UFW `22` LAN + `8200` edge-only; fluent-bit shipping
- [ ] §4 Vault installed (pinned, checksum-verified); service active but sealed; `:8200` TLS from edge only
- [ ] §5 init done; 5 shares in offline custody per the table; seal → restart → unseal rehearsal passed; kv-v2 + audit enabled
- [ ] §6 snapshot taken and shipped off-guest; **restore drill proven on a spare LXC with the original shares** (gate for #269)
- [ ] §7 `https://vault.internal:8200` serves with a `step-ca` leaf via the edge Caddy
- [ ] §8 OIDC login works for a `homelab-admins` member; **non-member refused at the IdP**
- [ ] §9 first AppRole + path-scoped policy created; canary read succeeds, cross-prefix read denied; synthetic data only
- [ ] §10 initial root token revoked; break-glass (`generate-root`) documented; OIDC + AppRole still work
- [ ] No credential, key share or token value committed anywhere in this repo

## Follow-ups

- **Migration off AKV** — [#269](https://github.com/jaroslaw-bagnicki/Homelab/issues/269):
  dual-read per workload, bootstrap secrets first (CA provisioner password, CA root certificate —
  copied and fingerprint-validated, not rotated, per ADR 61 §6), rotate moved credentials, AKV
  frozen read-only then decommissioned. Blocked on the §6 restore gate.
- **BUSL-1.1 license watch** — re-check terms at every Vault upgrade (ADR 61 §5); OpenBao is the
  named fallback.
- **TPM auto-unseal** — operator ruling 2026-12-27: manual day 1, TPM layered on later. When added:
  external helper only (Vault CE has no native TPM seal) — tpm2-tools + boot unit + TPM passthrough
  into the LXC (runbook 35 §1 measured pitfalls), offline Shamir shares retained as break-glass,
  both paths rehearsed; **no re-init needed** (it automates entry of the same shares);
  `pve2`'s discrete Nuvoton TPM is the anchor.
- **State docs** — `docs/overview.md` / `docs/hardware.md` rows for `vault` land in the execution
  PR (AGENTS.md: state docs update with the workload, not before).
- **HA / second node** — out of scope for the lab per ADR 61 (single node + rehearsed restore);
  revisit only if the store's hard-dependency blast radius (idea 14 risks) ever demands it.

## References

- [ADR 61 — HashiCorp Vault as the fleet secret store](../decisions/61-hashicorp-vault-secret-store.md) (decision authority) ·
  [issue #268](https://github.com/jaroslaw-bagnicki/Homelab/issues/268) (this setup) ·
  [issue #269](https://github.com/jaroslaw-bagnicki/Homelab/issues/269) (migration, follow-up)
- [ADR 31 — static address scheme](../decisions/31-static-address-scheme.md) (LXC 218 = `.218`; `25x` reserved for VMs per operator ruling 2026-12-27) ·
  [ADR 44 — Authentik IdP](../decisions/44-authentik-identity-provider.md) ·
  [ADR 38 — CA hierarchy and custody](../decisions/38-private-ca-hierarchy-and-custody.md) (offline custody pattern) ·
  [ADR 60 — deployment authority split](../decisions/60-ansible-hosts-control-plane-workloads.md) (native service stays Ansible-managed) ·
  [ADR 34 — LAN TLS-only](../decisions/34-lan-tls-only.md)
- [Research 46 §1.5](../research/46-identity-and-access-stack.md) (TPM unseal options and limits) ·
  [idea 14](../ideas/14-self-hosted-secret-store.md) (placement risk, unseal material custody, migration shape)
- [Runbook 35 — deploy step-ca](35-deploy-step-ca.md) (native systemd pattern, nesting finding) ·
  [runbook 54 — deploy Authentik](54-deploy-authentik.md) ·
  [runbook 57 — Authentik OIDC consumer pattern](57-authentik-stepca.md) ·
  [runbook 60 — deploy Bitwarden](60-deploy-bitwarden.md) (LXC on `pve2`, edge Caddy site pattern) ·
  [runbook 33 — deploy VictoriaLogs](33-deploy-victorialogs.md) (UFW/DNAT finding) ·
  [runbook 37 — internal access stack](37-deploy-internal-access-stack.md)
- Upstream: [Vault documentation](https://developer.hashicorp.com/vault/docs) ·
  [Vault install](https://developer.hashicorp.com/vault/install) ·
  [Production hardening](https://developer.hashicorp.com/vault/docs/concepts/production-hardening)
  (dedicated host, bare metal > VM > container, no swap, unprivileged service account) ·
  [OIDC auth method](https://developer.hashicorp.com/vault/docs/auth/jwt) ·
  [AppRole auth method](https://developer.hashicorp.com/vault/docs/auth/approle) ·
  [Integrated storage snapshots](https://developer.hashicorp.com/vault/docs/commands/operator/raft)
