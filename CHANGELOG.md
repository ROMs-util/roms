# Changelog - roms (Package Manager)

All notable changes to the `roms` package manager will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [v0.10.1-rc.2] - 2027-01-02
### Security
- **Verify the publisher signature on downloaded registry files**: `lib/sync.ps1`, `lib/util.ps1`, `lib/core.ps1` - a downloaded index lands in a temp file, is validated as JSON, and must carry a signature from the maintainer's root key before it replaces the cached copy; a failed check keeps the previous cache. The trusted public key loads from `lib\trusted_key.xml` at startup; without it every sync fails closed.
- **Verify the author signature on downloaded packages**: `lib/orchestrator.ps1`, `lib/util.ps1` - staging fetches `<download url>.sig` and verifies it against the author key carried in the signed index. Strict: no key, no signature, or a mismatch refuses the package and deletes the staged file. Local files given on the command line are not signature-checked.
- **Engine self-heal integrity and containment**: `lib/bootstrap.ps1`, `lib/util.ps1` - the registry download path verifies the engine artifact's SHA256, and every zip entry name is contained to the engine directory before extraction.
- **Reject percent signs in executable paths**: `lib/alternatives.ps1` - cmd.exe expands `%VAR%` even inside quotes; a percent path is now rejected like the other shell metacharacters.

### Fixed
- **Wrap the whole command run in try/catch with clean exits**: `roms.ps1` - engine initialization and the transaction lock ran outside the only try block; install/uninstall never entered the transaction gate. A busy lock now exits 3, other failures exit 1 with the reason logged.
- **Gate ghost-file cleanup on name shape and a prompt**: `roms.ps1` - the 20-second "most recently touched" file is deleted only if it looks like a version text and only after a y/n prompt.
- **Resolve package names from the handshake, not a fragile regex**: `lib/alternatives.ps1`, `lib/orchestrator.ps1` - pre-release versions no longer write metadata to the wrong file; upgrades dedupe providers by package name and carry a manual pin forward.
- **Pass the verified package hash to the engine**: `lib/orchestrator.ps1` - the hash travels through the process environment, so installed packages record their verified sha256 in metadata.
- **Rollback names come from the engine handshake**: `lib/orchestrator.ps1` - locally installed `.rms` files no longer guess the package name from the filename.
- **Rollback is honest and unattended**: `lib/orchestrator.ps1` - the summary distinguishes restored from incomplete, and rollback uninstalls run without a prompt.
- **Incompatible shared dependencies fail the install**: `lib/resolver.ps1` - two packages requiring conflicting ranges of one dependency no longer resolve silently.
- **A corrupted registry cache file no longer crashes installs**: `lib/orchestrator.ps1` - the read is guarded the same way search already was.
- **One architecture value everywhere**: `lib/core.ps1`, `lib/discovery.ps1` - x64-tagged packages install on the default shell again (the old 5.1 branch returned AMD64 and filtered them out).
- **A bad commandName fails the install**: `lib/alternatives.ps1` - invalid names throw and roll back instead of installing with no working command; the suite asserts the throw.
- **Resolution failures log their reason and exit cleanly**: `lib/resolver.ps1`, `lib/orchestrator.ps1` - six raw throws became logged sentinel exits.
- **A declined uninstall keeps its registration**: `lib/executor.ps1`, `lib/orchestrator.ps1` - the engine's exit code 2 is returned as a cancellation; the shim and alternatives entry stay.
- **An unreadable registry version can no longer win by position**: `lib/orchestrator.ps1` - entries whose version is not SemVer 2.0 are skipped with a warning instead of being resolvable when listed first.
- **Start pwsh 7 everywhere**: `roms.bat`, `roms.ps1`, `lib/executor.ps1`, `lib/core.ps1`, `lib/alternatives.ps1`, test harnesses - no launch site uses Windows PowerShell 5.1 anymore; `#Requires -Version 7.0` refuses 5.1 up front.
- **Staging purge and integrity failures exit cleanly**: `lib/orchestrator.ps1` - locked staging files and hash/size mismatches report through the sentinel pattern instead of raw crashes.
- **Channel names validated at read and at the cache path**: `lib/source.ps1`, `lib/sync.ps1` - corrupted or hand-edited `sources.json` values warn or refuse instead of passing through silently.
- **Dead code and stale comments removed**: dead duplicate install orchestrator, never-read verbosity boolean and constants, misleading lock-file and bundler comments, duplicated flag reconstruction.

### Added
- `tests/Test-RegistryResolution.ps1`: resolution-ordering suite (11 checks) covering the unreadable-version guard; `tests/Test-Alternatives.ps1` gains an assertion that invalid command names throw.

## [v0.10.1-rc.1] - 2026-12-29
### Fixed
- **Write .bat shims without UTF-8 BOM**: `lib/alternatives.ps1` — the v0.10.1-beta.3 change to UTF-8-with-BOM encoding broke every generated shim: cmd.exe cannot parse a `.bat` file that begins with a BOM, so the first line failed as `'@echo' is not recognized`. Shims are now written UTF-8 without BOM (`[System.Text.UTF8Encoding]::new($false)`), which preserves non-ASCII characters in paths (the original beta.3 goal) while remaining parseable by cmd.exe.

## [v0.10.1-beta.3] - 2026-09-20
### Fixed
- **Re-throw after rollback so caller knows install failed**: `lib/orchestrator.ps1` — catch blocks in `Invoke-RomsMultiInstall` and `Invoke-RomsInstall` swallowed exceptions after rollback, causing `roms.ps1` to exit 0 even on failure. Added bare `throw` after the rollback log in both catch blocks so the exception propagates to the router.
- **Reject empty or whitespace-only channel names**: `lib/source.ps1` — `Set-RomsChannelStatus` and `Set-RomsPreferredChannel` used `-not $Channel` which silently accepted empty strings. Changed to `[string]::IsNullOrWhiteSpace($Channel)` to properly reject empty and whitespace-only channel names at parse time.
- **Write .bat shims with UTF-8 BOM**: `lib/alternatives.ps1` — shim `.bat` files were written with ASCII encoding, causing cp1252 codepage interpretation risk for non-ASCII paths. Changed to UTF-8 with BOM (`[System.Text.UTF8Encoding]::new($true)`) so cmd.exe interprets shims correctly regardless of system codepage.

### Test
- **Comprehensive test suite**: `tests/Test-SemVer.ps1` (74 unit tests), `tests/Test-Utilities.ps1` (25 unit tests), `tests/Test-Alternatives.ps1` (22 unit tests), `tests/Run-E2E.ps1` (19 integration tests), `tests/Negative-Cases.ps1` (8 error-path tests). Baseline: 148/148.
- **Lab integration tests**: `tests/Run-Lab.ps1` — 53 scenarios using `package_testnet`: recursive resolver, atomic AVC cleanup, transactional rollback, global rollback, alternatives auto-pivot, priority takeover, environment variables, lifecycle hooks, heterogeneous chain, SemVer resolution matrix.
- **Test suite documentation**: `tests/README.md` — full architecture, run instructions, known edge cases.
- **Master log truncation**: `tests/Run-Lab.ps1` — truncate `roms.log` at start of each run to prevent stale log contamination.

## [v0.10.1-beta.2] - 2026-09-06
### Fixed
- **Nested Array Pipeline Unrolling**: `lib/resolver.ps1`, `lib/orchestrator.ps1` — Removed unary comma return operator (`return ,$CollectedList`) in `Get-RomsDependencyList` which caused the caller's `@(...)` array subexpression in `Invoke-RomsMultiInstall` to generate a nested 2D array (`[ [string[]]@() ]`). Iterating `$CollectedList` evaluated `$item` as an inner array instead of a string, causing `.StartsWith()` method invocation failures. Added defensive string type guards in both resolver and orchestrator loops.

## [v0.10.1-beta.1] - 2026-09-06
### Security Fixed
- **Unsanitized Command Name in Alternatives (L1)**: `lib/alternatives.ps1` — Validated `$CommandName` against `^[a-zA-Z0-9_\-]+$` in `Manage-Shim` and `Register-Alternative` before constructing shim path `C:\roms\bin\$CommandName.bat`, preventing path traversal (`..`) or file creation/deletion outside `C:\roms\bin`.

## [1ee3597]
### Security Fixed
- **Unsanitized Channel Name Logging & Session State (M3)**: `lib/source.ps1` — Validated `$sessionData.channel` read from session JSON against `^[a-zA-Z0-9_\-]+$` in `Get-RomsActiveChannel`, preventing log forgery and injection attacks from corrupted disk state. Added strict pattern matching to `Set-RomsChannelStatus` and `Set-RomsPreferredChannel`.

## [1ba9497]
### Security Fixed
- **Path Traversal in Channel Filename (M2)**: `lib/sync.ps1` — Validated `$chan.file` against path separators (`/`, `\`) and parent traversal (`..`) sequences before constructing download URLs in `Update-Registry`. Rejects invalid/malicious channel filenames with an error log entry while safely continuing synchronization for remaining valid channels.

## [88cec64]
### Security Fixed
- **Lock File TOCTOU Race (H2)**: `lib/core.ps1` — Replaced the file-based PID lock (which had a time-of-check-to-time-of-use vulnerability allowing two processes to race and both acquire the lock simultaneously) with a kernel-level `.NET Mutex` (`Global\ROMs_Transaction`). The mutex provides atomic OS-granted acquisition via `WaitOne(5000)`, reference-counted re-entrancy, automatic OS cleanup on process crash, and eliminates the lock file entirely.

## [fce4157]
### Security Fixed
- **Sub-Dependency Version Not Verified (M1)**: `lib/resolver.ps1` — `Get-RomsDependencyList` now reads the installed version from package metadata and verifies it satisfies the version constraint before skipping installation. Previously, the resolver only checked file existence (`[System.IO.File]::Exists($metaPath)`) and skipped any installed dependency regardless of whether the installed version satisfied the required constraint (e.g., `^1.0.0` on a `v2.0.1` installation would be incorrectly skipped). Fix includes try/catch around metadata read and null-check on version field for safe fallthrough on malformed metadata.

## [bd775f0]
### Security Fixed
- **Shim Path Injection (C2)**: `lib/alternatives.ps1` — Six-layer industrial-grade protection in `Manage-Shim` for `.bat` shim construction:
  - path canonicalization via `[System.IO.Path]::GetFullPath()` to resolve `..\` traversal,
  - absolute-path re-validation after canonicalization (`^[A-Za-z]:\\|^\\`),
  - extension allowlist (`.exe`, `.cmd`, `.bat`, `.ps1` only),
  - file-existence check via `[System.IO.File]::Exists()`,
  - batch metachar rejection (`[&|<>`;]`),
  - internal quote doubling before embedding in shim file. Also removed erroneous `call` keyword from non-.ps1 branch.

## [5d43a19]
### Security Fixed
- **Cleanup Script Injection (C1)**: `roms.ps1` — Escaped single quotes in `$cleanupPath` before embedding it in the background PowerShell cleanup command, preventing arbitrary script execution when staging filenames contain quotes and shell operators.

## [0056be7]
### Security Fixed
- **TLS Enforcement & HTTP Blocking (H1)**: `lib/core.ps1`, `lib/util.ps1`, `lib/orchestrator.ps1`, `lib/sync.ps1`, `lib/bootstrap.ps1` — Enforced TLS 1.2 and TLS 1.3 globally for the PowerShell session. Added `Assert-RomsSecureUrl` to block unencrypted remote `http://` downloads while permitting loopback/localhost testing.

## [6d80d97]
### Added
- **Unified Multi-Package Install (`feat#55`)**:
  - Implemented `Invoke-RomsMultiInstall` in `lib/orchestrator.ps1` as the new primary entry point for `roms install`. All packages in a single command share one staging directory, one dependency map (cross-package deduplication via a shared `$CollectedList`), and one global rollback scope — making `roms install pkg1 pkg2:>1.0 pkg3:1.2.2` a single atomic transaction.
  - Added `Expand-RomsVersionString` to `lib/semver.ps1`. Normalizes partial user-provided version constraints (`12.2` → `12.2.0`, `5` → `5.0.0`) before SemVer resolution, enabling user-friendly coordinates without requiring strict 3-part syntax.

### Fixed
- **Multi-Package Resolver Array Unrolling**:
  - Fixed a critical bug in `lib/resolver.ps1` where `Get-RomsDependencyList` returned a single-element `$CollectedList` that PowerShell silently unrolled into a bare `[String]` through the pipeline. The orchestrator's subsequent `+=` then performed string concatenation instead of array append, producing mangled staging keys (e.g. `helper:2.0.1autofirewall:0.1.0-alpha`) and crashing Phase 2 of multi-package installs.
  - Applied the **Dual-Defence Array Preservation** pattern: `return ,$CollectedList` (unary comma) in `resolver.ps1` and `$CollectedList = @(Get-RomsDependencyList ...)` (receiver cast) in `orchestrator.ps1`.
- **Argument Array Unrolling Regression**:
  - Fixed a critical command routing bug in `roms.ps1` where single-element subcommands (like `list`) were implicitly unrolled into plain strings, causing the parser to extract the first character instead of the full word.


## [d6fb7d7] - 2026-06-15
### Fixed
- **Argument Parsing Stability**:
  - Resolved "Cannot index into a null array" crash in `roms.ps1` when invoked without arguments via `roms.bat`.
  - Hardened `Get-RomsRawArguments` in `lib/util.ps1` to ensure it always returns an array, even when the tunnel or environment fallback is empty.

## [e6c2348] - 026-06-15

### Fixed
- Unified redirection variable to `$global:Roms_MirrorLogs`.
- Restored flags and verbosity parsing in `roms.ps1` during recovery.

## [16e07e4] - 2026-06-14
### Added
- **Mirror Pipe Standard (Redirection Guard)**:
  - Implemented high-fidelity ANSI-colored Stderr mirroring in `Write-Log`. This allows logs to bypass CMD's standard output redirection during version-range installations (e.g., `pkg:>1.0`) while preserving full UI coloring.
  - Introduced the `--mirror` handshake protocol in `lib/executor.ps1` to automatically synchronize the Engine's logging state with the Manager's redirection detection.
- **Redirection-Aware Handshake**:
  - Hardened redirection detection to trigger on both literal operators and tunnel-recovered coordinates, ensuring mirroring activates even when the argument tunnel succeeds.

### Fixed
- **Ecosystem-Wide Variable Standard**:
  - Unified redirection state under `$global:Roms_MirrorLogs` across all modules to resolve the "Split Brain" handshake failure.
- **Argument & Verbosity Persistence**:
  - Resolved a critical bug where flags (like `-vv`) were stripped during redirection recovery. The router now surgically re-injects flags into the arguments array and re-parses global state immediately.
- **Parser Operator Guard**:
  - Modified the Shell Operator Guard in `lib/util.ps1` to allow `>` and `<` symbols to pass through, enabling the Manager to correctly identify and recover from CMD redirection.

## [b998f2e] - 2026-06-12
### Fixed
- **Elevation Bridge Recovery**:
  - Resolved a critical crash in `lib/core.ps1` where relaunch logic failed due to missing `$global:OriginalArgs`.
  - Hardened `lib/util.ps1` to detect `-EncodedCommand` sessions and correctly recover arguments from the secure JSON tunnel.
- **Channel Persistence Safety**:
  - Refactored `Set-RomsChannelStatus` in `lib/source.ps1` to move error logging from the `finally` block to an explicit `catch` block, preventing false-positive failure reports.
  - Resolved a double-transaction-exit bug that caused inconsistent lock states during channel updates.
- **UX Consistency**:
  - Restored the default `list` behavior for the `roms source` command when invoked without a subcommand.


## [7e4ffc7] - 2026-06-11
### Added
- **Native SemVer Symbol Support**:
  - **Standard Caret & Tilde:** Implemented native `^` (Major compatibility) and `~` (Patch compatibility) logic in `lib/semver.ps1`, correctly handling pre-1.0 (`0.x.y`) safety boundaries.
  - **Explicit Pinning:** Added support for the `=` operator (e.g., `pkg:=1.0.0`) for strict version locking.
- **Unquoted Shell Safety (Bulletproof Tunnel)**:
  - **Delayed Expansion Fix:** Refactored `roms.bat` to use `enabledelayedexpansion` and `!VAR!` syntax. This protects unquoted carets (`^`) from CMD's parser during argument transfer.
  - **High-Fidelity Argument Parser:** Upgraded `Get-RomsRawArguments` in `lib/util.ps1` to extract arguments from literal shell memory, ensuring 100% fidelity without requiring quotes.
- **Shell Operator Guard**:
  - **Delimiter Isolation:** Added logic to truncate arguments at the first unquoted shell delimiter (`&`, `|`, `>`, `<`, `;`). This prevents "over-capture" when chaining commands (e.g., `roms install pkg && roms list`).

## [015892f] - 2026-06-05
### Added
- **Channel Awareness & Registry Orchestration**:
  - Implemented the `roms source` command suite supporting `list`, `on`, `off`, and `pick` sub-commands.
  - Introduced hierarchical `sources.json` schema with support for partitioned channels (e.g., `mainnet`, `testnet`).
  - Upgraded registry synchronization to download and cache partitioned indices (`source.channel.index.json`).
- **Ancestor Shell Detection**:
  - Implemented robust process-tree crawling to identify the persistent terminal host (CMD/PS). This ensures session-isolated `pick` commands remain stable through transient `.bat` wrappers and cross-process calls.
- **Channel Isolation Hardening**:
  - Enforced strict registry lookup filtering. `Search-Packages` and `Invoke-RomsInstall` now only scan channels that are globally "ON" or session-"PICKED", making experimental packages invisible in fresh windows.

### Changed
- **Surgical UAC Elevation**:
  - Removed Administrator privilege requirements for `roms update`, `roms install`, and `roms uninstall`. Elevation is now surgically restricted to system-wide configuration changes (`source on/off`, `select`).
- **Bootstrap Standardization**:
  - Refactored the core loading sequence in `roms.ps1` to follow the **Foundation-First** standard with mandatory TRACE-level "Physical Truth" audit logs for every sourced module.
- **Module Orchestration**:
  - Reordered module loading to ensure `source.ps1` (session discovery) is available to the sync and discovery layers.

### Fixed
- **Re-entrant Transaction Safety**:
  - Hardened the lock system in `lib/core.ps1` to allow a process to bypass its own lock, resolving the "System Busy" (Self-Locking) error during UAC transitions.
- **Robust PPID Discovery**:
  - Implemented multi-method PPID detection (CIM/WMI/Process) ensuring full compatibility with both PowerShell 5.1 and modern PowerShell Core.
- **SemVer Coordinate Stability**:
  - Ported the refactored `Parse-RomsSemVerIdentifier` to ensure accurate resolution of versioned identifiers without breaking under complex coordinate strings.
---
## [450d874]
### Added
- **Robust SemVer parsing**: Replaced brittle string-splitting with a structured `Parse-RomsSemVerIdentifier` function, ensuring accurate, future-proof resolution of versioned package identifiers (`name:constraint`).

---
## [d7257e0]
### Fixed
- **Verbose Output Visibility**: Resolved issue where verbose engine logs (Trace/Debug) were missing during uninstallation. Restored `Start-Process` for engine invocation to correctly stream engine output to the console while maintaining command-based execution priority.

## [v0.9.0-alpha] - 2026-05-31
### Added
- **Standard Diagnostic Standardization**:
  - Ported the refactored `Write-Log` with dual-target formatting (Pretty-RAW for Console, Tight-Inline for machine audits).
  - Enforced **"File-by-File Physical Truth"** for Level 2 (TRACE) logging, ensuring every individual file operation is audited.
  - Implemented **"Anti-Ghost"** diagnostics: all diagnostic logs are now physically verified via `Test-Path` before emission.
  - Synchronized all core paths to the standardized **`$global:ROMs_`** variable hierarchy.
- **Machine Handshake Integration**:
  - Implemented the **File Handshake**: the manager now receives 100% accurate installation data via a temporary `handshake.json` file, diffusing the "Logic Bomb" that relied on fuzzy newest-file lookups.
- **Robustness**:
  - Hardened argument parsing and router logic using array sub-expressions `@($args | ...)` to prevent null-indexing crashes.
  - Standardized the purging of legacy variables (e.g., `$systemRoot`, `$metadataRoot`).

## [b00fc6c] - 2026-05-29
### Fixed
- **Interactive Redirection Cleanup:** The manager now detects accidental files created by unquoted SemVer constraints (e.g., `>1.0.0`), prompts for deletion via Stderr, and performs background cleanup after shell-lock release.

## [2232294] - 2026-05-29
### Fixed
- **Path and Pipeline Hardening:** 
    - Switched to absolute entry path resolution (`$PSCommandPath`) to ensure deterministic UAC elevation regardless of working directory.
    - Captured engine exit codes in the orchestration layer to suppress stray `0` outputs in console and audit logs.

## [v0.8.1-alpha | 0d55b9a] - 2026-05-28
### Fixed
- **Log-First Audit Strategy:** Refactored `lib/alternatives.ps1` to log shim removal intent *before* execution. This ensures the master audit log (`roms.log`) captures the removal process even if the standalone engine deletes the artifact before the manager's post-check.

## [v0.8.0-alpha | c4955ee] - 2026-05-28
### Added
- **Robust SemVer Resolution:** Implemented comprehensive support for Caret (`^`), Tilde (`~`), and version ranges in CLI requests.
- **Shell-Bridge Hardening:** Implemented professional-grade quoting and redirection guards to protect special SemVer characters from being mangled during the CMD-to-PowerShell handoff.

## [d3ed04b] - 2026-05-28 
### Added
- **Transactional Rollback:** Implemented a global failure recovery system in the orchestrator. If a multi-package installation chain fails at any step, the manager now automatically uninstalls all previously successful dependencies from that session, ensuring a 100% clean system state.

### Fixed
- **Dependency String Hardening:** Updated the engine dependency check to strip version constraints (e.g., `:^1.0.0`) from package names. This allows the engine to correctly verify installed metadata even when requested with complex SemVer tags.
- **PowerShell String Safety:** Fixed a syntax error in the rollback logger where colons were misinterpreted as drive qualifiers; implemented delimited `${var}` syntax for robust logging.

## [v0.7.0-alpha | 98e7ec6] - 2026-05-27
### Added
- **SemVer 2.0 Engine:** Implemented a robust version resolution module (`lib/semver.ps1`) supporting caret (`^`), tilde (`~`), range (`>=`, `<=`, `>`, `<`), and wildcard (`*`) constraints.
- **Best-Match Selection:** Upgraded the registry discovery engine to collect all version candidates and select the highest satisfying version according to SemVer precedence.
- **Version-Locked Mapping:** Updated the recursive resolver to return explicit versioned identifiers (e.g., `name:version`), ensuring the orchestrator commits to the exact resolution found during the mapping phase.

### Fixed
- **Pre-release Ignoring (Legacy Logic):** Replaced the basic .NET `[version]` casting in `util.ps1` which incorrectly ignored pre-release tags and build metadata. The new engine uses segment-by-segment lexical and numeric comparison for full SemVer 2.0 compliance.
- **Constraint Loss:** Resolved a bug where the manager would default to the latest version of dependencies even if a specific constraint was provided, by ensuring constraints are passed through the entire mapping and acquisition lifecycle.

## [v0.6.1-alpha | aff7897] - 2026-05-27
### Fixed
- **Priority Registration:** Updated the installation orchestrator to correctly extract the `priority` field from package metadata and pass it to the Alternatives system. This enables automatic takeover by higher-priority providers.
- **Strict Auto-Pivot:** Refined the Alternatives switching logic to only pivot the active provider if the new candidate has a **strictly higher** priority than the current selection, preventing unwanted environment churn on equal priorities.
- **Dependency Schema Support:** Hardened the recursive resolver to support the Trinity v1.1.0 `packages` property in addition to legacy formats.

## [v0.6.1-alpha | 4f19d8f] - 2026-05-27
### Fixed
- **Strict Priority Comparison:** Replaced the sort-and-select auto-pivot logic in `lib/alternatives.ps1` with an explicit priority guard. The active provider is now only replaced if the incoming provider's priority is strictly greater than the current one, preventing inadvertent shim churn when equal-priority packages are installed.

## [v0.6.1-alpha | 6eb69eb] - 2026-05-27
### Fixed
- **Trinity `packages` Property Support:** Extended the dependency schema handler in `lib/resolver.ps1` to recognise the `packages` array key introduced in Trinity v1.1.0, in addition to the legacy `roms` key. Prevents dependency resolution failures for manifests using the newer schema.

---

## [v0.6.0-alpha | 328ed7e] - 2026-05-26
### Added
- **Truth-Verification Watchdog:** Implemented a manifest-driven integrity check that verifies engine files against their own metadata. This prevents "empty folder" false positives and ensures a robust self-healing bootstrap.
- **Sacred Ledger Audit:** Performed a full reconciliation of the project history to ensure 100% accuracy of commit hashes and task status.

## [v0.6.0-alpha | 31bf0a2] - 2026-05-26
### Changed
- **Command-Based Orchestration:** Refactored the core installation and uninstallation lifecycle to use the `Invoke-EngineCommand` wrapper, transitioning from script-pathing to global command resolution.
- **Same-Window Recovery:** Implemented automated session PATH synchronization, allowing the manager to use a bootstrapped engine immediately without a terminal restart.

## [v0.6.0-alpha | 2b1183c] - 2026-05-26
### Added
- **Command-Based Execution:** Implemented `lib/executor.ps1` with `Invoke-EngineCommand` to prioritize global command resolution over direct script paths.
- **Session PATH Synchronization:** Added automated `$env:PATH` refresh logic to ensure engine shims are immediately discoverable in the same terminal session.

## [v0.6.0-alpha | c30e455] - 2026-05-26
### Added
- **Engine Source Attribution:** Added explicit logging to identify if the standalone engine was sourced from the Official Registry or the GitHub Recovery API.

## [v0.6.0-alpha | 9dffc5b] - 2026-05-26
### Changed
- **Modular Foundations:** Relocated recovery and discovery logic to a dedicated `lib/bootstrap.ps1` module, enforcing Rule 5 of Modularity Standards (Side-Effect Isolation).
- **Loading Sequence:** Refactored the core router to follow the mandatory Foundation-First loading order for increased stability.

## [v0.6.0-alpha | 274f0c4] - 2026-05-25
### Fixed
- **Handshake Reporting:** Refactored orchestrator to use dynamic flag splatting, resolving the "Fake Error" where the manager reported failure despite engine success.

## [v0.6.0-alpha | b5df055] - 2026-05-25
### Added
- **Secure Engine Discovery:** Implemented deterministic path resolution in `util.ps1` to prevent environment injection attacks.
- **Dynamic Cloud Bootstrap:** Implemented `Initialize-RomsEngine` with live GitHub API discovery and .NET-powered extraction for architecture-specific recovery.
- **Self-Healing Startup:** Integrated automatic engine restoration into the core manager router for a zero-setup user experience.

## [v0.6.0-alpha | 0903717] - 2026-05-24
### Added
- **Modular Hook Orchestration:** Refactored the orchestrator to support the full 4-stage lifecycle (pre/post install & uninstall).
- **Log Contention Resilience:** Implemented a retry-logger with jitter in `core.ps1` to resolve the "Concurrent Log Lock" race condition between Manager and Engine.

---

## [v0.5.0-alpha | 257458a] - 2026-05-23
### Fixed
- **Registry Template Injection:** Hardened the template injector to correctly handle packages with empty `downloadUrl` strings, preventing resolution crashes.
- **Engine Orchestration:** Implemented mandatory exit-code verification for all `rmspkg` calls to ensure the manager correctly reports and halts on engine failures.

## [v0.5.0-alpha | 57534c7] - 2026-05-23
### Added
- **Trinity v1.1.0 Logic Sync**:
  - Implemented mandatory SHA256 and Size verification for all remote packages.
  - Standardized dependency resolution to support object-based manifest schemas.
  - Fixed shim creation bug by adding missing `Set-RomsFileContent` native utility.

---

## [v0.4.0-alpha | 886a810] - 2026-05-20
### Fixed
- **Absolute Path Enforcement:** Hardened the manager to ensure all registered alternative executables and shim targets are stored as absolute paths, preventing "Broken Shims."
- **Orchestration Stability:** Updated the installation lifecycle to force absolute path resolution for local `.rms` files before passing them to the engine.

## [v0.4.0-alpha | 714c0c9] - 2026-05-19
### Added
- **Atomic AVC Model:** Implemented the "Acquire-Verify-Commit" lifecycle for dependency resolution. Packages are staged to `C:\roms\temp\staging` and verified before any system modifications occur.
- **Recursive Resolver:** Implemented `resolver.ps1` for multi-tier dependency mapping with circular dependency detection.

### Changed
- **Pre-Install Verification:** The manager now aborts and cleans up the staging area if any dependency in the tree is missing or corrupted, ensuring zero system pollution.

---

## [v0.3.0-alpha | 6849299] - 2026-05-18
### Added
- **Recursive Dependency Resolution:** Implemented `resolver.ps1` module for automatic, multi-tier dependency fetching and installation.
- **Circular Dependency Detection:** Implemented stack-based guardrails to prevent infinite recursion in dependency chains.

### Fixed
- **Shim Migration Completion:** Fixed a variable inconsistency between `SHIM_DIR` and `BIN_DIR`.

## [v0.3.0-alpha | 03853f0] - 2026-05-15
### Added
- **Manual Provider Selection (`roms select`):** Implemented `Select-RomsAlternative` in `lib/logic.ps1` with full interactive mode — lists all managed commands with their current lock status, lets the user pick a numbered provider, and applies a manual lock. Supports `roms select <command> auto` to revert a locked command back to automatic mode.
- **Manual→Auto Safety Fallback:** If a manually-locked provider is uninstalled, the system automatically reverts that command to auto mode and promotes the next-best provider rather than leaving a broken shim.
- **Help Menu Updated:** Added `roms select <command> [pkg]` entry to the help output.
- **Router Updated:** Added `roms select` to the command routing table and elevated it alongside `install`/`uninstall` to require administrator privileges.

---

## [v0.3.0-alpha | 8b6062a] - 2026-05-16
### Added
- **Modular Refactor:** Decomposed monolithic logic into specialized library modules: `core`, `util`, `sync`, `discovery`, `alternatives`, and `orchestrator`.
- **Manual Locking (`roms select`):** Implemented interactive provider selection and shim locking.

---

## [v0.2.0-alpha | ff4a877] - 2026-05-15
### Added
- **Auto-Pivot:** Automatic shim redirection when the active provider for a command is uninstalled.
- **Improved Logging:** Master log (`roms.log`) tracks all system modifications with timestamps.

## [v0.2.0-alpha | f8f4862] - 2026-05-14
### Changed
- **Help Menu Styling:** Updated section headers in `lib/help.ps1` — "Usage:" and "Global Flags:" are now rendered in yellow (`USAGE:`, `GLOBAL FLAGS:`) for improved CLI readability.

## [v0.2.0-alpha | 231ce6c] - 2026-05-14
### Added
- **Manager-Side Shim Layer:** Implemented `Manage-Shim` in `lib/logic.ps1`. The manager now directly writes `.bat` shim files to `C:\roms\bin`, handling both `.ps1` and native executable targets. Returns the shim path as an artifact for transaction tracking.
- **Alternatives Registration:** Implemented `Register-Alternative` — after the engine reports a successful install via JSON, the manager parses the report and registers each executable as a provider in the alternatives database, creating shims immediately.
- **UAC Elevation Utility:** Implemented `Confirm-RomsElevation` in `lib/core.ps1`. Detects if the session lacks administrator rights and re-launches the script with `RunAs`, forwarding all original arguments verbatim.
- **Engine Delegation:** The install flow now calls `rmspkg install <path> -noShim`, parses the structured JSON report, and delegates shim creation entirely to the manager layer.

---

## [v0.1.0-alpha] - 2026-05-14
### Added
- **Initial Release:** Core `roms` CLI router with `install`, `uninstall`, and `list` capabilities.
- **Speed Search:** Remote registry synchronization with local caching.

## [v0.1.0-alpha | af58b6b] - 2026-05-13
### Added
- **Alternatives Database Persistence:** Implemented `Get-AlternativesData` and `Set-AlternativesData` helpers in `lib/logic.ps1` using `.NET` native IO (`[System.IO.File]`) for reliable read/write of `alternatives.json`. Added `$global:ALTERNATIVES_FILE` path constant to `lib/core.ps1`.

## [v0.1.0-alpha | ee9ead6] - 2026-05-13
### Fixed
- **Router Array Unwrapping Bug:** Fixed a PowerShell coercion issue in `roms.ps1` where a single-element argument array was being unwrapped into a bare string. Changed `[array](...)` cast to `@(...)` to enforce array type and prevent argument-parsing failures in sub-commands.

## [v0.1.0-alpha | e9cced5] - 2026-05-13
### Added
- **Remote Package Install:** `Invoke-RomsInstall` (renamed from `Install-Package`) now resolves packages by name from the local registry cache. Downloads the `.rms` file, performs SHA256 integrity verification using native `.NET` crypto, and aborts on mismatch.
- **Command-Based CLI Standard:** Install and uninstall calls to `rmspkg` now use subcommand syntax (`rmspkg install <path>`, `rmspkg uninstall <name>`) instead of positional flag passing.
- **Internal Namespace Protection:** Added help-as-default routing and input guards to prevent empty or internal command strings from reaching the engine.

## [v0.1.0-alpha | 35b7cb7] - 2026-05-12
### Added
- **Multi-Source Registry Synchronization (`roms update`):** Implemented `Update-Registry` and `Initialize-Sources` in `lib/logic.ps1`. On first run, bootstraps a default `sources.json` pointing to the official registry. On update, iterates all sources and caches their index files to `C:\roms\cache\`.
- **Package Discovery (`roms search`):** Implemented `Search-Packages` — queries all cached `.index.json` files, annotates each result with its source name, and renders a formatted table. Warns if the cache is empty and prompts `roms update`.
- **Path & Registry Constants:** Added `$global:SOURCES_FILE`, `$global:OFFICIAL_REPO`, and corrected cache path to `$global:CACHE_DIR = C:\roms\cache` in `lib/core.ps1`.

## [v0.1.0-alpha | 72124ea] - 2026-05-12
### Added
- **Initial Modular Release:** Created the foundational file structure: `roms.ps1` (CLI entry point), `roms.bat` (Windows launcher shim), `lib/core.ps1` (global constants, logging, transaction lock), `lib/help.ps1` (help output), `lib/logic.ps1` (install/uninstall/list stubs).
- **CLI Router:** `roms.ps1` dispatches `list`, `install`, `uninstall`, and `help` commands with argument parsing and global flag support (`-y`, `-v`).
- **Transaction System:** `Enter-RomsTransaction` / `Exit-RomsTransaction` in `lib/core.ps1` provides a file-based lock at `C:\roms\roms.lock` to prevent concurrent modifications.
- **Structured Logging:** `Write-Log` in `lib/core.ps1` writes timestamped, severity-tagged entries to `C:\roms\logs\roms.log` with retry-on-lock resilience.
- **Package Listing:** `List-Packages` reads installed package metadata from `C:\roms\.metadata\` and renders a formatted table.
