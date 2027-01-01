#!/usr/bin/env bash
# Mints a short-lived `automation`-principal SSH certificate on the `control` guest
# using the single `automation` JWK provisioner re-keyed to this node (ADR 63 decision 3): no password file, no
# AKV/Vault read. JWK provisioners cannot RENEW SSH certificates (smallstep docs) —
# expiry means re-mint, never renew.
#
# ON-DEMAND MINTING: there is NO
# standing re-issue timer — a valid certificate exists only when needed:
#   - Operator session start: `sudo /usr/local/sbin/get-automation-cert.sh` mints an
#     ≤ 8 h day-pass into /etc/control-plane/ssh/ (group-readable root:fleetadm);
#     the fleetadm session uses it via the ssh_config.d drop-in. Re-mint if a
#     session runs past the lifetime; after expiry the automation identity fails closed
#     (other explicitly loaded identities, e.g. agent-ai break-glass, remain usable —
#     the identity separation is procedural, not ssh-config-enforced).
#   - Drift service run: the unit sets CONTROL_PLANE_SSH_DIR to its own root-only
#     dir and mints via ExecStartPre, deleting the day-pass via ExecStopPost — the
#     cert exists only during the run and never collides with a session day-pass.
#
# Custody model (split custody):
#   - JWK private key (the long-lived minting credential ADR 63's custody gate
#     covers): /etc/control-plane/automation.jwk, 0600 root — this script must run
#     as ROOT (manual mints via sudo; the drift unit runs as root). The --agent mode
#     was removed: an interactive fleetadm shell cannot read the root-only JWK.
#   - Certificate derivatives (≤ 8 h lifetime): default /etc/control-plane/ssh/,
#     group-readable root:fleetadm (dir 0750, key 0640, cert 0644) so daily Ansible
#     runs as fleetadm authenticate via /etc/ssh/ssh_config.d/10-control-automation.conf.
#     Custody split (operator ruling, runbook 63 §3): the 0600-root gate covers the
#     JWK; the renewable ≤ 8 h cert files are group-readable derivatives.
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
  echo "get-automation-cert.sh must run as root (JWK is 0600 root): use sudo." >&2
  exit 1
fi

PROVISIONER="${1:-automation}"     # the single Ansible provisioner, re-keyed to this node (must match the step_ca entry)
PRINCIPAL="automation"               # shared principal, mapped to fleetadm on every host (ADR 41)
CA_URL="https://ca.internal:9000"
ROOT="/usr/local/share/ca-certificates/homelab-root-ca.crt"   # fleet root, single PEM (ca_trust);
# matches security_ssh_ca_root_file — --root must NOT be the multi-PEM system bundle
JWK="/etc/control-plane/automation.jwk"   # private JWK, UNENCRYPTED at rest (0600 root;
# created with `step crypto jwk create <pub> <priv> --kty OKP --crv Ed25519 --no-password --insecure`);
# public half: /etc/control-plane/automation.pub.json
# Output dir + group are env-overridable so the drift service can mint into its own
# root-only dir (CONTROL_PLANE_SSH_DIR / CONTROL_PLANE_IDENTITY_GROUP=root) without
# colliding with an operator session day-pass.
SSH_DIR="${CONTROL_PLANE_SSH_DIR:-/etc/control-plane/ssh}"
IDENTITY_GROUP="${CONTROL_PLANE_IDENTITY_GROUP:-fleetadm}"   # mirrors control_plane_identity_group

install -d -m 0750 -o root -g "$IDENTITY_GROUP" "$SSH_DIR"

# Re-issue a certificate for the SAME key (create only if absent) — the drop-in
# references stable paths, so rotation never breaks ssh config.
if [[ ! -f "$SSH_DIR/id" ]]; then
  ssh-keygen -t ed25519 -f "$SSH_DIR/id" -N '' -q
fi

# Token request per smallstep docs + local step 0.31.1 --help: subject FIRST
# positional, --ssh for SSH certs, --principal authorizes the principal, --key signs
# the JWT with the provisioner JWK. JWK is unencrypted → no --provisioner-password-file.
TOKEN="$(step ca token "$PRINCIPAL" --ssh \
  --provisioner "$PROVISIONER" \
  --key "$JWK" \
  --principal "$PRINCIPAL" \
  --ca-url "$CA_URL" \
  --root "$ROOT")"

# Sign per local --help usage `step ssh certificate key-id key-file --sign ...`:
# --sign signs the public key passed as argument; JWT content (not a file path) to --token.
step ssh certificate "$PRINCIPAL" "$SSH_DIR/id.pub" --sign \
  --provisioner "$PROVISIONER" \
  --token "$TOKEN" \
  --ca-url "$CA_URL" \
  --root "$ROOT"
# `step ssh certificate --sign` writes <key-base>-cert.pub next to the key, i.e.
# "$SSH_DIR/id-cert.pub" — the path the ssh_config.d drop-in points CertificateFile at.
chown root:"$IDENTITY_GROUP" "$SSH_DIR/id" "$SSH_DIR/id-cert.pub"
chmod 0640 "$SSH_DIR/id"
chmod 0644 "$SSH_DIR/id-cert.pub"
echo "Automation certificate written to $SSH_DIR (principal: $PRINCIPAL, provisioner: $PROVISIONER, group-readable: $IDENTITY_GROUP). Outbound SSH uses it via /etc/ssh/ssh_config.d/10-control-automation.conf."
