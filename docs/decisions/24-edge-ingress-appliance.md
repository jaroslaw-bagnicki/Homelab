# Edge Ingress on a Dedicated Thin-Client Appliance

**Date:** 2026-08-09  
**Status:** Accepted  
**Amended:** 2026-08-24 — `.home` DNS changed from dnsmasq-on-edge to the **OPNsense router** ([idea 07](../ideas/07-opnsense-futro-s930.md)); see Decision/Consequences.  
**Amended:** 2026-09-15 — the "ADR 19 pattern applies" bullet corrected: the edge uses the plain-HTTP origin (TLS terminates at the CF edge), not the abandoned Origin CA / Full (Strict) design.  
**Amended:** 2026-09-29 — the LAN name space is `.internal` and DNSMasq/`.home` are retired ([ADR 37](37-lan-name-space-internal.md)); the `.home` DNS assignment below (and the OPNsense owner in References) no longer stands — which host serves `.internal` is open in [idea 10](../ideas/10-internal-ca-dns-stack.md). See the amendment note at the end.  
**Amended:** 2026-11-14 — the public plane moves to the edge (held until now): `cloudflared` bare-metal on the appliance + a public zone on the edge Caddy; `lab` keeps only the Docker origin Caddy. Remote-access mechanism unchanged (Cloudflare Tunnel per ADR 19). See the amendment at the end.  
**Amended:** 2026-11-29 — **minimal public surface**: `hello` is the only name published; Portainer and the OpenCode instances stay LAN-only and reach a remote client through a **VPN**, not the public plane. See [Amendment — 2026-11-29](#amendment--2026-11-29-minimal-public-surface-vpn-for-the-rest).

---

## Context

The homelab's public ingress (`cloudflared` tunnel + Caddy reverse proxy) currently runs in Docker on the M910q (ADR 07/08, V1 design). Three pressures drive moving it:

- **ADR 22** migrates workloads to k3s on the M910q — cluster churn (upgrades, restarts, node maintenance) must not be able to drop the public tunnel.
- **ADR 23** scopes the ML110 OMV NAS as storage-only; its web UI (`omv.example.com`, runbook 23 §4d "Phase 2") still needs a tunnel path.
- **ADR 20** establishes Caddy as the single routing layer; a stable dedicated device strengthens "one Caddyfile is the source of truth".
- **Local `.home` DNS (ADR 06) on the M910q has the same churn problem** — k3s reboots would drop local name resolution too, so DNS must move off the M910q. **Amended 2026-08-24:** it goes to the OPNsense router (idea 07), not the edge appliance.

The home ISP is CGNAT (ADR 08): the ingress needs only a single outbound QUIC connection to Cloudflare's edge (UDP 7844) — no inbound ports, no router config. Hardware research ([research 25](../research/25-edge-ingress-sbc.md)) showed SBC international MSRP is not reachable in Poland; a used fanless x86 thin client is both cheaper than any reachable SBC/RPi and reuses the fleet's apt/.deb toolchain.

## Decision

Run the homelab's public ingress on a **dedicated, low-power edge appliance** on the home LAN, in front of all backends:

- **Hardware — Dell Wyse 3040** (Atom x5-Z8350, 2 GB DDR3L, 8 GB eMMC, GbE, ~90 PLN used — actual purchase 89,00 PLN on 2026-08-13, ~2–3 W fanless). Selected as a deliberate constrained-resources experiment and by far the cheapest reachable GbE device in PL. The Wyse 5070 (4 GB, SATA SSD) is the accepted fallback if the 2 GB ceiling is hit.
- **Deployment model — bare-metal, not Docker.** `cloudflared` and Caddy install directly on a minimal distro as systemd services. **OS: Debian minimal as the baseline; Alpine Linux trialed in parallel** (sequential on-device trial) as part of the constrained-resources experiment — the Caddy/cloudflared configs are identical either way. Config-as-code preserved: the Caddyfile and cloudflared config are templated by Ansible (ADR 10); Debian keeps the apt/.deb update path.
- **Architecture split — the edge appliance owns all inbound routing.** External: `*.example.com` → Caddy → backends over the LAN. Internal: `.internal` Caddy routing on the edge box. **Amended 2026-09-29:** the name space is `.internal` and DNSMasq/`.home` are retired ([ADR 37](37-lan-name-space-internal.md)); the `*.home` DNS owner is **no longer** the OPNsense router — which host serves `.internal` is open in [idea 10](../ideas/10-internal-ca-dns-stack.md). The M910q is **compute-only** (k3s, ADR 22) — it no longer runs dnsmasq, Caddy, or the tunnel.
- **ADR 19 pattern applies to the homelab edge.** cloudflared → Caddy in **plain HTTP over loopback** (`127.0.0.1:80`); TLS terminates at the Cloudflare edge — the HTTPS/Origin CA origin was attempted and abandoned (ADR 19).
- **Provisioning.** A new Ansible `edge_host`-style role (systemd units), distinct from `docker_services`.

## Consequences

- Ingress decoupled from M910q compute — k3s churn never drops external access.
- OMV web UI gains a tunnel path without breaking the storage-only scope (ADR 23).
- Single source of truth for routing stays (ADR 20), now on a stable box.
- **New single point of failure** — the edge appliance is the ingress; if it dies, external access drops until replaced. Cheap to keep a spare; accepted.
- **Bare-metal diverges from the container-first stack** (ADR 03/22) — an intentional exception for a small set of daemons on an internet-facing appliance (cloudflared, Caddy): fewer layers, smaller attack surface, less eMMC write wear, fits 2 GB/8 GB.
- **Constrained hardware** — 2 GB RAM / 8 GB eMMC are soldered (no upgrade); zero headroom for full-size agents or Arc enrolment. Monitoring on the appliance must use **lightweight components** — a **Netdata child node** ([ADR 27](27-monitoring-strategy.md)) and **Fluent Bit if adopted as a Tier B component** — and must **not cache/buffer data to the eMMC drive**: only a small RAM buffer is allowed (Netdata `memory mode = ram`, no `dbengine` disk store; Fluent Bit in-memory buffering only). If headroom is exhausted, move to the Wyse 5070. Cherry Trail is aging.
- **Appliance-only OS deviation from ADR 05** — the edge box runs Debian minimal (leaner base, same apt/.deb toolchain) while Ubuntu stays the fleet standard for workload hosts. The Debian-vs-Alpine outcome is locked before the `edge_host` provisioning role is written.
- **Local DNS moves off the M910q** — it is served by whatever host runs the internal stack ([idea 10](../ideas/10-internal-ca-dns-stack.md)). **Amended 2026-09-29:** the OPNsense router is **no longer** the owner — DNSMasq and `.home` are retired by [ADR 37](37-lan-name-space-internal.md), and nothing serves `.internal` yet, which amends the earlier dnsmasq-on-edge plan (ADR 06 pattern) as well. The M910q drops dnsmasq entirely, as [runbook 25](../runbooks/25-m910q-os-refresh.md) already did in practice.

### Alternatives Considered

- **Keep ingress on the M910q (no change)** — loses the decoupling benefit; ingress tied to cluster lifecycle. Rejected.
- **Docker/containers on the edge box** — keeps fleet consistency (ADR 10) but doesn't fit 2 GB/8 GB and adds a runtime layer to a public-facing device. Rejected for the edge; documented as the fallback path in research 25.
- **Orange Pi Zero 3 (ARM)** — ~370 PLN on Allegro (verified Aug 2026): ~4× the 3040, pricier than a used RPi 4B, and needs a new ARM64/Armbian provisioning path. Rejected on price; documented as Path B.
- **Raspberry Pi 4B** — best ecosystem/support but ~280–400 PLN in PL (2–8 GB) — ~3× the 3040. Rejected on cost.
- **Reuse the ML110 or existing M910q** — contradicts ADR 23's storage-only scope / loses the decoupling benefit. Rejected.

---

## References

- [Research 25 — Edge ingress SBC, PL market](../research/25-edge-ingress-sbc.md)
- [Idea 04 — Dedicated edge device for tunnel + caddy](../ideas/04-edge-device-tunnel-caddy.md)
- [Idea 07 — OPNsense router on Futro S930](../ideas/07-opnsense-futro-s930.md) — the router option; **no longer the `.home` DNS owner** (see the 2026-09-29 amendment)
- [Issue #65](https://github.com/jaroslaw-bagnicki/Homelab/issues/65) — Dedicated edge device for Cloudflare Tunnel + Caddy ingress
- [ADR 05](../decisions/05-os-decision-ubuntu-server.md) — OS decision (Ubuntu Server)
- [ADR 06](../decisions/06-local-dns-dnsmasq.md) — local DNS
- [ADR 07](../decisions/07-reverse-proxy-caddy.md) — Caddy reverse proxy
- [ADR 08](../decisions/08-remote-access-cloudflare-tunnel.md) — Cloudflare Tunnel / CGNAT
- [ADR 10](../decisions/10-ansible-host-config.md) — Ansible host configuration
- [ADR 19](../decisions/19-cloudflare-tunnel-http-origin.md) — Cloudflare Tunnel HTTP origin (TLS at the CF edge)
- [ADR 20](../decisions/20-caddy-single-routing-layer.md) — Caddy single routing layer
- [ADR 22](../decisions/22-k3s-arc-homelab.md) — k3s + Azure Arc
- [ADR 23](../decisions/23-nas-on-ml110.md) — ML110 OMV storage-only
- [ADR 27](../decisions/27-monitoring-strategy.md) — two-tier monitoring strategy

---

## Amendment — 2026-09-29

[ADR 37](37-lan-name-space-internal.md) retired DNSMasq and `.home`, and set the LAN name space to
`.internal`. Two clauses above depended on `.home` and no longer stand: the **architecture split**
(`*.home` DNS via the OPNsense router) and the **local-DNS consequence** (`*.home` resolution served by
the OPNsense router). Which host serves `.internal` is open in
[idea 10](../ideas/10-internal-ca-dns-stack.md); everything else — the appliance, the external ingress,
the bare-metal deployment model and the compute-only M910q — is unchanged.

---

## Amendment — 2026-11-14 (public plane moves to the edge; unblocks #81)

The hold on the public plane recorded in [issue #81](https://github.com/jaroslaw-bagnicki/Homelab/issues/81)
is lifted. The remote-access **mechanism** is unchanged — Cloudflare Tunnel per [ADR 19](19-cloudflare-tunnel-http-origin.md)
(ADR 08's alternatives, incl. Tailscale Funnel, remain rejected); a VPN/Tailscale was re-considered and
set aside — it can be layered on the OPNsense router later ([ADR 48](48-lan-router-futro-s930.md)) without
touching this. What changes is **placement and topology**, completing this ADR's "owns all inbound
routing" clause:

- `cloudflared` runs bare-metal on `edge` (new `cloudflared` role, systemd service, token from AKV
  secret `cloudflared-tunnel-token-edge`, on a **new tunnel dedicated to `edge`** — a reused UUID would
  share one service target between two connectors, and part of the public traffic would reach a connector
  whose origin does not resolve. The `cloud5.ovh` CNAMEs move to the new UUID as the cutover
  ([runbook 47](../runbooks/47-migrate-cloudlab-docker-to-lab.md) §4c), which also makes rollback a DNS
  flip while cloudlab's tunnel still runs). Origin is the edge Caddy on loopback `127.0.0.1:80` — the
  ADR 19 plain-HTTP origin pattern, unchanged.
- **One Caddy on `edge`, two zones**: the existing `*.internal` sites (step-ca leaves, ADR 40) plus a
  new public zone (`caddy_public_sites`: `cloud5.ovh` + `*.cloud5.ovh` → `http://192.168.2.200:8080`,
  `Host` preserved). No separate public Caddy on `lab` — its Docker Caddy is the origin router inside
  `homelab_net` only (ADR 20's single-routing-layer rule extends to the edge Caddyfile).
- `lab` publishes the origin on `192.168.2.200:8080`; the edge-only restriction is enforced in the
  `DOCKER-USER` iptables chain (host UFW does not filter Docker DNAT traffic, runbook 02 §2), and the
  plaintext edge→lab hop is the temporary [ADR 34](34-lan-tls-only.md) exception (removal: k3s ingress).
- `cloudlab` loses its ingress role with the cloudlab → `lab` Docker migration
  ([#44](https://github.com/jaroslaw-bagnicki/Homelab/issues/44), [runbook 47](../runbooks/47-migrate-cloudlab-docker-to-lab.md));
  the VPS keeps base management (Ansible + Arc) until its decommission record (ADR 13).

References: [runbook 47](../runbooks/47-migrate-cloudlab-docker-to-lab.md) · [#44](https://github.com/jaroslaw-bagnicki/Homelab/issues/44) · [#81](https://github.com/jaroslaw-bagnicki/Homelab/issues/81) · [#199](https://github.com/jaroslaw-bagnicki/Homelab/issues/199) (k3s re-planning) · [ADR 34](34-lan-tls-only.md)

---

## Amendment — 2026-11-29 (minimal public surface; VPN for the rest)

The public plane shrinks to **one name**. Only `hello` is published; every management or agent surface stays on the
LAN and is reached remotely through a **VPN** instead of a public hostname.

### What is published, and what is not

| Surface | Public (`cloud5.ovh`) | Remote access |
|---|---|---|
| `hello` | ✅ **the only published name** | — |
| Portainer | ❌ | VPN |
| OpenCode instances | ❌ | VPN |
| Zot | ❌ | VPN (pull-through is LAN-only anyway) |
| Proxmox, Netdata, DNS, VictoriaLogs | ❌ (already `*.internal` only) | VPN |

**Why.** A public hostname is a credential-guessing surface with an internet-wide audience; a VPN endpoint is a
network boundary with an authenticated perimeter. Portainer holds a root-equivalent Docker socket proxy behind a
single password, and the OpenCode instances hold provider API keys and a shell — neither belongs on a URL that any
scanner can reach. `hello` is a static echo with no state and no authority, which is why it is safe to keep
published as a reachability probe.

**Why a VPN rather than Cloudflare Access.** Access would put the same hosts behind Cloudflare's IdP (`icy-rice-12e2.cloudflareaccess.com`)
as SSO-gated public hostnames — that is [ADR 44](44-authentik-identity-provider.md)'s SSO-everywhere goal, not a
network boundary, and it leaves the service reachable by anyone who can authenticate to the tenant. A VPN removes the
public endpoint entirely. The VPN mechanism is **WireGuard on the OPNsense router** — already the direction in
[idea 07](../ideas/07-opnsense-futro-s930.md) and [research 53](../research/53-opnsense-vlans-segmentation-vpn.md);
this amendment does not choose it, it states that this is the path the *excluded* services take.

### Two tunnels, one of which is temporary

| Tunnel | UUID | Purpose |
|---|---|---|
| `cloudlab-tunnel` | `9558d789-1623-4b9e-ac67-3a1170ec9c0b` | 🪦 the retired cloudlab connector — **delete it**; deleting it revokes its token |
| `homelab-tunnel` | `cf10cc97-581a-4621-8be9-e0ff4c0c02d6` | the `edge` connector — carries `hello` only |

The runbook's earlier plan gave the edge tunnel every public hostname. **That is superseded:** `homelab-tunnel` gets
one route, `hello.cloud5.ovh` → `http://127.0.0.1:80`, and the edge Caddy's public zone carries only `hello`.

### Consequences

- The public zone shrinks from a wildcard (`cloud5.ovh` + `*.cloud5.ovh`) to a single explicit host. Losing the
  wildcard is the point — a wildcard publishes any future service by accident.
- The Cloudflare Access application on `portainer.cloud5.ovh` becomes dead surface and should be deleted; it protects
  a name that will no longer exist.
- Zot loses its public name. Nothing depends on pulling from the internet — the pull-through caches serve `lab`, and
  `zot.internal` stays available on the LAN.
- **Remote access to the excluded services now depends on the VPN landing**, which is OPNsense work not yet done. Until
  it lands, those services are LAN-only *and* unreachable from outside — the accepted trade for not publishing them.
- The `cloudflared` role and `caddy_public_sites` still describe the full set; they shrink in the same change that
  applies this amendment, so the config never claims a name the tunnel does not route.
