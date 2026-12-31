# Idea 25 — Small Power Controller for the On-Demand LLM Server

- **Status**: 🧠 Idea — operating concept only; no controller, hardware purchase, implementation or ADR
- **Date**: 2026-12-31
- **Research**: [research 65 — On-demand LLM server power control](../research/65-llm-server-power-control.md)
- **Related**: [idea 23 — Local LLM server](23-llm-server.md) · [research 60](../research/60-llm-server.md) · [idea 06 — Energy monitoring](06-homelab-energy-monitoring.md) · [idea 09 — UPS with NUT](09-ups-nut-home-assistant.md) · [ADR 41 — SSH certificates](../decisions/41-ssh-certificates-step-ca.md) · [ADR 34 — LAN TLS only](../decisions/34-lan-tls-only.md)

## Proposal

Evaluate a **small LAN-only power controller on an existing always-on homelab node** for the candidate local LLM server in [idea 23](23-llm-server.md). It would wake the server with **Wake-on-LAN (WoL)**, report real power/readiness state, and perform an **authenticated, guarded graceful suspend or shutdown** on request. An idle timeout can be added after the manual workflow is proven.

The operator's direction is on-demand operation, not a continuously running 24/7 inference node. The first version should be a small service or script, not a new fleet node or a complex orchestration platform. Controller host and implementation language are deliberately unselected; the C# packet sender in research 65 is only an example.

This idea does not select the Z440, P100, T4, model artifacts or bare-metal/VM hosting model. Those remain in idea 23. No node or workload is being added yet, so `docs/overview.md` and `docs/hardware.md` do not change.

## S3 suspend-to-RAM: fast-resume track worth evaluating

**S3 is a first-class candidate alongside S5 poweroff.** Its attraction is a potentially much faster return to inference: the source thread estimated **~5–10 s to service resume**, compared with **~60–90 s from S5 + WoL**. System RAM remains powered, potentially preserving model weights and avoiding a full POST/OS/driver/model-load cycle.

That benefit has a real cost and an unresolved hardware risk:

| Consideration | S3 suspend-to-RAM | S5 poweroff + WoL |
|---|---|---|
| Source-thread resume estimate | **~5–10 s** | **~60–90 s** |
| Source-thread off-state wall draw | **~6–10 W** | **~1–2 W** |
| Startup work | OS remains in RAM; GPU/model readiness still needs proof | Full POST, OS, driver and model initialization |
| Principal risk | P100/NVIDIA context or driver may fail after resume | Slower cold-boot path; baseline for comparison |
| Current disposition | **Promising experiment; operator interest recorded 2026-12-31** | **Baseline and fallback** |

All figures are unverified Gemini estimates, not measurements or promises. The decision gate is **actual WoL-to-first-successful-inference latency and wall energy**, not the advertised sleep-state name.

### S3 evaluation gates

1. Confirm the exact Z440/BIOS exposes S3 and Linux reports `mem` in `/sys/power/state` with `deep` available in `/sys/power/mem_sleep`; do not assume support from the model name.
2. Verify the intended NIC remains powered and responds to WoL from S3. **Linux S3 `deep` is not BIOS Deep Sleep/ErP**: the latter may remove NIC power and defeat wake-up.
3. Validate the selected NVIDIA driver's suspend/resume services and video-memory preservation behavior. Preserving allocations does not itself prove CUDA-context or model restoration.
4. Complete repeated suspend → WoL → `nvidia-smi` → **real inference** cycles, inspect `dmesg`, and measure wall power and time to a usable model. A successful ping or open SSH session is insufficient.
5. Adopt S3 only if resume is repeatably stable and its measured latency/energy benefit justifies the higher sleep draw. Otherwise retain **S5 + WoL** without treating the experiment as a failure of the broader controller idea.

The controller should therefore support distinct `suspended`/`off` states and must never claim `ready` until inference is proven after either wake path. Detailed commands and source claims are in [research 65 §6](../research/65-llm-server-power-control.md#6--s3-suspend-to-ram-alternative).

## Why it may belong in the homelab

- A GPU workstation can draw substantial power while idle; powering it off between experiments may reduce energy use without giving up local inference.
- A single controller can provide a consistent start/stop/status interface for a human or agent instead of ad-hoc WoL and SSH commands.
- Readiness and active-work guards prevent callers from treating a booting machine as ready or accidentally terminating an active generation.
- Metered wall power from idea 06 can later show whether on-demand operation actually saves energy after boot and model-loading costs are included.

The research thread's **45–95 s WoL-to-ready estimates**, idle-power figures and S3 resume claims are unverified. They are hypotheses to measure, not acceptance criteria or promised behavior.

## Candidate behavior

### Power and readiness states

| State | Meaning | Required evidence |
|---|---|---|
| `off` | Server is powered off (S5) | Expected SSH/health probes fail after a confirmed graceful shutdown; WoL remains available |
| `suspended` | Server is in S3 suspend-to-RAM, if that track is adopted | Confirmed suspend transition and WoL-capable NIC; RAM remains powered |
| `starting` | WoL sent; resume or POST/OS/driver/model initialization may be underway | Boot/resume timer and staged probes; callers receive a retry-after hint |
| `ready` | SSH and inference service are available **and the selected model is fully loaded** | Inference health plus an explicit model-ready indicator; a TCP open or `mmap` process alone is insufficient |
| `busy` | Inference or another protected operation is active | Active request/queue/lock evidence; routine shutdown is refused or deferred |
| `stopping` | Authenticated graceful suspend or poweroff is in progress | Requested target state and final off/suspended confirmation pending |
| `fault` / `unknown` | Boot, shutdown, probe or state transition failed or cannot be determined | Error, last successful transition and manual-recovery guidance; never silently report `off` |

### Start flow

1. Validate the request and serialize start requests so concurrent callers cannot create a WoL/retry storm.
2. Send the Magic Packet to the recorded NIC MAC address from an always-on host in the **same L2 segment**, or through an explicitly configured WoL relay.
3. Poll in stages: host/SSH availability, NVIDIA/inference service, then full model readiness. Use bounded timeouts and backoff.
4. Return `starting` until the readiness gate passes; do not equate a successful UDP send with a powered-on or usable server.
5. On timeout, expose `fault`/`unknown` and preserve logs for diagnosis rather than endlessly retransmitting.

### Stop flow

1. Authenticate and authorize the caller with a dedicated least-privilege identity.
2. Refuse or defer routine suspend/shutdown while inference, a queue/lockfile or another protected operation is active. Define whether active SSH sessions also block it.
3. Invoke the constrained graceful-suspend or poweroff command over SSH, or through a small mTLS service if that proves a better fit. **Never expose an unauthenticated HTTP `/shutdown` endpoint.**
4. Confirm the requested `suspended` or `off` transition and record the result. UPS/NUT emergency behavior takes precedence; the controller must not delay a required safety shutdown.

### Optional idle suspend/shutdown

After manual wake/suspend/shutdown is reliable, evaluate a configurable timer requiring all of the following:

- no inference requests for the chosen interval;
- no active generation, queue or protected session;
- no explicit “keep awake” override;
- no UPS or other safety condition requiring different behavior.

The interval and activity signals are open. Automatic request-triggered startup is a separate later decision, not a requirement for the first version.

## Security and placement guardrails

- Run the controller on an **existing always-on node**, not on the LLM server it controls. Same-L2 placement is preferred for the first WoL proof; `edge`, `lab` and `pve1` are possible locations to evaluate, not a selection.
- Keep any HTTP interface LAN-only and reuse the fleet's TLS, identity, secret-storage and audit-logging conventions. ADR 34 rules out plaintext LAN HTTP; ADR 41 is the existing SSH-certificate foundation to evaluate.
- A dedicated SSH identity must be restricted to fixed suspend/poweroff operations. For an `authorized_keys` implementation, use `restrict` plus a forced command and non-interactive `sudo -n` with an absolute helper path; disable port/agent/X11 forwarding and PTY allocation, and keep the helper root-owned and not writable by the service account. The sudoers rule must allow only the fixed helper operations. Do not reuse the broadly privileged fleet key; align with [ADR 28](../decisions/28-fleet-admin-account-and-key.md). The illustrative configuration is in [research 65 §4](../research/65-llm-server-power-control.md#boundary-conditions-before-writing-the-controller).
- WoL itself is UDP with no strong caller authentication or TLS. Restrict the controller and network path rather than treating possession of a MAC address as authorization; any new WoL relay/listener also needs an explicit ADR 34 exception review and verified LAN ACL.
- Keep a manual recovery path for WoL, SSH, controller and health-check failures. The LLM server's local/NUT shutdown must not depend on this new service.

## Alternatives considered

| Option | Disposition | Reason |
|---|---|---|
| Manual WoL + guarded SSH commands | **Proof-of-concept baseline** | Smallest way to validate NIC, BIOS, L2 and shutdown behavior before writing a service |
| **Small controller with state, guards and audit** | **Leading idea** | Adds safe concurrent-start behavior, readiness and optional idle shutdown without requiring a new node |
| [S3 suspend-to-RAM](#s3-suspend-to-ram-fast-resume-track-worth-evaluating) | **Prominent parallel evaluation track** | Potentially much faster resume; must prove P100/CUDA stability and justify higher off-state draw. S5 remains fallback — see the dedicated section above |
| Continuous 24/7 running | Not current direction | Conflicts with the operator's on-demand goal; reconsider only if measured latency/complexity outweighs energy savings |
| Tesla T4 instead of P100 | Hardware alternative owned by idea 23 | Lower power and newer features versus P100 bandwidth; does not remove the need for power control |
| Bare unauthenticated shutdown API | **Rejected** | Unsafe remote power interruption and no workload guard |

## Proof of concept and acceptance evidence

1. **Inventory the actual target.** Record exact Z440/BIOS, NIC and MAC, RAM, GPU, driver, OS, model artifact/revision, quantization, context and inference backend. Do not use the thread's candidate specification as a substitute.
2. **Prove S5 WoL.** Enable and persist `Wake-on: g`, inspect BIOS WoL/PME and Deep Sleep/ErP behavior, then complete at least three controlled off → WoL → SSH cycles from the intended controller segment.
3. **Measure real latency and power.** Separately record POST, OS/driver start, full model load and first successful inference; measure wall draw in off, booting, idle and loaded states. Compare total energy with an equivalent always-on period.
4. **Prove authorization.** Positive start/stop/status tests must pass; unauthenticated, unauthorized, arbitrary-command, interactive-shell, PTY, port/agent/X11-forwarding and interactive-sudo attempts must fail. Verify that the shutdown identity cannot open a general shell or reuse its credential for tunneling.
5. **Prove workload safety.** An active inference/protected lock must block routine suspend/shutdown; an idle server must reach the confirmed target state.
6. **Prove readiness and concurrency.** `/ready` must not pass before weights are usable after either S5 boot or S3 resume. Simultaneous start requests must produce one coordinated wake attempt, bounded waiting and a useful `starting` response.
7. **Test failure handling.** Simulate no WoL response, slow model load, failed SSH and failed health checks; require bounded timeouts, accurate `fault`/`unknown` state and actionable logs.
8. **Evaluate the dedicated S3 track.** Complete every gate in [S3 suspend-to-RAM](#s3-suspend-to-ram-fast-resume-track-worth-evaluating), including repeated real-inference resume cycles and measured power. Test optional idle suspend/shutdown independently; otherwise retain S5.

## Open questions

- Which existing node should host the controller, and should the first implementation be PowerShell, C#/.NET or another small service?
- Is the first interface manual/operator-only, or should agents and inference clients request startup too?
- Which SSH-certificate, forced-command or mTLS pattern best fits the fleet identity model?
- What exact model-ready signal can distinguish loaded weights from a listening socket or lazy `mmap` process?
- What idle threshold, active-work signals and keep-awake override are appropriate?
- Does the actual NIC support reliable WoL from both S5 and S3 across the intended VLAN/L2 path?
- Are measured cold-start times acceptable, and does S3 provide stable enough P100 resume to justify its higher off-state draw?
- Do measured energy savings justify the controller's complexity compared with manual WoL/SSH?

## Exit criteria

Promote to 📋 Planned only after the actual hardware, security model and measured start/readiness/shutdown workflow support a specific ADR. Retire or keep the manual baseline if WoL is unreliable, safe authorization is disproportionately complex, startup latency is unacceptable, or measured savings do not justify operating the controller.
