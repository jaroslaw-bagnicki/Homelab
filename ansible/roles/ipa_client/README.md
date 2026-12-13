# ipa_client role

Idempotent FreeIPA **client enrolment** — issue [#164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164)
M3 (pilot) and M4 (fleet), decision [ADR 43](../../../../docs/decisions/43-freeipa-domain-realm.md),
runbook [49](../../../../docs/runbooks/49-freeipa-pilot-client.md).

## What it does

1. Asserts `ansible_fqdn == ipa_client_expected_fqdn` — FreeIPA requires
   `hostname -f` to be the FQDN. The OS hostname itself stays the short
   inventory name; the FQDN comes from the `/etc/hosts` mapping via `common_fqdn`
   in the base playbook (`common` role), so this role never changes the hostname.
2. Installs `ipa-client` / `freeipa-client` (plus `sssd-tools`,
   `oddjob-mkhomedir` on EL) and drops a `50-ipaclient-otp.conf` sshd drop-in
   setting `KbdInteractiveAuthentication yes` — OTP logins (the operator's
   TOTP token) go through PAM keyboard-interactive, and sshd_config.d is
   first-match-wins, so the 50-* file overrides the `security` role's `no` in
   its 99-* drop-in. sshd is restarted on change.
3. If the role's marker (`/etc/ipa/.homelab-client-enrolled`) is absent, fetches
   the one-time password from Key Vault (`ipa_client_otp_secret`, per host) and
   runs `ipa-client-install --unattended --password=<OTP> --server=ipa.internal
   --mkhomedir --no-ntp --no-dns-sshfp`, then touches the marker. The OTP is a
   bulk password from `ipa host-add <fqdn> --random` on the server; the join
   command runs `no_log` and the OTP is never written to disk. `/etc/ipa/default.conf`
   is deliberately NOT the marker — the installer creates it before finishing, so
   a failed join would otherwise look enrolled.
4. Enables `sssd` (+ `oddjobd` on EL), asserts the marker **and**
   `/etc/krb5.keytab` exist and that `sssd` is running, and resolves the server
   via `getent ahostsv4` (not `getent hosts` — `myhostname` would answer with a
   link-local address).

Already-enrolled clients are only verified — no OTP is fetched, nothing is
re-joined. If a join fails midway, run `ipa-client-install --uninstall` before
retrying (the marker only appears after a successful install).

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
  `freeipa_operator` role (recorded in runbook [51](../../../../docs/runbooks/51-freeipa-operator-account.md));
  the client's UFW stays default-deny from `security`.

## Deploy

```powershell
ansible-playbook ansible/workloads/freeipa/freeipa-client-playbook.yml --diff
```

Run only after CR (see [Ansible Verification](../../../../AGENTS.md#ansible-verification)).
Needs `AZURE_CLIENT_ID` / `AZURE_CLIENT_SECRET` / `AZURE_TENANT_ID` on the
controller for the OTP lookup.
