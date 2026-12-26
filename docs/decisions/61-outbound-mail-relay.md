# Outbound Mail Relay — External Transactional SMTP for Fleet and Workload Mail; Self-Hosted Mail Server a Separate Later Workstream

**Date:** 2026-12-26  
**Status:** Proposed

> Analysis and sources: [research 63](../research/63-email-relay-and-mail-server.md). Operator input
> of 2026-12-26 is recorded in the Decision below; this ADR stays **Proposed** until the operator
> accepts it.

---

## Context

[Issue #218](https://github.com/jaroslaw-bagnicki/Homelab/issues/218) — patch-event mail from the
six patched hosts via msmtp + msmtp-mta, password from AKV, UU `MailReport "on-change"`, disabled by
default until vars exist — is blocked on exactly one architectural input: the outbound relay. The
same relay must serve Bitwarden Lite's `globalSettings__mail__smtp__*` (deferred to M2, runbook 60 §7).
The fleet has no public IP (cloudlab retired 2026-12-16), its only public plane is a Cloudflare
Tunnel that cannot carry SMTP, and the residential connection blocks outbound :25 with its ranges on
the Spamhaus PBL — so direct internet delivery from any self-hosted server is not viable here
(research 63 §Track 2).

## Decision

1. **Outbound mail goes through an external transactional SMTP relay** with plain submission
   (587 STARTTLS / 465) and username/password auth — the exact shape #218's msmtp pattern and
   Bitwarden's SMTP settings both accept. Credentials live in AKV (`homelab-bysxdb-kv`) and are
   rendered to root-only config at deploy time; never committed.
2. **One relay identity serves both consumers** — shared vars (relay host/port, sender, recipient)
   plus one AKV secret feed both `/etc/msmtprc` on the six patched hosts and Bitwarden's
   `settings.env`.
3. **Provider: Brevo free tier, selected by the operator for a POC (2026-12-26)**; the owner's
   Gmail account is excluded. Amazon SES (eu-west-1) remains the documented scale-up alternative.
   Microsoft 365 basic auth is excluded (disabled by default end of Dec 2026); SendGrid/Postmark/
   Mailchimp have no free tier; Resend/Mailgun free caps are 100/day.
4. **Addressing (operator input 2026-12-26, sanitized in this public repo):** From
   `notification@<owner-domain>` now (real domain held by the operator, not committed per the
   AGENTS.md sanitization rule) → `notification@homelab.cloud5.ovh` if Track 2 lands; To the owner's
   internet mailbox now → a local mailbox (`jarek@` / `admin@homelab.cloud5.ovh`) if Track 2 lands.
   The Brevo POC therefore needs **domain authentication** (DKIM + SPF + Brevo-code DNS records) for
   the owner's domain — the expected path for a `notification@` address that is not a real mailbox —
   or single-sender verification if that mailbox exists and is readable.
5. **A whole self-hosted mail server is NOT part of this decision.** It is deferred to a separate
   future workstream (own issue + ADR), **LAN-only mode** (local delivery + IMAP); internet-facing
   direct delivery is rejected on the current edge/public-IP situation. If it lands, it smart-hosts
   outbound through the same external relay — the relay stays in the path either way.
6. **Disabled by default until the vars exist** — the #218 convergence pattern is preserved.

## Consequences

- #218 and Bitwarden M2 are unblocked pending the remaining owner inputs: the KV secret name
  (proposed default `smtp-relay-password`) and the Brevo account + domain-authentication DNS records.
- Mail content (patch lists, hostnames, account addresses) transits Brevo (EU data residency, FR/DE).
- No new always-on infrastructure for Track 1 — msmtp is relay-only, no local queue (edge eMMC stays
  write-light).
- A future LAN-only mail server adds local mailboxes/IMAP/webmail but does not remove the external
  relay dependency for internet delivery.
- Free-tier figures change often — re-verify Brevo's limits at implementation time.

### Alternatives Considered

- **Mailbox-provider app password as primary (Gmail)** — rejected by the operator (2026-12-26) and on
  consumer-ToS grounds: automated sending from a personal mailbox is prohibited.
- **Microsoft 365 / Outlook SMTP** — rejected: basic auth disabled by default end of Dec 2026;
  OAuth token refresh does not fit the msmtprc-from-vars pattern.
- **Self-hosted mail server now as the Track-1 answer** — rejected: it cannot deliver to internet
  mailboxes on this connection without a smart-host anyway, so it would add a workstream before
  unblocking #218.
- **SendGrid / Postmark / Mailchimp Transactional / Resend / Mailgun free tiers** — rejected on 2026
  terms: no free tier, or 100/day caps, or US-only data residency.
- **Internet-facing self-hosted mail (public MX, inbound :25)** — rejected for this homelab: no
  public IP after the cloudlab retirement, Cloudflare Tunnel cannot carry :25, residential :25
  blocked + Spamhaus PBL.

---

## References

- [Research 63](../research/63-email-relay-and-mail-server.md) — the full analysis, option tables and sources
- [Issue #218](https://github.com/jaroslaw-bagnicki/Homelab/issues/218) · [runbook 60 §7](../runbooks/60-deploy-bitwarden.md)
- [ADR 57](57-os-patching-policy.md) · [ADR 34](34-lan-tls-only.md) · [ADR 36](36-log-collector-fluentbit.md) · [ADR 24](24-edge-ingress-appliance.md)
