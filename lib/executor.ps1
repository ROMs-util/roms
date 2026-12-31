# executor.ps1 - Command Execution and Session Path Synchronization

# ---------------------------------------------
# COMMAND EXECUTION (Phase 2 - Professionalism)
# Forwards commands to the standalone engine (rmspkg) via session PATH or absolute path.
# Auto-adds ROMs bin to PATH if engine not found, then falls back to $ResolvedEnginePath.
# Passes through verbosity flags (-v, -vv, -vvv) to the engine.
# Uses Start-Process to preserve engine's native Write-Host colors and spacing.
# Returns nothing on success; throws on any non-zero exit code. With -AllowCancel, returns 2
# when the engine exits 2 (user cancelled) so the caller can stop cleanly.
# ---------------------------------------------
function Invoke-EngineCommand {
    param(
        [Parameter(Mandatory=$true)][string]$Command,
        [string]$Target,
        [switch]$Yes,
        [switch]$ShowVerbose,
        [switch]$NoShim,
        # Opt-in: with -AllowCancel, an engine exit code of 2 ("cancelled by the user")
        # is RETURNED to the caller instead of being thrown as a failure. Without the
        # switch nothing changes: any non-zero exit code still throws.
        [switch]$AllowCancel
    )

    # 1. Resolve Engine Entry Point
    # Mandate: Use direct .ps1 execution via pwsh.exe to bypass shell-association issues.
    $engineEntry = $global:ResolvedEnginePath
    if (-not (Test-Path $engineEntry)) {
        throw "Standalone Engine entry point not found at '$engineEntry'."
    }

    # 2. Build Arguments (Design Standard: Flag Pattern)
    # Use explicit powershell array for -ArgumentList to preserve symbols.
    [array]$finalArgs = @("-ExecutionPolicy", "Bypass", "-File", $engineEntry, $Command)
    if ($Target)      { $finalArgs += $Target }
    if ($Yes)         { $finalArgs += "--yes" }
    if ($NoShim)      { $finalArgs += "--no-shim" }
    if ($global:Roms_MirrorLogs) { $finalArgs += "--mirror" }

    # Forward Diagnostic Verbosity ( Propagation)
    if ($global:VerboseLevel -eq 3) { $finalArgs += "-vvv" }
    elseif ($global:VerboseLevel -eq 2) { $finalArgs += "-vv" }
    elseif ($global:VerboseLevel -eq 1 -or $ShowVerbose) { $finalArgs += "-v" }

    # 3. Simple & Clean Execution (Restores Native Colors and Spacing)
    Write-Log "Executing engine: pwsh.exe $($finalArgs -join ' ')" "TRACE"
    
    # Use pwsh.exe explicitly to ensure the script runs correctly.
    $proc = Start-Process pwsh.exe -ArgumentList $finalArgs -Wait -NoNewWindow -PassThru
    
    if ($AllowCancel -and $proc.ExitCode -eq 2) {
        Write-Log "Engine command was cancelled by the user (Exit Code: 2)" "INFO"
        return 2
    }

    # Standard Handshake verification
    if ($proc.ExitCode -ne 0) {
        throw "Standalone Engine reported failure (Exit Code: $($proc.ExitCode))."
    }
    Write-Log "Engine command completed successfully (Exit Code: 0)" "TRACE"

    # We return NOTHING to the pipeline to prevent the '0' leak
    return
}

