# 61 — Self-Hosted Bitwarden Password Vault

**Source**: [Gemini chat 47 — “Alternatywy Self-Hosted Keeper Vault”](https://gemini.google.com/share/cee7e218f1dc6b791ebfbd2278f34725?skid=fe3d967b-9b36-4b2c-8d21-80d76b933a4f) (created 2026‑12‑25, published 2026‑12‑26; seven user turns, captured 2026‑12‑26 and transcribed here in English). Some claims were checked against the official Bitwarden and Vaultwarden documentation on 2026‑12‑26; corrections are identified below.

**Scope**: selecting a self-hosted replacement for Keeper Vault with mobile clients and MFA; migrating existing records; client-side encryption; web/mobile access; biometric unlock; licensing; and exposure through Cloudflare Tunnel. This concerns a **human-facing personal password vault**, not the machine-secret replacement evaluated in [idea 14](../ideas/14-self-hosted-secret-store.md).

**Status**: 📝 Research — no product, host, hostname, license or exposure decision has been made.

---

## Decision summary

| Question | Thread finding | Research assessment |
|---|---|---|
| What can replace Keeper Vault? | Vaultwarden first; official Bitwarden second; Passbolt, Psono and KeePassXC + sync also compared | **Vaultwarden is the leading candidate to evaluate**, not an adopted decision |
| Are official mobile and web clients available? | Yes; point Bitwarden clients at the self-hosted server URL | Supported by upstream; test the exact mobile, browser and web-vault versions before migration |
| Can Keeper records be imported? | Export Keeper JSON and import it through **Keeper (json)** | Confirmed by Bitwarden’s import-format list; attachments and sharing require separate handling |
| Is vault data encrypted at rest? | Yes, client-side zero-knowledge encryption; account/administrative metadata remains readable | Confirmed; do not equate zero-knowledge vault encryption with encryption of every server file |
| Is MFA supported? | TOTP, FIDO2/WebAuthn, YubiKey and Duo; vault entries can also store TOTP seeds | Supported, but feature availability depends on server edition and licensing |
| Does biometrics replace the master password? | No: biometrics normally unlock an already authenticated client | Confirmed distinction; passkey login/unlock is a separate capability to validate |
| Is self-hosting free? | Basic self-hosting is free; advanced features can require a license | Official server licensing and the exact free limits must be checked for the selected edition |
| Is Cloudflare Tunnel safe? | Reasonable with hardening; Cloudflare terminates TLS but sees encrypted vault blobs, not plaintext vault contents | Feasible, not preferred by default; LAN/VPN is the lower-exposure starting point |

## Product comparison

| Option | Clients and MFA discussed in the thread | Cost/footprint claimed in the thread | Fit and caveats |
|---|---|---|---|
| **Vaultwarden** | Official Bitwarden iOS/Android and browser clients; TOTP, WebAuthn/FIDO2, YubiKey and Duo | Unofficial Rust server; thread claimed `<512 MB` and one container | Leading candidate for a small personal/family vault. Upstream calls it an alternative implementation of the Bitwarden Client API, licensed **AGPLv3**, and explicitly unaffiliated with Bitwarden. Resource use must be measured |
| **Official Bitwarden self-hosted** | Official mobile/web/desktop clients; TOTP, FIDO2/WebAuthn and Duo | Thread claimed 2–4 GB standard or about 200 MB Lite | Choose only if official-server support and licensing fit. Current standard Linux documentation lists **2 GB minimum / 4 GB recommended RAM**, **12/25 GB storage**, and a multi-container deployment |
| **Passbolt** | Dedicated mobile apps; OpenPGP-based design and MFA | Community Edition; PHP + MariaDB | More team-oriented sharing; not the closest drop-in Keeper replacement |
| **Psono** | Mobile apps; TOTP and WebAuthn/YubiKey | Thread claimed free for up to ten users; Django + PostgreSQL | Business-oriented; current limits and licensing need verification |
| **KeePassXC + sync** | KeePass2Android/Strongbox; hardware keys and local TOTP | No server; sync through Syncthing/WebDAV/Nextcloud | Good offline/control trade-off, but sync conflict handling and mobile UX differ from a client/server vault |

## Recommended evaluation direction

Evaluate **Vaultwarden as a personal vault**, with official Bitwarden self-hosted as the alternative if vendor support or a specific licensed feature becomes necessary. This is a recommendation for a proof of concept, **not an ADR**.

The existing Keeper entries include operational break-glass credentials and the CA signing-key passphrase. Treat migration as sensitive infrastructure work: inventory what moves, preserve an offline recovery path, and do not make the new vault the only copy until import and restore tests pass.

Keep this scope separate from [idea 14](../ideas/14-self-hosted-secret-store.md): Bitwarden Password Manager/Vaultwarden does not automatically replace Azure Key Vault lookups, service-principal authentication, certificate storage or Ansible’s machine-secret workflow. Bitwarden Secrets Manager is a different product and was only a fallback in that earlier evaluation.

## Keeper migration

Bitwarden’s current import-format documentation explicitly lists **Keeper (json)**. The thread’s recommended sequence is:

1. In Keeper, export to **JSON** from the web or desktop app. Prefer JSON over CSV for richer record structures.
2. Export into a local temporary directory that is **not synchronized** to OneDrive, Google Drive, iCloud or another cloud service. An unencrypted Keeper JSON export contains plaintext secrets.
3. In the Bitwarden-compatible web vault, open the import function, choose **Keeper (json)**, select the destination vault/collection, and import once. Imports do not deduplicate; repeating the import creates duplicates.
4. Reconcile item counts and spot-check logins, passwords, URIs, notes, folders, custom fields and TOTP seeds. Test actual authentication for a small representative set rather than trusting item counts alone.
5. Handle attachments separately; official import guidance says file attachments must be uploaded individually. Recreate Sends and review shared folders/sharing permissions separately.
6. Securely remove the plaintext export and any temporary copies, including cloud-sync and recycle-bin copies. Never commit the export or place it in the repository.

| Data | Expected handling |
|---|---|
| Logins, passwords, URIs, notes | Import through Keeper JSON; verify against Keeper |
| Folder structure | Import and inspect; map shared material to an organization/collection deliberately |
| TOTP seeds | Verify each imported seed by generating a code; do not assume every custom field survived |
| Custom record types/fields | Inspect and manually correct unsupported mappings |
| File attachments | Not a normal JSON import; download/upload and verify separately |
| Password history and existing Sends | Do not assume migration; recreate or retain through an approved exception process |
| Shared folders | Recreate organization, members, collections and permissions; test each recipient |

**Cutover gate**: retain Keeper read-only until the imported vault, MFA recovery methods, encrypted export and a restore drill all pass. Then rotate any credential whose plaintext export may have been exposed.

## Encryption and recovery

Official Bitwarden documentation confirms that vault data is encrypted on the client before storage. This includes item names, notes, usernames, passwords, password history, URIs, TOTP seeds, card/identity fields, custom fields, folder names, attachments and Send contents. It uses **AES-256-CBC with HMAC-SHA256**; RSA-OAEP is used for public-key sharing flows. Current documented KDF defaults are **PBKDF2-SHA256 with 600,000 iterations**, or **Argon2id with 32 MiB memory, 6 iterations and 4 parallel threads**.

Administrative data is not vault data. Account email, verification state, optional name, device GUIDs and organization/billing metadata can remain accessible to the service. A database or disk copy therefore protects secret contents through client-side encryption but can still reveal account and operational metadata. Proxy logs can reveal IP addresses, request paths and timing.

Consequences for the homelab:

- Use a long, unique master passphrase and store its recovery copy offline; the server cannot reset a forgotten master password.
- Configure and test MFA recovery codes and a second recovery method before migration.
- Prefer Argon2id after testing unlock performance on the oldest phone and desktop; higher KDF cost affects every client.
- Encrypt off-site backups as well, both for metadata and for server configuration files that may contain secrets.
- Do not describe the whole SQLite/data directory as “end-to-end encrypted”: `config.json`, RSA keys and other operational files have their own sensitivity.

## Clients, MFA and biometrics

Both official Bitwarden self-hosted and Vaultwarden provide a web vault. Official Bitwarden mobile, desktop, browser and CLI clients can be configured to use a self-hosted server URL. The web vault needs HTTPS because browser cryptography requires a secure context.

MFA protects account login; TOTP seeds stored inside vault entries protect **other services**. Keep those concepts separate. Enroll at least two account-recovery factors where supported and test recovery before disabling Keeper.

Biometric support is primarily **unlock**, not initial authentication:

| Platform | Thread/upstream finding |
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
| **Cloudflare Tunnel** | Conditional | Outbound-only connectivity and no router port forwarding, but Cloudflare terminates TLS and becomes an availability/privacy dependency |
| **Direct public reverse proxy** | Not preferred initially | Largest exposure; requires especially strong rate limiting, patching and admin-plane isolation |
| **Cloudflare Access over the entire vault** | Reject for client compatibility | Mobile apps and browser extensions may not handle the Access interstitial before API calls |

If Cloudflare Tunnel is piloted, disable public signup with `SIGNUPS_ALLOWED=false`; keep invitations disabled until needed; disable `/admin` or restrict it to LAN/VPN; use a strong Argon2id-hashed admin token if the panel is enabled; apply rate limits to authentication endpoints; and enforce MFA on every account. Restrict any Access/WAF rule to the admin path, not the whole vault API. Client-side encryption limits plaintext exposure at Cloudflare but does not hide account metadata, IP addresses or traffic patterns.

For the LAN design, reuse the existing `edge` Caddy, Technitium `.internal` DNS and `step-ca` trust chain only after confirming that **all** intended mobile/desktop clients trust the CA. A certificate trusted only on fleet servers is insufficient for phones and personal laptops.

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
3. Verify web, Android/iOS, browser extension and CLI against the self-hosted URL; test online sync and offline cached access.
4. Enroll TOTP plus a hardware-key or recovery-code method; test lost-device recovery.
5. Import a non-production Keeper sample, then the real inventory only after field-level reconciliation; test attachments and sharing separately.
6. Prove biometric **unlock** and separately test any desired passkey/device login flow.
7. Complete an encrypted backup and isolated restore drill before Keeper cutover.
8. Decide remote access explicitly: VPN-first, or a hardened tunnel pilot with `/admin` blocked externally.
9. Document host placement, resource limits, monitoring, update policy, backup ownership and break-glass recovery before requesting an ADR.

## Open questions

- Is the driver replacing Keeper, reducing subscription cost, controlling vault location, or learning? Each changes the product trade-off.
- Which Keeper record types, attachments, TOTP seeds and shared folders actually exist?
- Must the CA root passphrase and break-glass credentials move, or remain in an offline vault?
- Which phones, browsers and desktop packages must be supported, and do they trust `step-ca`?
- Does Vaultwarden’s current web build support every required current Bitwarden client feature, including any desired passkey flow?
- What are the current official self-hosted free limits and license requirements for the exact desired edition?
- Where should the instance run, given existing `pve1`, `pve2`, `lab`, `edge` and NAS commitments?
- Should remote access be VPN-only, or is Internet access without VPN a hard requirement?
- Who owns backup restoration, master-password recovery and MFA recovery when the operator is unavailable?

## References

- [Gemini source thread](https://gemini.google.com/share/cee7e218f1dc6b791ebfbd2278f34725?skid=fe3d967b-9b36-4b2c-8d21-80d76b933a4f)
- [Vaultwarden project and feature list](https://github.com/dani-garcia/vaultwarden)
- [Vaultwarden admin-page guidance](https://github.com/dani-garcia/vaultwarden/wiki/Enabling-admin-page)
- [Vaultwarden reverse-proxy guidance](https://github.com/dani-garcia/vaultwarden/wiki/Proxy-examples)
- [Vaultwarden backup and restore guidance](https://github.com/dani-garcia/vaultwarden/wiki/Backing-up-your-vault)
- [Bitwarden import formats](https://bitwarden.com/help/import-faqs/) and [import procedure](https://bitwarden.com/help/import-data/)
- [Bitwarden encrypted data](https://bitwarden.com/help/vault-data/) and [administrative data](https://bitwarden.com/help/administrative-data/)
- [Bitwarden encryption protocols](https://bitwarden.com/help/what-encryption-is-used/) and [KDF algorithms](https://bitwarden.com/help/kdf-algorithms/)
- [Bitwarden biometric unlock](https://bitwarden.com/help/biometrics/)
- [Bitwarden standard Linux self-hosting](https://bitwarden.com/help/install-on-premise-linux/) and [current pricing](https://bitwarden.com/pricing/)
- Related repo context: [idea 14 — self-hosted secret store](../ideas/14-self-hosted-secret-store.md) · [research 46 — identity and access stack](46-identity-and-access-stack.md) · [idea 10 — internal CA/DNS/proxy](../ideas/10-internal-ca-dns-stack.md) · [idea 20 — 3‑2‑1 backups](../ideas/20-backup-3-2-1-strategy.md)
