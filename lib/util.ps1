# util.ps1 - Shared native .NET primitives and helper functions

# ---------------------------------------------
# CRYPTOGRAPHY ()
# Computes SHA256 hash of a file using native .NET (version-independent).
# Uses streaming to handle large files without memory bloat.
# Returns uppercase hex string, or $null if file doesn't exist.
# ---------------------------------------------
function Get-RomsFileHash {
    param([Parameter(Mandatory=$true)][string]$FilePath)

    if (-not (Test-Path $FilePath)) { return $null }

    $fileStream = $null
    try {
        # Native .NET Implementation (Universal Support)
        $fileStream = [System.IO.File]::OpenRead($FilePath)
        $sha256 = [System.Security.Cryptography.SHA256]::Create()
        $hashBytes = $sha256.ComputeHash($fileStream)
        $fileStream.Close()
        
        return [System.BitConverter]::ToString($hashBytes).Replace("-", "").ToUpper()
    } finally {
        if ($fileStream) { $fileStream.Dispose() }
    }
}

# ---------------------------------------------
# INDEX SIGNATURE CHECK
# Checks that a registry file was signed by the maintainer's root key.
# HOW IT WORKS:
# 1. The trusted public key comes from lib\trusted_key.xml (loaded into $global:ROMS_TRUSTED_PUBKEY by core.ps1).
# 2. The signature is read from -SignatureFile (base64, one line).
# 3. RSA + SHA-256 is verified over the exact bytes of -FilePath.
# Returns $true only when the signature is valid. Every other case (no key, no signature file,
# unreadable signature, wrong signature) logs an ERROR and returns $false.
# Example: Test-RomsIndexSignature -FilePath .\mainnet.json -SignatureFile .\mainnet.json.sig
# ---------------------------------------------
function Test-RomsIndexSignature {
    param([string]$FilePath, [string]$SignatureFile)

    if (-not $global:ROMS_TRUSTED_PUBKEY) {
        Write-Log "The trusted public key (lib\trusted_key.xml) is missing, so $FilePath cannot be verified." "ERROR"
        return $false
    }
    if (-not (Test-Path -LiteralPath $SignatureFile)) {
        Write-Log "No signature file for $FilePath." "ERROR"
        return $false
    }

    $rsa = $null
    try {
        $rsa = [System.Security.Cryptography.RSACryptoServiceProvider]::new()
        $rsa.FromXmlString($global:ROMS_TRUSTED_PUBKEY)
        $sig = [Convert]::FromBase64String((Get-Content -LiteralPath $SignatureFile -Raw).Trim())
        $full = (Resolve-Path -LiteralPath $FilePath).ProviderPath
        return $rsa.VerifyData([System.IO.File]::ReadAllBytes($full), "SHA256", $sig)
    } catch {
        Write-Log "Signature check could not be completed for ${FilePath}: $($_.Exception.Message)" "ERROR"
        return $false
    } finally {
        if ($rsa) { $rsa.Dispose() }
    }
}

# ---------------------------------------------
# PATH CONTAINMENT
# Throws (sentinel "containment") when -Path is not inside -Root; otherwise returns the full path.
# Example: Assert-RomsWithinRoot -Path (Join-Path $dest $entry.FullName) -Root $dest
# ---------------------------------------------
function Assert-RomsWithinRoot {
    param([Parameter(Mandatory=$true)][string]$Path, [Parameter(Mandatory=$true)][string]$Root)
    $fullPath = [System.IO.Path]::GetFullPath($Path)
    $fullRoot = [System.IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    if (-not $fullPath.StartsWith($fullRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        Write-Log "Blocked unsafe path outside root: $Path" "ERROR"
        throw [System.Security.SecurityException]::new($global:ROMS_REASON_CONTAINMENT)
    }
    return $fullPath
}

# ---------------------------------------------
# FILE IO ()
# Writes text content to a file using native .NET (prevents encoding corruption).
# Creates parent directory automatically if it doesn't exist.
# Uses specified encoding (default UTF-8) to avoid PowerShell quote-mangling.
# ---------------------------------------------
function Set-RomsFileContent {
    param(
        [Parameter(Mandatory=$true)][string]$FilePath,
        [Parameter(Mandatory=$true)][string]$Content,
        [Parameter(Mandatory=$false)][System.Text.Encoding]$Encoding = [System.Text.Encoding]::UTF8
    )

    try {
        # Ensure parent directory exists
        $dir = Split-Path $FilePath
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

        # Native .NET Write (Prevents encoding/quote corruption)
        [System.IO.File]::WriteAllText($FilePath, $Content, $Encoding)
    } catch {
        throw "Failed to write file '$FilePath': $($_.Exception.Message)"
    }
}
# ---------------------------------------------
# NETWORKING ()
# Resolves a download URL template by replacing placeholders with package metadata.
# Replaces <name>, <version>, <architecture>, <filename> in the template string.
# Returns the fully resolved URL ready for Invoke-RestMethod or file copy.
# ---------------------------------------------
function Get-RomsResolvedUrl {
    param(
        [Parameter(Mandatory=$true)][string]$Template,
        [Parameter(Mandatory=$true)][PSCustomObject]$Package
    )
    
    if (-not $Template) { return "" }
    
    # Filename fallback: use metadata if exists, otherwise split URL leaf, otherwise generate standard name
    $filename = if ($Package.filename) { $Package.filename } else { Split-Path $Package.downloadUrl -Leaf }
    if (!$filename -or $filename -eq "") { 
        $filename = "$($Package.name)_$($Package.architecture)-v$($Package.version).rms" 
    }

    # : Replace ALL occurrences of placeholders
    $url = $Template
    $url = $url.Replace("<name>", $Package.name)
    $url = $url.Replace("<version>", $Package.version)
    $url = $url.Replace("<architecture>", $Package.architecture)
    $url = $url.Replace("<filename>", $filename)
    
    return $url
}

# ---------------------------------------------
# Assert-RomsSecureUrl
# Enforces HTTPS for all web requests to prevent MITM attacks.
# Allows plain HTTP ONLY for loopback/localhost testing.
# ---------------------------------------------
function Assert-RomsSecureUrl {
    param([Parameter(Mandatory=$true)][string]$Url)

    if ($Url -like "http:*") {
        try {
            $uri = [System.Uri]$Url
            if ($uri.Scheme -eq "http") {
                $hostName = $uri.Host
                if ($hostName -ne "localhost" -and $hostName -ne "127.0.0.1" -and $hostName -ne "[::1]") {
                    throw "Insecure download URL blocked: '$Url'. Only HTTPS is permitted (TLS Enforcement)."
                }
            }
        } catch {
            throw "Invalid or insecure download URL: '$Url'. $_"
        }
    }
}

# ---------------------------------------------
# ARGUMENT RECOVERY (Raw Input Recovery)
# Captures arguments from the environment tunnel or raw command line.
# Preserves symbols like '>', '^', and '~' by parsing the raw string.
# Returns a high-fidelity array of arguments.
# ---------------------------------------------
function Get-RomsRawArguments {
    param([array]$FallbackArgs = @())

    # Ensure FallbackArgs is at least an empty array
    if ($null -eq $FallbackArgs) { $FallbackArgs = @() }

    try {
        # 1. TUNNEL RECOVERY: Capture literal input from the protected CMD tunnel.
        $raw = $env:ROMS_RAW_ARGS
        
        # Extract everything after the 'roms' command in the raw shell string
        if (-not [string]::IsNullOrWhiteSpace($raw) -and $raw -match 'roms(?:\.bat)?["\s]+(.*)$') {
            $raw = $Matches[1].Trim()
            # Remove trailing quote from shell wrapping (cmd /c)
            if ($raw -match '^(.*)"$') { $raw = $Matches[1].Trim() }
        }

        # 2. SHELL OPERATOR GUARD: Truncate at first unquoted delimiter (&, |, ;)
        # We allow '>' and '<' to pass through because they are used in SemVer ranges
        # and are required for the Mirror Pipe redirection detection in the Manager.
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            $cleanRaw = ""
            $inQuote = $false
            for ($i = 0; $i -lt $raw.Length; $i++) {
                $char = $raw[$i]
                if ($char -eq '"') { $inQuote = -not $inQuote }
                if (-not $inQuote -and ($char -match '[&|;]')) { break }
                $cleanRaw += $char
            }
            $raw = $cleanRaw.Trim()
        }

        # 3. CLEAR TUNNEL
        $env:ROMS_RAW_ARGS = $null
        
        # 4. Fallback to [Environment]::CommandLine if tunnel is missing
        if ([string]::IsNullOrWhiteSpace($raw)) {
            $rawEnv = [Environment]::CommandLine
            $anchor = $global:EntryScriptPath
            if (-not [string]::IsNullOrWhiteSpace($anchor)) {
                $index = $rawEnv.IndexOf($anchor)
                if ($index -ne -1) {
                    $raw = $rawEnv.Substring($index + $anchor.Length).Trim()
                    # Robust quote stripping (Leading AND Trailing)
                    if ($raw.StartsWith('"')) { $raw = $raw.Substring(1).Trim() }
                    if ($raw.EndsWith('"')) { $raw = $raw.Substring(0, $raw.Length - 1).Trim() }
                } else {
                    # Anchor not found (e.g. -EncodedCommand elevation relaunch)
                    # Trust the FallbackArgs which were splatted in.
                    return $FallbackArgs
                }
            }
        }

        if ([string]::IsNullOrWhiteSpace($raw)) { return $FallbackArgs }

        # 5. Regex Tokenization (Standard Pattern)
        $regex = '(?i)"([^"]*)"|([^\s]+)'
        $matches = [regex]::Matches($raw, $regex)
        
        $result = @()
        foreach ($m in $matches) {
            $token = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }
            $result += $token
        }
        
        if ($result.Count -eq 0) { return $FallbackArgs }
        return ,$result
    } catch {
        return $FallbackArgs
    }
}

# ---------------------------------------------
# PACKAGE SIGNATURE CHECK
# Checks a package against its author's public key. The key comes from the registry index,
# which was already verified with the maintainer's root key, so it can be trusted.
# HOW IT WORKS:
# 1. Read the author key (RSA public key, XML form) and the base64 signature file.
# 2. Verify RSA + SHA-256 over the exact bytes of the package.
# Returns $true only when the signature is valid. Every other case (no key, no signature file,
# unreadable signature, wrong signature) logs an ERROR and returns $false.
# Example: Test-RomsPackageSignature -FilePath .\tool.rms -SignatureFile .\tool.rms.sig -AuthorPubKeyXml $pkg.authorPubKey
# ---------------------------------------------
function Test-RomsPackageSignature {
    param([string]$FilePath, [string]$SignatureFile, [string]$AuthorPubKeyXml)

    if (-not $AuthorPubKeyXml) {
        Write-Log "The registry has no author key for this package, so its signature cannot be checked." "ERROR"
        return $false
    }
    if (-not (Test-Path -LiteralPath $SignatureFile)) {
        Write-Log "No signature file for $FilePath." "ERROR"
        return $false
    }

    $rsa = $null
    try {
        $rsa = [System.Security.Cryptography.RSACryptoServiceProvider]::new()
        $rsa.FromXmlString($AuthorPubKeyXml)
        $sig = [Convert]::FromBase64String((Get-Content -LiteralPath $SignatureFile -Raw).Trim())
        $full = (Resolve-Path -LiteralPath $FilePath).ProviderPath
        return $rsa.VerifyData([System.IO.File]::ReadAllBytes($full), "SHA256", $sig)
    } catch {
        Write-Log "Signature check could not be completed for ${FilePath}: $($_.Exception.Message)" "ERROR"
        return $false
    } finally {
        if ($rsa) { $rsa.Dispose() }
    }
}
