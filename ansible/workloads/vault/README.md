# Vault workload — HashiCorp Vault on the `vault` guest

Self-contained recipe (workload convention, [docs/workloads.md](../../../docs/workloads.md)):
installs **HashiCorp Vault** (pinned in `vault/defaults/main.yml`) as a **native systemd
service** on the `vault` guest (LXC 218 on `pve2`, `192.168.2.218`) — the step-ca pattern
([runbook 35](../../../docs/runbooks/35-deploy-step-ca.md)), per
[ADR 61](../../../docs/decisions/61-hashicorp-vault-secret-store.md) and
[runbook 61 §4](../../../docs/runbooks/61-deploy-vault.md).

## Run

```powershell
ansible-playbook ansible/workloads/vault/vault-playbook.yml --diff
```

## What the role enforces

- **Pinned, verified install** — the release zip is verified on the guest against
  HashiCorp's `SHA256SUMS` **and** its GPG signature; the signing-key fingerprint is
  pinned and asserted (`vault/defaults/main.yml`, key in `vault/files/`) so a key
  rotation fails closed until re-pinned. License re-check (BUSL-1.1, licensor IBM,
  ADR 61 §5) at every version bump; OpenBao is the named fallback.
- **Dedicated `vault` system user** (nologin); layout `/opt/vault/{bin,config,data,backup}`
  — config root-owned (`root:vault`), data `vault:vault` `0700`.
- **`vault.hcl`** — integrated Raft storage, one TLS listener (`:8200`, cluster
  `127.0.0.1:8201`), UI enabled, `disable_mlock = true` (required for Raft; pairs with
  the guest's no-swap policy, runbook 61 §1), `api_addr = https://vault.internal`.
- **Self-signed guest certificate** for `vault.internal` (generated once on the guest,
  the runbook 60 §5 pattern); the client-facing leg is the step-ca leaf at the edge
  Caddy (runbook 61 §6), the edge → guest hop uses `tls_skip_verify` (ADR 34).
- **`vault.service`** — enabled, `restart=on-failure`, runs as `vault`; starts
  **sealed** after every boot until initialized and unsealed (runbook 61 §5).

## Verify

```sh
ssh fleetadm@192.168.2.218 'systemctl is-active vault'          # active
ssh fleetadm@192.168.2.218 'sudo -u vault env VAULT_ADDR=https://127.0.0.1:8200 \
  VAULT_SKIP_VERIFY=true /opt/vault/bin/vault status'           # Sealed: true (pre-§5)
```

Guest-local CLI needs `VAULT_ADDR=https://127.0.0.1:8200` + `VAULT_SKIP_VERIFY=true`
(loopback only — LAN clients use `https://vault.internal` via the edge, validated
against the fleet root). `:8200` is reachable from the edge only (UFW, runbook 61 §3).
