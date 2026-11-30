# Add the `oc` name space for the OpenCode instances

> Gives the OpenCode instances the [ADR 37](../decisions/37-lan-name-space-internal.md) `<service>.internal` shape — `<instance>.oc.internal` — **alongside** the historical `<instance>-oc.internal`. The `-oc` names keep working, so this is purely additive: no existing hostname, certificate or public route changes.
>
> **Split out of [runbook 47](47-migrate-cloudlab-docker-to-lab.md) on purpose.** It shares nothing with the cloudlab → `lab` move except the containers that arrive in runbook 47 §6, and it can run before or after that migration. Keeping it in the migration run mixed a naming decision into a host move — a change that only touches DNS, `edge` and one Caddy matcher does not belong in a run whose last step deletes a VPS.
>
> **Why it needs its own run:** a wildcard certificate is impossible here (see *Why explicit blocks*), so the change touches three files in three layers — DNS, the `edge` proxy and the lab origin — and each has to be verified separately. That is a runbook, not a bullet in someone else's §6.

## What it adds

| Name | Layer | Status |
|---|---|---|
| `<instance>-oc.internal` | DNS + `edge` + origin | ✅ existing, unchanged |
| `<instance>.oc.internal` | DNS + `edge` + origin | ➕ **new** |
| `<instance>.oc.cloud5.ovh` | — | ❌ **not** published — see *Public names* |
| `<instance>-oc.cloud5.ovh` | public zone | ✅ existing, unchanged |

With `homelab`, `prospera` and `test` configured, the new names are `homelab.oc.internal`, `prospera.oc.internal` and `test.oc.internal`.

**No ADR change is needed.** ADR 37 settles `.internal` as the LAN name space and already plans services as `<service>.internal`; this is that shape applying to the OpenCode instances. What it deliberately does *not* do is rename the `-oc` names, which would be a decision about the agent's public surface — the `-oc` forms are the historical names and stay working, so nothing an operator or the ingress template already relies on changes.

## Prerequisites

- [x] The OpenCode instances are deployed on `lab` — either by [runbook 47](47-migrate-cloudlab-docker-to-lab.md) §6, or already running there. `docker ps` on `lab` lists `opencode-homelab`, and `caddy-opencode` is up.
- [x] `ansible/host_vars/lab.yml` carries the instance list under `opencode_instances` — the origin matcher does **not** read it, but the `edge` site blocks are enumerated from it, so a name missing there is a name missing here.
- [x] The automation certificate for the `edge` and `lab` runs: `./scripts/Initialize-HomelabFleetSession.ps1`, or the `fleet-connect` skill by hand. Both playbooks need `AZURE_*` for their CA-root and Key Vault lookups.

## The change — three layers

| Where | Change | Why |
|---|---|---|
| `ansible/roles/technitium/defaults/main.yml` | `- { name: "*.oc.internal", ip: "192.168.2.240" }` | Resolves every `*.oc.internal` name to `edge` |
| `ansible/host_vars/edge.yml` | `caddy_workload_sites`: `homelab.oc.internal`, `prospera.oc.internal`, `test.oc.internal` | One **explicit** block per name |
| `ansible/roles/docker_services/templates/Caddyfile.j2` | one `@oc_oc` matcher + one `handle` branch | The origin routes `<inst>.oc.internal` to `opencode-<inst>:4096` |

All three are already in the repo; this runbook is what applies and verifies them.

### Why explicit `edge` blocks and not a wildcard

The `caddy` role's ACME issuer sets `disable_http_challenge` and configures **no DNS-01 solver**, so TLS-ALPN-01 is the only challenge available — and neither TLS-ALPN-01 nor HTTP-01 can validate a **wildcard**. A `*.oc.internal` site block would fail issuance outright, and the name would answer with a certificate error rather than a 404.

So the `edge` `caddy_workload_sites` entries are enumerated, exactly as the `-oc` names already are. The **DNS** wildcard still absorbs any future instance, so adding a fourth instance later costs one line in `host_vars/edge.yml`, not a new challenge solver.

### Why the origin hop captures the instance from `Host`

`docker_services_internal_domain` is `internal`, **not** `oc.internal`, so a suffix match against the existing `@oc` matcher does not cover this shape — `.oc.internal` and `-oc.internal` are different strings. A regex pulls out which instance was asked for:

```caddyfile
@oc_oc header_regexp ococ Host ^([a-z0-9-]+)\.oc\.{{ docker_services_internal_domain }}(:\d+)?$
handle @oc_oc {
    # No `http://` scheme: Caddy rejects a placeholder in an upstream that carries one.
    reverse_proxy opencode-{re.ococ.1}:4096 {
        header_up Host {http.request.host}
        header_up X-Forwarded-Proto https
        transport http {
            dial_timeout 5s
            response_header_timeout 30s
        }
    }
}
```

`header_regexp` populates `{re.<name>.<group>}` ([Caddy matcher docs](https://caddyserver.com/docs/caddyfile/matchers)), so `{re.ococ.1}` is the instance name. The hop bypasses `caddy-opencode` and targets `opencode-<inst>:4096` directly — no ingress template change — and the capture group is a container name, not a path, so path traversal is not a concern.

> **Verified, not assumed.** `caddy validate` on Caddy 2.11.9 adapts the schemeless form above; `reverse_proxy http://opencode-{re.ococ.1}:4096` fails with *"placeholders are not allowed when an upstream address contains a scheme"*. The scheme is therefore omitted deliberately — the `transport http` block still speaks HTTP to the container.

## Run — DNS first, so names resolve before TLS is issued

```bash
ansible-playbook ansible/playbooks/playbook-technitium.yml   # the *.oc.internal record
ansible-playbook ansible/playbooks/playbook-caddy.yml        # edge: three explicit oc blocks
ansible-playbook ansible/playbooks/playbook-docker.yml       # lab origin: the @oc_oc matcher
```

The order matters only for diagnosis: if the last check fails, a name that never resolved and a certificate that never issued look identical from the client. DNS first isolates them.

## Checks

- [x] `dig +short homelab.oc.internal` from a LAN host → `192.168.2.240`
- [x] `curl -sI https://homelab.oc.internal` → **`401`**, not 200 — the origin requires basic auth, so a bare
  request proves only that TLS and routing work. What matters here is the **leaf's SAN showing
  `homelab.oc.internal`** issued by the fleet CA: a wildcard site block would have failed issuance, so an explicit
  SAN proves it did not. Verified on the host: `DNS:homelab.oc.internal`.
  ```sh
  openssl s_client -connect homelab.oc.internal:443 -servername homelab.oc.internal \
    </dev/null 2>/dev/null | openssl x509 -noout -ext subjectAltName
  ```
- [x] `curl -s https://homelab.oc.internal/global/health -u opencode:<password>` → `{"healthy":true,…}` — the password is `opencode-homelab-server-password` in `homelab-bysxdb-kv`
- [x] `https://homelab-oc.internal/global/health` still answers — the new name space is additive, not a rename
- [x] Each `.oc.` name reaches its **own** instance. The two name forms do **not** share a path: `-oc.` goes through
  `caddy-opencode` (the ingress), `.oc.` hops straight to `opencode-<inst>:4096`. So check this by credential, not
  by log: every instance has its own password, and only the matching one may succeed.
  ```powershell
  # cross-credential matrix — the diagonal must be 200 and every off-diagonal 401
  $c = @{}; foreach ($i in 'homelab','prospera','test') {
    $c[$i] = Get-AzKeyVaultSecret -VaultName homelab-bysxdb-kv -Name "opencode-$i-server-password" -AsPlainText }
  foreach ($h in 'homelab','prospera','test') { foreach ($u in 'homelab','prospera','test') {
    ssh fleetadm@192.168.2.240 "curl -s -o /dev/null -w '%{http_code}' -u 'opencode:$($c[$u])' https://$h.oc.internal/global/health" } }
  ```
  Observed: **200 on the diagonal, 401 everywhere else**, which is what proves `{re.ococ.1}` captured the instance
  rather than routing everything to one container.
- [x] Re-run of `playbook-docker.yml` reports **`changed=0`**

> ✅ **Executed 2026-11-29.** All three layers applied and the six checks pass.
>
> **Run order and results.** `playbook-technitium.yml` → `ok=31 changed=0` (the record was already in the zone
> from runbook 47 §8.2's edge run); `playbook-caddy.yml` → `ok=16 changed=0` (the three site blocks were
> already deployed for the same reason); `playbook-docker.yml` → **`ok=14 changed=2`** — the origin Caddyfile
> and `Restart Caddy`. That last run was the missing layer: until it ran, `homelab.oc.internal` resolved, got a
> valid certificate and then answered **404** from the origin's `unknown host` handler.
>
> **Live config on `edge`:** three explicit blocks at lines 179/192/205 — `homelab.oc.internal`,
> `prospera.oc.internal`, `test.oc.internal`.
>
> **Leaf SAN is explicit:** `DNS:homelab.oc.internal` for `homelab.oc.internal`. A `*.oc.internal` site block would
> have failed TLS-ALPN-01 issuance outright, so the explicit SAN is the proof that the enumeration was necessary and
> correct.
>
> **All six names healthy:** `homelab`, `prospera` and `test` each answer `{"healthy":true,"version":"1.19.6"}` on
> **both** `<inst>.oc.internal` and `<inst>-oc.internal` — six names, all 200 through the full chain
> `edge → lab:8080 → opencode-<inst>:4096`.
>
> **Idempotent:** the second `playbook-docker.yml` run reports **`changed=0`**.
>
> **Two runbook instructions were wrong and are corrected above.** The `curl -sI` check claimed **200**; it is
> **401**, because the origin requires basic auth — a bare request proves TLS and routing, not that the app answers.
> And the "same container" check told the reader to look for both hostnames in `docker logs caddy-opencode`, which
> cannot work: the dot form deliberately **bypasses** `caddy-opencode`, so it never appears in that container's log.
> The credential matrix replaces it and is a stronger proof, since it distinguishes the three instances from each
> other rather than merely showing a request arrived.
>
> **The service was correct before any operator could use it.** Every fleet-side test passed — `edge` and `lab`
> resolved and served both name forms for hours — while a workstation still saw `ERR_CONNECTION_TIMED_OUT` on
> `homelab.oc.internal`. The cause was **client-side, and unrelated to this change**: that PC resolved through the
> **Tenda router** (`192.168.2.1`) rather than Technitium, and the router **round-robins between two upstreams**, one
> of which does not know `.internal`. Measured: 20 fresh names scored exactly **10 NXDOMAIN / 10 NOERROR**, and six
> consecutive queries for one name alternated every time. Windows caches whichever answer arrived, so the same
> hostname appeared to work or fail at random. Pointing the adapter at `192.168.2.240` fixed it immediately —
> both names then resolved and returned **401**.
>
> **This is a standing gap, not a one-off.** [ADR 37](../decisions/37-lan-name-space-internal.md) makes `.internal`
> the LAN name space, but nothing requires LAN DHCP to advertise Technitium, so **every `.internal` name — not just
> these — depends on which resolver each client happens to ask.** Until the router hands out `192.168.2.240` as the
> only DNS server, an `.internal` name can resolve on one device and fail on another with no service-side fault.
> `scripts/Test-HomelabOcNames.ps1` diagnoses a client in one run: it prints the adapter's DNS list, resolves both
> name forms, tests TCP/443 and HTTPS, and flags any configured resolver that is not Technitium or does not answer
> on `:53`.
>
> **`401` is the success signal here.** It is the basic-auth challenge, and it proves DNS + TLS + routing all
> worked. A `200` would mean authentication is switched off at the origin.

## Troubleshooting — the name resolves on one client but not another

Check the client before the server. Run `scripts/Test-HomelabOcNames.ps1` in PowerShell on the affected machine:

```powershell
.\scripts\Test-HomelabOcNames.ps1
```

| Symptom | Cause | Action |
|---|---|---|
| `RESOLVES` on the fleet, `NXDOMAIN` on one PC | That PC asks a resolver which does not know `.internal` | Set the adapter's DNS to `192.168.2.240`, then `ipconfig /flushdns` |
| Works, then fails, then works again | A resolver round-robining between upstreams (the Tenda does this) | Same fix — bypass the middlebox |
| Lookup hangs instead of failing fast | A second DNS entry that does not exist (an IPv4 typo) | Remove it; Technitium forwards everything it does not own |
| `401` in a browser | Expected — the basic-auth challenge | Log in |
| Certificate warning | The client does not trust the fleet root | [Runbook 39](39-trust-private-ca.md) |

## Public names are deliberately out of scope

`<instance>.oc.cloud5.ovh` is **two labels** below the apex, and Cloudflare's Universal SSL certificate covers only the apex plus *one* wildcard level. A public `oc` subdomain therefore needs **Total TLS** (Pro plan) or **Advanced Certificate Manager** — a paid dependency.

That keeps it out of [runbook 47](47-migrate-cloudlab-docker-to-lab.md) entirely: that run freezes public access until its last step, and a paid certificate decision must not gate a host migration. If the `oc` name space is ever wanted publicly, it is a **separate, zero-LAN-risk** addition after the migration — `*.oc` DNS plus `*.<instance>.oc` site blocks in the public zone — with the certificate plan settled first.

## Rollback

Cheap and complete, because nothing was renamed:

1. Remove the three `.oc.internal` entries (`homelab.oc.internal`, `prospera.oc.internal`, `test.oc.internal`) from `host_vars/edge.yml`, the `@oc_oc` matcher from the origin template and the `*.oc.internal` Technitium record.
2. Re-run the three playbooks above in the same order.
3. The `-oc` names never stopped working, so there is nothing to restore for them.

> **The Technitium role adds records — it never reconciles.** Removing the `*.oc.internal` entry from `defaults/main.yml` and re-running does **not** delete it from the zone. Delete it by hand through the API or the UI, or the name resolves forever to an `edge` that no longer serves it.

## Related

- [Runbook 47 — migrate the Docker workload stack cloudlab → lab](47-migrate-cloudlab-docker-to-lab.md) — deploys the OpenCode instances this name space addresses (its §6)
- [ADR 37 — LAN name space `.internal`](../decisions/37-lan-name-space-internal.md) · [ADR 53 — retire OpenCode](../decisions/53-adopt-mistral-vibe.md) · [ADR 34 — LAN TLS only](../decisions/34-lan-tls-only.md) · [ADR 24 (2026-11-14 amendment) — edge ingress](../decisions/24-edge-ingress-appliance.md)
- [Runbook 37 — internal access stack](37-deploy-internal-access-stack.md) — the `edge` Caddy zones this extends · [Runbook 39 — trust the private CA](39-trust-private-ca.md) — a LAN client needs it before any `https://*.internal` check passes
- [Runbook 17 — OpenCode on lab](17-deploy-opencode-on-lab.md)
