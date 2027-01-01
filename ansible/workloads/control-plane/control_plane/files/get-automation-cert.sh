#!/usr/bin/env bash
# ⚠ AUTHORED, NOT EXECUTED (runbook 63 §3, ⏸ status). Verify every step command
# against the live CA at execution — smallstep docs are the authority for the exact
# `step ca token` / `step ssh certificate` flag set for a JWK provisioner.
#
# Mints a short-lived `automation`-principal SSH certificate on the `control` guest
# using the per-node JWK provisioner (ADR 63 decision 3): the private JWK never
# leaves this guest, no password file, no AKV/Vault read. JWK provisioners cannot
# RENEW SSH certificates (smallstep docs) — this wrapper re-issues before expiry;
# the systemd timer (control-automation-cert.timer) drives it.
#
# Custody: the JWK private key lives at /etc/control-plane/automation.jwk (0600 root)
# by default until a TPM-backed signer consumable by `step ca token` is proven —
# the ruling is recorded in #281 at runbook 63 §3 execution (ADR 63 custody gate).
set -euo pipefail

PROVISIONER="${1:-control-node}"     # ⚠ must match the step_ca declarative entry (pinned at execution)
PRINCIPAL="automation"               # shared principal, mapped to fleetadm on every host (ADR 41)
CA_URL="https://ca.internal:9000"
ROOT="/etc/ssl/certs/ca-certificates.crt"   # fleet root via ca_trust + update-ca-certificates
JWK="/etc/control-plane/automation.jwk"
LIFETIME="8h"

WORK="$(mktemp -d /dev/shm/control-cert.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

# Ephemeral SSH key per certificate — same pattern as scripts/Get-HomelabSshAutomationCert.ps1.
ssh-keygen -t ed25519 -f "$WORK/id" -N '' -q

# ⚠ VERIFY AT EXECUTION: exact token + sign invocation for a JWK provisioner.
# Expected shape (smallstep docs): a JWT signed with the provisioner JWK private key,
# then the SSH sign call carrying that token. Flag names below are placeholders
# until verified against the live CLI.
step ca token "$PRINCIPAL" \
  --provisioner "$PROVISIONER" \
  --key "$JWK" \
  --ca-url "$CA_URL" \
  --root "$ROOT" > "$WORK/token"

step ssh certificate --sign \
  --provisioner "$PROVISIONER" \
  --token "$WORK/token" \
  --ca-url "$CA_URL" \
  --root "$ROOT" \
  "$PRINCIPAL" "$WORK/id.pub"

ssh-add -t "$LIFETIME" "$WORK/id"
echo "Automation certificate loaded into ssh-agent (principal: $PRINCIPAL, provisioner: $PROVISIONER, lifetime: $LIFETIME)."
