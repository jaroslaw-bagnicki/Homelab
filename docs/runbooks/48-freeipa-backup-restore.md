# FreeIPA Guest Backup and Restore — Proxmox `vzdump` to a Local Directory

> Back up and restore the lab's **directory server**: FreeIPA on VM **250** (`ipa.internal`, realm
> `LAB.INTERNAL`) on the `pve2` node, using Proxmox's own `vzdump` — a full image of the guest, scheduled
> by `pvescheduler`, retained by `prune-backups` and restored with `qmrestore`. Target for now: `pve2`'s
> `local` directory, a **temporary** stand-in until the NAS exists — see **This is a bridge** below.
> Decision: [ADR 43](../decisions/43-freeipa-domain-realm.md) · Backup policy:
> [ADR 49](../decisions/49-backup-3-2-1-strategy.md) · Tracker:
> [#164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) M2.
>
> ⚠ **Scope.** One guest, one job, one drill. **Not** covered: other guests, and the NAS and off-site
> legs — see **This is a bridge**. Nothing here changes FreeIPA's configuration.
>
> ⚠ **Execution note.** §1 lists what to check before creating anything. §5 restores a copy while the
> real server keeps running, so it is deliberate, bounded work — and the copy is destroyed the same day.

## Why

**The lab is about to make one virtual machine a single point of failure.** FreeIPA is the directory the
lab's Linux hosts will authenticate against and take their login policy from. Today only the server
exists: no host has joined as a client, and no login policy is enforced anywhere.

The step that changes that is enrolment. The first client to join makes every later login depend on this
guest, so the question to settle *before* it happens is not "can this be backed up" but "can it be brought
back" — and the only honest answer to that is a restore that has actually been performed.

What is lost if VM 250 is lost and cannot be restored:

| Piece | Consequence |
|---|---|
| **User, host, HBAC and `sudo` records** (LDAP) | The accounts *and* the login policy itself. A rebuilt server starts empty |
| **Kerberos keys** | No tickets. Directory users fail as soon as their cached credentials expire — local break-glass accounts keep working, which is why they stay ([ADR 28](../decisions/28-fleet-admin-account-and-key.md)) |
| **The Dogtag CA and its private key** | The server's own certificate — and later the LDAPS certificate Authentik binds with — becomes unverifiable, and every leaf under that CA must be reissued through another offline signing ceremony ([runbook 41](41-deploy-freeipa-server.md) §7) |

All three live inside the guest, which is why the artefact is a **full image of the VM**: it captures them
together rather than as three backups that have to agree with each other. Proxmox supplies that image,
along with the schedule, the retention and the restore — nothing here is hand-built.

## This is a bridge

The target below is `pve2`'s **`local`** directory — the hypervisor's own disk, on the node that runs the
guest. That is **copy 1 standing in for a backup**, and it is deliberately temporary:

- **It expires when the NAS share exists.** At the OMV → TrueNAS cutover the job's storage is repointed
  (one property, **When the NAS exists** below) and the retention returns to ADR 49's window.
- **Copies 2 and 3 do not exist meanwhile.** [ADR 49](../decisions/49-backup-3-2-1-strategy.md) places the
  guest backups on the NAS and replicates that copy off-site; neither leg is built, so the workload is
  **not** 3‑2‑1 compliant during the bridge.
- **ADR 49 is not amended for it.** A one-to-two-week bridge with a stated expiry is an operational
  state, not a settled decision — it belongs here and in `overview.md`, not in the decision log. The ADR
  applies again once the share exists.

## 1. Preflight

On `pve2`:

```sh
pveversion                                            # record it — restore must match the same PVE major
qm config 250 | grep -E '^(agent|ide2|scsi0|net0)'    # agent on, cloud-init drive present, disk 16G
qm guest cmd 250 network-get-interfaces               # agent answers — fsfreeze depends on it
pvesm status --storage local                          # active, type dir
pvesm list local --content backup                     # what is already in the dump area
df -h /var/lib/vz                                     # the binding constraint — see §4
pvesh get /cluster/backup --output-format yaml        # no existing job may already target VM 250
```

> **Executed 2026-11-28** — `pve-manager/9.2.26/41a0e2e09b9e6f9d` (kernel `7.0.14-28-pve`), measured on
> `pve2`:
>
> | Check | Output |
> |---|---|
> | `qm config 250` | `agent: enabled=1` · `ide2: local:250/vm-250-cloudinit.qcow2,media=cdrom` · `scsi0: local-lvm:vm-250-disk-0,size=16G` · `net0: virtio=BC:24:11:FF:E4:23,bridge=vmbr0` · `memory: 3072` · `cores: 2` |
> | agent | ✅ answers, reports `192.168.2.250` |
> | `qm list` | only `250 ipa running 3072 16.00` — **251 free** |
> | `pvesm status` | `local dir active 40589800 / 10384740 / 28110980 (25.58%)` · `local-lvm lvmthin active 56905728 / 3915114 / 52990613 (6.88%)` |
> | `pvesm list local` | empty — no artefact in the dump area |
> | `df -h /var/lib/vz` | `39G 10G 27G 27% /` |
> | `pvesh get /cluster/backup` | `[]` — no job targets 250 |
>
> Two checks not in the list above earned their place at execution time: **VMID 251 must be free**
> (`qm list`), and `free -h` showed **7.5 Gi total with 5.0 Gi used and 2.5 Gi available** — the drill's
> second 3 GB guest on the same node, which §5 has to live with on a busy `pve2`.

VM 250's disk sits on `local-lvm` (LVM-thin). That is **not** a requirement for `snapshot` mode — a
Proxmox live backup provides snapshot-like semantics on any storage type — but thin, discard-capable
storage is what makes the optional fleecing scratch space usable if guest I/O during the copy ever
becomes a problem. The job below does not enable fleecing.

## 2. Create the job

UI: **Datacenter → Backup → Add**. One job, these values:

| Field | Value |
|---|---|
| Node / Storage | `pve2` / `local` |
| Virtual machine | `250` (`ipa`) only |
| Schedule | daily, `02:30` |
| Selection mode | `snapshot` — live backup; the guest agent calls `guest-fsfreeze-freeze` / `thaw` |
| Compression | `zstd` (fastest of lzo/gzip/zstd, multi-threaded) |
| Retention | `prune-backups keep-daily=7` — sized in §4, not ADR 49's window |
| Repeat missed | **on** — catches up if `pve2` was off at 02:30 |
| Notes-template | `{{guestname}} {{node}}` (records what the artefact belongs to) |

The same job through the API, if you prefer it scripted:

```sh
pvesh usage /cluster/backup --verbose        # confirm the property names on this PVE version first
pvesh create /cluster/backup \
  --node pve2 --storage local --vmid 250 --enabled 1 \
  --schedule '02:30' --mode snapshot --compress zstd \
  --prune-backups keep-daily=7 --repeat-missed 1
```

Verify it landed as cluster configuration, not host-local state:

```sh
cat /etc/pve/jobs.cfg
pvesh get /cluster/backup
```

Jobs live in `/etc/pve/jobs.cfg` and are executed by `pvescheduler`; both nodes see the same file.

> **Executed 2026-11-28** — created through the API path, id `cb498751-e59c-4355-8636-912f1001cbbd`.
> `/etc/pve/jobs.cfg` and `pvesh get /cluster/backup` agree while `pvesh create` printed no output of its
> own:
>
> ```text
> vzdump: cb498751-e59c-4355-8636-912f1001cbbd
>         schedule 02:30
>         compress zstd
>         enabled 1
>         mode snapshot
>         node pve2
>         notes-template {{guestname}} {{node}}
>         prune-backups keep-daily=7
>         repeat-missed 1
>         storage local
>         vmid 250
> ```
>
> `next-run: 1795919400` — 02:30 the following day, so nothing was waited for: §3's manual run is the
> artefact of record.

## 3. Verify the first artefact

Do not wait for 02:30 — run one by hand and read the result:

```sh
vzdump 250 --storage local --mode snapshot --compress zstd --prune-backups keep-daily=7
```

Then:

```sh
ls -lh /var/lib/vz/dump/vzdump-qemu-250-*
zstd -t /var/lib/vz/dump/vzdump-qemu-250-<UTC>.vma.zst   # compressed stream reads back whole
pvesm list local --content backup
pvesh get /nodes/pve2/tasks --limit 5 --output-format yaml
```

`zstd -t` is not a substitute for §5 — it proves the file was not truncated on its way to the target, not
that the guest inside it is sound. It is the cheap check that fails in seconds instead of at restore time.

> **Executed 2026-11-28 11:56:38 UTC** — `/var/lib/vz/dump/vzdump-qemu-250-2026_11_28-11_56_38.vma.zst`,
> **1.71 GB** (`pvesm` counts 1,834,807,297 bytes); `zstd -t` exits clean and reports `3993224704 bytes`
> of decompressed stream.
>
> ```text
> INFO: issuing guest-agent 'fs-freeze' command
> INFO: starting backup via QMP command
> INFO: issuing guest-agent 'fs-thaw' command
> INFO:  100% (16.0 GiB of 16.0 GiB) in 32s, read: 733.6 MiB/s, write: 78.2 MiB/s
> INFO: backup is sparse: 12.28 GiB (76%) total zero data
> INFO: transferred 16.00 GiB in 32 seconds (512.0 MiB/s)
> INFO: archive file size: 1.71GB
> INFO: pruned 0 backup(s)
> INFO: Finished Backup of VM 250 (00:00:33)
> ```
>
> Freeze **and** thaw are both named, the task ends `OK`, and the whole copy took 33 s — comfortably
> inside the space §4 sets aside for the run. That headroom was never tested: a quiet guest on
> discard-capable storage copies at 512 MiB/s, and a busy one will not.

Record three things in the execution record at the bottom:

1. **the artefact size** — this number, not an estimate, decides §4;
2. whether the task log names the **fs-freeze / thaw** steps. If the guest agent could not freeze, the
   log says so; a silent absence of those lines is a warning, not a success;
3. the **filename timestamp** (UTC), so a later check can tell a fresh artefact from a stale one.

## 4. Capacity and retention

`local` on `pve2` is **40.6 GB with ~30.8 GB free**, and it is the node's **root** filesystem.
`pvescheduler` runs as root, so a retention window that outruns free space does not merely fail a
backup — it can fill `/` on the hypervisor that hosts the domain.

With §3's measured size `S`:

| Retention | Approximate footprint | Fits today |
|---|---|---|
| `keep-daily=7` | 7 × S | yes if `7S` leaves ≥ 5 GB free |
| `keep-daily=7,keep-weekly=4` | up to 11 × S | only for a small `S` |
| ADR 49's window (7 daily + 4 weekly + 6 monthly) | up to 17 × S | **no** — that is the NAS's job |

Leave room for the run itself, not only for what it leaves behind. A `dir` target cannot snapshot, so
Proxmox holds guest writes aside while the job copies; a long backup needs free space beyond the finished
artefact. A backup that dies halfway because the target filled is the same outcome as no backup.

Start with `keep-daily=7` and revisit when the real `S` is known. If 7 copies do not fit, reduce to
`keep-daily=3` — a shorter window beats a full root filesystem.

Protect the copy you mean to keep so no prune run can take it — but keep **exactly one** protected
artefact. Protection is an exemption from `prune-backups`, not a copy of it: every newly protected artefact
is one the retention will never delete, so protecting afresh each cycle without releasing the previous one
makes the table above wrong within a week.

> **Amended 2026-11-29 — the rotation is automated, no manual step.** The `backup_sentinel` role
> (deployed by `playbook-pve2.yml`) installs `/usr/local/sbin/freeipa-sentinel-rotate` plus a systemd
> timer (`freeipa-sentinel-rotate.timer`, daily 03:15, `Persistent=true`) on `pve2`. After each 02:30
> `vzdump` run the script lists VM 250's artefacts, takes the newest, **verifies it before touching any
> flag** (size floor 1 GiB — the measured artefact is ~1.71 GiB — plus `zstd -t` on `.zst` files), then
> **protects the verified newest first and only then releases the previous sentinel**, so at least one
> prune-exempt copy exists at every instant. On any verification failure the flags are left untouched and
> the error lands in the journal under tag `freeipa-sentinel-rotate` (shipped to VictoriaLogs by Fluent
> Bit). The rule of thumb holds: after each verified run, **the most recent artefact is the protected
> sentinel**.
>
> Manual fallback (troubleshooting only) — the same steps by hand:
>
> ```sh
> pvesm list local --content backup --vmid 250     # newest artefact + task log check (§3)
> pvesh set /nodes/pve2/storage/local/content/<new-volid>  --protected 1
> pvesh set /nodes/pve2/storage/local/content/<old-volid>  --protected 0   # only after the new one verifies
> ```
>
> That sentinel is the copy §5 restores from, so the order is not cosmetic: never leave zero protected
> copies. Count it against free space as well — it sits *outside* the `keep-daily` window, so
> `df -h /var/lib/vz` right after the first rotation is the number to trust.

> **Executed 2026-11-28** — `S = 1.71 GiB`, so the planned footprint is `8S` (7 daily + the out-of-window
> sentinel) ≈ **14 GB against 26 G free**: `keep-daily=7` stands, and the `keep-weekly=4` variant
> (~19 GB) was rejected as too close to the edge. Protection is not in the UI-only path — it went in as
> `pvesh set /nodes/pve2/storage/local/content/<volid> --protected 1`, after which
> `pvesh get … --content backup --vmid 250` reported `protected: 1`. No unprotect step ran: the dump area
> was empty beforehand, so this artefact is the first sentinel. Post-copy `df -h /var/lib/vz`:
> `39G 12G 26G 32% /`.

## 5. The restore drill

The gate. Throwaway guest, destroyed the same day — a second KDC and CA answering on the LAN is an
incident waiting to happen.

### 5a. Restore it, with the link down

```sh
ls -t /var/lib/vz/dump/vzdump-qemu-250-*.vma.zst | head -1      # newest artefact

qmrestore /var/lib/vz/dump/vzdump-qemu-250-<UTC>.vma.zst 251 \
  --storage local-lvm --unique                                  # fresh MACs, no identity clash
qm set 251 --net0 virtio=<MAC from --unique>,bridge=vmbr0,link_down=1
qm set 251 --ipconfig0 ip=192.168.2.251/24,gw=192.168.2.1      # .251 is inside the 25x block (ADR 31)
qm cloudinit update 251                                        # rewrite the drive — without this the guest starts as .250
qm start 251
```

`qm set` only edits the pending configuration; `qm cloudinit update` is what regenerates the cloud-init
drive the guest actually reads. Skipping it is the one failure mode this section cannot absorb.

**Confirm the address before the guest can touch the wire — from the drive, not the agent.** The agent
runs over virtio-serial and answers with the link down, but NetworkManager does not activate a
carrier-less profile, so `network-get-interfaces` reports `eth0` with **no address at all**. The check
that does work is the drive itself:

```sh
qm cloudinit dump 251 network     # must carry 192.168.2.251 and the --unique MAC
```

If it still carries `.250`, the drive was not regenerated — `qm shutdown 251`, correct `--ipconfig0`,
`qm cloudinit update 251` again, start again. Nothing leaked: the link is down.

> **Executed 2026-11-28** — `qmrestore` read `17179869184` bytes with `sparse bytes 13188972544 (76.8%)`
> in 60 s, creating `local-lvm:vm-251-disk-0` and `vm-251-cloudinit`; `--unique` assigned MAC
> `BC:24:11:35:A7:30`, which is what the second `qm set --net0` must reuse (the first `qm set` is where a
> drill usually breaks). With the link still down, `qm cloudinit dump 251 network` carried exactly:
>
> ```text
> name: eth0   mac_address: 'bc:24:11:35:a7:30'
> subnets: - type: static   address: '192.168.2.251'   netmask: '255.255.255.0'   gateway: '192.168.2.1'
> nameserver: 192.168.2.240   search: internal
> ```
>
> `qm guest cmd 251 network-get-interfaces` answered, but reported `eth0` with **no `ip-addresses`** — the
> carrier-less profile never activates, which is why the drive is the pre-link check. After the link came
> up the same command returned `192.168.2.251`.

### 5b. Enable the link and get in

```sh
qm set 251 --net0 virtio=<same MAC>,bridge=vmbr0     # drops link_down
ssh -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no fleetadm@192.168.2.251
```

Two failures appeared here on the first run, both artefacts of the drill rather than of the restore —
worth knowing before they are mistaken for a broken backup:

- **`Host key verification failed`** — the guest's host certificate names `.250`, not the drill address,
  so the plain `ssh` above is refused. Bypass the check; this is a throwaway LAN copy, not a fleet node
  whose identity matters.
- **`pki-tomcatd@pki-tomcat` is `failed`** — its post-start probe (`ipa-pki-wait-running` →
  `ipa.internal:8080`) ran while the NIC had no carrier and logged `Network is unreachable` on a loop
  until systemd timed the unit out. The CA is intact; restart the unit once the link is up:
  `systemctl restart pki-tomcatd@pki-tomcat` (came back `active` and passed §5c).

### 5c. Prove the directory — against itself only

The restored guest carries the live server's configuration, including a `/etc/hosts` entry and Kerberos
discovery that point at **`.250` — the running DC**. Pin both before testing, or the drill proves the
wrong server's health:

```sh
# resolve ipa.internal to the restored copy
sudo sed -i 's/^192\.168\.2\.250[[:space:]]\+ipa\.internal.*/192.168.2.251 ipa.internal ipa/' /etc/hosts

# a self-contained Kerberos config: no DNS discovery, no path to the live KDC
sudo tee /root/drill-krb5.conf >/dev/null <<'EOF'
[libdefaults]
  default_realm = LAB.INTERNAL
  dns_lookup_realm = false
  dns_lookup_kdc = false
  rdns = false
  forwardable = true
[realms]
  LAB.INTERNAL = {
    kdc = 192.168.2.251
    admin_server = 192.168.2.251
  }
[domain_realm]
  .lab.internal = LAB.INTERNAL
  lab.internal = LAB.INTERNAL
  ipa.internal = LAB.INTERNAL
EOF

# the drill ccache is its own file: RHEL's system krb5.conf defaults to KEYRING
DRILL="env KRB5_CONFIG=/root/drill-krb5.conf KRB5CCNAME=FILE:/tmp/drill-ccache"
sudo $DRILL kinit admin && sudo $DRILL klist
sudo $DRILL kinit m1test          # password from AKV freeipa-test-user-password, fed on stdin
sudo $DRILL ipa user-find --pkey-only | head
sudo $DRILL ipa ca-show ipa | grep -iE 'Subject DN|Issuer DN'
sudo $DRILL ipa ca-show ipa | sed -n 's/^ *Certificate: //p' | base64 -d | openssl x509 -noout -serial
sudo getcert list | grep -c MONITORING
```

Both drill-config additions are load-bearing, and omitting either fails *late* with a misleading error:

- **`forwardable = true`** — the IPA WebUI authenticates the user, then binds to LDAP by constrained
delegation on the user's own ticket. A non-forwardable TGT makes the server answer
`401 Unauthorized` while `krb5kdc.log` reports `EVIDENCE_TKT_NOT_FORWARDABLE`.
- **`ipa.internal = LAB.INTERNAL`** — without it the SPN realm falls back to the domain's last label,
so the client asks for `HTTP/ipa.internal@INTERNAL` and the KDC has no such realm
(`ccselect can't find appropriate cache`), which also surfaces as a 401.

Pass conditions:

| Check | Expected |
|---|---|
| `kinit admin` / `kinit m1test` | succeed against `.251` |
| `ipa user-find` | returns the directory users (`admin`, `m1test`) |
| `ipa ca-show ipa` | serial, decoded from the certificate, **identical** to runbook 41 §11 — the CA came back, not a new one |
| `getcert list` | the same `MONITORING` count as the source (9 at M1) |

A different CA serial means the artefact predates the signed CA or was taken from a differently-configured
server. Stop and investigate — every certificate under that CA is otherwise untrusted.

> **Executed 2026-11-28** — every check passed, with the KDC pinned to `.251`:
>
> | Check | Output |
> |---|---|
> | `kinit admin` | `rc=0` — `krbtgt/LAB.INTERNAL@LAB.INTERNAL`, 11/28 12:06 → 11/29 11:21 |
> | `kinit m1test` | `rc=0` — fresh TGT 12:09 |
> | `ipa user-find --pkey-only` | `2 users matched` — `admin`, `m1test` |
> | `ipa ca-show ipa` | `Subject DN: CN=Certificate Authority,O=LAB.INTERNAL` · `Issuer DN: CN=Homelab Internal CA` |
> | serial, decoded | `368CFCE5393D43159345FC04C42719DC` — **identical** to runbook 41 §11 |
> | `getcert list` | `9` × `MONITORING` |
>
> The trail to those two config defects is kept because each one looks like a *directory* failure:
> `ipa ping` returned `401` and `httpd/error_log` said `SASL(-1) … Credential cache is empty`; `KRB5_TRACE`
> showed the request going out as `HTTP/ipa.internal@INTERNAL`, and after the mapping was added
> `krb5kdc.log` reported `EVIDENCE_TKT_NOT_FORWARDABLE`. Meanwhile
> `ldapsearch -Y GSSAPI -H ldaps://ipa.internal` bound as `admin@LAB.INTERNAL` throughout — the restored
> directory was healthy the whole time, and the failure sat in the drill's client config.

### 5d. Destroy it

```sh
qm stop 251 && qm destroy 251
```

> **Executed 2026-11-28** — `qm destroy 251 --purge 1` (the added flag also clears the leftover
> cloud-init snippet/state): `Logical volume "vm-251-cloudinit" successfully removed`,
> `Logical volume "vm-251-disk-0" successfully removed`, `purging VM 251 from related configurations`.
> Afterwards `qm list` showed only `250 ipa running`, and `local-lvm` was back to `3915114 KiB` used — the
> exact pre-drill figure. The live guest kept the same PID from before the drill to after it.

Record the outcome in the execution record at the bottom. A restore that passed every check above is what
closes milestone **M2** of [#164](https://github.com/jaroslaw-bagnicki/Homelab/issues/164) — nothing else
in this runbook does.

## 6. Failure visibility

A backup nobody checks is a rumour. Nothing alerts you yet, so check by hand:

- **Task log** — `pvesh get /nodes/pve2/tasks --limit 20` or UI *pve2 → Task History*; a failed `vzdump`
  is an `ERROR` entry with the reason (usually free space).
- **Freshness** — the newest `vzdump-qemu-250-*` timestamp must be within ~24 h. One `ls -t` a week.
- **Partials after a failure** — a `vzdump` that dies mid-copy leaves a half-written
  `vzdump-qemu-250-*` on the target, and `prune-backups` only understands filenames, so it stays. Delete
  it by hand after any `ERROR`; otherwise it quietly consumes the space §4 counted as headroom.
- **Not automated yet** — Proxmox's notification system can route job failures and Netdata already
  watches `pve2`, but wiring either is a follow-up, not part of this bridge. Say so rather than assume
  coverage.

## When the NAS exists

Out of scope here. The share becomes Proxmox storage on `pve2`, the job's `storage` property is
repointed at it, and retention returns to [ADR 49](../decisions/49-backup-3-2-1-strategy.md)'s window
(7 daily + 4 weekly + 6 monthly). Nothing else in the job changes.

## Verification checklist

- [x] preflight clean; agent answers; `local` accepts `backup` content (empty before the first artefact);
      no job already targets 250 (§1)
- [x] job created: `snapshot`, `zstd`, `keep-daily=7`, `repeat-missed`, VM 250 → `local` (§2)
- [x] job visible in `/etc/pve/jobs.cfg` and `pvesh get /cluster/backup` (§2)
- [x] first artefact produced by hand; **size recorded** (1.71 GiB); `zstd -t` passes; freeze/thaw
      visible in the task log (§3)
- [x] retention sized against the measured size, with headroom on `/` and room for the run itself (§4)
- [x] one protected sentinel — rotated automatically after each verified run by the `backup_sentinel` timer on `pve2`; never zero protected copies (§4, amended 2026-11-29)
- [x] restore: VM 251, `--unique`, link **down** first, `qm cloudinit dump 251 network` confirms `.251`
      before the link comes up (§5a)
- [x] `qm cloudinit update 251` run after `--ipconfig0` and before `qm start` (§5a)
- [x] `kinit admin` + `kinit m1test` against the restored copy, with `/etc/hosts` and KDC pinned to it (§5c)
- [x] `ipa ca-show ipa` serial matches runbook 41 §11 (§5c)
- [x] drill guest destroyed the same day (§5d)
- [x] bridge and its expiry stated in `docs/overview.md` (*Not Scheduled*) and plan 01 (see **This is a
      bridge** above)

## Execution record

**Executed 2026-11-28** against `pve2` (PVE `9.2.26`, kernel `7.0.14-28-pve`).

| Item | Result |
|---|---|
| §1 preflight | ✅ agent on and answering, cloud-init drive present, `local` active with `backup` content, `/var/lib/vz` 26.8 GiB free, `local-lvm` 50.5 GiB free, no job on 250 |
| §3 artefact | `vzdump-qemu-250-2026_11_28-11_56_38.vma.zst`, **1,834,807,297 bytes (1.71 GiB)**, `zstd -t` clean, 76% sparse, 33 s |
| Freeze/thaw | ✅ `issuing guest-agent 'fs-freeze'` … `'fs-thaw'` in the task log, task status `OK` |
| §4 retention | `keep-daily=7` — 8 × 1.71 GiB ≈ 14 GB against 26 G free, well inside the 5 G headroom rule |
| Sentinel | the 11:56 artefact protected; no other protected copy existed (`local` was empty) |
| §2 job | `cb498751-e59c-4355-8636-912f1001cbbd`, `snapshot`/`zstd`/`keep-daily=7`/`repeat-missed`, next run 02:30 |
| §5a restore | ✅ VM 251 from the artefact, `--unique` MAC `BC:24:11:35:A7:30`, `local-lvm`, 60 s |
| §5c `kinit` | ✅ `admin` and `m1test` both succeed against `.251` with the KDC pinned |
| §5c directory | ✅ `ipa user-find` → `admin`, `m1test`; `getcert list` → 9 × `MONITORING` |
| §5c CA serial | ✅ `368CFCE5393D43159345FC04C42719DC` — identical to runbook 41 §11, not re-keyed |
| §5d destroy | ✅ VM 251 destroyed same day; `local-lvm` back to 3,915,114 KiB used; VM 250 untouched |

Four defects the dry run exposed, all fixed above:

1. **`forwardable = true` was missing** from the drill `krb5.conf` — `ipa` answered 401 while
   `krb5kdc.log` said `EVIDENCE_TKT_NOT_FORWARDABLE` (§5c).
2. **No `ipa.internal` → `LAB.INTERNAL` mapping** — the SPN realm resolved to `INTERNAL`, so the client
   never found a cache and `ipa ping` fell back to 401 (§5c).
3. **The agent cannot confirm the address with the link down** — NetworkManager keeps a carrier-less
   profile inactive, so the check is `qm cloudinit dump 251 network`, not `network-get-interfaces` (§5a).
4. **`pki-tomcatd` fails its post-start probe** while the NIC is down (`Network is unreachable` → systemd
   timeout); restart it after the link comes up (§5b).

Host memory is the tight constraint: with the live guest running, `pve2` sat at ~7.0/7.5 GiB used with
swap engaged while the drill guest ran. It completed, but a second 3 GB guest is close to the node's
limit — note it before scheduling a drill on a busier `pve2`.
