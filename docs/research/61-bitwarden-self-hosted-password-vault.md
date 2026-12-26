# 61 — Self-Hosted Bitwarden Password Vault

**Sources**: official Bitwarden documentation, checked 2026‑12‑26.

**Scope**: self-hosting **official Bitwarden** with mobile and browser clients, MFA, client-side encryption, biometric unlock, licensing, remote access, and recoverable backups. Existing-password-manager migration is private operational work and is deliberately excluded from this public repository. This is also distinct from the machine-secret replacement evaluated in [idea 14](../ideas/14-self-hosted-secret-store.md).

> **Decision authority:** [ADR 58](../decisions/58-bitwarden-lite-password-manager.md) records the accepted choice of **official Bitwarden Lite** and rejects Vaultwarden. This document retains the analysis; host, database, licensing, exposure and private migration remain outside that ADR.

**Status**: 📝 Research — product and edition settled by **ADR 58**; implementation choices remain open.

---

## Decision summary

| Question | Research assessment |
|---|---|
| Which server and edition were selected? | **Official Bitwarden Lite**, authoritatively recorded in [ADR 58](../decisions/58-bitwarden-lite-password-manager.md); Vaultwarden is rejected |
| Are official mobile and web clients available? | Yes; point Bitwarden clients at the self-hosted server URL and test the exact client versions |
| Is vault data encrypted at rest? | Vault contents use client-side zero-knowledge encryption; account/administrative metadata and server operational files are separate |
| Is MFA supported? | TOTP, FIDO2/WebAuthn, YubiKey and Duo are available, subject to server edition, client and licensing |
| Does biometrics replace the master password? | No: biometrics normally unlock an already authenticated client; passkey login/unlock is a separate capability |
| Is self-hosting free? | Basic self-hosting is free; advanced features can require a license. Verify the exact edition and current limits |
| Is Cloudflare Tunnel safe? | Cloudflare terminates TLS: vault contents remain encrypted, but authentication material and API session credentials cross that trust boundary. VPN-first remains preferred |

## Deployment editions

| Official Bitwarden edition | Footprint and database | Fit and operational caveats |
|---|---|---|
| **Bitwarden Lite** | Single container; at least **200 MB RAM**, **1 GB storage**, Docker 26+; no bundled database server | Official documentation targets personal use and home labs, not businesses. SQLite can create `vault.db` under `/etc/bitwarden`; PostgreSQL, MySQL/MariaDB and MSSQL use external database servers. Database maintenance and backups are the operator’s responsibility |
| **Bitwarden standard** | **2 GB minimum / 4 GB recommended RAM**, **12/25 GB storage**, multiple containers and MSSQL by default | Larger official deployment with bundled MSSQL operations. Docker deployments using the bundled MSSQL container receive nightly backups while it runs; Helm and external-database deployments require an operator-managed schedule. Automatic database backups never replace backing up the full deployment state |

## Selected direction

[ADR 58](../decisions/58-bitwarden-lite-password-manager.md) selects **official Bitwarden Lite** and rejects Vaultwarden and Standard for the current personal-homelab deployment. Standard remains a fallback only if a later ADR identifies a hard requirement Lite cannot satisfy. Host and database remain implementation decisions; use synthetic test accounts and non-production data for every public runbook and acceptance test.

Self-hosting is free, but Premium and organization features require the applicable license file. Confirm required features and current license terms before implementation. Lite does not bundle a database server: choose explicitly between local SQLite and an external PostgreSQL, MySQL/MariaDB or MSSQL server. It does not provide the bundled-MSSQL Docker deployment’s nightly backups.

### Installation and licensing dependencies

Bitwarden Lite requires `BW_INSTALLATION_ID` and `BW_INSTALLATION_KEY` obtained from `bitwarden.com/host`. Paid individual and organization license files are retrieved through the Bitwarden cloud web app and applied to the self-hosted instance. Organization billing synchronization can also require outbound communication with Bitwarden cloud identity/API services. Record which required functions depend on that connectivity and which must continue to work without it before finalizing the network design.

Keep this scope separate from [idea 14](../ideas/14-self-hosted-secret-store.md): Bitwarden Password Manager does not automatically replace Azure Key Vault lookups, service-principal authentication, certificate storage or Ansible’s machine-secret workflow. Bitwarden Secrets Manager is a different product and was only a fallback in that earlier evaluation.

## Encryption and recovery

Official Bitwarden documentation confirms that vault data is encrypted on the client before storage. This includes item names, notes, usernames, passwords, password history, URIs, TOTP seeds, card/identity fields, custom fields, folder names, attachments and Send contents. Encryption depends on the **account encryption version**:

| Account version | Documented protection |
|---|---|
| **Version 1** — existing accounts until a future migration | AES-256-CBC with HMAC for vault data and keys, plus an RSA key pair for public-key encryption; default PBKDF2 with 600,000 iterations |
| **Version 2** — new accounts when the updated-encryption rollout reaches the creating server/client | XAES-GCM for vault data, an RSA key pair for public-key encryption and an ML-DSA-44 key pair for digital signatures; default Argon2id with 32 MiB memory and 6 iterations |

Starting with server **2026.11.0**, new Bitwarden accounts use the updated encryption algorithms; the release notes mark this as a **progressive rollout**, so the calendar month alone does not determine the version. Existing accounts remain on version 1 until migrated in a future release; automated migration is not currently available. Organization data currently uses AES-256-CBC-HMAC. RSA-OAEP is used for public-key sharing flows. The configurable Argon2id default also documents 4 parallel threads. Record the actual Lite server and client versions during implementation and verify the resulting account version and compatibility on every required client rather than inferring it from the account-creation date.

Administrative data is not vault data. Account email, verification state, optional name, device GUIDs and organization/billing metadata can remain accessible to the service. A database or disk copy therefore protects secret contents through client-side encryption but can still reveal account and operational metadata. Proxy logs can reveal IP addresses, request paths and timing.

**Authentication is a separate trust boundary from vault encryption.** Bitwarden’s security whitepaper states that the master password itself is never transmitted, but the client sends a derived **master-password hash** to the server for authentication. Authenticated API requests also carry access-session credentials. A reverse proxy or tunnel provider that terminates TLS can observe request bodies, headers and tokens; it could capture the password hash/verifier or a valid bearer session and attempt to reuse them. This does **not** directly reveal the master password or decrypt vault contents, but it exposes authentication material and makes session replay a credential-theft risk. TLS also authenticates and protects delivery of the web client, so a malicious TLS terminator could alter that client.

Consequences for the homelab:

- Use a long, unique master passphrase and store its recovery copy offline; the server cannot reset a forgotten master password.
- Configure two independent 2FA methods where supported, save the recovery code offline, and test lost-device recovery separately from master-password recovery.
- Treat any suspected proxy/tunnel credential capture as an incident: revoke all sessions, rotate the master password and account encryption key where supported, review devices and audit logs, and rotate affected recovery material.
- Retain the account’s default KDF unless there is a documented reason to change it. Verify server/client support and test login, unlock and autofill on every required device. Changing KDF settings updates the protected key and authentication hash but does **not** rotate the account encryption key or re-encrypt vault data.
- Encrypt off-site backups as well, both for metadata and for server configuration files that may contain secrets.
- Do not describe the whole server data directory as “end-to-end encrypted”: environment, certificate and data-protection files have their own sensitivity.

## Clients, MFA and biometrics

Official Bitwarden self-hosted provides a web vault. Official Bitwarden mobile, desktop, browser and CLI clients can be configured to use a self-hosted server URL. The web vault needs HTTPS because browser cryptography requires a secure context.

MFA protects account login; TOTP seeds stored inside vault entries protect **other services**. Keep those concepts separate. Enroll two independent 2FA methods where supported, store the recovery code offline, and test lost-device recovery with a synthetic test account.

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

Do not pilot Cloudflare Tunnel for production credentials until that threat model is explicitly accepted. If a non-production pilot proceeds, use the selected edition’s documented registration and admin settings. Lite documents `globalSettings__disableUserRegistration` for registration and `adminSettings__admins` for named portal administrators; restrict the admin portal through LAN/VPN or proxy ACLs. **Do not set `BW_ENABLE_ADMIN=false`** — upstream explicitly says not to disable that service. Verify the standard-edition equivalents before writing its runbook. Keep invitations disabled until needed, apply rate limits to authentication endpoints, and enforce phishing-resistant MFA where supported. Restrict any Access/WAF rule to the admin path, not the whole vault API. Test session revocation and expiry, stolen-token rejection, device deauthorization, master-password/account-key rotation, and recovery after suspected capture. Client-side encryption still does not hide account metadata, IP addresses, traffic patterns or authentication material from the TLS terminator.

For the LAN design, reuse the existing `edge` Caddy, Technitium `.internal` DNS and `step-ca` trust chain only after confirming that **all** intended mobile/desktop clients trust the CA. A certificate trusted only on fleet servers is insufficient for phones and personal laptops. The LAN reverse proxy is also a TLS terminator, but it remains under the operator’s control rather than adding Cloudflare as another trusted credential handler.

## Backup and restore

For **Bitwarden standard**, manually back up the complete deployment state. In the standard Docker layout this means the entire `./bwdata` directory, especially `env` (database/certificate secrets), `core/attachments`, `mssql/data`, and `core/aspnet-dataprotection`. Only Docker deployments using the bundled MSSQL container receive automatic nightly backups while that container is running; those files are retained for 30 days and do not replace the full directory backup. Helm deployments require an external scheduled job or CronJob, and external-database deployments require the operator to manage the database backup schedule.

For **Bitwarden Lite**, back up `/etc/bitwarden` configuration/certificate data and produce a provider-consistent database backup; Lite does not take nightly database backups. With local SQLite, include `vault.db` and any required WAL state, or copy it while the service is stopped. With PostgreSQL, MySQL/MariaDB or MSSQL, use the external server’s supported backup procedure and include its connection configuration.

Back up the consistent data set to the NAS and an encrypted off-site copy under the existing 3‑2‑1 strategy. A VM snapshot alone is not the application-consistent backup. Rehearse a restore to an isolated instance, then verify web, mobile and CLI login/sync. Keep an encrypted client export as an additional recovery format, not a substitute for server backups.

## Proof-of-concept acceptance criteria

1. Implement **official Bitwarden Lite** per [ADR 58](../decisions/58-bitwarden-lite-password-manager.md); record the database and host decision in the implementation ADR/runbook before deployment.
2. Deploy an isolated instance with no public signup, no Internet exposure initially, persistent storage and HTTPS trusted by every test client.
3. Using synthetic test accounts and data, verify web, Android/iOS, browser extension and CLI against the self-hosted URL; test online sync and offline cached access.
4. Enroll two independent 2FA methods where supported, store the recovery code offline, and test lost-device recovery separately from master-password recovery.
5. Prove biometric **unlock** and separately test any desired passkey/device login flow.
6. Complete an encrypted backup and isolated restore drill using only synthetic data.
7. Decide remote access explicitly: VPN-first by default. Before any tunnel pilot, document acceptance of TLS-termination risk and prove session expiry/revocation, captured-token rejection, device deauthorization, MFA enforcement, and credential/key rotation; keep `/admin` blocked externally.
8. Document host placement, resource limits, monitoring, update policy, backup ownership, and account-recovery and restore ownership in the implementation ADR/runbook.

## Open questions

- Which Lite database fits the backup and operating model: local SQLite or an external PostgreSQL, MySQL/MariaDB or MSSQL server?
- Which phones, browsers and desktop packages must be supported, and do they trust `step-ca`?
- Does the selected Lite edition and client set support the resulting account encryption version and every required feature, including any desired passkey flow?
- Which installation, licensing and organization functions require Bitwarden cloud connectivity, and which must work without it?
- What are the current free limits and license requirements for the exact desired edition?
- Where should the instance run, given existing `pve1`, `pve2`, `lab`, `edge` and NAS commitments?
- Should remote access be VPN-only, or is Internet access without VPN a hard requirement?
- Who owns backup restoration, master-password recovery and MFA recovery when the operator is unavailable?

## References

- [ADR 58 — official Bitwarden Lite decision](../decisions/58-bitwarden-lite-password-manager.md) — authoritative product and edition decision
- [Bitwarden Lite deployment](https://bitwarden.com/help/install-and-deploy-lite/) — selected edition
- [Bitwarden standard Linux deployment](https://bitwarden.com/help/install-on-premise-linux/) — rejected for the current deployment; fallback only through a later ADR
- [Bitwarden self-hosted licensing](https://bitwarden.com/help/licensing-on-premise/)
- [Bitwarden backup guidance](https://bitwarden.com/help/backup-on-premise/)
- [Bitwarden encrypted data](https://bitwarden.com/help/vault-data/) and [administrative data](https://bitwarden.com/help/administrative-data/)
- [Bitwarden encryption protocols](https://bitwarden.com/help/what-encryption-is-used/) and [KDF algorithms](https://bitwarden.com/help/kdf-algorithms/)
- [Bitwarden security whitepaper](https://bitwarden.com/help/bitwarden-security-white-paper/) — master-password-hash authentication, session/key architecture and TLS trust boundaries
- [Bitwarden 2026.11.0 release notes](https://bitwarden.com/help/releasenotes/#2026-11-0) — progressive updated-encryption rollout for new accounts and future migration for existing accounts
- [Bitwarden biometric unlock](https://bitwarden.com/help/biometrics/)
- [Bitwarden current pricing](https://bitwarden.com/pricing/)
- Related repo context: [idea 14 — self-hosted secret store](../ideas/14-self-hosted-secret-store.md) · [research 46 — identity and access stack](46-identity-and-access-stack.md) · [idea 10 — internal CA/DNS/proxy](../ideas/10-internal-ca-dns-stack.md) · [idea 20 — 3‑2‑1 backups](../ideas/20-backup-3-2-1-strategy.md)
