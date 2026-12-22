import io

def readlines(p):
    with io.open(p, encoding='utf-8', newline='') as f: return f.readlines()
def writelines(p, ls):
    with io.open(p, 'w', encoding='utf-8', newline='') as f: f.writelines(ls)

def check(ls, idx, expect_prefix):
    assert ls[idx].startswith(expect_prefix), f"line {idx+1}: expected {expect_prefix!r}, got {ls[idx][:60]!r}"

# ============ runbook 54 (bottom-up) ============
p = 'docs/runbooks/54-deploy-authentik.md'
ls = readlines(p)

# --- conflict 640–649: Follow-ups MFA bullet -> theirs (negate:false) + runbook 56 pointer
check(ls, 639, '<<<<<<< HEAD')
check(ls, 643, '=======')
check(ls, 648, '>>>>>>> origin/docs/runbook-54-execution')
assert 'negate: true' in ls[640] and 'negate: false' in ls[644]
new_followup = [
"  `negate: false`, order 20) so the stage applies **only to members**, with\n",
"  `not_configured_action: deny` — members without a device are refused, non-members\n",
"  (`akadmin`) keep the password-only path — once `akadmin` has a token or a tested\n",
"  break-glass route (§7 gap, 2026-12-20). Deliberately deferred until runbook 56 §1 makes the\n",
]
ls[639:649] = new_followup

# --- big conflict 476–616: rescope deletion wins (HEAD side empty)
# find it fresh after the edit above
start = next(i for i, l in enumerate(ls) if l.startswith('<<<<<<< HEAD') and ls[i+1].startswith('======='))
end = next(i for i, l in enumerate(ls) if l.startswith('>>>>>>> origin/docs/runbook-54-execution') and i > start)
assert end - start > 100, f"big conflict span unexpected: {start}..{end}"
assert '## 8. OIDC application' in ''.join(ls[start:end]), "expected §8 content on theirs side"
ls[start:end+1] = []

# --- conflict 451–468 region: Recommended shape -> theirs (negate:false) + runbook 56 pointers
start = next(i for i, l in enumerate(ls) if l.startswith('<<<<<<< HEAD'))
end = next(i for i, l in enumerate(ls) if l.startswith('>>>>>>> origin/docs/runbook-54-execution') and i > start)
head_side = ''.join(ls[start+1:end]).split('=======')[0]
assert 'negate: true' in head_side and 'Recommended shape' in head_side
new_shape = [
"> **Recommended shape (deferred — runbook 56 §1, not applied):** prefer per-stage scoping over a\n",
"> custom flow. Add a second policy binding to that stage: a group policy on `homelab-ssh`\n",
"> with **`negate: false`** at order 20 — bindings are ANDed with the built-in expression,\n",
"> so the stage then applies **only to members**: with `not_configured_action` set to\n",
"> `deny` (or `configure`) a member without a device is refused (or forced to enrol),\n",
"> while non-members — `akadmin` — keep the password-only break-glass path. Enforce\n",
"> strictly only once `akadmin` has a token or a tested break-glass route exists — and\n",
"> only after runbook 56 §1 makes the certificate gate real.\n",
]
ls[start:end+1] = new_shape
writelines(p, ls)

# ============ overview ============
p = 'docs/overview.md'
ls = readlines(p)
# bottom conflict first (status board ~line 100)
start = next(i for i, l in enumerate(ls) if l.startswith('<<<<<<< HEAD'))
end = next(i for i, l in enumerate(ls) if l.startswith('>>>>>>> origin/docs/runbook-54-execution') and i > start)
assert 'Authentik IdP (milestone 3)' in ls[start+1] and '§1–§8 done' in ls[end-1]
ls[start:end+1] = [
"| **Authentik IdP (milestone 3)** | ⭐⭐⭐ | **§1–§8 done 2026-12-20** — stack healthy, `auth.internal` live, uTrust FIDO2 WebAuthn MFA enrolled + verified, `akadmin` break-glass verified, operator user fully provisioned, step-ca OIDC gate proven both directions; runbook 54 complete at §7 — consumers (SSO/Proxmox first · step-ca · Netdata · backup) in runbooks 55–58, milestone 4 (#166) = runbook 56 | [#226](https://github.com/jaroslaw-bagnicki/Homelab/issues/226) · [ADR 44](decisions/44-authentik-identity-provider.md) · [runbook 54](runbooks/54-deploy-authentik.md) · runbooks 55–58 |\n",
]
# top conflict (LXC 250 row): take HEAD side (§1–§7 done)
start = next(i for i, l in enumerate(ls) if l.startswith('<<<<<<< HEAD'))
end = next(i for i, l in enumerate(ls) if l.startswith('>>>>>>> origin/docs/runbook-54-execution') and i > start)
assert 'LXC 250' in ls[start+1] and '§1–§7 done' in ls[start+1] and '§1–§6 done' in ls[end-1]
ls[start:end+1] = [ls[start+1]]
writelines(p, ls)

# ============ CHANGELOG ============
p = 'CHANGELOG.md'
ls = readlines(p)
start = next(i for i, l in enumerate(ls) if l.startswith('<<<<<<< HEAD'))
end = next(i for i, l in enumerate(ls) if l.startswith('>>>>>>> origin/docs/runbook-54-execution') and i > start)
block = ls[start:end+1]
assert len(block) == 6, f"changelog conflict block unexpected: {len(block)} lines"
# keep HEAD docs entry (block[1]) + theirs fixed feat entry (block[4])
assert block[1].startswith('- **(docs)** Scope') and block[4].startswith('- **(feat)** Authentik stage 3 executed §1–§8')
ls[start:end+1] = [block[1], block[4]]
writelines(p, ls)

# ============ runbook 56: apply the §8-heading fix that lived in the deleted region ============
p = 'docs/runbooks/56-authentik-stepca.md'
s = io.open(p, encoding='utf-8', newline='').read()
old = '(§1 applied; refusal gate proven, member test pending)'
assert s.count(old) == 1, "runbook 56 heading fix anchor missing"
s = s.replace(old, '(§1 applied; refusal and member gates proven)')
io.open(p, 'w', encoding='utf-8', newline='').write(s)

print('MERGE RESOLVED')
