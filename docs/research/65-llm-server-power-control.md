# 65 — On-Demand LLM Server Power Control

**Source**: [Gemini chat 49 — “Porównanie procesorów E2160 i Xeon E5-2680 v3”](https://gemini.google.com/share/07003ee39d40784b1ef2a9e32961bcc9?skid=ac3dec80-4a78-4b9e-8b50-4c93cd8c7b70)

Created and published 2026-12-31; conversation in Polish; **8 user turns**, captured 2026-12-31 and transcribed here in English.

**Scope**: Pentium E2160 versus Xeon E5-2680 v3; CPU/GPU idle power; Tesla T4 versus P100; the operator's proposed Wake-on-LAN and remote-shutdown program; estimated cold-start/model-load latency; and S3 suspend as a faster alternative. Feeds [idea 25 — LLM server power controller](../ideas/25-llm-power-controller.md) and supplements [research 60](60-llm-server.md) / [idea 23](../ideas/23-llm-server.md).

**Status**: 📝 Analysis — no controller, purchase, implementation or ADR. The operator's explicit direction is **on-demand operation**, with a small program that starts the workstation through Wake-on-LAN (WoL) and shuts it down on request.

> ⚠️ **Verification status**: this is an archive of AI-generated answers, not independent hardware research or a test report. The Z440 configuration is a candidate discussed in the thread, not evidence of an owned or tested machine. CPU/GPU idle draw, boot times, model sizes, memory bandwidth, S3 behavior and software compatibility are unverified estimates. Exact model artifacts, BIOS settings, NIC behavior, driver support and wall-power measurements must be checked on the actual hardware.

---

## Decision summary

| Question | Thread discussion | Current interpretation / status |
|---|---|---|
| Is the Pentium E2160 a useful comparison platform? | Two cores at 1.8 GHz, 65 W TDP and no AVX, versus a 12-core/24-thread Xeon with AVX2 | **Context only** — the Xeon/Z440 remains the relevant candidate; no purchase decision follows from this comparison |
| Which CPU idle states were described? | Core C0/C1/C1E/C3/C6 and package PC0/PC2/PC3/PC6/PC6R; BIOS and PCIe devices can prevent deep states | **Verification checklist**, not measured residency — inspect sysfs/`turbostat` and BIOS on the actual unit |
| What idle power should be expected? | Thread estimated Z440-class platform idle at 45–85 W without GPU load; P100 P8 at 25–30 W | **Unverified estimates** — measure at the wall with the exact RAM, GPU, disks and fans |
| Is Tesla T4 better than P100? | T4 favors efficiency and Tensor Cores; P100 favors memory bandwidth and may cost less | **Open alternative** — on-demand operation reduces the importance of idle draw but does not settle token/s, model fit or price |
| How should the server be powered? | Operator plans WoL start and remote shutdown on demand | **Leading operating model** — detailed controller concept captured in [idea 25](../ideas/25-llm-power-controller.md) |
| How should shutdown be exposed? | Dedicated SSH key with a forced command, or a small mTLS service; avoid an unauthenticated HTTP `/shutdown` | **Security requirement** — exact identity and authorization mechanism remain unselected |
| How long is cold start? | Thread estimated 35–55 s to service readiness, then roughly 45–95 s from WoL to ready for its example model/quantization combinations | **Unmeasured estimates** — record POST, OS, driver and full model-load times separately |
| Can S3 suspend replace S5 poweroff? | Thread claimed Z440 supports S3 and estimated 5–10 s resume, but warned about P100/CUDA resume failures | **Conditional experiment only** — S5 + WoL remains the safe baseline until repeated GPU/inference resume tests pass |

## §1 — E2160 versus E5-2680 v3

The opening comparison explains why the old Pentium is not a serious LLM-server candidate. Its lower TDP does not imply better performance per watt at the platform level.

| Parameter | Intel Pentium Dual-Core E2160 | Intel Xeon E5-2680 v3 |
|---|---|---|
| Segment / release | Budget desktop, Q2 2007 | Server/workstation, Q3 2014 |
| Architecture / process | Conroe-1M, Core, 65 nm | Haswell-EP, 22 nm |
| Socket | LGA 775 | LGA 2011-3 |
| Cores / threads | 2 / 2 | 12 / 24 |
| Base / turbo | 1.80 GHz / none | 2.50 / 3.30 GHz |
| Cache | 1 MB L2; no L3 | 30 MB L3 |
| Memory | DDR2 through chipset/FSB, 800 MT/s | Integrated quad-channel DDR4 up to 2133 MT/s, ECC |
| Instruction set | x86-64, SSE3, SSSE3 | Adds AVX2, FMA3, AES-NI, VT-x/VT-d |
| TDP | 65 W | 120 W |
| I/O claimed in thread | Legacy FSB platform | 40 PCIe 3.0 lanes; theoretical memory bandwidth up to 68 GB/s |

Gemini claimed roughly **3–4× single-thread** and **15–25× multi-thread** Xeon advantages, depending on workload and AVX2 use. These are not local benchmark results. Its practical conclusion was that the E2160 is suitable only for retro/very light systems, while the E5-2680 v3 remains usable for virtualization, compilation and as a GPU-server base.

## §2 — CPU C-states and idle-power estimates

### States described by the thread

- **Core states:** `C0` active; `C1`/`C1E` halted with C1E also reducing voltage/frequency; `C3` core clocks and L1/L2 stopped with cache flushed toward L3; `C6` deep power-down of the core.
- **Package states:** `PC0` active; `PC2` short package idle; `PC3` partial uncore shutdown while L3 remains powered; `PC6`/`PC6R` deepest package states. The answer distinguished retention and non-retention behavior but did not establish exact Z440 BIOS behavior.
- It said Haswell-EP does not expose the consumer C7/C8/C9/C10 states. Actual exposed states must be read from the machine rather than inferred from the CPU name.
- Deep package residency requires suitable core states and cooperation from memory, PCIe and other I/O controllers. BIOS power profiles, RDIMMs, NICs and GPUs can prevent it.

Commands supplied for verification:

```bash
# List states exposed for CPU 0
grep . /sys/devices/system/cpu/cpu0/cpuidle/state*/name

# Inspect residency; confirm that this turbostat version supports every requested column
sudo turbostat --Summary --show Pkg%pc2,Pkg%pc3,Pkg%pc6,CPU%c1,CPU%c3,CPU%c6 --interval 2
```

BIOS suggestions in the thread were to enable **Extended Idle Power States/C6**, set **Package C-State Limit** to `C6 (Non-Retention)` or `Auto`, and enable PCIe **ASPM**. These are items to inspect, not settings already applied.

### Power figures claimed in the thread

| Measurement | Xeon E5-2680 v3 | Pentium E2160 |
|---|---:|---:|
| Estimated CPU-only idle | ~8–25 W | ~8–15 W |
| Estimated whole-platform idle, without GPU load | ~45–85 W | ~35–65 W |
| TDP reference | 120 W | 65 W |

The answer emphasized that Intel does not publish one definitive idle number for these processors. VRM/PSU efficiency, C-states, RAM and PCIe devices dominate the wall figure. The proposed measurement method is a wattmeter or metering smart plug for the whole machine, compared with `turbostat`/RAPL package telemetry to expose PSU, VRM and board overhead.

## §3 — GPU sleep and Tesla T4 versus P100

### Sleep mechanisms described

- **P-states** reduce GPU/memory clocks and voltage. The thread used `P0` for full load and `P8`/`P12` for low-power idle, depending on architecture.
- **PCIe runtime D-states** range from `D0` active through `D3hot` to `D3cold`, where main power is largely removed.
- It claimed Pascal/Tesla P100 does not provide modern laptops' full hardware `D3cold` behavior and typically idles around **P8 at 25–30 W**. This needs verification with the exact card, driver and slot.
- NVIDIA **Persistence Mode** (`nvidia-smi -pm 1`) was described as a startup-latency versus idle-power trade-off, not a universal optimization.
- A PCIe device that remains active can also prevent deep CPU package C-states unless slot ASPM/runtime power management works.

Commands supplied:

```bash
nvidia-smi --query-gpu=name,pstate,power.draw,clocks.sm,clocks.mem --format=csv

# Replace 0000:03:00.0 with the actual GPU PCI address
cat /sys/bus/pci/devices/0000:03:00.0/power/runtime_status
```

`active` means runtime PM has not suspended the device; `suspended` indicates runtime suspension. This single file does not prove wall-power savings or CUDA readiness.

### Accelerator comparison in the thread

| Parameter | Tesla P100 PCIe 16 GB | Tesla T4 16 GB |
|---|---|---|
| Architecture | Pascal (2016) | Turing (2018) |
| Memory | 16 GB HBM2 | 16 GB GDDR6 |
| Memory bandwidth | **732 GB/s** | **320 GB/s** |
| Board power | 250 W | 70 W; thread said slot-powered without an extra cable |
| Estimated idle | ~25–30 W at P8 | ~8–12 W |
| Tensor Cores | None | Second generation; FP16/INT8/INT4 claimed |
| Modern kernel/ecosystem | Thread described limited support and possible fallbacks | Thread described better support in newer `vLLM`/`llama.cpp`/`SGLang` paths |
| Form / cooling | Full-height, passive; strong forced airflow required | Low-profile, single-slot, passive |
| Main advantage | Higher bandwidth for memory-bound token generation; often cheaper used | Much lower load/idle power and newer inference features |

For single-request LLM decoding, the thread argued that memory bandwidth often dominates, so P100 could generate more tokens/s despite T4's newer features. Both have 16 GB VRAM, so neither capacity alone fits the larger example models without system-RAM offload. T4 was favored for continuous 24/7 operation; P100 remained attractive for **on-demand** use, existing cooling/power arrangements, bandwidth and purchase price.

**No GPU selection is settled here.** Idea 23's P100/P40 workload hypotheses remain unchanged; T4 is an additional alternative requiring current pricing, exact model/backend benchmarks and driver-support verification. Claims about FlashAttention-2 and INT4 support must be checked against the selected backend build rather than inferred from the architecture table.

## §4 — Operator's on-demand controller concept

The operator stated: the server will be started on demand, and they plan a small program that powers on the workstation using **Wake-on-LAN** and shuts it down on request.

### Boundary conditions before writing the controller

1. **BIOS/UEFI:** enable Wake on LAN/Wake on PME; inspect Deep Sleep/ErP if it removes NIC power in S5; verify that the intended onboard or PCIe NIC receives power while off.
2. **Linux NIC:** `ethtool <iface>` should report `Wake-on: g`; check that NetworkManager, systemd or shutdown scripts do not clear it.
3. **Layer 2:** a Magic Packet is normally UDP port 7 or 9 to limited/subnet broadcast. Routers and VLANs do not necessarily forward it. The simplest design sends from an always-on controller in the same L2 segment, or uses a deliberate WoL relay/directed-broadcast configuration.
4. **Authenticated shutdown:** do not expose a bare HTTP `/shutdown`. The thread proposed either a dedicated SSH key with an `authorized_keys` forced command such as `command="sudo /sbin/shutdown -h now"`, or a small mTLS service using the existing private PKI. **The command alone is insufficient:** any implementation must also disable port/agent/X11 forwarding and PTY allocation, and invoke only an absolute, non-interactive sudo command. The hardened illustrative key and sudoers entries below are documentation additions made during review, not commands from the thread:

   ```text
   # authorized_keys — replace <public-key> and <operation> for each allowed action
   restrict,command="sudo -n /usr/local/sbin/llm-power <operation>" <public-key>

   # /etc/sudoers.d/llm-power — dedicated unprivileged service account only
   llmpower ALL=(root) NOPASSWD: /usr/local/sbin/llm-power poweroff, /usr/local/sbin/llm-power suspend
   ```

   `restrict` disables port, agent and X11 forwarding, PTY allocation, and execution of `~/.ssh/rc`; the forced command ignores any client-supplied command. The helper must be root-owned, not writable by `llmpower`, accept only fixed operations, and enforce the active-work guard. `sudo -n` prevents a password prompt or interactive escalation. Verify that shell, forwarding and PTY attempts fail before deployment. These restrictions align with [ADR 28](../decisions/28-fleet-admin-account-and-key.md); do not reuse the broadly privileged fleet key.
5. **Work guard:** before poweroff, check active inference/generation, a queue or lockfile, and optionally active SSH sessions.
6. **Readiness:** WoL success and a responding TCP port do not mean the model is loaded. Expose `off`/`booting`/`ready`/`busy` and avoid client retry storms while POST, OS, NVIDIA initialization and weight loading complete.
7. **Idle timeout:** optionally power off after no inference requests for a configurable interval and no conflicting activity, so a test does not leave the machine running indefinitely.

The thread's minimal C# example constructs a **102-byte** Magic Packet: six `0xFF` bytes followed by sixteen repetitions of the six-byte MAC address, sent with `UdpClient.EnableBroadcast = true`. Standard imports are added below for standalone readability. **Review correction:** the thread's separator-splitting parser overflows on dotted MACs such as `0011.2233.4455`; the example below normalizes separators, validates 12 hexadecimal digits, and parses fixed two-character octets:

```csharp
using System;
using System.Globalization;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Threading;
using System.Threading.Tasks;

static async Task SendMagicPacketAsync(
    string macAddress, IPAddress broadcastIp, int port = 9,
    CancellationToken ct = default)
{
    string hex = macAddress.Replace(":", "").Replace("-", "").Replace(".", "");
    if (hex.Length != 12 || !hex.All(Uri.IsHexDigit))
        throw new ArgumentException("Invalid MAC address.", nameof(macAddress));

    byte[] mac = Enumerable.Range(0, 6)
        .Select(i => byte.Parse(hex.Substring(i * 2, 2), NumberStyles.HexNumber))
        .ToArray();

    byte[] packet = new byte[6 + 16 * 6];
    Array.Fill(packet, (byte)0xFF, 0, 6);
    for (int i = 0; i < 16; i++)
        Buffer.BlockCopy(mac, 0, packet, 6 + i * 6, 6);

    using var client = new UdpClient { EnableBroadcast = true };
    await client.SendAsync(packet, new IPEndPoint(broadcastIp, port), ct);
}
```

This is only a packet-sending sketch, not a complete controller. It has no authorization, persistent state, shutdown guard, readiness probe, timeout, retry policy or audit trail. SSH.NET or an SSH subprocess was suggested for shutdown; no implementation language or controller host was selected.

## §5 — Estimated WoL-to-ready latency

The operator supplied this candidate setup: **HP Z440, E5-2680 v3, 4×16 GB DDR4-2133 (64 GB), Tesla P100 and Gen3 NVMe**. They named “Qwen 4 36B” and “Mistral 5 Nano,” linking `https://huggingface.co/mistralai/NemoChonk-Nano-95B-A7B-Preview`; Gemini's answer used **NemoChonk-Nano-95B-A7B**. The exact model names, revisions, architectures and artifacts are **not verified** and must not be treated as confirmed targets.

### Platform and loading estimates

- BIOS/POST, memory training and PCIe/P100 initialization: **~25–40 s**, sometimes ~45 s with full memory test/Option ROM.
- Linux/NVMe boot, systemd, NVIDIA driver and inference-engine startup: **~10–15 s**.
- Combined service-start estimate: **~35–55 s**, before model weights are ready.
- Gen3 NVMe sequential read: **~1.5–2.8 GB/s**; PCIe 3.0 x16 transfer toward P100: **~11–12 GB/s**. The thread considered NVMe, not PCIe VRAM transfer, the usual loading bottleneck.
- With 16 GB VRAM, the larger examples require hybrid VRAM/system-RAM placement. The nominal 80 GB combined memory is not all available for weights: OS, runtime buffers and KV cache also need headroom.

| Example named by Gemini | Quantization / claimed weight size | Claimed NVMe + RAM/VRAM load | Claimed total WoL-to-ready |
|---|---|---:|---:|
| Qwen 4 ~36B | Q4_K_M, ~21–23 GB | ~10–16 s | **~45–70 s** |
| Qwen 4 ~36B | Q8_0, ~38 GB | ~18–25 s | **~55–80 s** |
| NemoChonk-Nano-95B-A7B | Q4_K_M/IQ4, ~54–57 GB | ~25–38 s | **~60–95 s** |

The thread warned that Q5/Q6 variants of the large example could cause swap or OOM on this candidate. It described the large model as MoE and expected lower active compute than a dense model of equal total parameters, but gave no verified artifact or benchmark.

For automation, it recommended **full weight pre-load before `/health` returns 200**. With `mmap`, a server may report ready before pages are faulted in, leaving the first request stalled; `--no-mmap` was mentioned as a `llama.cpp` comparison point. Enabling Z440 Fast Boot and disabling unused SATA/PXE/Option ROM initialization was claimed to save another 10–15 s, also unmeasured.

## §6 — S3 suspend-to-RAM alternative

Gemini said the HP Z440 supports **S3** in hardware/BIOS, but this must be confirmed on the exact unit and BIOS. Its proposed checks were:

```bash
cat /sys/power/state       # thread expected "mem" to be listed
cat /sys/power/mem_sleep   # thread expected [deep], not only s2idle
```

If `deep` is available but `s2idle` is selected, it suggested the kernel parameter `mem_sleep_default=deep`. BIOS guidance was to enable S3 under Advanced → Power Management Options and disable Deep Sleep/ErP where that would conflict with WoL/PME.

### Claimed benefit and risks

| Mode | Thread estimate | Main caveat |
|---|---|---|
| S5 poweroff + WoL | ~60–90 s to ready; ~1–2 W off | Safe baseline; full POST/OS/model initialization |
| S3 suspend + WoL | ~5–10 s to service resume; ~6–10 W at wall | RAM remains powered; P100/NVIDIA context may fail and weights may still need reloading |

The thread warned that Pascal/P100 can lose CUDA context or hang the driver after S3 unless `nvidia-suspend.service`, `nvidia-resume.service` and `nvidia-hibernate.service` are correctly configured. It also suggested checking `/etc/modprobe.d/nvidia-power-management.conf` for:

```conf
options nvidia NVreg_PreserveVideoMemoryAllocations=1
```

That option and the required services must be validated against the actual driver version; preserving video-memory allocations does not by itself prove model or CUDA-context restoration.

The proposed experiment was `systemctl suspend`, WoL resume, `nvidia-smi`, one short inference request and `dmesg`, repeated for **2–3 cycles**. Only stable repeated results would justify S3; CUDA/PCIe errors leave **S5 + WoL** as the fallback.

## Alternatives and disposition

| Option | Verdict | Reason |
|---|---|---|
| Continuous 24/7 operation | Not the operator's current direction | Avoidable idle draw; remains a baseline if startup latency or controller complexity outweighs savings |
| **S5 poweroff + WoL + guarded SSH/mTLS shutdown** | **Leading baseline** | Matches the operator's request and avoids S3 GPU-resume uncertainty; requires NIC/S5 and L2 verification |
| S3 suspend + WoL | Conditional experiment | Potentially much faster resume, but higher off-state draw and unproven P100/CUDA resume stability |
| Tesla T4 instead of P100 | Open hardware alternative | Lower power/newer features versus P100 bandwidth; on-demand use weakens the idle-power argument but not the benchmark requirement |
| Dedicated SSH forced command | Candidate shutdown mechanism | Small and auditable; exact key/certificate restrictions and sudoers policy need design |
| Small mTLS status/power service | Candidate alternative | Useful for structured status and existing private PKI; more moving parts than SSH |
| Unauthenticated HTTP shutdown endpoint | **Rejected** | Allows anyone who can reach it to interrupt workloads |

## Open questions

- What are the actual Z440 BIOS, NIC, MAC address, S5 WoL behavior, PCIe ASPM and C-state capabilities?
- Where does the always-on controller live, in which language, and how does it reach the server's L2 segment?
- Which fleet identity authorizes start/stop/status, and how are arbitrary-command execution and unauthenticated access prevented?
- Is startup manual only, or should an inference request trigger it? What timeout and single-flight behavior prevent retry storms?
- What measured idle interval and active-work checks make automatic shutdown safe?
- What are the exact model artifacts, quantizations, context sizes, memory placements and measured WoL-to-first-token times?
- Does P100 resume reliably from S3 with the selected driver, or should S3 be rejected?
- Do measured token/s, total cost and current availability change the P100/P40/T4 comparison in idea 23?
- What manual recovery path exists if WoL, SSH, the controller or the inference health endpoint fails?

## Source

https://gemini.google.com/share/07003ee39d40784b1ef2a9e32961bcc9?skid=ac3dec80-4a78-4b9e-8b50-4c93cd8c7b70
