# roms.ps1 - The ROMs-util Package Manager (Router)
# Usage: roms <command> [args]
#Requires -Version 7.0

# ---------------------------------------------
# BOOTSTRAP LIBRARY 
# ---------------------------------------------
$global:EntryScriptPath = $PSCommandPath
$libPath = Join-Path $PSScriptRoot "lib"
if (-not (Test-Path $libPath)) {
    Write-Error "[FATAL] Library folder not found at $libPath"
    exit 1
}

# Load Modules in safe Foundation-First order (Modularity Standard)
. (Join-Path $libPath "core.ps1")         ; Write-Log "Sourced core.ps1" "TRACE"
. (Join-Path $libPath "util.ps1")         ; Write-Log "Sourced util.ps1" "TRACE"
. (Join-Path $libPath "semver.ps1")       ; Write-Log "Sourced semver.ps1" "TRACE"
. (Join-Path $libPath "bootstrap.ps1")    ; Write-Log "Sourced bootstrap.ps1" "TRACE"
. (Join-Path $libPath "executor.ps1")     ; Write-Log "Sourced executor.ps1" "TRACE"
. (Join-Path $libPath "help.ps1")         ; Write-Log "Sourced help.ps1" "TRACE"
. (Join-Path $libPath "source.ps1")       ; Write-Log "Sourced source.ps1" "TRACE"
. (Join-Path $libPath "sync.ps1")         ; Write-Log "Sourced sync.ps1" "TRACE"
. (Join-Path $libPath "discovery.ps1")    ; Write-Log "Sourced discovery.ps1" "TRACE"
. (Join-Path $libPath "resolver.ps1")     ; Write-Log "Sourced resolver.ps1" "TRACE"
. (Join-Path $libPath "alternatives.ps1") ; Write-Log "Sourced alternatives.ps1" "TRACE"
. (Join-Path $libPath "orchestrator.ps1") ; Write-Log "Sourced orchestrator.ps1" "TRACE"

# ---------------------------------------------
# ARGUMENT PARSING
# ---------------------------------------------
# USER-RECOMMENDED TUNNEL BRIDGE: Capture raw input via environment variable.
$global:ROMs_Args = Get-RomsRawArguments -FallbackArgs @($args)
if ($null -eq $global:ROMs_Args) { $global:ROMs_Args = @() } # Safety Guard

$command = if ($global:ROMs_Args.Count -gt 0) { $global:ROMs_Args[0] } else { $null }
# Natively wrap the selection in an array to prevent PowerShell from implicitly unrolling single-element returns into a [String]
$subArgs = @($global:ROMs_Args | Select-Object -Skip 1)

# Handle global flags
$global:AutoConfirm = ($global:ROMs_Args -contains "-y") -or ($global:ROMs_Args -contains "--yes")
$global:VerboseLevel = 0
if ($global:ROMs_Args -contains "-vvv") { $global:VerboseLevel = 3 }
elseif ($global:ROMs_Args -contains "-vv") { $global:VerboseLevel = 2 }
elseif ($global:ROMs_Args -contains "-v" -or ($global:ROMs_Args -contains "--verbose")) { $global:VerboseLevel = 1 }

# Legacy flag compatibility
# $global:Verbose removed here. It was set but never read anywhere in roms,
# rmspkg, or rms-builder -- all three repos carry this exact never-read
# pattern independently. $global:VerboseLevel (set just above) is the real,
# actively-used verbosity value -- use that instead. If an external hook
# script outside this ecosystem reads this boolean instead of VerboseLevel,
# deleting this will break it -- not possible to check from inside these
# repos.

# Raw Telemetry
if ($global:ROMs_Args) { Write-Log "Raw Args: $($global:ROMs_Args -join ' ')" "RAW" }

# ---------------------------------------------
# COMMAND ROUTING & MIRRORING (Log Restoration)
# ---------------------------------------------
if ($command -eq "install") {
    # --- GHOST OUTPUT RECOVERY (MIRROR PIPE) ---
    # Detect if CMD mangled output into a file. If so, we enable MIRRORING
    # to show all logs in the CURRENT terminal bypassing the redirection.
    for ($i = 0; $i -lt $subArgs.Count; $i++) {
        # Detection Trigger: Argument ends with colon OR contains a redirection symbol (fixed by tunnel)
        if (($subArgs[$i].EndsWith(":") -or $subArgs[$i] -match '[><]') -and -not $subArgs[$i].StartsWith("-")) {
            $pkgName = if ($subArgs[$i].Contains(":")) { $subArgs[$i].Split(":")[0] } else { $subArgs[$i] }
            
            $potentialFile = Get-ChildItem -File | 
                                Where-Object {
                    $_.LastWriteTime -gt (Get-Date).AddSeconds(-20) -and
                    ($_.Name -split " ")[0] -match '^=?\d+(\.\d+)+(-[0-9A-Za-z][0-9A-Za-z.-]*)?(\+[0-9A-Za-z][0-9A-Za-z.-]*)?$|^=?\d+$'
                } | 
                Sort-Object LastWriteTime -Descending | Select-Object -First 1

            if ($null -ne $potentialFile) {
                # 1. Recover coordinate from trash file (only if not already recovered by tunnel)
                if ($subArgs[$i].EndsWith(":")) {
                    $verPart = ($potentialFile.Name -split " ")[0]
                    $op = ">"; if ($verPart.StartsWith("=")) { $op = ">="; $verPart = $verPart.Substring(1) }
                    $subArgs[$i] = "${pkgName}:${op}${verPart}"
                }
                
                # 2. Enable Mirroring: Write-Log will now use Console.Error for all output.
                $global:Roms_MirrorLogs = $true
                Write-Log "Redirection Detected. Mirroring logs to terminal for $pkgName..." "SUCCESS"

                # 3. Ask before scheduling the deletion. The name check above is strong but not proof,
                # and a deleted file cannot be recovered. Mirroring is already on here, so Write-Log reaches
                # the terminal even though stdout is redirected into the very file we are asking about.
                $deleteOk = [bool]$global:AutoConfirm
                if (-not $deleteOk) {
                    Write-Log "Found '$($potentialFile.Name)' ($($potentialFile.Length) bytes) - it looks like the file CMD created for your '>' redirect. Delete it when this command finishes? Type y and press Enter to delete; anything else keeps it." "WARN"
                    $resp = [Console]::In.ReadLine()
                    $deleteOk = ($resp -and $resp.Trim().ToLower() -eq "y")
                }

                if ($deleteOk) {
                    # SCHEDULE AGGRESSIVE CLEANUP: Wait for current PID and its children to exit.
                    $cleanupPath = $potentialFile.FullName
                    $safePath = $cleanupPath -replace "'", "''"
                    $cleanupScript = "while (Get-Process -Id $PID -ErrorAction SilentlyContinue) { Start-Sleep -Milliseconds 500 }; if (Test-Path '$safePath') { Remove-Item '$safePath' -Force }"
                    Start-Process pwsh -WindowStyle Hidden -ArgumentList "-ExecutionPolicy Bypass", "-Command", $cleanupScript
                } else {
                    Write-Log "Leaving '$($potentialFile.Name)' in place." "INFO"
                }
            }
        }
    }
    # Update globals with reconstructed values
    $flags = @($global:ROMs_Args | Where-Object { $_ -like "-*" })
    $global:ROMs_Args = @($command) + $subArgs + $flags

    # RE-PARSE VERBOSITY: Ensure recovered flags are applied to the global state IMMEDIATELY
    $global:VerboseLevel = 0
    if ($global:ROMs_Args -contains "-vvv") { $global:VerboseLevel = 3 }
    elseif ($global:ROMs_Args -contains "-vv") { $global:VerboseLevel = 2 }
    elseif ($global:ROMs_Args -contains "-v" -or ($global:ROMs_Args -contains "--verbose")) { $global:VerboseLevel = 1 }
    # (The never-read $global:Verbose assignment that followed here was removed too --
    # see the comment near the top of this file.)

    if ($subArgs[0] -and (Test-Path $subArgs[0] -PathType Leaf)) {
        $subArgs[0] = (Resolve-Path $subArgs[0]).Path
        $global:ROMs_Args = @($command) + $subArgs + $flags
    }
    }

    # ---------------------------------------------
    # COMMAND NORMALIZATION
    # ---------------------------------------------
if (-not $command -or $command -eq "help") { Show-Help; exit 0 }

try {
    # ---------------------------------------------
    # ENGINE INITIALIZATION
    # ---------------------------------------------
    if (-not (Test-RomsEngineIntegrity)) {
        Initialize-RomsEngine
        if (-not (Test-RomsEngineIntegrity)) {
            Write-Error "[FATAL] Standalone Engine could not be initialized or is corrupted."
            exit 1
        }
    }
    $global:ResolvedEnginePath = Get-RomsEnginePath

    # Start Transaction for modifying commands. select/source on|off alone need
    # elevation (system-wide config); install/uninstall/update only need the lock
    # (own-user state), taken WITHOUT elevation so installs stay UAC-free.
    # Enter-RomsTransaction's return value is checked here -- a failed/busy
    # acquisition throws the "busy" sentinel the catch below handles, instead of
    # silently continuing as if the lock had been taken.
    if ($command -in @("select", "source", "install", "uninstall", "update")) {
        $needsWrite = $false
        if ($command -eq "source" -and $subArgs[0] -in @("on", "off")) { $needsWrite = $true }
        elseif ($command -in @("select")) { $needsWrite = $true }

        if ($needsWrite) {
            Confirm-RomsElevation | Out-Null
        }

        if ($needsWrite -or $command -in @("install", "uninstall", "update")) {
            if (-not (Enter-RomsTransaction)) {
                Write-Log "Another ROMs operation is already running. Try again once it finishes." "ERROR"
                throw [System.Security.SecurityException]::new($global:ROMS_REASON_BUSY)
            }
        }
    }

    switch ($command) {
        "list"      { List-Packages }
        "update"    { Update-Registry }
        "source"    { Invoke-RomsSourceCommand -SubCommand $subArgs[0] -RemainingArgs @($subArgs | Select-Object -Skip 1) }
        "search"    { Search-Packages -Query $subArgs[0] }
        "select"    { Select-RomsAlternative -CommandName $subArgs[0] -Selection $subArgs[1] }
        "install"   { 
            if (-not $subArgs[0]) { Write-Log "Package name or .rms path required." "ERROR"; break }
            # Collect all non-flag arguments into a single array for the unified atomic transaction.
            # Flags (starting with '-') are global options already parsed above; skip them here.
            $pkgIdentifiers = @($subArgs | Where-Object { -not $_.StartsWith("-") })
            Invoke-RomsMultiInstall -Identifiers $pkgIdentifiers
        }
        "uninstall" { 
            if (-not $subArgs[0]) { Write-Log "Package name required." "ERROR"; break }
            foreach ($pkgName in $subArgs) {
                if ($pkgName.StartsWith("-")) { continue }
                Invoke-RomsUninstall -Name $pkgName
            }
        }
        Default     { 
            Write-Log "Unknown command: $command" "ERROR"
            Show-Help 
        }
    }
} catch {
    if ($_.Exception -is [System.Security.SecurityException] -and $_.Exception.Message -eq $global:ROMS_REASON_BUSY) {
        exit 3
    } elseif ($_.Exception -is [System.Security.SecurityException]) {
        exit 1
    } else {
        Write-Log "$($_.Exception.Message)" "ERROR"
        exit 1
    }
} finally {
    Exit-RomsTransaction
}
