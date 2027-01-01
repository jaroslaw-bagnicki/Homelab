#!/usr/bin/env bash
# ⚠ AUTHORED, NOT EXECUTED (runbook 63 §3, ⏸ status). Verify every step command
# against the live CA at execution — smallstep docs are the authority for the exact
# `step ca token --ssh` / `step ssh certificate --token` flag set for a JWK
# provisioner (CR round 1 on PR #282 corrected the token handling: the JWT content
# is passed, not a file path, and the token request carries --ssh).
#
# Mints a short-lived `automation`-principal SSH certificate on the `control` guest
# using the per-node JWK provisioner (ADR 63 decision 3): the private JWK never
# leaves this guest, no password file, no AKV/Vault read.
#
# Modes (CR round 1 redesign — a systemd timer has no SSH agent, so ssh-add from a
# service cannot work):
#   default (on-disk)  — writes key+cert to /etc/control-plane/ssh/ (0700 root);
#                        outbound SSH picks them up via the /etc/ssh/ssh_config.d
#                        drop-in deployed by the control_plane role. This is the mode
#                        the re-issue timer uses.
#   --agent            — interactive mode for the operator's tmux session: ephemeral
#                        key in /dev/shm, ssh-add into the CALLER's agent (same
#                        pattern as scripts/Get-HomelabSshAutomationCert.ps1).
#
# JWK provisioners cannot RENEW SSH certificates (smallstep docs) — the timer
# re-issues before expiry. Custody: the JWK private key lives at
# /etc/control-plane/automation.jwk (0600 root) by default until a TPM-backed signer
# consumable by `step ca token` is proven — ruling recorded in #281 (ADR 63 gate).
set -euo pipefail

MODE="disk"
if [[ "${1:-}" == "--agent" ]]; then MODE="agent"; shift; fi
PROVISIONER="${1:-control-node}"     # ⚠ must match the step_ca declarative entry (pinned at execution)
PRINCIPAL="automation"               # shared principal, mapped to fleetadm on every host (ADR 41)
CA_URL="https://ca.internal:9000"
ROOT="/etc/ssl/certs/ca-certificates.crt"   # fleet root via ca_trust + update-ca-certificates
JWK="/etc/control-plane/automation.jwk"
LIFETIME="8h"
SSH_DIR="/etc/control-plane/ssh"

if [[ "$MODE" == "agent" ]]; then
  WORK="$(mktemp -d /dev/shm/control-cert.XXXXXX)"
  trap 'rm -rf "$WORK"' EXIT
  KEY_DIR="$WORK"
else
  KEY_DIR="$SSH_DIR"
  install -d -m 0700 -o root -g root "$KEY_DIR"
fi

# Key handling: on-disk mode re-issues a certificate for the SAME key (create only
# if absent); agent mode uses an ephemeral key per run (PS-loader pattern).
if [[ ! -f "$KEY_DIR/id" ]]; then
  ssh-keygen -t ed25519 -f "$KEY_DIR/id" -N '' -q
fi

# ⚠ VERIFY AT EXECUTION: exact token + sign invocation for a JWK provisioner
# (smallstep docs). CR round 1 corrections applied: --ssh on the token request,
# JWT content (not a file path) passed to --token.
TOKEN="$(step ca token --ssh \
  --provisioner "$PROVISIONER" \
  --key "$JWK" \
  --ca-url "$CA_URL" \
  --root "$ROOT" \
  "$PRINCIPAL")"

step ssh certificate --sign \
  --provisioner "$PROVISIONER" \
  --token "$TOKEN" \
  --ca-url "$CA_URL" \
  --root "$ROOT" \
  "$PRINCIPAL" "$KEY_DIR/id.pub"
# ⚠ VERIFY AT EXECUTION: output cert naming — expected "$KEY_DIR/id-cert.pub"
# (step writes <key>-cert.pub next to the key); the ssh_config.d drop-in deployed
# by the control_plane role points CertificateFile at that path.

if [[ "$MODE" == "agent" ]]; then
  ssh-add -t "$LIFETIME" "$KEY_DIR/id"
  echo "Automation certificate loaded into the caller's ssh-agent (principal: $PRINCIPAL, lifetime: $LIFETIME)."
else
  chmod 0600 "$KEY_DIR/id" "$KEY_DIR/id-cert.pub"
  echo "Automation certificate written to $KEY_DIR (principal: $PRINCIPAL, provisioner: $PROVISIONER). Outbound SSH uses it via /etc/ssh/ssh_config.d/10-control-automation.conf."
fi
