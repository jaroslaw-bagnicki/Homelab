# Self-Hosted Password Manager — Official Bitwarden Lite as the Keeper Alternative

**Date:** 2026-12-26
**Status:** Accepted
**Amended:** 2026-12-26 — point 6 (remote access) superseded by operator decision; see the amendment under Decision and [ADR 59](59-bitwarden-lite-implementation.md)
**Tracked in:** [#254](https://github.com/jaroslaw-bagnicki/Homelab/issues/254)

---

## Context

The homelab needs a self-hosted alternative to Keeper Vault with mobile clients and MFA. The evaluation also required the **official vendor backend**, and examined licensing, encryption at rest, web access, remote exposure and biometric/passkey support. Analysis and current upstream references: [research 61](../research/61-bitwarden-self-hosted-password-vault.md).

Bitwarden Lite and Standard were compared. Lite is a single container for personal use and home labs, with a much smaller documented footprint and selectable SQLite/PostgreSQL/MySQL/MariaDB/MSSQL storage. Standard provides a larger multi-container deployment with bundled MSSQL operations. Lite shifts database maintenance, updates and backups to the operator and has no nightly backups. Standard's automatic nightly MSSQL backups apply only to Docker deployments using the bundled MSSQL container while it runs; Helm and external-database deployments require an operator-managed schedule.

This decision covers product and edition only. It does not select the host, database, hostname, licence, remote-access design or migration procedure.

## Decision

**Adopt official Bitwarden as the self-hosted Keeper alternative, using the official Bitwarden backend — never Vaultwarden — and deploy the Bitwarden Lite edition for the personal homelab.**

1. **Official backend is a hard requirement.** Use Bitwarden's own server and clients; do not substitute Vaultwarden or another compatible implementation.
2. **Lite is the selected edition.** Its single-container model and documented personal/home-lab scope fit this deployment. Standard remains the fallback if a later ADR finds a hard requirement that Lite cannot satisfy.
3. **Database and host remain open.** If Lite uses local SQLite, its file lives under `/etc/bitwarden`; an external PostgreSQL, MySQL/MariaDB or MSSQL server is the alternative. Select both in the implementation ADR/runbook after measuring resources and proving backup/restore ownership.
4. **Licensing remains explicit.** Base self-hosting is free; required Premium or organization features need the applicable license file. Installation ID/key and license retrieval have Bitwarden cloud dependencies that must be documented before implementation.
5. **Security gates remain mandatory.** Trusted HTTPS, disabled public registration, restricted admin access, MFA and recovery testing, encrypted backups and an isolated restore drill are required before production credentials are stored.
6. **Remote access starts LAN-only with VPN.** Cloudflare Tunnel is a separate high-trust decision, not an implicit consequence of this ADR; TLS termination exposes authentication material and session credentials even though vault contents remain encrypted.

   > **Amendment 2026-12-26 (operator decision):** point 6 is superseded for this deployment — public access via the existing Cloudflare Tunnel is the accepted remote-access path (M2 of #254), with the authentication trust boundary explicitly accepted. Gates before production credentials: session revocation, captured-token rejection, device deauthorization and credential/key rotation tests; short session/token lifetimes; `/admin` stays LAN-only; whole-vault Cloudflare Access remains rejected. Recorded in [ADR 59](59-bitwarden-lite-implementation.md).
7. **Private migration is out of scope.** No existing-password-manager export, import or cutover procedure belongs in this public repository or this ADR.

## Consequences

- Official vendor server and client lineage is preserved; no unofficial API-compatible backend enters the trust boundary.
- Lite minimizes container count and documented resource requirements and supports local SQLite or an external database.
- The operator assumes database maintenance, update and backup responsibility; Lite has no nightly database backups.
- A restore drill and explicit SQLite-versus-external-database choice become implementation blockers.
- Installation, paid licensing and some organization functions retain Bitwarden cloud dependencies.
- Standard's larger footprint and bundled MSSQL lifecycle are not adopted unless a later requirement justifies revisiting this decision.
- Host, database, licence, exposure and migration remain unresolved rather than being implied by this product decision.

### Alternatives Considered

- **Vaultwarden** — rejected by operator direction: the requirement is the official Bitwarden backend, not an unofficial compatible implementation.
- **Bitwarden Standard** — not selected: its larger multi-container/MSSQL footprint is unnecessary for the chosen personal-homelab deployment. Reconsider only through a later ADR if Lite cannot meet a hard requirement.
- **Keep Keeper Vault** — rejected: the decided direction is a self-hosted alternative.
- **Other password managers** — not selected: the operator chose official Bitwarden.

## References

- [Research 61 — self-hosted Bitwarden password vault](../research/61-bitwarden-self-hosted-password-vault.md)
- [Issue #254 — Self-host Bitwarden password manager](https://github.com/jaroslaw-bagnicki/Homelab/issues/254)
- [Bitwarden Lite deployment](https://bitwarden.com/help/install-and-deploy-lite/)
- [Bitwarden Standard Linux deployment](https://bitwarden.com/help/install-on-premise-linux/)
- [Bitwarden self-hosted licensing](https://bitwarden.com/help/licensing-on-premise/)
- [Bitwarden backup guidance](https://bitwarden.com/help/backup-on-premise/) — bundled-MSSQL Docker backups versus operator-managed Helm/external-database schedules
- [Bitwarden 2026.11.0 release notes](https://bitwarden.com/help/releasenotes/#2026-11-0) — progressive encryption rollout and future existing-account migration
- [Idea 14 — separate machine-secret store evaluation](../ideas/14-self-hosted-secret-store.md)
