# ipa_client role

Idempotent FreeIPA **client enrolment** — issue [#164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164)
M3 (pilot) and M4 (fleet), decision [ADR 43](../../../../docs/decisions/43-freeipa-domain-realm.md),
runbook [49](../../../../docs/runbooks/49-freeipa-pilot-client.md).

## What it does

1. Asserts the guest hostname is the expected FQDN (`ipa_client_expected_fqdn`) —
   FreeIPA requires the system hostname to be the FQDN.
2. Installs `ipa-client` / `freeipa-client` plus **`sssd-idp`** (the SSSD IdP
   provider, SSSD ≥ 2.7, needed for the passwordless operator login) and
   `oddjob-mkhomedir` on EL.
3. If `/etc/ipa/default.conf` is absent, fetches the one-time password from Key
   Vault (`ipa_client_otp_secret`, per host) and runs
   `ipa-client-install --unattended --password=<OTP> --server=ipa.internal
   --mkhomedir --no-ntp --no-dns-sshfp`. The OTP is a bulk password from
   `ipa host-add <fqdn> --random` on the server; the join command runs `no_log`
   and the OTP is never written to disk.
4. Enables `sssd` (+ `oddjobd` on EL), asserts the marker and that `sssd` is
   active, and resolves the server via `getent ahostsv4` (not `getent hosts` —
   `myhostname` would answer with a link-local address).

Already-enrolled clients are only verified — no OTP is fetched, nothing is
re-joined.

## Deliberately not done here

- **DNS** — Technitium owns A/PTR/SRV (ADR 40); the installer runs with
  `--no-host-dns`-equivalent behaviour and SSHFP stays unmanaged (ADR 43: the
  fleet host-trust path is step-ca, not SSHFP).
- **sshd / PAM** — `ipa-client-install --mkhomedir` wires PAM itself; the
  `security` role's certificate trust (`TrustedUserCAKeys`,
  `AuthorizedPrincipalsFile`) is untouched, so Ansible keeps authenticating with
  the `automation` certificate — the host keytab is **not** the Ansible path
  (#161).
- **Firewall** — 389/tcp is opened LAN-scoped on the **server** by the
  `freeipa_idp` role (recorded in runbook 49); the client's UFW stays
  default-deny from `security`.

## Deploy

```powershell
ansible-playbook ansible/workloads/freeipa/freeipa-client-playbook.yml --diff
```

Run only after CR (see [Ansible Verification](../../../../AGENTS.md#ansible-verification)).
Needs `AZURE_CLIENT_ID` / `AZURE_CLIENT_SECRET` / `AZURE_TENANT_ID` on the
controller for the OTP lookup.
