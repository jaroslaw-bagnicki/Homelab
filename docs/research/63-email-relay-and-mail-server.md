# 63 — Email for the Homelab: Outbound Relay and a Self-Hosted Mail Server

**Sources**: web research read 2026-12-26 (provider pages, docs, comparisons — URLs inline and in
References; free-tier figures change often, re-verify at implementation time) ·
[issue #218](https://github.com/jaroslaw-bagnicki/Homelab/issues/218) + its comments ·
[runbook 60](../runbooks/60-deploy-bitwarden.md) §7 · ADRs 57, 27, 34, 36, 24, 37.

**Scope**: email for the homelab on two tracks — (1) the low-volume **outbound relay** that
[issue #218](https://github.com/jaroslaw-bagnicki/Homelab/issues/218) is blocked on (patch-event
mail from the six patched hosts, plus Bitwarden verification mail), and (2) a **whole self-hosted
mail server** as a workstream in its own right — then how the tracks relate and in what order to do
them. Account creation, real addresses and credentials are operator work and deliberately excluded;
all addresses here are placeholders.

> **Decision authority:** none drafted — per operator direction (2026-12-26) this session is
> **research only**; no ADR was authored. The recommendations and the operator input recorded below
> are input for the operator's decision, not a decision record.

**Status**: 📝 Research only (no ADR drafted, per operator direction 2026-12-26). **Operator input
2026-12-26 recorded below**: Brevo selected for a POC, Gmail excluded, sender/recipient topology
set. The operator decides what, if anything, becomes a decision record later.

---

## Decision summary

| Question | Research assessment |
|---|---|
| Track 1 — solve now? | **Yes.** An external transactional SMTP relay with credentials in AKV unblocks #218 and Bitwarden M2 with zero new always-on infrastructure |
| Track 1 — recommended option | **Brevo free tier — selected by the operator for a POC (2026-12-26)**; the owner's Gmail is excluded by the operator. Amazon SES (eu-west-1) remains the documented scale-up alternative; Microsoft 365 basic auth excluded (default-disabled rollout begins end of Jan 2027, final removal H2 2027 TBD) |
| Track 2 — viable on this homelab? | **LAN-only: yes** (learning workstream, local delivery + IMAP on `.internal`). **Internet-facing direct delivery: no** — no public IP after the cloudlab retirement, no public SMTP ingress via the Cloudflare Tunnel (see deployment modes), residential :25 blocked + Spamhaus PBL |
| Can one server serve both tracks? | **Yes, but only as a smart-host client** of the external relay — it cannot replace the relay for internet delivery on this connection |
| Sequencing | **Track 1 now** (decision needed now); **Track 2 later** as a separate workstream with its own issue + ADR; the external relay stays in the path either way |

## Context

Three live demands meet one gap — no outbound mail path exists anywhere in the fleet:

1. **[Issue #218](https://github.com/jaroslaw-bagnicki/Homelab/issues/218)** (open, blocked on owner
   input): msmtp + msmtp-mta on the six patched hosts (`lab`, `edge`, `pve1`, `pve2`, `vtstack`,
   `ca`), `/etc/msmtprc` rendered from vars, the SMTP password fetched from AKV
   (`homelab-bysxdb-kv`) via the `azure.azcollection.azure_keyvault_secret` lookup the `fluentbit`
   role already uses, UU `Mail` + `MailReport "on-change"`, **disabled by default until the vars
   exist**. Blocked on exactly: the relay choice, the KV secret, the sender/recipient addresses.
   (Note: the issue body cites "ADR 55" for the patching policy — renumbered to
   [ADR 57](../decisions/57-os-patching-policy.md) while in review, per the issue's own comment.)
2. **Bitwarden Lite M2** ([runbook 60](../runbooks/60-deploy-bitwarden.md) §7): the instance on
   `pwdman` shows a "verify your email" banner; `globalSettings__mail__smtp__*` configuration is
   deferred to M2 and needs the same relay.
3. **ADR 27** defers alarm delivery; patch-event mail is the first push channel to a human.

Constraints that shape both tracks: the **cloudlab VPS is retired** (termination 2026-12-16) — there
is **no public IP and no VPS**; the only public plane is a single **Cloudflare Tunnel** name on
`edge`, and the tunnel's public ingress is HTTP/HTTPS only (its arbitrary-TCP mode requires an
Access-authenticated `cloudflared` client on every connecting machine, which no MTA can run);
`edge` is a Wyse 3040 whose 8 GB eMMC must stay
write-light ([ADR 24](../decisions/24-edge-ingress-appliance.md)); `pve2` has **8 GB RAM total**,
already carrying `auth` (3 GiB) + `pwdman` (1 GiB); the LAN namespace is `.internal`
([ADR 37](../decisions/37-lan-name-space-internal.md)) and LAN services are TLS-only
([ADR 34](../decisions/34-lan-tls-only.md)).

**Volume estimate** (drives every free-tier comparison below): 6 hosts × UU on-change mails (only
runs that actually install something — order of 1–4 mails/week fleet-wide) + Bitwarden verification
(one-off per account + occasional invites) + acceptance test mails → **tens of mails per month,
peaks well under 100/day**.

---

## Track 1 — outbound relay options (the decision #218 is blocked on)

### A. Mailbox-provider SMTP with an app password

| Option | App password in 2026 | Sending limit | Automated-mail ToS | Verdict |
|---|---|---|---|---|
| **Gmail consumer** (`smtp.gmail.com:587/465`) | Yes | ~500 recipients/day (Workspace: 2,000/day; SMTP-relay service 10,000/day) | **Prohibited** — Gmail Program Policies (updated Oct 2026) bar automated/bulk sending from consumer accounts; flag/suspension risk | Fallback only — ToS-grey, but zero signup if the owner already has the account |
| **Microsoft 365** (`smtp.office365.com:587`) | **Basic auth default-disabled rollout begins end of Jan 2027** for existing tenants (gradual rollout; self-service exemptions for up to 50 mailboxes to 31 Mar 2027); OAuth-only ahead (final removal date TBD, expected H2 2027) | — | — | **Excluded** — password auth is being retired; msmtp ≥ 1.8.24 supports XOAUTH2/OAUTHBEARER but token-refresh machinery does not fit an msmtprc-rendered-from-vars pattern |
| **Outlook.com consumer** | App passwords exist | Low daily limits (not verified in this research) | Grey (consumer) | Unverified — treat as fallback only |
| **iCloud Mail** (`smtp.mail.me.com:587`) | App-specific password | ~1,000 messages/day | Grey (consumer) | Viable fallback if the owner is an iCloud user |
| **Owner's domain provider** | Varies by provider | Varies | Varies | Verify per provider — often no app passwords and low limits |

### B. Transactional email services with SMTP credentials

| Service | Free tier 2026 | Sender verification | SMTP submission | Cost at homelab volume | EU data residency |
|---|---|---|---|---|---|
| **Brevo** (FR) | **300 emails/day (~9,000/mo), no time limit, no credit card** | Single-sender verification suffices; domain auth (DKIM + SPF + Brevo-code) recommended — without it the From domain is rewritten to `@brevosend.com` | `smtp-relay.brevo.com:587`, SMTP key as password | **€0** (paid from €7/mo / 5,000) | **Yes — FR/DE data centers**; free plan carries Brevo branding |
| **Amazon SES** | Sandbox: 200/day, 1/sec, verified recipients only; **production access request** (24–96 h) after domain verification | Domain identity + Easy DKIM CNAMEs required | `email-smtp.eu-west-1.amazonaws.com:587`, dedicated SMTP credentials | **~$0** — $0.10/1,000 à la carte (new accounts default to $0.16 Essentials, switchable) | **Yes — eu-west-1 / eu-central-1** |
| **SendGrid** (Twilio) | **No permanent free tier** — 60-day trial, 100/day | Domain or single sender | `smtp.sendgrid.net:587` | $19.95/mo Essentials (50k) | Only on Pro/Premier/Custom with EU subuser + dedicated EU IP |
| **Mailgun** | 100/day free (generous tier gutted late 2023) | Domain verification | `smtp.eu.mailgun.org:587` (EU region selectable per domain) | $0 within 100/day; $15/mo Basic | Yes — EU region for message data (account data global) |
| **Resend** | 3,000/mo, **hard cap 100/day** | Domain DKIM | SMTP + API | $0 within cap; $20/mo Pro | **No — all data stored in the US** |
| **Postmark** | No free production tier (dev plan 100/mo, testing only) | Domain DKIM | SMTP | $15/mo Basic (10k) | **No — US data centers only** |
| **Mailchimp Transactional** (Mandrill) | No free tier | Domain | SMTP | $20 per block of 25,000/mo **and requires a paid Mailchimp marketing plan** | US |
| **Migadu** (CH, servers in FR) — honorable mention | No free tier; Micro $19/yr (20 outbound/day), Standard from $9.75/mo (500/day) | Domain | `smtp.migadu.com:465/587` | $19/yr Micro | Yes — FR; also sells **real mailboxes** (flat-rate per account, not per mailbox) — a Track-1 + mailbox hybrid without self-hosting |

### Evaluation against the criteria

| Criterion | Brevo | SES eu-west-1 | Gmail app pw | Mailgun | Migadu |
|---|---|---|---|---|---|
| Fit with #218's msmtp pattern (plain submission 587/465 + user/pass auth) | ✅ SMTP key as password | ✅ SMTP credentials | ✅ app password | ✅ | ✅ |
| Fit with Bitwarden `globalSettings__mail__smtp__*` (host/port/ssl/username/password/startTls) | ✅ | ✅ | ✅ | ✅ | ✅ |
| AKV secret storage (one secret, rendered 0600, never committed) | ✅ | ✅ | ✅ | ✅ | ✅ |
| Free-tier volume vs homelab scale (tens/mo) | ✅ 300/day | ✅ 200/day sandbox → production | ✅ 500/day | ⚠️ 100/day | ⚠️ 20/day (Micro) |
| Deliverability to the owner's real mailbox | ✅ good (shared IPs; better with domain auth) | ✅ excellent | ✅ excellent | ✅ good | ✅ good |
| Privacy of mail content (patch lists + hostnames, account addresses transit the provider) | EU residency FR/DE | EU region selectable | US (Google) | EU message data | FR |
| Setup + maintenance effort | **Low** — account + sender verification; DNS optional | **High** — AWS account, domain verify, production-access review | **Lowest** — existing account | Medium | Low–medium |
| ADR 34 consistency | ✅ submission leg is TLS (587 STARTTLS / 465); the relay itself is off-LAN, outside ADR 34's scope | ✅ | ✅ | ✅ | ✅ |

### Track 1 recommendation — operator decision recorded 2026-12-26

**Operator input (2026-12-26):** **Brevo free tier selected for a POC**; the owner's Gmail account is
**excluded** (no app-password relay through a personal mailbox). Amazon SES (eu-west-1) remains the
documented scale-up alternative if the POC ever outgrows the free tier.

**Addressing topology (operator input 2026-12-26; sanitized here — the repo is public):**

| | Now (Track 1, via Brevo) | If Track 2 (self-hosted mail server) lands |
|---|---|---|
| **From** | `notification@example.com` — placeholder for the operator's real domain (not committed, see note below) | `notification@homelab.cloud5.ovh` |
| **To** | the owner's internet mailbox (`owner@example.com` placeholder) | a local mailbox on the server: `jarek@homelab.cloud5.ovh` or `admin@homelab.cloud5.ovh` |

**Practical consequence for the Brevo POC:** sending as `notification@<owner-domain>` requires
either **single-sender verification** (Brevo emails a verification link to that address — it must
exist as a readable mailbox) or **domain authentication** (DKIM + SPF + Brevo-code DNS records at
the domain's DNS provider — then any address on the domain works without a mailbox). Since
`notification@` is unlikely to be a real mailbox, **domain authentication is the expected path** —
that is the one piece of DNS work the POC needs.

**One relay identity serves both consumers**: shared vars (relay host/port, sender, recipient) +
one AKV secret (proposed name `smtp-relay-password` in `homelab-bysxdb-kv`) feed both #218's
`/etc/msmtprc` and Bitwarden's `settings.env` (`globalSettings__mail__smtp__*`; `ssl=false` +
`startTls=true` for 587, `ssl=true` for 465).

**Sanitization note:** per AGENTS.md the repo is public and real personal domains are not committed
— the real From/To addresses on the owner's domain stay out of git (at implementation they live in
AKV or a git-ignored vars file). `cloud5.ovh` addresses are already public throughout this repo and
can be committed.

---

## Track 2 — a whole self-hosted mail server (first-class track)

### Components — integrated suite vs hand-rolled

| Stack | Components | RAM (2026 sources) | Web UI | Maturity | Fit for this homelab |
|---|---|---|---|---|---|
| **Hand-rolled** | Postfix (MTA) + Dovecot (IMAP/POP3, LDA) + Rspamd (+ ClamAV) + Roundcube/Snappymail | 1–2 GB | Roundcube, separate | All mature | Maximum learning value, maximum effort — every piece its own role |
| **Mailcow** | Postfix + Dovecot + Rspamd + ClamAV + SOGo + admin UI, Docker | **6 GB + 1 GB swap default** | Yes | High | **Rejected on footprint** — pve2 has 8 GB total, already carrying `auth` (3 GiB) + `pwdman` (1 GiB) |
| **Mail-in-a-Box** | Opinionated all-in-one, single-command Ubuntu install | 512 MB–1 GB | Yes | High | Conflicts with fleet architecture — takes over the whole host **including DNS** (Technitium lives on `edge`); not the LXC+Docker pattern |
| **Stalwart** | Single Rust binary: SMTP + IMAP + JMAP + POP3 + CalDAV + CardDAV; **v1.2 (Nov 2026) adds Exchange protocols** (MAPI/HTTP, EWS, ActiveSync, Autodiscover) | ~1 GB | Yes | v1.0 Oct 2026 → v1.2 Nov 2026 — young, fast-moving | Lightweight candidate; **classic Outlook for Windows connects via MAPI/HTTP** (new Outlook for Windows not supported); Outlook for Mac / Apple Mail via EWS; can import from / relay via Microsoft 365 (OAuth2); watch maturity |
| **iRedMail** | Postfix + Dovecot +…, bare-metal/VM, LDAP/MySQL backends | 2–4 GB | Yes | High | Heavier, enterprise-shaped |
| **docker-mailserver** | Postfix + Dovecot (+ optional Rspamd), file-based config, Docker | 512 MB–2 GB | No (Roundcube separate) | High | **Best fit with the fleet's LXC+Docker + Ansible pattern** |

**Stalwart ↔ Outlook / Exchange (verified 2026-12-26):** since **v1.2 (Nov 2026)** Stalwart speaks
Exchange protocols (MAPI over HTTP, EWS, ActiveSync, Autodiscover). Per upstream docs this path
works for **classic Outlook for Windows** (2016+, MAPI/HTTP) and **Outlook for Mac / Apple Mail**
(EWS) — the **new Outlook for Windows does not support it** (no on-prem Exchange accounts, untested
with Stalwart); plain IMAP/POP3/SMTP work for any client. Stalwart can additionally import mailboxes
from Exchange Online (Microsoft Graph) and relay outbound through Microsoft 365 over OAuth2.
Caveats for this homelab: reaching the server from outside the LAN still needs a VPN
(WireGuard/Tailscale) — the Tunnel offers no public mail-protocol ingress (see deployment modes
below) — and internet *delivery* still smart-hosts via the Track-1 relay.

### DNS and identity — what each mode needs

| Record | LAN-only mode | Internet-facing mode | What breaks without it |
|---|---|---|---|
| **MX** | Not needed (no internet inbound) | Required — public MX to a host reachable on :25 | No inbound internet mail |
| **SPF** | Optional | Required | Receivers spam-folder or reject |
| **DKIM** | Optional | Required (signing key + DNS record) | DMARC alignment fails |
| **DMARC** | Optional | Required policy record | No alignment enforcement; Gmail/Yahoo sender rules unmet |
| **PTR/rDNS** | Not needed | Required — must match the sending IP, controlled by the IP owner | Most receivers reject; under CGNAT a residential IP cannot get a matching PTR |

### Deployment modes — honest trade-offs

**LAN-only** (local domains like `homelab.internal`, no internet mail):

- **Works:** local delivery, IMAP/POP3 (Dovecot), webmail via the edge Caddy with a step-ca leaf
  (the ADR 34 pattern), aliases, filtering, DKIM signing as a lab exercise.
- **Doesn't work:** delivery to internet mailboxes — without public MX/PTR/SPF/DKIM and sender
  reputation, internet receivers reject or junk the mail. Outbound to the internet must
  **smart-host through the Track-1 relay**.
- **Open-relay risk:** real and must be closed by configuration — relay restrictions
  (`permit_mynetworks` for fleet hosts + `permit_sasl_authenticated`), authenticated submission on
  587 only, no unauthenticated relaying. A misconfigured LAN mail server is an open relay on the
  LAN; a misconfigured internet-facing one is an open relay on the internet.
- **ADR 34 fit:** clean — all listeners TLS via step-ca leaves; submission authenticated.

**Internet-facing** (public MX, inbound :25) — **verdict for THIS homelab: not viable**:

- **No public IP.** The cloudlab VPS was terminated 2026-12-16; the only public plane is a
  Cloudflare Tunnel name on `edge`.
- **Cloudflare Tunnel offers no public SMTP ingress.** Public listeners are HTTP/HTTPS only — not
  :25/:587/:465 or IMAP. Arbitrary TCP exists only as `cloudflared access tcp`, an
  Access-authenticated client-side proxy (browser SSO login on each connecting machine) that no
  ordinary MTA can run, so it cannot serve as a public MX; Cloudflare Spectrum (arbitrary TCP
  ingress) is Enterprise-only.
- **Residential connection reality (2026):** ISPs block outbound :25 (Orange Poland blocks it on
  residential connections — community-reported, verify with the ISP); CGNAT removes PTR control;
  residential ranges sit on the **Spamhaus PBL**, so direct delivery from a home connection is
  effectively impossible in 2026. The standard workaround is exactly the smarthost relay of Track 1.
- **Burden:** blocklist monitoring, reputation warm-up, and deliverability firefighting become the
  job — on a home connection, against a home IP's reputation.
- **Reopens only with** a business static IP + PTR control + unblocked :25, or a cheap VPS used
  purely as MX/smart-host — a different workstream with its own cost and trust questions.

### Security

- **Open-relay prevention:** relay restrictions + SASL-authenticated submission; fleet hosts in
  `mynetworks`, everything else auth-only; UFW/DOCKER-USER origin rules per the fleet pattern.
- **Authentication for submission:** Dovecot SASL on 587; fleet services (msmtp, Bitwarden)
  authenticate with credentials from AKV.
- **Spam handling:** Rspamd (SPF/DKIM/DMARC checks, Bayesian) — on LAN-only mode mostly learning
  value, since no internet inbound exists; ClamAV optional.
- **TLS:** IMAP 993 and submission 587 with step-ca leaves ([ADR 34](../decisions/34-lan-tls-only.md));
  webmail HTTPS via the edge Caddy.

### Operations

- **Backup:** mail stores (Maildir) join the restic 3-2-1 pattern ([ADR 49](../decisions/49-backup-3-2-1-strategy.md),
  [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md)) → `nas` + encrypted B2.
- **Updates:** suite/image updates via the workload pattern; Rspamd rule updates.
- **Monitoring fit:** Netdata child ([ADR 27](../decisions/27-monitoring-strategy.md)) + Fluent Bit →
  VictoriaLogs ([ADR 36](../decisions/36-log-collector-fluentbit.md)) — Postfix/Dovecot log through
  journald like any fleet unit.
- **Footprint vs pve2 budget:** pve2 has 8 GB RAM total with `auth` (3 GiB) + `pwdman` (1 GiB)
  already placed; a lean **docker-mailserver or Stalwart LXC at 1–2 GiB fits**, Mailcow (6 GB) does
  not. `pve1` is the alternative host. Storage is fine at homelab scale (pve2 local-lvm ~57 GB thin).
- **eMMC wear on edge: rejected.** A mail server is write-heavy by nature (queue + mail stores);
  `edge`'s 8 GB soldered eMMC must stay write-light ([ADR 24](../decisions/24-edge-ingress-appliance.md)).
  Host on `pve1`/`pve2`, never `edge`.

### Experimentation value

Real and significant — this is a homelab: aliases and virtual domains, sieve filtering, DKIM key
management and DMARC report analysis, mailing lists, JMAP (Stalwart), spam-filter tuning against
real samples, an IMAP client matrix. A **LAN-only** server is a safe sandbox: nothing
internet-facing is at stake, and the blast radius of a misconfiguration stops at the LAN.

### Integration — can this server also serve Track 1?

**Yes, but only as a smart-host client of the external relay.** The server can be the submission
target for #218's msmtp and Bitwarden's SMTP settings (`mail.internal:587`, auth), but to reach the
owner's internet mailbox it must relay outbound through the Track-1 provider — direct delivery is
impossible on this connection (above). The external relay therefore **stays in the path either
way**; the mail server adds local mailboxes, IMAP, webmail and filtering on top. The recipient
topology decides how much that is worth:

| Recipient topology | External relay still needed? | Trade-off |
|---|---|---|
| **Owner's internet mailbox** (`owner@example.com`) | **Yes** — server smart-hosts through it (or msmtp/Bitwarden use it directly) | Simplest Track 1; mail server adds learning + local services mail only |
| **Local mailbox on the server** (`owner@homelab.internal`, read via IMAP/webmail) | Only if internet delivery is wanted at all — local-to-local delivery needs no relay | Self-contained, no third party sees mail content; but the owner must actually read the local mailbox, and Bitwarden verification links must be clickable from there |

---

## Track 3 — how the tracks relate: recommendation and sequencing

**Can one self-hosted mail server serve both tracks?** Yes — as the submission target that
smart-hosts outbound through the external relay. It cannot *replace* the relay for internet
delivery on this connection, so it does not remove the Track-1 decision; it builds on it.

**Recommendation:**

- **Track 1 — decide NOW.** Pick the external relay (Brevo primary, SES alternative), the sender
  identity, the recipient, and the KV secret name. This unblocks #218 and Bitwarden M2
  independently of any mail-server work, with zero new always-on infrastructure — exactly the
  shape #218 prescribes (disabled by default until the vars exist).
- **Track 2 — separate LATER workstream.** A LAN-only mail server (docker-mailserver or Stalwart on
  `pve1`/`pve2`, 1–2 GiB) is a legitimate learning workstream with its own issue + ADR; internet-facing
  mode is rejected on the current edge/public-IP situation. If it lands, it consumes the same
  external relay as smart-host.

| Decision | When | Owner input needed |
|---|---|---|
| Relay provider + sender identity + recipient + KV secret name | **NOW** — blocks #218 | Provider choice; sender address (single sender vs own domain); recipient address; secret name in `homelab-bysxdb-kv` |
| Bitwarden M2 SMTP wiring (`globalSettings__mail__smtp__*`) | With M2 | Same vars as above |
| Self-hosted mail server go/no-go, suite, host, recipient topology | **LATER** — separate workstream | Go/no-go; docker-mailserver vs Stalwart vs hand-rolled; placement; local vs internet mailbox |
| Internet-facing mail (public MX, inbound :25) | **Not on the current connection** | Only with a business static IP + PTR control, or a VPS smart-host — new workstream |

---

## Open questions

**Resolved by operator input 2026-12-26:**

1. **Relay choice** — Brevo free tier, as a POC. The owner's Gmail is excluded.
2. **Sender identity** — `notification@` on the owner's domain now (Brevo domain authentication
   expected, see above); `notification@homelab.cloud5.ovh` if Track 2 lands.
3. **Recipient topology** — the owner's internet mailbox now; a local mailbox (`jarek@` /
   `admin@homelab.cloud5.ovh`) if Track 2 lands.

**Still open:**

4. **KV secret name** in `homelab-bysxdb-kv` — proposed default `smtp-relay-password`; confirm or
   rename at implementation.
5. **Public IP situation** — operator confirmed 2026-12-26: no external/public IP is available and
   its absence is a serious blocker for internet-facing mail (the operator had asked not to restrict
   a mail server to internal-only; the network path is what prevents it). Internet-facing mode stays
   rejected unless a static IP + PTR control (business internet) or a small VPS is acquired — the
   VPS route remains the open option if real internet mail is ever wanted.
6. **Track 2 go/no-go** and suite choice — separate future ADR, not blocked on Track 1. Note: the
   operator's Track-2 addressing (`@homelab.cloud5.ovh`) implies DNS for that name — for pure
   LAN-local delivery Technitium split-horizon can resolve it internally; public MX is only needed
   if internet delivery is ever wanted.

---

## References

- [Issue #218](https://github.com/jaroslaw-bagnicki/Homelab/issues/218) (patch-event mail, blocked on relay choice) · [#215](https://github.com/jaroslaw-bagnicki/Homelab/issues/215) · [#254](https://github.com/jaroslaw-bagnicki/Homelab/issues/254) (Bitwarden milestones)
- [Runbook 60](../runbooks/60-deploy-bitwarden.md) §7 (Bitwarden SMTP deferred to M2) · [research 61](61-bitwarden-self-hosted-password-vault.md)
- [ADR 57](../decisions/57-os-patching-policy.md) (os-patching-policy; issue #218's "ADR 55" was renumbered) · [ADR 27](../decisions/27-monitoring-strategy.md) · [ADR 34](../decisions/34-lan-tls-only.md) · [ADR 36](../decisions/36-log-collector-fluentbit.md) (KV-lookup pattern) · [ADR 24](../decisions/24-edge-ingress-appliance.md) (edge eMMC) · [ADR 37](../decisions/37-lan-name-space-internal.md) · [ADR 49](../decisions/49-backup-3-2-1-strategy.md) · [ADR 50](../decisions/50-backblaze-b2-offsite-backup.md)

**Web sources (read 2026-12-26):**

- Gmail limits: [tomba.io/blog/gmail-smtp-setup](https://tomba.io/blog/gmail-smtp-setup) · Gmail Program Policies: [support.google.com/mail/answer/16734397](https://support.google.com/mail/answer/16734397)
- Microsoft 365 SMTP AUTH basic-auth retirement (updated timeline): [techcommunity.microsoft.com …/4489835](https://techcommunity.microsoft.com/blog/Exchange/updated-exchange-online-smtp-auth-basic-authentication-deprecation-timeline/4489835) · […/4114750](https://techcommunity.microsoft.com/blog/exchange/exchange-online-to-retire-basic-auth-for-client-submission-smtp-auth/4114750)
- iCloud Mail SMTP: [emailchaser.com/smtp-settings/icloud](https://www.emailchaser.com/smtp-settings/icloud)
- Brevo: [brevo.com/products/transactional-email](https://www.brevo.com/products/transactional-email/) · [smtpcompared.com/reviews/brevo](https://smtpcompared.com/reviews/brevo/) · [captaindns.com Brevo DKIM guide](https://www.captaindns.com/en/blog/brevo-transactional-email-technical-guide)
- SendGrid: [twilio.com email-api pricing](https://www.twilio.com/en-us/products/email-api/pricing) · [SendGrid EU data residency](https://www.twilio.com/docs/sendgrid/data-residency)
- Amazon SES: [aws.amazon.com/ses/pricing](https://aws.amazon.com/ses/pricing/) · [SES production access](https://docs.aws.amazon.com/ses/latest/dg/request-production-access.html)
- Resend: [resend.com/pricing](https://resend.com/pricing) · Postmark: [postmarkapp.com/support/article/1107](https://postmarkapp.com/support/article/1107-how-does-monthly-pricing-work) · Mailgun regions: [mailgun.com/about/regions](https://www.mailgun.com/about/regions/) · Mailchimp Transactional: [mailchimp.com/pricing/transactional-email](https://mailchimp.com/pricing/transactional-email/)
- Migadu: [hostprodigy.com/host/migadu](https://www.hostprodigy.com/host/migadu/) · [europeanstack.io Migadu review](https://www.europeanstack.io/en/products/migadu)
- msmtp OAuth2 support: [marlam.de/msmtp/news](https://marlam.de/msmtp/news/) · Bitwarden SMTP settings: [bitwarden.com/help/smtp-configurations](https://bitwarden.com/help/smtp-configurations/)
- Suite comparison: [opensourcegroups.com best open-source email servers](https://www.opensourcegroups.com/open-source-email/best-open-source-email-servers.php) · [ahasend.com 2026 comparison](https://ahasend.com/blog/choosing-self-hosted-mail-server-2026-ten-complete-servers-compared) · [thewebisfree.com Mail-in-a-Box vs Mailcow vs Stalwart](https://www.thewebisfree.com/mail-in-a-box-vs-mailcow-vs-stalwart/)
- Stalwart ↔ Outlook/Exchange: [stalw.art/docs/email/exchange/outlook](https://stalw.art/docs/email/exchange/outlook/) · [stalw.art Exchange replacement blog](https://stalw.art/blog/microsoft-exchange-replacement/) · [stalw.art Microsoft 365 migration](https://stalw.art/docs/migration/sources/microsoft-365/)
- Residential deliverability: [spamhaus.org PBL](https://www.spamhaus.org/blocklists/policy-blocklist/) · [dev.to deliverability checklist 2026](https://dev.to/paulogier/self-hosting-email-in-2026-the-deliverability-checklist-nobody-warns-you-about-5g48) · [vkttech.com home SMTP relay guide](https://vkttech.com/how-to-run-an-smtp-relay-home-server-in-2026/)
- Cloudflare Tunnel vs SMTP: [community.cloudflare.com thread 371224](https://community.cloudflare.com/t/using-cloudflared-to-route-mail-traffic-ports-25-587-993/371224) · [Cloudflare arbitrary TCP via Access (client-side cloudflared)](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/non-http/cloudflared-authentication/arbitrary-tcp/) · Orange PL :25 block (community-reported): [lowendtalk.com discussion 194827](https://lowendtalk.com/discussion/194827/looking-for-static-residential-proxy-with-port-25-open)
