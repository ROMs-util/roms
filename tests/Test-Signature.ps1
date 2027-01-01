# Test-Signature.ps1 - Unit tests for lib/util.ps1 signature verification
#
# Covers Test-RomsPackageSignature (author key over a .rms package) and
# Test-RomsIndexSignature (maintainer root key over a registry file).
# Self-contained: generates ephemeral RSA key pairs in a temp directory;
# no live environment required. When ROMS_TESTNET_ROOT points at rebuilt
# fixtures, additionally verifies the real signed-demo fixture through the
# same code path the installer uses.

$ErrorActionPreference = "Stop"

# Stub Write-Log (same pattern as Test-Utilities.ps1)
$script:LogLines = @()
function Write-Log {
    param([string]$Message, [string]$Level = "INFO", [string]$Source = "Manager")
    $script:LogLines += [PSCustomObject]@{ Level = $Level; Message = $Message }
}

. (Join-Path $PSScriptRoot "..\lib\util.ps1")

$script:Pass = 0
$script:Fail = 0
$script:Skip = 0
$script:TempDir = Join-Path ([System.IO.Path]::GetTempPath()) "roms_sig_test_$(Get-Random)"
New-Item -ItemType Directory -Path $script:TempDir -Force | Out-Null

function Report {
    param([bool]$Ok, [string]$Name, [string]$Detail = "")
    if ($Ok) { $script:Pass++; Write-Host "[PASS] $Name" }
    else { $script:Fail++; Write-Host "[FAIL] $Name -- $Detail" -ForegroundColor Red }
}

function Report-Skip {
    param([string]$Name, [string]$Reason)
    $script:Skip++
    Write-Host "[SKIP] $Name -- $Reason" -ForegroundColor Yellow
}

function New-TestKeyPair {
    param([string]$Name)
    $rsa = [System.Security.Cryptography.RSACryptoServiceProvider]::new(2048)
    $privPath = Join-Path $script:TempDir "$Name.key.xml"
    $pubPath = Join-Path $script:TempDir "$Name.pub.xml"
    [System.IO.File]::WriteAllText($privPath, $rsa.ToXmlString($true))
    [System.IO.File]::WriteAllText($pubPath, $rsa.ToXmlString($false))
    $rsa.Dispose()
    return @{ Priv = $privPath; Pub = $pubPath }
}

function Sign-File {
    param([string]$PrivXmlPath, [string]$FilePath, [string]$SigPath)
    $rsa = [System.Security.Cryptography.RSACryptoServiceProvider]::new()
    $rsa.FromXmlString((Get-Content $PrivXmlPath -Raw))
    $sig = $rsa.SignData([System.IO.File]::ReadAllBytes($FilePath), "SHA256")
    $rsa.Dispose()
    [System.IO.File]::WriteAllText($SigPath, [Convert]::ToBase64String($sig))
}

# --- package signature tests -------------------------------------------------
Write-Host "--- Test-RomsPackageSignature ---"

$keys = New-TestKeyPair "authorA"
$otherKeys = New-TestKeyPair "authorB"
$pkg = Join-Path $script:TempDir "tool.rms"
$origBytes = "synthetic package bytes"
[System.IO.File]::WriteAllText($pkg, $origBytes)
$sig = Join-Path $script:TempDir "tool.rms.sig"
Sign-File $keys.Priv $pkg $sig
$pubXml = Get-Content $keys.Pub -Raw

$r = Test-RomsPackageSignature -FilePath $pkg -SignatureFile $sig -AuthorPubKeyXml $pubXml
Report ($r -eq $true) "valid author signature accepted"

[System.IO.File]::WriteAllText($pkg, "tampered package bytes")
$r = Test-RomsPackageSignature -FilePath $pkg -SignatureFile $sig -AuthorPubKeyXml $pubXml
Report ($r -eq $false) "tampered package rejected"
[System.IO.File]::WriteAllText($pkg, $origBytes)

$r = Test-RomsPackageSignature -FilePath $pkg -SignatureFile $sig -AuthorPubKeyXml (Get-Content $otherKeys.Pub -Raw)
Report ($r -eq $false) "wrong author key rejected"

$r = Test-RomsPackageSignature -FilePath $pkg -SignatureFile (Join-Path $script:TempDir "absent.sig") -AuthorPubKeyXml $pubXml
Report ($r -eq $false) "missing signature file rejected"

$r = Test-RomsPackageSignature -FilePath $pkg -SignatureFile $sig -AuthorPubKeyXml ""
Report ($r -eq $false) "missing author key rejected"

[System.IO.File]::WriteAllText($sig, "not-base64!!")
$r = Test-RomsPackageSignature -FilePath $pkg -SignatureFile $sig -AuthorPubKeyXml $pubXml
Report ($r -eq $false) "corrupt signature rejected"

# --- index signature tests ----------------------------------------------------
Write-Host "`n--- Test-RomsIndexSignature ---"

$rootKeys = New-TestKeyPair "rootMaintainer"
$idx = Join-Path $script:TempDir "index.json"
$origIdx = '{"repo":{},"packages":[]}'
[System.IO.File]::WriteAllText($idx, $origIdx)
$idxSig = Join-Path $script:TempDir "index.json.sig"
Sign-File $rootKeys.Priv $idx $idxSig

$global:ROMS_TRUSTED_PUBKEY = Get-Content $rootKeys.Pub -Raw
$r = Test-RomsIndexSignature -FilePath $idx -SignatureFile $idxSig
Report ($r -eq $true) "valid root index signature accepted"

[System.IO.File]::WriteAllText($idx, '{"repo":{},"packages":[{"tampered":true}]}')
$r = Test-RomsIndexSignature -FilePath $idx -SignatureFile $idxSig
Report ($r -eq $false) "tampered index rejected"
[System.IO.File]::WriteAllText($idx, $origIdx)

$r = Test-RomsIndexSignature -FilePath $idx -SignatureFile (Join-Path $script:TempDir "absent.json.sig")
Report ($r -eq $false) "missing index signature rejected"

$global:ROMS_TRUSTED_PUBKEY = ""
$r = Test-RomsIndexSignature -FilePath $idx -SignatureFile $idxSig
Report ($r -eq $false) "missing trusted key rejected"

# --- real fixture check (optional) -------------------------------------------
Write-Host "`n--- fixture pipeline check (ROMS_TESTNET_ROOT) ---"
if ($env:ROMS_TESTNET_ROOT -and (Test-Path (Join-Path $env:ROMS_TESTNET_ROOT "signed-demo-1.0.0.rms"))) {
    $fPkg = Join-Path $env:ROMS_TESTNET_ROOT "signed-demo-1.0.0.rms"
    $fSig = "$fPkg.sig"
    $fPub = Get-Content (Join-Path $env:ROMS_TESTNET_ROOT "signed-demo-1.0.0.rms.pub") -Raw
    $r = Test-RomsPackageSignature -FilePath $fPkg -SignatureFile $fSig -AuthorPubKeyXml $fPub
    Report ($r -eq $true) "builder-signed fixture verifies with manager code"
} else {
    Report-Skip "fixture pipeline check" "ROMS_TESTNET_ROOT not set or fixtures not built"
}

# --- cleanup + summary --------------------------------------------------------
Remove-Item $script:TempDir -Recurse -Force -ErrorAction SilentlyContinue

Write-Host "`n=============================================="
Write-Host " RESULT: $script:Pass passed, $script:Fail failed, $script:Skip skipped"
Write-Host "=============================================="
if ($script:Fail -gt 0) { exit 1 } else { exit 0 }