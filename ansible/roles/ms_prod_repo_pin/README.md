# ms_prod_repo_pin

Pins the Microsoft prod APT repository (`packages-microsoft-prod`, installed by `azure_arc`) to the keyring the package ships: `signed-by=/usr/share/keyrings/microsoft-prod.gpg`.

Microsoft rotated the repo signing key; a source list without `signed-by` makes libapt's cache update fail hard (`NO_PUBKEY`), which breaks any apt task with `update_cache` on the host — while the `apt-get` CLI only warns, so the breakage stays invisible until Ansible runs.

## Files

- `tasks/main.yml` — two `stat` guards + one idempotent `replace`.

## Parameters

None.

## Notes

- Guarded: a no-op on hosts without the repo (both `stat` guards must pass).
- **Include it first** in any playbook that can reach a host with `packages-microsoft-prod` installed, so the repair runs before the first apt cache refresh. `azure_arc` also includes it right after adding the repo, so a fresh install is pinned immediately.
- Idempotent: the `replace` regex only matches a deb line without `signed-by`; once pinned it no-ops.

---

[← Roles index](../README.md) · [← Ansible](../../README.md)
