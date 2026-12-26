# 61 — Self-Hosted Bitwarden Password Vault

**Sources**: official Bitwarden and Vaultwarden documentation, checked 2026‑12‑26.

**Scope**: self-hosting a human-facing password vault with mobile and browser clients, MFA, client-side encryption, biometric unlock, licensing, remote access, and recoverable backups. Existing-password-manager migration is private operational work and is deliberately excluded from this public repository. This is also distinct from the machine-secret replacement evaluated in [idea 14](../ideas/14-self-hosted-secret-store.md).

**Status**: 📝 Research — no product, host, hostname, license or exposure decision has been made.

---

## Decision summary

| Question | Research assessment |
|---|---|
| Which server should be evaluated? | **Vaultwarden is the leading candidate**, with official Bitwarden self-hosted as the alternative; neither is adopted |
| Are official mobile and web clients available? | Yes; point Bitwarden clients at the self-hosted server URL and test the exact client versions |
| Is vault data encrypted at rest? | Vault contents use client-side zero-knowledge encryption; account/administrative metadata and server operational files are separate |
| Is MFA supported? | TOTP, FIDO2/WebAuthn, YubiKey and Duo are available, subject to server edition, client and licensing |
| Does biometrics replace the master password? | No: biometrics normally unlock an already authenticated client; passkey login/unlock is a separate capability |
| Is self-hosting free? | Basic self-hosting is free; advanced features can require a license. Verify the exact edition and current limits |
| Is Cloudflare Tunnel safe? | Cloudflare terminates TLS: vault contents remain encrypted, but authentication material and API session credentials cross that trust boundary. VPN-first remains preferred |

## Product comparison

| Option | Clients and authentication | Footprint and licensing | Fit and caveats |
|---|---|---|---|
| **Vaultwarden** | Official Bitwarden iOS/Android and browser clients; TOTP, WebAuthn/FIDO2, YubiKey and Duo | Unofficial Rust server, **AGPLv3**, one lightweight container | Leading candidate for a small personal vault. Upstream calls it an alternative implementation of the Bitwarden Client API, explicitly unaffiliated with Bitwarden. Measure actual resource use and verify current client compatibility |
| **Official Bitwarden self-hosted** | Official mobile/web/desktop clients; TOTP, FIDO2/WebAuthn and Duo | Current standard Linux documentation lists **2 GB minimum / 4 GB recommended RAM**, **12/25 GB storage**, and multiple containers | Choose if official-server support and licensing fit; verify current free limits and paid features |
| **Passbolt** | Dedicated mobile apps; OpenPGP-based design and MFA | Community Edition; PHP + MariaDB | More team-oriented sharing; assess separately if granular team sharing is the primary goal |
| **Psono** | Mobile apps; TOTP and WebAuthn/YubiKey | Django + PostgreSQL | Business-oriented; current limits and licensing need verification |
| **KeePassXC + sync** | Compatible mobile clients; hardware keys and local TOTP | No server; sync through Syncthing/WebDAV/Nextcloud | Offline/control trade-off, but sync conflict handling and mobile UX differ from a client/server vault |

## Recommended evaluation direction

Evaluate **Vaultwarden as a personal vault**, with official Bitwarden self-hosted as the alternative if vendor support or a specific licensed feature becomes necessary. This is a recommendation for a proof of concept, **not an ADR**. Use synthetic test accounts and non-production data for every public runbook and acceptance test.

Keep this scope separate from [idea 14](../ideas/14-self-hosted-secret-store.md): Bitwarden Password Manager/Vaultwarden does not automatically replace Azure Key Vault lookups, service-principal authentication, certificate storage or Ansible’s machine-secret workflow. Bitwarden Secrets Manager is a different product and was only a fallback in that earlier evaluation.

## Encryption and recovery

Official Bitwarden documentation confirms that vault data is encrypted on the client before storage. This includes item names, notes, usernames, passwords, password history, URIs, TOTP seeds, card/identity fields, custom fields, folder names, attachments and Send contents. It uses **AES-256-CBC with HMAC-SHA256**; RSA-OAEP is used for public-key sharing flows. Current documented KDF defaults are **PBKDF2-SHA256 with 600,000 iterations**, or **Argon2id with 32 MiB memory, 6 iterations and 4 parallel threads**.

Administrative data is not vault data. Account email, verification state, optional name, device GUIDs and organization/billing metadata can remain accessible to the service. A database or disk copy therefore protects secret contents through client-side encryption but can still reveal account and operational metadata. Proxy logs can reveal IP addresses, request paths and timing.

**Authentication is a separate trust boundary from vault encryption.** Bitwarden’s security whitepaper states that the master password itself is never transmitted, but the client sends a derived **master-password hash** to the server for authentication. Authenticated API requests also carry access-session credentials. A reverse proxy or tunnel provider that terminates TLS can observe request bodies, headers and tokens; it could capture the password hash/verifier or a valid bearer session and attempt to reuse them. This does **not** directly reveal the master password or decrypt vault contents, but it exposes authentication material and makes session replay a credential-theft risk. TLS also authenticates and protects delivery of the web client, so a malicious TLS terminator could alter that client.

Consequences for the homelab:

- Use a long, unique master passphrase and store its recovery copy offline; the server cannot reset a forgotten master password.
- Configure and test MFA recovery codes and a second recovery method during the proof of concept.
- Treat any suspected proxy/tunnel credential capture as an incident: revoke all sessions, rotate the master password and account encryption key where supported, review devices and audit logs, and rotate affected recovery material.
- Prefer Argon2id after testing unlock performance on the oldest phone and desktop; higher KDF cost affects every client.
- Encrypt off-site backups as well, both for metadata and for server configuration files that may contain secrets.
- Do not describe the whole SQLite/data directory as “end-to-end encrypted”: `config.json`, RSA keys and other operational files have their own sensitivity.

## Clients, MFA and biometrics

Both official Bitwarden self-hosted and Vaultwarden provide a web vault. Official Bitwarden mobile, desktop, browser and CLI clients can be configured to use a self-hosted server URL. The web vault needs HTTPS because browser cryptography requires a secure context.

MFA protects account login; TOTP seeds stored inside vault entries protect **other services**. Keep those concepts separate. Enroll at least two account-recovery factors where supported and test recovery with a synthetic test account.

Biometric support is primarily **unlock**, not initial authentication:

| Platform | Upstream finding |
|---|---|
| Android | Fingerprint/face unlock after login; Android biometric Class 3 requirements apply |
| iOS | Face ID/Touch ID unlock in the mobile app |
| Windows/macOS/Linux | Windows Hello, Touch ID or system authentication, depending on client/package |
| Browser extension | Uses the running desktop app and **Synchronize unlock with desktop** |

Passkey login/unlock and **Log in with device** are separate flows. Validate their exact server/client/edition support in a proof of concept; do not promise passwordless first login on every platform.

## Exposure options

| Option | Verdict | Reason |
|---|---|---|
| **LAN-only HTTPS + VPN for remote access** | **Preferred starting point** | Smallest public attack surface and no third-party TLS termination; requires every client to trust the private CA or use a publicly trusted certificate |
| **Cloudflare Tunnel** | **High-trust exception, not the default** | Avoids inbound port forwarding, but the TLS-terminating operator can observe authentication hashes/verifiers and session tokens, alter web-client delivery, and potentially replay captured sessions |
| **Direct public reverse proxy** | Not preferred initially | Largest exposure; requires especially strong rate limiting, patching and admin-plane isolation |
| **Cloudflare Access over the entire vault** | Reject for client compatibility | Mobile apps and browser extensions may not handle the Access interstitial before API calls |

Client-side encryption protects vault contents from the server and TLS terminator; it does **not** make their authentication plane end-to-end encrypted. Bitwarden sends a derived master-password hash for password authentication, never the master password itself, and authenticated API traffic carries session credentials. Whoever terminates TLS can observe those values and replay a still-valid session. MFA reduces some login-replay risk but does not make a captured bearer token harmless. Session expiry, revocation, device trust and token binding must therefore be verified for the exact server and clients rather than assumed.

Do not pilot Cloudflare Tunnel for production credentials until that threat model is explicitly accepted. If a non-production pilot proceeds, disable public signup with `SIGNUPS_ALLOWED=false`; keep invitations disabled until needed; disable `/admin` or restrict it to LAN/VPN; use a strong Argon2id-hashed admin token if the panel is enabled; apply rate limits to authentication endpoints; and enforce phishing-resistant MFA where supported. Restrict any Access/WAF rule to the admin path, not the whole vault API. Test session revocation and expiry, stolen-token rejection, device deauthorization, master-password/account-key rotation, and recovery after suspected capture. Client-side encryption still does not hide account metadata, IP addresses, traffic patterns or authentication material from the TLS terminator.

For the LAN design, reuse the existing `edge` Caddy, Technitium `.internal` DNS and `step-ca` trust chain only after confirming that **all** intended mobile/desktop clients trust the CA. A certificate trusted only on fleet servers is insufficient for phones and personal laptops. The LAN reverse proxy is also a TLS terminator, but it remains under the operator’s control rather than adding Cloudflare as another trusted credential handler.

## Backup and restore

Vaultwarden’s upstream backup guide identifies these data classes:

| Data | Requirement |
|---|---|
| SQLite database (`db.sqlite3`, including WAL handling) | Required; use SQLite’s online backup mechanism or `/vaultwarden backup`, not a naive copy of a live database |
| `attachments/` | Required when attachments exist; stored outside the database |
| `sends/` | Optional for ephemeral use, required to preserve existing file Sends across restore |
| `config.json` | Recommended; can contain admin and SMTP secrets |
| `rsa_key*` | Recommended; protects session/invitation continuity and is security-sensitive |
| `icon_cache/` | Optional cache |

Back up the consistent data set to the NAS and an encrypted off-site copy under the existing 3‑2‑1 strategy. A VM snapshot alone is not the application-consistent backup. Rehearse a restore to an isolated instance, remove stale WAL files when restoring a SQLite online-backup file, then verify web, mobile and CLI login/sync. Keep an encrypted client export as an additional recovery format, not a substitute for server backups.

## Proof-of-concept acceptance criteria

1. Select Vaultwarden versus official Bitwarden only after comparing current license terms, required features and measured resources.
2. Deploy an isolated instance with no public signup, no Internet exposure initially, persistent storage and HTTPS trusted by every test client.
3. Using synthetic test accounts and data, verify web, Android/iOS, browser extension and CLI against the self-hosted URL; test online sync and offline cached access.
4. Enroll TOTP plus a hardware-key or recovery-code method; test lost-device recovery.
5. Prove biometric **unlock** and separately test any desired passkey/device login flow.
6. Complete an encrypted backup and isolated restore drill using only synthetic data.
7. Decide remote access explicitly: VPN-first by default. Before any tunnel pilot, document acceptance of TLS-termination risk and prove session expiry/revocation, captured-token rejection, device deauthorization, MFA enforcement, and credential/key rotation; keep `/admin` blocked externally.
8. Document host placement, resource limits, monitoring, update policy, backup ownership and break-glass recovery before requesting an ADR.

## Open questions

- Is the driver subscription cost, controlling vault location, offline access, or learning? Each changes the product trade-off.
- Which phones, browsers and desktop packages must be supported, and do they trust `step-ca`?
- Does Vaultwarden’s current web build support every required current Bitwarden client feature, including any desired passkey flow?
- What are the current official self-hosted free limits and license requirements for the exact desired edition?
- Where should the instance run, given existing `pve1`, `pve2`, `lab`, `edge` and NAS commitments?
- Should remote access be VPN-only, or is Internet access without VPN a hard requirement?
- Who owns backup restoration, master-password recovery and MFA recovery when the operator is unavailable?

## References

- [Vaultwarden project and feature list](https://github.com/dani-garcia/vaultwarden)
- [Vaultwarden admin-page guidance](https://github.com/dani-garcia/vaultwarden/wiki/Enabling-admin-page)
- [Vaultwarden reverse-proxy guidance](https://github.com/dani-garcia/vaultwarden/wiki/Proxy-examples)
- [Vaultwarden backup and restore guidance](https://github.com/dani-garcia/vaultwarden/wiki/Backing-up-your-vault)
- [Bitwarden encrypted data](https://bitwarden.com/help/vault-data/) and [administrative data](https://bitwarden.com/help/administrative-data/)
- [Bitwarden encryption protocols](https://bitwarden.com/help/what-encryption-is-used/) and [KDF algorithms](https://bitwarden.com/help/kdf-algorithms/)
- [Bitwarden security whitepaper](https://bitwarden.com/help/bitwarden-security-white-paper/) — master-password-hash authentication, session/key architecture and TLS trust boundaries
- [Bitwarden biometric unlock](https://bitwarden.com/help/biometrics/)
- [Bitwarden standard Linux self-hosting](https://bitwarden.com/help/install-on-premise-linux/) and [current pricing](https://bitwarden.com/pricing/)
- Related repo context: [idea 14 — self-hosted secret store](../ideas/14-self-hosted-secret-store.md) · [research 46 — identity and access stack](46-identity-and-access-stack.md) · [idea 10 — internal CA/DNS/proxy](../ideas/10-internal-ca-dns-stack.md) · [idea 20 — 3‑2‑1 backups](../ideas/20-backup-3-2-1-strategy.md)
