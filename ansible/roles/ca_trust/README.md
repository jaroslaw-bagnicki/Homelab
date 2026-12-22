# ca_trust

Installs the fleet `step-ca` **root** certificate into a node's system trust store, and the **SSH CA
public keys** that make host certificates and `@cert-authority` verification work
([ADR 38](../../../docs/decisions/38-private-ca-hierarchy-and-custody.md),
[ADR 40](../../../docs/decisions/40-internal-dns-proxy-edge.md),
[ADR 41](../../../docs/decisions/41-ssh-certificates-step-ca.md)).

Only the **root** is distributed: the intermediate is re-signed yearly and reaches clients the
ordinary way, inside the TLS handshake — shipping it to clients would force an update on every
re-sign.

- `tasks/main.yml` — Key Vault fetch, root into the system trust store, store rebuild, `openssl verify`
  against the resulting bundle; then the SSH host/user CA public keys at
  `/etc/ssh/ssh_host_ca_key.pub` and `/etc/ssh/ssh_user_ca_key.pub`.
- `handlers/main.yml` — the family's rebuild command, fired only when the certificate content changes.
- `vars/main.yml` — one `ca_trust_layouts` table keyed by `os_family` (anchor path, bundle path,
  rebuild command). Tasks and the handler both read it, so the three OS-specific values live in one
  place and cannot drift.

## Trust-store layouts

| Family | Anchor directory | Bundle | Rebuild |
|---|---|---|---|
| Debian/Ubuntu | `/usr/local/share/ca-certificates` | `/etc/ssl/certs/ca-certificates.crt` | `update-ca-certificates` |
| RHEL/AlmaLinux/Rocky | `/etc/pki/ca-trust/source/anchors` | `/etc/pki/tls/certs/ca-bundle.crt` | `update-ca-trust extract` |

Only three values actually differ between families, so the role stays a single task list rather than
splitting into `tasks/Debian.yml` + `tasks/RedHat.yml` — a split would duplicate the eleven
OS-agnostic tasks for a three-task payoff. `ansible.builtin.package` covers the prerequisite install
without a per-family pair.

## Parameters

| Variable | Default | Meaning |
|---|---|---|
| `ca_trust_keyvault_name` | `homelab-bysxdb-kv` | Vault holding the CA root. |
| `ca_trust_secret_name` | `ca-root-cert` | Secret name — PEM value, `Expires` mirrors the root's `notAfter`. |
| `ca_trust_root_sha256` | `02:83:B2:6B:…:2C:E0` | Pinned SHA-256 fingerprint of the fleet root; the Key Vault value must match. `""` skips the pin (tests). |
| `ca_trust_cert` | `""` | Override to skip the Key Vault lookup (tests). |
| `ca_trust_ssh_enabled` | `true` | Install the SSH CA public keys. |
| `ca_trust_ssh_host_secret_name` | `ssh-host-ca-pub` | Key Vault secret for the SSH host CA public key. |
| `ca_trust_ssh_user_secret_name` | `ssh-user-ca-pub` | Key Vault secret for the SSH user CA public key. |
| `ca_trust_ssh_host_key` / `..._user_key` | `""` | Override to skip the Key Vault lookups (tests). |

## Behaviour

- **One source of truth** — the root is read from Key Vault, never checked in: a repo copy and a
  vault copy would be two truths for a 10-year anchor. Trust comes from the authenticated read.
- **Pinned identity, not a self-check** — the fetched certificate's SHA-256 fingerprint must equal
  `ca_trust_root_sha256` *before* anything is installed, so a stale or foreign vault entry fails on
  every node (the fingerprint is public; it is the root's identity, not a secret). Change the pin
  only when the root itself is re-issued.
- **Content-driven idempotence** — `copy` compares content, so `update-ca-certificates` runs only
  on a real change.
- **Store presence is asserted** — the last task proves the installed root is in the bundle the
  system consults (`openssl verify -CAfile /etc/ssl/certs/ca-certificates.crt`). That proves
  ingestion, not the live chain: end-to-end validation against `ca.internal` is
  [runbook 39](../../../docs/runbooks/39-trust-private-ca.md) §2.
- **Debian/Ubuntu only** — the whole fleet runs Debian/Ubuntu; the FreeBSD `certctl` path is not
  implemented because no FreeBSD host exists.
- **Not applied to `ca`** — the CA guest installs root **and** intermediate in `/etc/step-ca/certs`
  for its own TLS ([runbook 35](../../../docs/runbooks/35-deploy-step-ca.md) §7).
  Exception (2026-12-22, [runbook 57](../../../docs/runbooks/57-authentik-stepca.md) / PR #239
  CR remark 3): the `step_ca` role installs a byte-identical **local copy** of that root into
  ca's system store for OIDC discovery/JWKS fetches to the IdP — `ca` still never receives
  this role, and no KV lookup is involved on ca.
- **Containers are not covered** — a host store does not reach inside a container; see
  [runbook 39](../../../docs/runbooks/39-trust-private-ca.md).

---

[← Roles](../README.md)
