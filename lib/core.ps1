# core.ps1 - Global Constants, Logging, and Transaction Safety

# ---------------------------------------------
# GLOBAL CONSTANTS (Foundational Purity)
# ---------------------------------------------
$global:ROMs_ROOT       = "C:\roms"
$global:ROMs_BIN        = "$global:ROMs_ROOT\bin"
$global:ROMs_METADATA   = "$global:ROMs_ROOT\.metadata"
$global:ROMs_CACHE      = "$global:ROMs_ROOT\cache"
$global:ROMs_LOGS       = "$global:ROMs_ROOT\logs"
$global:ROMs_MASTER_LOG = "$global:ROMs_LOGS\roms.log"

$global:ROMs_SOURCES    = "$global:ROMs_ROOT\sources.json"
$global:ROMs_ALTS       = "$global:ROMs_ROOT\alternatives.json"
# $global:ROMs_OFFICIAL removed here. Nothing read it, and it named rms-atlas/main/index.json,
# the old single index. roms reads each channel's file (mainnet.json, testnet.json) from the source's base_url (lib/sync.ps1).

# Channel Awareness Globals 
$global:ROMs_CHANNEL         = "mainnet"

# Standalone Engine Constants
$global:ROMs_ENGINE_DIR = "$global:ROMs_ROOT\rmspkg"
$global:ROMs_ENGINE_ENTRY = "$global:ROMs_ENGINE_DIR\rmspkg.ps1"
$global:ROMs_RECOVERY   = "https://api.github.com/repos/ROMs-util/rmspkg/releases/latest"

$global:ROMs_TEMP       = "$global:ROMs_ROOT\temp"
$global:ROMs_LOCK       = "$global:ROMs_TEMP\roms.lock"

# Sentinel reasons. The text a guard puts inside [System.Security.SecurityException].
# Always use these names, never retype the string: a mistyped literal silently lands
# in the wrong catch branch.
$global:ROMS_REASON_BUSY                 = "busy"                  # a write command hit a lock held by another process (router exits 3)
$global:ROMS_REASON_CONTAINMENT          = "containment"           # integrity or path-containment failure
$global:ROMS_REASON_DEPENDENCY_CONFLICT  = "dependency_conflict"   # two packages need incompatible versions of one dependency
$global:ROMS_REASON_INVALID_COMMAND_NAME = "invalid_command_name"  # a manifest command name fails the allowlist
$global:ROMS_REASON_RESOLUTION_FAILED    = "resolution_failed"     # a package or version could not be resolved
$global:ROMS_REASON_UNTRUSTED_INDEX      = "untrusted_index"       # a downloaded registry file failed signature verification
$global:ROMS_REASON_UNTRUSTED_PACKAGE    = "untrusted_package"     # a downloaded package failed signature verification

# The maintainer's root PUBLIC key (lib\trusted_key.xml, committed next to this file).
# Test-RomsIndexSignature checks every downloaded registry file against it. If the file is
# missing this stays $null: every sync then fails closed with a clear ERROR, instead of every
# roms command crashing while core.ps1 loads.
$global:ROMS_TRUSTED_PUBKEY = if (Test-Path (Join-Path $PSScriptRoot "trusted_key.xml")) {
    Get-Content (Join-Path $PSScriptRoot "trusted_key.xml") -Raw
} else {
    $null
}

# Architecture Detection. RuntimeInformation.OSArchitecture works correctly on
# PowerShell 5.1 too (a .NET Framework 4.7.1+ API, not version-gated) and
# always returns a consistent "X64"/"X86"/"Arm64" form -- discovery.ps1 already
# proves this by using it unconditionally. The old PS5.1 branch used
# $env:PROCESSOR_ARCHITECTURE instead, which returns "AMD64" on 64-bit
# Windows and never matched a registry package tagged "architecture": "x64",
# so installs silently filtered out every x64 package on the default shell.
$global:ROMs_ARCH = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()

# Enforce TLS 1.2 and TLS 1.3 (with fallback for legacy environments)
try {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12 -bor [System.Net.SecurityProtocolType]::Tls13
} catch {
    try {
        [System.Net.ServicePointManager]::SecurityProtocol = 3072 -bor 12288
    } catch {
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
    }
}

# ---------------------------------------------
# LOGGING SYSTEM
# Writes timestamped log entries to console (color-coded) and master log file.
# Uses global $VerboseLevel: 0=INFO/WARN/ERROR/SUCCESS, 1=+DEBUG, 2=+TRACE, 3=+RAW
# Detects JSON in message and pretty-prints it for human readability.
# Retries file write up to 5 times on lock contention.
# ---------------------------------------------
function Write-Log {
    param(
        [Parameter(Mandatory=$true)][string]$Message,
        [ValidateSet("INFO", "WARN", "ERROR", "SUCCESS", "DEBUG", "TRACE", "RAW")][string]$Level = "INFO",
        [string]$Source = "Manager"
    )

    # Initialize global verbosity if not set
    if ($null -eq $global:VerboseLevel) { $global:VerboseLevel = 0 }

    if (-not (Test-Path $global:ROMs_LOGS)) {
        New-Item -ItemType Directory -Path $global:ROMs_LOGS -Force | Out-Null
    }

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    
    # 1. DATA NORMALIZATION (Extract JSON once)
    $isJson = ($Message -match "^\s*\{" -or $Message -match "^\s*\[" -or $Message -match ":\s*\{" -or $Message -match ":\s*\[")
    $prefix = ""
    $jsonObj = $null
    
    if ($isJson) {
        try {
            # Extraction logic (Non-greedy prefix capture)
            if ($Message -match "(?s)(.*?):\s*([\{\[].*)") {
                $prefix = $matches[1].Trim()
                $jsonObj = $matches[2].Trim() | ConvertFrom-Json
            } else {
                $jsonObj = $Message | ConvertFrom-Json
            }
        } catch { 
            $isJson = $false # False positive or corrupt JSON
        }
    }

    # 2. FILE LOGGING (Tight Inline: One Line, One Event)
    $fileContent = if ($isJson) {
        $compactJson = $jsonObj | ConvertTo-Json -Depth 10 -Compress
        if ($prefix) { "${prefix}: $compactJson" } else { $compactJson }
    } else {
        # Flatten multi-line strings for log consistency
        ($Message -split "\r?\n" | ForEach-Object { $_.Trim() }) -join " "
    }

    # Log to BOTH the master log and the task-specific log if available
    $logFileLine = "[$timestamp] [$Level] [$Source] $fileContent"
    $targetLogs = @($global:ROMs_MASTER_LOG)
    if ($script:logFile) { $targetLogs += $script:logFile }

    foreach ($logPath in $targetLogs) {
        $retryCount = 0
        $success = $false
        while (-not $success -and $retryCount -lt 5) {
            try {
                $logFileLine | Out-File -FilePath $logPath -Append -Encoding utf8 -ErrorAction Stop
                $success = $true
            } catch {
                $retryCount++
                Start-Sleep -Milliseconds 50
            }
        }
    }

    # 3. CONSOLE OUTPUT (Pretty-RAW for Humans)
    $shouldDisplay = $true
    if ($Level -eq "DEBUG" -and $global:VerboseLevel -lt 1) { $shouldDisplay = $false }
    elseif ($Level -eq "TRACE" -and $global:VerboseLevel -lt 2) { $shouldDisplay = $false }
    elseif ($Level -eq "RAW"   -and $global:VerboseLevel -lt 3) { $shouldDisplay = $false }

    if ($shouldDisplay) {
        $consoleContent = if ($isJson) {
            $prettyJson = $jsonObj | ConvertTo-Json -Depth 10
            if ($prefix) { "${prefix}:`n$prettyJson" } else { $prettyJson }
        } else {
            $Message
        }

        # DESIGN STANDARD: No timestamps at Level 0
        $consoleLine = if ($global:VerboseLevel -ge 1) { "[$timestamp] [$Level] [$Source] $consoleContent" } else { "[$Level] [$Source] $consoleContent" }
        
        $color = switch ($Level) {
            "ERROR"   { "Red" }
            "WARN"    { "Yellow" }
            "SUCCESS" { "Green" }
            "DEBUG"   { "Gray" }
            "TRACE"   { "Cyan" }
            "RAW"     { "Magenta" }
            Default   { "White" }
        }

        # MIRROR PIPE: If redirection is active, standard Write-Host is hidden in the trash file.
        # We mirror to Console.Error with ANSI colors to force visibility in the current terminal.
        if ($global:Roms_MirrorLogs) {
            # ANSI Escape Codes for high-fidelity terminal coloring
            $ansiColor = switch ($Level) {
                "ERROR"   { "$([char]27)[31m" } # Red
                "WARN"    { "$([char]27)[33m" } # Yellow
                "SUCCESS" { "$([char]27)[32m" } # Green
                "DEBUG"   { "$([char]27)[90m" } # Gray
                "TRACE"   { "$([char]27)[36m" } # Cyan
                "RAW"     { "$([char]27)[35m" } # Magenta
                Default   { "$([char]27)[0m"  } # Reset
            }
            $reset = "$([char]27)[0m"
            
            # Bypasses redirection handle with full color support
            [Console]::Error.WriteLine("${ansiColor}${consoleLine}${reset}")
        } else {
            Write-Host $consoleLine -ForegroundColor $color
        }
    }
}

# ---------------------------------------------
# TRANSACTION SAFETY (The Lock System)
# Prevents concurrent ROMs operations with a .NET named mutex ('Global\ROMs_Transaction').
# The lock file (roms.lock) is only a diagnostic marker holding the PID and start time; it does
# not enforce anything. Implements re-entrant safety (a per-process reference count) and
# process-exclusive cleanup.
# ---------------------------------------------
$script:RomsLockAcquired = $false

# ---------------------------------------------
# ENTER TRANSACTION
# Acquires an exclusive lock for the current process.
#
# HOW IT WORKS:
# 1. If this process already holds the lock (same PID, reference count above 0), adds one
#    reference and returns (re-entry).
# 2. Otherwise takes the named mutex, waiting up to 100 ms. If another process holds it,
#    logs 'System Busy' and returns $false.
# 3. Writes the JSON lock file (PID, start time, reference count) as a diagnostic marker only.
#    The code never reads that file back and never checks it for a stale PID.
# ---------------------------------------------
function Enter-RomsTransaction {
    if (-not (Test-Path $global:ROMs_TEMP)) {
        New-Item -ItemType Directory -Path $global:ROMs_TEMP -Force | Out-Null
    }

    # Re-entrant safety: already acquired by this PID
    if ($script:ROMs_LockRefCount -and $script:ROMs_LockRefCount -gt 0 -and $script:ROMs_LockPID -eq $PID) {
        $script:ROMs_LockRefCount++
        $script:RomsLockAcquired = $true
        return $true
    }

    # Acquire atomic .NET named mutex (100ms timeout)
    try {
        $mutex = New-Object System.Threading.Mutex($false, 'Global\ROMs_Transaction')
        $acquired = $mutex.WaitOne(100)
        if (-not $acquired) {
            $mutex.Dispose()
            Write-Log "System Busy: Another ROMs operation is running." "ERROR"
            return $false
        }
        $script:ROMs_Mutex = $mutex
    } catch {
        Write-Log "Could not acquire transaction mutex: $($_.Exception.Message)" "ERROR"
        return $false
    }

    # Write lock file as marker (mutex is the real synchronization)
    $lockData = @{ pid = $PID; startTime = (Get-Date -Format "o"); refCount = 1 }
    $lockData | ConvertTo-Json | Out-File -FilePath $global:ROMs_LOCK -Encoding utf8
    $script:ROMs_LockPID = $PID
    $script:ROMs_LockRefCount = 1
    $script:RomsLockAcquired = $true
    return $true
}

# ---------------------------------------------
# EXIT TRANSACTION
# Releases the exclusive lock held by the current process.
#
# HOW IT WORKS:
# 1. Does nothing unless this script instance actually acquired the lock.
# 2. If it holds more than one reference (re-entry), drops one reference and returns.
# 3. On the last reference: releases and disposes the mutex, then deletes the lock file marker.
#    There is no PID check on the lock file; the mutex is what keeps other processes out.
# ---------------------------------------------
function Exit-RomsTransaction {
    if ($script:RomsLockAcquired) {
        if ($script:ROMs_LockRefCount -and $script:ROMs_LockRefCount -gt 1) {
            $script:ROMs_LockRefCount--
        } else {
            # Last reference — release mutex
            $script:ROMs_LockRefCount = 0
            $script:RomsLockAcquired = $false
            if ($script:ROMs_Mutex) {
                try { $script:ROMs_Mutex.ReleaseMutex() } catch {}
                $script:ROMs_Mutex.Dispose()
                $script:ROMs_Mutex = $null
            }
            if (Test-Path $global:ROMs_LOCK) {
                Remove-Item $global:ROMs_LOCK -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

# ---------------------------------------------
# ELEVATION UTILITY (Manager Level)
# Checks if running as Administrator. If not, re-launches the script
# with elevation (RunAs), preserving all original args and verbosity flags.
# ---------------------------------------------
function Confirm-RomsElevation {
    $currentUser = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $currentUser.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Log "Elevation required for system modification. Requesting Administrator privileges..." "INFO"
        
        $scriptPath = $global:EntryScriptPath
        
        # PREVENTION-FIRST BRIDGE: Pass arguments via Base64 JSON
        # This makes it physically impossible for the shell to interpret '>' or '^' as redirections.
        try {
            $argsToPass = if ($null -ne $global:ROMs_Args) { $global:ROMs_Args } else { @($args) }
            $argsJson = ConvertTo-Json -InputObject $argsToPass -Compress
            $argsBase64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($argsJson))
            
            # Build the relaunch command: Decode JSON array and splat into the entry script
            $relaunchCmd = "`$a = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String('$argsBase64')) | ConvertFrom-Json; & '$scriptPath' @a"
            $encodedCmd = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($relaunchCmd))

            $currentDir = (Get-Location).Path
            Start-Process pwsh -Verb RunAs -WorkingDirectory $currentDir -ArgumentList "-NoExit", "-ExecutionPolicy", "Bypass", "-EncodedCommand", $encodedCmd
            exit 0 # Exit the non-elevated process
        } catch {
            Write-Log "Elevation failed or was cancelled by user: $($_.Exception.Message)" "ERROR"
            exit 1
        }
    }
    return $true
}
