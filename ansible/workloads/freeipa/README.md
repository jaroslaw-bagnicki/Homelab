# FreeIPA workload

## Purpose

A self-contained Ansible recipe that installs the **FreeIPA server** on the `ipa` VM (VMID 250,
`192.168.2.250`) on the `pve2` node, realm **`LAB.INTERNAL`**, DNS domain **`lab.internal`**,
integrated DNS **off**. Decision: [ADR 43](../../../docs/decisions/43-freeipa-domain-realm.md);
CA relation: [ADR 42](../../../docs/decisions/42-pki-topology-sibling-cas.md); implementation:
[issue #164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) and
[runbook 41](../../../docs/runbooks/41-deploy-freeipa-server.md).

## Two-phase external CA

The role targets `freeipa_ca_mode: external`:

1. **Phase 1** runs `ipa-server-install --external-ca` and emits `/root/ipa.csr`.
2. The operator signs that CSR with the offline fleet root
   ([`04-signing-ipa-ca.md`](../../../docs/ca-signing-kit/v1-ironkey/04-signing-ipa-ca.md), the active IronKey
   flow — [runbook 41](../../../docs/runbooks/41-deploy-freeipa-server.md) §7) and copies
   `ipa-ca.crt` + `root_ca.crt` back to `/root`.
3. **Phase 2** reruns the installer with both `--external-cert-file` arguments and completes the
   server.

`freeipa_ca_mode: selfsigned` is the documented interim fallback; it must be re-parented before M3.
The role refuses to complete Phase 2 until both signed files exist.

## Variables

| Variable | Default | Purpose |
|---|---|---|
| `freeipa_ca_mode` | `external` | `external` or `selfsigned` |
| `freeipa_server_package` | `ipa-server` | RHEL/AlmaLinux/Rocky package name; override to `freeipa-server` on Fedora |
| `freeipa_ds_password_secret` | `freeipa-directory-manager-password` | AKV secret for Directory Manager |
| `freeipa_admin_password_secret` | `freeipa-admin-password` | AKV secret for `admin` |
| `freeipa_ds_password` / `freeipa_admin_password` | `""` | Override to skip the AKV lookup (tests) |
| `freeipa_test_user` | the M1 test user | M1 install-verification user (runbook 41 §9); its password is set interactively in the runbook |

The realm, domain, FQDN and address are fixed in `defaults/main.yml` and must match
`host_vars/ipa.yml` and Technitium. The hostname (`ipa.internal`) deliberately differs from the
IPA domain (`lab.internal`) — `ipa-server-install` refuses a hostname equal to the domain, and
requires the hostname to be fully qualified.

## Base guest

The role assumes `playbook-ipa.yml` has already applied `ipa_host`: AlmaLinux 9, FQDN
`ipa.internal`, `/etc/hosts`, the Technitium resolver pin, chrony, firewalld LAN rules and the
`fleetadm` key. It is **not** a Debian guest and does not use `common`/`security`.

RHEL/AlmaLinux/Rocky ship the server as `ipa-server`; Fedora calls it `freeipa-server`. The role
uses `freeipa_server_package` so either name works without changing the tasks.

## Deploy

```powershell
# phase 1 — emits /root/ipa.csr on the ipa VM
ansible-playbook ansible/workloads/freeipa/freeipa-playbook.yml --diff

# sign /root/ipa.csr with the offline root, copy ipa-ca.crt + root_ca.crt back to /root

# phase 2 — completes the install
ansible-playbook ansible/workloads/freeipa/freeipa-playbook.yml --diff
```

Run only after CR ([Ansible Verification](../../../AGENTS.md#ansible-verification)).

## Scope

M1: server, external CA, test user, verification — **done**. M2: guest backup, which is **not a role in
this workload** — it is Proxmox's own `vzdump` job for VM 250, configured by hand per
[runbook 48](../../../docs/runbooks/48-freeipa-backup-restore.md). M3: pilot client + the operator as a
**local user with password + TOTP** (uTrust FIDO2 NFC+ token; the 2026-11-28 Entra external-IdP leg was
withdrawn 2026-11-30) —

- `freeipa-operator-playbook.yml` (hosts: `ipa`) — `freeipa_operator` role: `allow_all` HBAC posture
  (explicit all-categories; the M1 test user is pruned at M1 completion — runbook 41 — so the rule
  serves only the operator),
  the `jarek` user (`mail` = `jarek@lab.internal`) created without a password and then given an
  admin-set password (`ipa passwd` over stdin twice, `no_log`), the TOTP token `jarek-totp`
  (`ipa otptoken-add --key=<base32 seed>`), and the LAN-scoped 389/tcp firewall rule.
  The operator password and TOTP seed come from Key Vault at run time (`freeipa-operator-password`,
  `freeipa-operator-totp-seed`, provisioned by `scripts/New-HomelabFreeIpaPasswords.ps1`); the repo
  carries secret names only. The seed is programmed into the uTrust token by hand
  ([runbook 49](../../../docs/runbooks/49-freeipa-pilot-client.md) §2).
- `freeipa-client-playbook.yml` (hosts: `ipaclients`) — the shared `ansible/roles/ipa_client` role
  enrols each host with the OTP from `ipa host-add <fqdn> --random` (stored per host in AKV) and
  deploys the `50-ipaclient-otp.conf` sshd drop-in (`KbdInteractiveAuthentication yes`, overriding the
  `security` role's `no` — first-match-wins) so OTP logins work over SSH. M4 adds the fleet hosts to
  the `[ipaclients]` inventory group.

Operational steps: [runbook 49](../../../docs/runbooks/49-freeipa-pilot-client.md). HBAC/sudo proper and
the LDAPS endpoint moved to issue #165 / stage 3.
