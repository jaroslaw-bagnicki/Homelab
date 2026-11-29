# Provision a New OpenCode Instance

> ♻️ **Co-supported 2026-11-29** (dormant between 2026-11-21 and the reinstatement) — OpenCode is a co-supported agent per [ADR 53](../decisions/53-adopt-mistral-vibe.md)'s amendment. This procedure provisions instances on **`lab`**; it is kept for the three existing ones and no new instance is provisioned until [idea 22](../ideas/22-validate-opencode-2.md) settles the OpenCode 2.0 boundary.

> Runbook for adding a new per-project OpenCode server instance on `lab` (migrated from cloudlab — [runbook 47](47-migrate-cloudlab-docker-to-lab.md)) — extends the initial deployment from [runbook 17](17-deploy-opencode-on-lab.md).

> **Note:** `example.com` is a placeholder domain used in this runbook for documentation purposes. Replace with the actual domain when following these steps for a real deployment.

## Prerequisites

- [ ] At least one OpenCode instance already deployed (see [runbook 17](17-deploy-opencode-on-lab.md))
- [ ] `homelab-bysxdb-kv` Key Vault accessible from the Ansible controller with write access (Key Vault Secrets Officer RBAC role)
- [ ] Ansible collections installed: `community.docker`, `azure.azcollection`
- [ ] SSH access to `lab` via `ansible_user: fleetadm` (from a LAN workstation)
- [ ] A dedicated inference provider API key for the new instance (see [Choosing a provider](#4-choose-a-model-provider))

---

## 1. Add instance entry to inventory

Edit `ansible/host_vars/lab.yml` and add a new entry under `opencode_instances`:

```yaml
opencode_instances:
  - name: homelab
  - name: prospera
  - name: <your-new-instance>    # <-- add this line
```

The instance name becomes the container name (`opencode-<name>`), the subdomain (`<name>-oc.example.com`), and the AKV secret name suffix.

The `example.com` literal is a placeholder; the `opencode_public_domain` Ansible var (in `host_vars/lab.yml`) controls the deployed domain. The `oc` suffix is hardcoded in the Caddyfile template.

---

## 2. Deploy

Run the OpenCode workload playbook from the `ansible/` directory. The new instance is picked up automatically from `opencode_instances`.

```bash
ansible-playbook ansible/workloads/opencode/opencode-playbook.yml
```

The playbook runs a 7-step atomic loop per instance:
1. Ensures data directories exist (`data`, `state`, `config`, `workspace`)
2. Checks if a password already exists in Key Vault
3. Generates a random password if missing
4. Creates the KV secret if missing
5. Fetches the password from KV
6. Deploys the container on `opencode_net`
7. Polls `/global/health` until the instance responds

Existing instances are left untouched; only the new one is created. Every instance gets its own randomly-generated password — no shared passwords across instances.

The standalone script `scripts/New-OpencodePasswordInKV.ps1` is available for pre-provisioning secrets without running the playbook.

---

## 3. Verify

- [ ] Container is running: `docker ps --filter name=opencode-<name>` → status `Up`
- [ ] Internal health: `docker exec caddy-opencode wget -qO- http://opencode-<name>:4096/global/health` → `{"healthy":true,...}`
- [ ] Via Cloudflare Tunnel: `curl -u opencode:$PASSWORD https://<name>-oc.example.com/global/health` → `{"healthy":true,...}`
- [ ] Idempotent: re-running the playbook reports `changed=0`

---

## 4. Choose a model provider

Model provider authentication is **not automated** — each instance is configured manually. This is intentional: provider choice depends on the project, available subscriptions, and model needs. A manual step keeps each instance's provider decision explicit.

1. Open the instance WebUI at `https://<name>-oc.example.com` and authenticate with the password auto-provisioned during deployment.
2. Run the `/connect` command in the TUI to pick a provider.
3. Follow the provider's auth flow (API key paste, OAuth device flow, etc.).
4. Run `/models` to select the desired model.

Each instance should use its own dedicated inference provider API key — do not reuse keys across instances. This provides:

- **Per-instance billing isolation** — usage is attributable to a single project
- **Revocation independence** — a key can be rotated or revoked without affecting other instances

Supported providers are documented at [opencode.ai/docs/providers](https://opencode.ai/docs/providers).

---

## 5. How auth survives container restarts

Provider credentials are stored by OpenCode in `~/.local/share/opencode/auth.json` inside the container. Because this directory is bind-mounted from the host (`/var/lib/opencode/instances/<name>/data/`), credentials survive container recreates, image pulls, and host reboots.

No re-authentication is needed after a restart.

---

## 6. Security note: plaintext API keys on host

**Inference provider API keys are stored as plaintext** in the bind-mounted `auth.json` on the Cloudlab host filesystem. This is a known concern:

- Anyone with `root` or `fleetadm` access to Cloudlab can read all provider API keys
- Docker volume encryption is not currently in place

Future investigation: encrypting selected Docker volumes at rest (e.g., via LUKS on a dedicated mountpoint, or filesystem-level encryption scoped to `/var/lib/opencode/instances/*/data/`). This is tracked in [issue #37](https://github.com/jaroslaw-bagnicki/Homelab/issues/37) as an open follow-up.

**Mitigations in place:**

- Cloudlab is single-tenant — only the operator has SSH access
- `auth.json` is written with mode `0600` inside the container (`root`-only readable)
- Provider API keys are never logged by Ansible (all relevant tasks use `no_log: true`)

---

## Next Steps after provisioning

- Configure MCP servers in `~/.config/opencode/opencode.jsonc` per instance (see [issue #34 §5](https://github.com/jaroslaw-bagnicki/Homelab/issues/34))
- Set up workspace repo cloning (see [issue #34 §3](https://github.com/jaroslaw-bagnicki/Homelab/issues/34))
- Configure Azure SP credentials (see [issue #34 §4](https://github.com/jaroslaw-bagnicki/Homelab/issues/34))

---

## Related

- [Runbook 17 — Deploy OpenCode on lab](17-deploy-opencode-on-lab.md)
- [ADR 18 — Host OpenCode Server Instances on Homelab](../decisions/18-opencode-sandbox.md)
- [Workload README — OpenCode](../../ansible/workloads/opencode/README.md)
- [Issue #37 — Configure model providers for OpenCode instances](https://github.com/jaroslaw-bagnicki/Homelab/issues/37)
- [Issue #34 — Customize OpenCode server instances on Cloudlab](https://github.com/jaroslaw-bagnicki/Homelab/issues/34)
