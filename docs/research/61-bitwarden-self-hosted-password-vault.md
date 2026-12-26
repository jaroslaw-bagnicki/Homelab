# 61 — Self-Hosted Bitwarden Password Vault

**Sources**: official Bitwarden and Vaultwarden documentation, checked 2026‑12‑26.

**Scope**: self-hosting a human-facing password vault with mobile and browser clients, MFA, client-side encryption, biometric unlock, licensing, remote access, and recoverable backups. Existing-password-manager migration is private operational work and is deliberately excluded from this public repository. This is also distinct from the machine-secret replacement evaluated in [idea 14](../ideas/14-self-hosted-secret-store.md).

**Status**: 📝 Research — **official Bitwarden is the operator’s selected product**. **Bitwarden Lite** is the candidate deployment for this personal homelab; host, edition, hostname, license and exposure remain undecided. Vaultwarden is retained only as an alternative, not as the leading candidate.

---

## Decision summary

| Question | Research assessment |
|---|---|
| Which server should be evaluated? | **Official Bitwarden self-hosted**, with **Bitwarden Lite** as the personal-homelab deployment candidate |
| Are official mobile and web clients available? | Yes; point Bitwarden clients at the self-hosted server URL and test the exact client versions |
| Is vault data encrypted at rest? | Vault contents use client-side zero-knowledge encryption; account/administrative metadata and server operational files are separate |
| Is MFA supported? | TOTP, FIDO2/WebAuthn, YubiKey and Duo are available, subject to server edition, client and licensing |
| Does biometrics replace the master password? | No: biometrics normally unlock an already authenticated client; passkey login/unlock is a separate capability |
| Is self-hosting free? | Basic self-hosting is free; advanced features can require a license. Verify the exact edition and current limits |
| Is Cloudflare Tunnel safe? | Cloudflare terminates TLS: vault contents remain encrypted, but authentication material and API session credentials cross that trust boundary. VPN-first remains preferred |

## Product comparison

| Option | Clients and authentication | Footprint and licensing | Fit and caveats |
|---|---|---|---|
| **Official Bitwarden Lite** | Official mobile/web/desktop clients; TOTP, FIDO2/WebAuthn and Duo, subject to edition and license | Single container; at least **200 MB RAM**, **1 GB storage**, Docker 26+; external SQLite/PostgreSQL/MySQL/MariaDB/MSSQL | **Selected product and candidate deployment** for personal/home-lab use. Official documentation explicitly targets personal use and home labs, not businesses. Database backups are the operator’s responsibility |
| **Official Bitwarden standard** | Same official client family | **2 GB minimum / 4 GB recommended RAM**, **12/25 GB storage**, multiple containers and MSSQL by default | Alternative if standard-deployment integration or operations are preferred; nightly MSSQL backups do not replace backing up the full `bwdata` directory |
| **Vaultwarden** | Official Bitwarden iOS/Android and browser clients; TOTP, WebAuthn/FIDO2, YubiKey and Duo | Unofficial Rust server, **AGPLv3**, one lightweight container | **Alternative only**, not the selected direction. Upstream is explicitly unaffiliated with Bitwarden; measure resources and verify client compatibility if ever reconsidered |
| **Passbolt** | Dedicated mobile apps; OpenPGP-based design and MFA | Community Edition; PHP + MariaDB | More team-oriented sharing; assess separately if granular team sharing is the primary goal |
| **Psono** | Mobile apps; TOTP and WebAuthn/YubiKey | Django + PostgreSQL | Business-oriented; current limits and licensing need verification |
| **KeePassXC + sync** | Compatible mobile clients; hardware keys and local TOTP | No server; sync through Syncthing/WebDAV/Nextcloud | Offline/control trade-off, but sync conflict handling and mobile UX differ from a client/server vault |

## Selected direction

Use **official Bitwarden self-hosted**, evaluating **Bitwarden Lite** first because upstream explicitly positions it for personal use and home labs. This records the operator’s product choice; it is **not an ADR** and does not settle the host, database, license or remote-access design. Use synthetic test accounts and non-production data for every public runbook and acceptance test.

Self-hosting is free, but Premium and organization features require the applicable license file. Confirm required features and current license terms before choosing the edition. Lite requires an external/database configuration chosen by the operator and does not provide the standard deployment’s nightly MSSQL backups.

Keep this scope separate from [idea 14](../ideas/14-self-hosted-secret-store.md): Bitwarden Password Manager does not automatically replace Azure Key Vault lookups, service-principal authentication, certificate storage or Ansible’s machine-secret workflow. Bitwarden Secrets Manager is a different product and was only a fallback in that earlier evaluation.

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
- Do not describe the whole server data directory as “end-to-end encrypted”: environment, certificate and data-protection files have their own sensitivity.

## Clients, MFA and biometrics

Official Bitwarden self-hosted provides a web vault. Official Bitwarden mobile, desktop, browser and CLI clients can be configured to use a self-hosted server URL. The web vault needs HTTPS because browser cryptography requires a secure context.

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

Do not pilot Cloudflare Tunnel for production credentials until that threat model is explicitly accepted. If a non-production pilot proceeds, disable public signup using the setting supported by the selected Bitwarden edition; keep invitations disabled until needed; disable `/admin` or restrict it to LAN/VPN; apply rate limits to authentication endpoints; and enforce phishing-resistant MFA where supported. Restrict any Access/WAF rule to the admin path, not the whole vault API. Test session revocation and expiry, stolen-token rejection, device deauthorization, master-password/account-key rotation, and recovery after suspected capture. Client-side encryption still does not hide account metadata, IP addresses, traffic patterns or authentication material from the TLS terminator.

For the LAN design, reuse the existing `edge` Caddy, Technitium `.internal` DNS and `step-ca` trust chain only after confirming that **all** intended mobile/desktop clients trust the CA. A certificate trusted only on fleet servers is insufficient for phones and personal laptops. The LAN reverse proxy is also a TLS terminator, but it remains under the operator’s control rather than adding Cloudflare as another trusted credential handler.

## Backup and restore

For **Bitwarden standard**, manually back up the entire `./bwdata` directory, especially `env` (database/certificate secrets), `core/attachments`, `mssql/data`, and `core/aspnet-dataprotection`. Standard deployments take nightly MSSQL backups for 30 days, but these do not replace the full directory backup.

For **Bitwarden Lite**, the operator fully manages the selected external database and its backups; Lite does not take nightly database backups. Back up `/etc/bitwarden` configuration/certificate data and produce a database-consistent backup using the chosen provider’s supported procedure.

Back up the consistent data set to the NAS and an encrypted off-site copy under the existing 3‑2‑1 strategy. A VM snapshot alone is not the application-consistent backup. Rehearse a restore to an isolated instance, then verify web, mobile and CLI login/sync. Keep an encrypted client export as an additional recovery format, not a substitute for server backups.

## Proof-of-concept acceptance criteria

1. Confirm the official Bitwarden edition and database after comparing current license terms, required features and measured resources; **Bitwarden Lite** is the starting candidate.
2. Deploy an isolated instance with no public signup, no Internet exposure initially, persistent storage and HTTPS trusted by every test client.
3. Using synthetic test accounts and data, verify web, Android/iOS, browser extension and CLI against the self-hosted URL; test online sync and offline cached access.
4. Enroll TOTP plus a hardware-key or recovery-code method; test lost-device recovery.
5. Prove biometric **unlock** and separately test any desired passkey/device login flow.
6. Complete an encrypted backup and isolated restore drill using only synthetic data.
7. Decide remote access explicitly: VPN-first by default. Before any tunnel pilot, document acceptance of TLS-termination risk and prove session expiry/revocation, captured-token rejection, device deauthorization, MFA enforcement, and credential/key rotation; keep `/admin` blocked externally.
8. Document host placement, resource limits, monitoring, update policy, backup ownership and break-glass recovery before requesting an ADR.

## Open questions

- Which phones, browsers and desktop packages must be supported, and do they trust `step-ca`?
- Does the selected Bitwarden edition support every required client feature, including any desired passkey flow?
- Which Lite database fits the backup and operating model, and what are the current free limits and license requirements?
- Where should the instance run, given existing `pve1`, `pve2`, `lab`, `edge` and NAS commitments?
- Should remote access be VPN-only, or is Internet access without VPN a hard requirement?
- Who owns backup restoration, master-password recovery and MFA recovery when the operator is unavailable?

## References

- [Bitwarden Lite deployment](https://bitwarden.com/help/install-and-deploy-lite/) — selected product’s personal/home-lab deployment candidate
- [Bitwarden standard Linux deployment](https://bitwarden.com/help/install-on-premise-linux/)
- [Bitwarden self-hosted licensing](https://bitwarden.com/help/licensing-on-premise/)
- [Bitwarden backup guidance](https://bitwarden.com/help/backup-on-premise/)
- [Vaultwarden project](https://github.com/dani-garcia/vaultwarden) — alternative only, not the selected direction
- [Bitwarden encrypted data](https://bitwarden.com/help/vault-data/) and [administrative data](https://bitwarden.com/help/administrative-data/)
- [Bitwarden encryption protocols](https://bitwarden.com/help/what-encryption-is-used/) and [KDF algorithms](https://bitwarden.com/help/kdf-algorithms/)
- [Bitwarden security whitepaper](https://bitwarden.com/help/bitwarden-security-white-paper/) — master-password-hash authentication, session/key architecture and TLS trust boundaries
- [Bitwarden biometric unlock](https://bitwarden.com/help/biometrics/)
- [Bitwarden current pricing](https://bitwarden.com/pricing/)
- Related repo context: [idea 14 — self-hosted secret store](../ideas/14-self-hosted-secret-store.md) · [research 46 — identity and access stack](46-identity-and-access-stack.md) · [idea 10 — internal CA/DNS/proxy](../ideas/10-internal-ca-dns-stack.md) · [idea 20 — 3‑2‑1 backups](../ideas/20-backup-3-2-1-strategy.md)
