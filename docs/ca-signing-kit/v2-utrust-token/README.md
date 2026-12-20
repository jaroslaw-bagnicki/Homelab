# v2 — token signing kit (dormant)

> 🪦 **FreeIPA CA signing retired 2026-12-20** — `New-IpaCa.ps1` and the `ipa-ca.*` artifacts below
> belonged to the withdrawn domain ([ADR 55](../../decisions/55-withdraw-freeipa-domain.md)); kept as
> history, retirement record in [runbook 52 §9](../../runbooks/52-retire-freeipa-domain.md). Root and
> intermediate signing are unaffected.

> ⏸ **Dormant — do not run.** This kit is complete and correct, but the token it needs does not exist
> in the lab yet. The plain-NFC uTrust 905601 was rejected on 2026-11-14 (its PIV applet cannot
> generate a key — [research 54 §9](../../research/54-utrust-fido2-nfc-piv-root-diagnostic.md)).
> It becomes active when a **uTrust FIDO2 NFC+** or **YubiKey 5** arrives; until then use the
> [IronKey kit](../v1-ironkey/README.md). See the [parent README](../README.md).

The root CA's private key lives **inside a uTrust FIDO2 NFC+ Security Key** (PIV slot 9C) and cannot
be exported. This kit is how you use it: create the root once, then sign the CAs that sit under it.

> **The plain-NFC 905601 does not work** — its PIV applet answers AID select but cannot generate a key
> ([research 54 §9](../../research/54-utrust-fido2-nfc-piv-root-diagnostic.md)). `Test-uTrustKey.ps1`
> gates this: a missing Card Capability Container (`5FC107`) means stop. Use an **NFC+** or a YubiKey 5.

## The mental model

```
root key  ── lives in the uTrust Security Key, never leaves it, PIN per signature
   │
   ├── signs ── step-ca intermediate   (1 year, key in pve1's TPM)   ← re-signed annually
   └── signs ── FreeIPA CA             (1 year, key on the IPA guest)
```

Two things follow from that picture, and they explain the whole kit:

- **Creating the root happens once, ever.** Replacing a root is a trust rotation — every client
  re-trusts, both CAs are re-signed, the old root is removed by hand. There is no "re-run".
- **Signing the CAs is the repeating job.** That is the annual ceremony, and it is what the scripts
  are mostly for.

## The scripts

| Script | What it does | How often |
|---|---|---|
| [`Test-uTrustKey.ps1`](Test-uTrustKey.ps1) | Read-only health check: PKCS#11 token, **PIV applet capability (CCC)**, tooling, and whether a root key exists. Enters no PIN, writes nothing to the card. | before every ceremony |
| [`New-Root.ps1`](New-Root.ps1) | Creates the 10-year root on the uTrust Security Key: replaces factory credentials, generates the key in slot 9C, writes and verifies the certificate, proves it can sign. | **once, ever** |
| [`New-Intermediate.ps1`](New-Intermediate.ps1) | Signs `intermediate_ca.csr` → `intermediate_ca.crt`, then machine-checks the result. | every year |
| [`New-IpaCa.ps1`](New-IpaCa.ps1) | Signs `ipa.csr` → `ipa-ca.crt`, then machine-checks the result. | when the FreeIPA CA is built or re-signed |

Every script does the same three things: **check the inputs**, **do the one operation**, **verify the
result before letting you keep it**. A failed check leaves the previous certificate untouched and
discards the bad one, so nothing unfit to install is ever carried away.

## Where it runs

**Inside WSL (Ubuntu), on the Windows 11 workstation.** Windows cannot see the uTrust Security Key
directly — it is handed to WSL with `usbipd`. That is the only place the key is reachable, so that is
where the scripts run.

```sh
wsl
cd ~/ca-signing-kit/v2-utrust-token
pwsh ./Test-uTrustKey.ps1
```

The scripts need `pcscd`, OpenSC and `step` installed in WSL — [01-setup.md](01-setup.md) does that
once.

## The flow

1. **Set up** — [01-setup.md](01-setup.md). Install the tooling in WSL, put `step` and
   `step-kms-plugin` in the kit, attach the uTrust Security Key. Do this once.
2. **Check the uTrust Security Key** — `pwsh ./Test-uTrustKey.ps1`. All checks must pass.
3. **Create the root** — `pwsh ./New-Root.ps1`, **once ever** — [02-root.md](02-root.md).
4. **Sign the intermediate** — `pwsh ./New-Intermediate.ps1` — [03-sign.md](03-sign.md). This is the
   repeating ceremony, annual re-sign included.
5. **Sign the FreeIPA CA** — `pwsh ./New-IpaCa.ps1`, when M1 needs it — [03-sign.md](03-sign.md).
6. **Carry back the public certificates** and put the uTrust Security Key in the safe.

## What you carry back

All public — none of it is secret:

| File | Installed by |
|---|---|
| `root_ca.crt` | [runbook 39](../../runbooks/39-trust-private-ca.md) — the trust anchor for the fleet and workstations |
| `intermediate_ca.crt` | [runbook 35 §7](../../runbooks/35-deploy-step-ca.md) — the CA serving LAN TLS |
| `ipa-ca.crt` | [runbook 41](../../runbooks/41-deploy-freeipa-server.md) — the FreeIPA CA |

## Files

| File | Notes |
|---|---|
| `intermediate-ca.tpl` | signing template for the step-ca intermediate — a copy of the versioned source in `ansible/workloads/step-ca/files/`; change both or neither |
| `ipa-ca.tpl` | signing template for the FreeIPA CA |
| `step` | the `step` CLI — **not in git**, added by [01-setup.md](01-setup.md) |
| `step-kms-plugin` | the CGO PKCS#11 plugin — **not in git**, added by [01-setup.md](01-setup.md) |
| `intermediate_ca.csr` | produced on the CA host by the key in `pve1`'s TPM ([runbook 35 §6](../../runbooks/35-deploy-step-ca.md)) — **not in git**, bring the file |
| `ipa.csr` | produced on the IPA guest by `ipa-server-install --external-ca` — **not in git**, bring the file |
| `root_ca.crt`, `intermediate_ca.crt`, `ipa-ca.crt` | ceremony output — **not in git** |
| [`docs/`](docs) | vendor documents — the Key Manager manual (its support matrix is why the plain-NFC 905601 cannot work) and the uTrust datasheets; see [research 54 §9](../../research/54-utrust-fido2-nfc-piv-root-diagnostic.md) |

## If something goes wrong

| Symptom | What to do |
|---|---|
| `step` fails with `Permission denied` | You are running the kit straight off a USB stick. FAT32, exFAT and NTFS have no executable bit, so `chmod` does nothing there. Copy the kit to a real filesystem first — [01-setup.md](01-setup.md). |
| `step-kms-plugin was not found on PATH` | The plugin is missing from the kit. The stock `step` is a static build that execs it for every `pkcs11:` URI — see [01-setup.md](01-setup.md). |
| `Test-uTrustKey.ps1` fails the PIV or PKCS#11 check | OpenSC cannot drive this card. Fix the WSL setup ([01-setup.md](01-setup.md)) — every script here rejects native Windows and hard-codes the Linux OpenSC module path, so there is no Windows fallback. If the applet itself is the problem, use the active IronKey kit. |
| A `FAIL` line appears during signing | Stop and carry nothing away. The uTrust Security Key is untouched and re-signing the same CSR is safe; any certificate already on disk was left as it was. |
| `No smart card reader` | `pcscd` is not running, or the uTrust Security Key is not attached to WSL. `sudo service pcscd start`; for WSL, `usbipd attach --wsl --busid <busid>`. |

## Reference

- [ADR 38](../../decisions/38-private-ca-hierarchy-and-custody.md) — the hierarchy: 10-year offline root, 1-year TPM-bound intermediate
- [ADR 42](../../decisions/42-pki-topology-sibling-cas.md) — the two sibling CAs under one root
- [runbook 46](../../runbooks/46-adopt-utrust-piv-root-custody.md) — adopting the uTrust Security Key as root custody
- [research 54](../../research/54-utrust-fido2-nfc-piv-root-diagnostic.md) — the hardware diagnostic, verified command shapes
- [runbook 35](../../runbooks/35-deploy-step-ca.md) — producing the CSR and installing the intermediate
- [runbook 41](../../runbooks/41-deploy-freeipa-server.md) — the FreeIPA CA ceremony
