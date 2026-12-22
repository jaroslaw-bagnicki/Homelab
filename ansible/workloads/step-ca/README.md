# step-ca workload

## Purpose

A self-contained Ansible recipe that deploys the fleet **private CA** — **`step-ca`** — as a native
systemd service on the `ca` guest (LXC 215, `192.168.2.215`) on the `pve1` node, with the intermediate
CA private key held in the host's **TPM 2.0**. Decision:
[ADR 38](../../../docs/decisions/38-private-ca-hierarchy-and-custody.md); measured gate:
[#141](https://github.com/jaroslaw-bagnicki/Homelab/issues/141); operational steps:
[runbook 35](../../../docs/runbooks/35-deploy-step-ca.md) and
[runbook 36](../../../docs/runbooks/36-private-ca-init.md).

`step-ca` is a **native service, not a container** — the TPM KMS is pure Go on the stock binary, so
there is no image to build and the CA keeps the smallest possible attack surface
([research 36 §5](../../../docs/research/36-step-ca-machine-identity.md)). It also serves the fleet
SSH CA: two SSH signing keys in the same TPM, host certificates, the `automation` control path and the
shared `agent-ai` AI-agent identity ([ADR 41](../../../docs/decisions/41-ssh-certificates-step-ca.md),
[runbook 40](../../../docs/runbooks/40-deploy-ssh-certificates.md)).

## Two-phase recipe (one idempotent run)

| Phase | When | What |
|---|---|---|
| **prepare** | every run | install `step`/`step-ca`/`step-kms-plugin` (checksum-verified) + `libpcsclite1`; create the intermediate key **in the TPM**; emit `intermediate_ca.csr`; write the TPM-backed `ca.json`; stage the systemd unit **disabled** |
| **start** | only once the root-signed `intermediate_ca.crt` and `root_ca.crt` are present in `/etc/step-ca/certs/` | enable and start `step-ca` |

The root signs the CSR **offline** on an air-gapped machine ([runbook 36](../../../docs/runbooks/36-private-ca-init.md)),
so between the two phases the operator copies the two public certificates onto the guest. The start
step is gated on their presence, so a run before the offline signing simply prepares and stops.

**Safety.** The TPM key is create-once — never recreated, with no force path. The CSR is create-only
unless `step_ca_csr_force=true` (the annual re-sign). A routine run therefore cannot destroy the
sealed key or clobber a CSR awaiting signing.

## Capabilities

- **Hardware key custody** — the intermediate private key is generated inside `/dev/tpmrm0` and never
  exists in the clear; `ca.json` pins the `tpmkms` **storage directory** (gate #141).
- **Native systemd service** — enabled, `restart=on-failure`; no Docker.
- **ACME provisioner** — added to `ca.json` so the reverse proxy ([#142](https://github.com/jaroslaw-bagnicki/Homelab/issues/142))
  and LAN services renew short-lived leaves automatically.
- **SSH CA** — host and user signing keys in the TPM, `sshpop` for host renewal, `hosts` for
  initial host issuance, `automation` for non-agent playbooks, `agent-ai` for the
  AI-agent class and `authentik` (OIDC) for the human operator. The SSH templates fix each principal
  and preserve the requested key ID; the authority policy allows only the fleet names and addresses.
- **SSH provisioners via the admin API** — step CLI 0.31 dropped the offline `--ca-config` write, so the
  service is restarted with the merged configuration (tracked in `.active-ca-config.sha256`) before
  `hosts`, `automation` and `agent-ai` are created against `ca.internal:9000`
  with the admin password. A failed run therefore leaves `ca.json` ahead of the running service, and the
  next run restarts it once. The `authentik` OIDC provisioner needs no key minting, so it is constructed
  directly in the ca.json merge (`ssh_ca.yml`) like `admin`/`sshpop` — its client secret never appears
  in a process argv, and drift in any field corrects on the next run.
- **Checksum-verified tooling** — the current upstream release, verified against the release
  `checksums.txt` (gate #141: a truncated download produced a false "step-ca is broken" result).
- **Provisioner password from AKV** — written to a root-only `file://` path, never in the unit's
  environment or a command line.
- **Not backed up as a node** — recovery is **re-issue, not restore**: the offline root is untouched
  and the intermediate is re-signed, with no client re-trust (ADR 38).

## Services

| Service | Port | Owned by |
|---|---|---|
| `step-ca` (`/usr/local/bin/step-ca`) | `:9000` (LAN-only via UFW, runbook 35 §4) | `step_ca` role |

## Host on-disk layout

```
/etc/step-ca/
├── config/ca.json          # root/crt/key/kms/db; mode 0600
├── certs/
│   ├── root_ca.crt         # offline root (public) — installed after runbook 36
│   └── intermediate_ca.crt # root-signed intermediate (public)
├── secrets/password        # provisioner password from AKV (mode 0600)
├── intermediate_ca.csr     # public CSR for the offline root (create-only)
└── db/                     # badgerv2 database
/var/lib/step-ca/tpm/key-homelab-intermediate-ca.tpmobj   # TPM sealed blob — NOT a key file
/usr/local/bin/{step,step-ca,step-kms-plugin}
/etc/step-ca/config/templates/ssh/{hosts,automation,agent-ai}.tpl
/etc/step-ca/certs/ssh_{host,user}_ca_key.pub
```

The `.tpmobj` is the **sealed blob** the TPM key lives in — it is useless off this TPM and required on
disk for the service to start.

## Variables

The role is single-host and single-purpose, so paths (`/etc/step-ca`,
`/var/lib/step-ca/tpm`), the CA identity (`Homelab Internal CA`, `ca.internal`, `:9000`), the key
name and the ACME provisioner name are **hardcoded in the tasks/templates**. Only these are knobs:

| Variable | Default | Purpose |
|---|---|---|
| `step_ca_keyvault_name` | `homelab-bysxdb-kv` | Key Vault holding the password |
| `step_ca_password_secret_name` | `step-ca-provisioner-password` | secret name |
| `step_ca_password` | `""` | override to skip the Key Vault lookup (tests) |
| `step_ca_csr_force` | `false` | regenerate the CSR from the existing TPM key (annual re-sign) |
| `step_ca_reset` | `false` | recovery: clear the stale blob/CSR/public key/cert and SSH CA artefacts before recreating (e.g. after a PTT clear) |
| `step_ca_ssh_key_custody` | `tpm` | `tpm` for both SSH CA keys; `file` is the documented fallback and requires an ADR 41 amendment |
| `step_ca_ssh_hosts` | `groups['all']` — every inventory host | Hosts allowed to receive host certificates |
| `step_ca_ssh_provisioner_passwords` | `{}` | Override the Key Vault lookups (tests) |
| `step_ca_oidc_provisioner` | `enabled: true`, name `authentik` | Human operator OIDC provisioner (Authentik, runbook 57 §3); `enabled: false` runs the CA without the human login path |
| `step_ca_oidc_provisioner_secrets` | `{}` | Override the OIDC Key Vault lookups (tests) |

The repos to install are in `vars/main.yml` (`step_ca_releases`); the exact archive + checksums are
resolved from the GitHub release API at run time (the `step-kms-plugin` asset is versioned), so the
current release is installed without pinning. Upgrades follow normal package practice — clear
`/var/tmp/step-ca-install` and re-run.

## Secrets

- `step-ca-provisioner-password` — the CA admin password (`step_ca_password_secret_name`) in
  `homelab-bysxdb-kv`. Written to `/etc/step-ca/secrets/password` (mode `0600`); the service
  reads it with `--password-file`.
- `step-ca-ssh-hosts-password`, `step-ca-ssh-automation-password`, `step-ca-ssh-agent-ai-password` —
  the SSH JWK provisioner passwords, seeded by
  [`scripts/New-HomelabSshProvisionerPasswords.ps1`](../../../scripts/New-HomelabSshProvisionerPasswords.ps1).
  The role uses them only to create the provisioners; per-identity passwords are not left on the guest.
- `ssh-host-ca-pub`, `ssh-user-ca-pub` — the SSH CA public keys, published by
  [`scripts/Set-HomelabSshCaKeys.ps1`](../../../scripts/Set-HomelabSshCaKeys.ps1) after the CA starts.
- `authentik-stepca-client-id`, `authentik-stepca-client-secret`, `authentik-stepca-discovery-url` —
  the OIDC client credentials for the `authentik` provisioner, published by the runbook 57 §1
  blueprint import. The role writes them into ca.json (0600 root) when constructing the provisioner
  entry; a missing secret fails the run loudly rather than silently dropping the human login path.

## Deploy

```powershell
# from a LAN workstation, with the fleet key loaded, after CR
chmod 755 /workspaces/Homelab /workspaces/Homelab/ansible
ansible-playbook ansible/workloads/step-ca/step-ca-playbook.yml --diff
```

Run order across the two workstreams: base guest ([`playbook-ca.yml`](../../playbooks/playbook-ca.yml))
→ this workload (`prepare`) → offline ceremony ([runbook 36](../../../docs/runbooks/36-private-ca-init.md))
→ this workload again (`start`).

## References

- [ADR 38](../../../docs/decisions/38-private-ca-hierarchy-and-custody.md) — hierarchy, custody, `pve1` host
- [Runbook 35](../../../docs/runbooks/35-deploy-step-ca.md) — deploy + validate · [Runbook 36](../../../docs/runbooks/36-private-ca-init.md) — offline root/signing
- [Research 36 §5](../../../docs/research/36-step-ca-machine-identity.md) · [Research 37 §5](../../../docs/research/37-tpm2-hardware-and-fleet.md) · [#141](https://github.com/jaroslaw-bagnicki/Homelab/issues/141)
