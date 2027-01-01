# Test-RegistryResolution.ps1 - Registry package resolution tests
# Covers: an entry whose version is not SemVer 2.0 must never win resolution by
# position, and its skip must be visible (one WARN per lookup, not silent).
# Runs entirely on a fake cache in a temp folder; nothing touches a real install.

$ErrorActionPreference = 'Stop'
$script:PassCount = 0
$script:FailCount = 0

function Report {
    param([string]$Name, [bool]$Ok, [string]$Detail)
    if ($Ok) {
        $script:PassCount++
        Write-Host "[PASS] $Name"
    } else {
        $script:FailCount++
        Write-Host "[FAIL] $Name  --  $Detail"
    }
}

# --- Test environment: fake cache, real lib functions ---
$testCache = Join-Path ([System.IO.Path]::GetTempPath()) ("roms-resolution-test-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testCache -Force | Out-Null

# Real functions under test. core.ps1 re-points the standard globals when it
# loads, so the fake cache must be assigned AFTER these dot-sources.
. (Join-Path $PSScriptRoot "..\lib\core.ps1")
. (Join-Path $PSScriptRoot "..\lib\semver.ps1")
. (Join-Path $PSScriptRoot "..\lib\orchestrator.ps1")
$global:ROMs_CACHE = $testCache

# Route the lookup to the fake channel only; count WARN lines instead of writing them.
function Get-RomsActiveChannelIdentifiers { return @("test") }
$script:WarnCount = 0
function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    if ($Level -eq "WARN") { $script:WarnCount++ }
}

function New-FakeIndex {
    param([string[]]$Versions)
    $pkgs = foreach ($v in $Versions) {
        [ordered]@{ name = "helper"; version = $v; architecture = "all"; downloadUrl = "https://example.test/helper.rms" }
    }
    $doc = [ordered]@{
        repo        = [ordered]@{ schemaVersion = "1.1.1"; channel = "test" }
        packages    = @($pkgs)
    }
    ($doc | ConvertTo-Json -Depth 6) | Set-Content -Path (Join-Path $testCache "test.index.json") -Encoding utf8
}

# 1. banana/1.0.0/2.0.0 in all six orders: the valid 2.0.0 must win, one WARN each.
$orders = @(
    @("banana", "1.0.0", "2.0.0"),
    @("banana", "2.0.0", "1.0.0"),
    @("1.0.0", "banana", "2.0.0"),
    @("2.0.0", "banana", "1.0.0"),
    @("1.0.0", "2.0.0", "banana"),
    @("2.0.0", "1.0.0", "banana")
)
foreach ($order in $orders) {
    New-FakeIndex -Versions $order
    $script:WarnCount = 0
    $pkg = Get-RomsRegistryPackage -Name "helper" -Constraint "*"
    Report "unreadable entry loses regardless of position [$($order -join ', ')]" ((($null -ne $pkg) -and ($pkg.version -eq "2.0.0")) -and ($script:WarnCount -eq 1)) "resolved='$($pkg.version)' warns=$($script:WarnCount)"
}

# 2. Only the unreadable entry: no resolution, one WARN.
New-FakeIndex -Versions @("banana")
$script:WarnCount = 0
$pkg = Get-RomsRegistryPackage -Name "helper" -Constraint "*"
Report "only-unreadable entry returns nothing with one WARN" (($null -eq $pkg) -and ($script:WarnCount -eq 1)) "resolved='$($pkg.version)' warns=$($script:WarnCount)"

# 3. Valid forms still resolve and do not warn (no false positives).
New-FakeIndex -Versions @("1.2.3-beta.1", "1.2.3+build.5", "1.2.2")
$script:WarnCount = 0
$pkg = Get-RomsRegistryPackage -Name "helper" -Constraint "*"
Report "valid SemVer forms resolve to the highest build" ((($null -ne $pkg) -and ($pkg.version -eq "1.2.3+build.5")) -and ($script:WarnCount -eq 0)) "resolved='$($pkg.version)' warns=$($script:WarnCount)"

# 4. Pinned and ranged constraints behave exactly as before.
New-FakeIndex -Versions @("1.0.0", "2.0.0")
$pkg = Get-RomsRegistryPackage -Name "helper" -Constraint "=2.0.0"
Report "pinned constraint still resolves" (($null -ne $pkg) -and ($pkg.version -eq "2.0.0")) "resolved='$($pkg.version)'"
$pkg = Get-RomsRegistryPackage -Name "helper" -Constraint ">=1.0.0"
Report "ranged constraint still resolves to highest" (($null -ne $pkg) -and ($pkg.version -eq "2.0.0")) "resolved='$($pkg.version)'"

# 5. Empty version entry: skipped with a WARN instead of a parameter-binding crash.
New-FakeIndex -Versions @("", "1.0.0")
$script:WarnCount = 0
$pkg = Get-RomsRegistryPackage -Name "helper" -Constraint "*"
Report "empty version entry is skipped with one WARN" ((($null -ne $pkg) -and ($pkg.version -eq "1.0.0")) -and ($script:WarnCount -eq 1)) "resolved='$($pkg.version)' warns=$($script:WarnCount)"

# Cleanup
Remove-Item $testCache -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ""
Write-Host "----- Test-RegistryResolution.ps1 Summary -----"
Write-Host "PASSED: $script:PassCount"
Write-Host "FAILED: $script:FailCount"
if ($script:FailCount -gt 0) { exit 1 }
exit 0
