# Diagnose `.internal` name resolution from a Windows workstation.
#
# Why this exists: `.internal` is authoritative on Technitium (192.168.2.240).
# A client that resolves through any other device inherits whatever that device
# does with the name. The Tenda router, for example, round-robins between two
# upstreams and returns NXDOMAIN on every second query, so the same name appears
# to work or fail at random - and Windows caches whichever answer it got.
#
# This checks the client's own resolver stack, which is what the browser uses.

$names = @('homelab.oc.internal', 'homelab-oc.internal')
$authoritative = '192.168.2.240'
$problems = @()

Write-Host "=== 1. Which DNS servers does this PC use? ===" -ForegroundColor Cyan
$dns = Get-DnsClientServerAddress -AddressFamily IPv4 |
    Where-Object { $_.ServerAddresses } |
    Select-Object InterfaceAlias, ServerAddresses
$dns | Format-Table -AutoSize

foreach ($entry in $dns) {
    foreach ($server in $entry.ServerAddresses) {
        if ($server -eq $authoritative) { continue }
        $reach = Test-NetConnection -ComputerName $server -Port 53 `
            -InformationLevel Quiet -WarningAction SilentlyContinue
        if (-not $reach) {
            $problems += "DNS server $server ($($entry.InterfaceAlias)) does not answer on port 53 - likely a typo"
        } else {
            $problems += "DNS server $server ($($entry.InterfaceAlias)) is not Technitium - .internal answers depend on it"
        }
    }
}

Write-Host "=== 2. Resolve both names with the system resolver ===" -ForegroundColor Cyan
foreach ($n in $names) {
    Write-Host "--- $n"
    try {
        Resolve-DnsName -Name $n -Type A -DnsOnly -ErrorAction Stop |
            Select-Object Name, Type, IPAddress, NameHost | Format-Table -AutoSize
    } catch {
        Write-Host ("    FAILED: " + $_.Exception.Message) -ForegroundColor Red
        $problems += "$n did not resolve"
    }
}

Write-Host "=== 3. TCP reachability to edge:443 ===" -ForegroundColor Cyan
foreach ($n in $names) {
    $r = Test-NetConnection -ComputerName $n -Port 443 -InformationLevel Quiet -WarningAction SilentlyContinue
    Write-Host ("{0,-24} tcp443={1}" -f $n, $r)
    if (-not $r) { $problems += "$n is not reachable on 443" }
}

Write-Host "=== 4. TLS + HTTP, trusting only what the OS trusts ===" -ForegroundColor Cyan
foreach ($n in $names) {
    try {
        $resp = Invoke-WebRequest -Uri "https://$n/global/health" -Method GET `
            -SkipHttpErrorCheck -TimeoutSec 15 -ErrorAction Stop
        # 401 is the expected answer: the origin requires basic auth, so it proves
        # DNS + TLS + routing worked. Only 200 would mean auth is switched off.
        Write-Host ("{0,-24} status={1}" -f $n, [int]$resp.StatusCode)
    } catch {
        Write-Host ("{0,-24} ERROR: {1}" -f $n, $_.Exception.Message) -ForegroundColor Red
        $problems += "$n failed the HTTPS request"
    }
}

Write-Host ""
if ($problems.Count -eq 0) {
    Write-Host "All checks passed. 401 is the expected response - it is the basic-auth challenge." -ForegroundColor Green
} else {
    Write-Host "Problems found:" -ForegroundColor Yellow
    $problems | ForEach-Object { Write-Host "  - $_" -ForegroundColor Yellow }
    Write-Host ""
    Write-Host "Fix: set this adapter DNS to $authoritative only, then run 'ipconfig /flushdns'." -ForegroundColor Yellow
}
