# resolver.ps1 - Recursive Dependency Resolution Logic

$script:ResolutionStack = @()

# ---------------------------------------------
# DEPENDENCY RESOLUTION (Recursive Depth-First)
# Resolves package dependencies into a flat install list using depth-first traversal.
# Input: $Dependencies (array of "name:constraint" strings like "beta:^1.0.0")
# Output: Array of "name:version" strings ready for installation
#
# HOW IT WORKS:
# 1. Normalize input (packages, roms, or flat array) into name:constraint pairs
# 2. Skip if already in metadata (already installed)
# 3. Detect circular dependencies via ResolutionStack tracking
# 4. Skip if already collected in this resolution run
# 5. Find best satisfying version in registry via Get-RomsRegistryPackage
# 6. Recurse into sub-dependencies before adding to the list
# 7. Return collected list in install order (leaf dependencies first)
#
# THROWS: "Dependency 'X' not found in registry" or "Circular dependency chain found"
# ---------------------------------------------
function Get-RomsDependencyList {
    param(
        [Parameter(Mandatory=$true)]
        $Dependencies,
        
        [Parameter(Mandatory=$false)]
        [string[]]$ResolutionStack = @(),
        
        [Parameter(Mandatory=$false)]
        [string[]]$CollectedList = @()
    )

    Write-Log "Tracing dependency resolution for: $($Dependencies -join ', ')" "TRACE"
    Write-Log "Raw Dependency Input: $($Dependencies | ConvertTo-Json -Compress)" "RAW"

    # 1. Normalize Dependencies to an array
    $depIdentifiers = @()
    if ($Dependencies -is [System.Array]) {
        $depIdentifiers = $Dependencies
    } elseif ($Dependencies.packages -is [System.Array]) {
        $depIdentifiers = $Dependencies.packages
    } elseif ($Dependencies.roms -is [System.Array]) {
        $depIdentifiers = $Dependencies.roms
    }

    if ($depIdentifiers.Count -eq 0) {
        return $CollectedList
    }

    foreach ($depIdentifier in $depIdentifiers) {
        # 2. Parse Identifier (e.g., "beta:^1.0.0" or just "beta")
        $parsed = Parse-RomsSemVerIdentifier -Identifier $depIdentifier
        $depName = $parsed.Name
        $constraint = $parsed.Constraint

        Write-Log "Tracing dependency: $depName (Constraint: $constraint)" "TRACE"

        # 3. Check if already installed with satisfying version
        $metaPath = [System.IO.Path]::Combine($global:ROMs_METADATA, "$depName.json")
        if ([System.IO.File]::Exists($metaPath)) {
            try {
                $meta = [System.IO.File]::ReadAllText($metaPath) | ConvertFrom-Json
                $installedVersion = $meta.version
                if ($installedVersion -and (Test-RomsVersionMatch -CurrentVersion $installedVersion -Constraint $constraint)) {
                    Write-Log "Dependency '$depName' already installed (v$installedVersion) satisfies '$constraint'. Skipping." "TRACE"
                    continue
                }
                Write-Log "Dependency '$depName' installed v$installedVersion does NOT satisfy '$constraint'. Will upgrade." "TRACE"
            } catch {
                Write-Log "Could not read metadata for '$depName'. Proceeding with resolution." "WARN"
            }
        }

        # 4. Detect Circular Dependencies
        if ($ResolutionStack -contains $depName) {
            $path = ($ResolutionStack + $depName) -join " -> "
            Write-Log "CIRCULAR DEPENDENCY DETECTED: $path" "ERROR"
            throw [System.Security.SecurityException]::new($global:ROMS_REASON_RESOLUTION_FAILED)
        }

        # 5. Skip if already collected for this run
        # 5. Skip if already collected for this run -- but only if the version
        # already chosen actually satisfies THIS constraint too. Two packages
        # can depend on the same name with incompatible constraints (e.g.
        # lib:^1.0.0 and lib:^2.0.0); silently keeping whichever was resolved
        # first would install one of them against a version it never agreed to.
        $existingItem = $null
        foreach ($item in $CollectedList) {
            # Type guard ensures safe string evaluation if non-string enters the collection
            if ($item -is [string] -and ($item -eq $depName -or $item.StartsWith("${depName}:"))) {
                $existingItem = $item
                break
            }
        }
        if ($existingItem) {
            $existingVersion = ($existingItem -split ':', 2)[1]
            if ($existingVersion -and (Test-RomsVersionMatch -CurrentVersion $existingVersion -Constraint $constraint)) {
                Write-Log "Dependency '$depName' already in collection at v$existingVersion, satisfies '$constraint'. Skipping." "TRACE"
                continue
            }
            Write-Log "Dependency conflict: '$depName' needed at '$constraint' but v$existingVersion was already chosen for another package in this install." "ERROR"
            throw [System.Security.SecurityException]::new($global:ROMS_REASON_DEPENDENCY_CONFLICT)
        }

        # 6. Find best satisfying version in registry
        $pkg = Get-RomsRegistryPackage -Name $depName -Constraint $constraint
        if (!$pkg) {
            Write-Log "Dependency '$depName' (Constraint: $constraint) not found in registry." "ERROR"
            throw [System.Security.SecurityException]::new($global:ROMS_REASON_RESOLUTION_FAILED)
        }

        Write-Log "Found satisfying package: $($pkg.name) v$($pkg.version)" "TRACE"

        # 7. Discover Sub-Dependencies (Recursion)
        if ($pkg.dependencies) {
            $CollectedList = @(Get-RomsDependencyList -Dependencies $pkg.dependencies -ResolutionStack ($ResolutionStack + $depName) -CollectedList $CollectedList)
        }

        # 8. Add specific versioned identifier to the list
        $item = "${depName}:$($pkg.version)"
        $CollectedList += $item
        Write-Log "Added to resolution list: $item" "TRACE"
    }

    Write-Log "Raw Collected List: $($CollectedList -join ', ')" "RAW"
    # Stream the array directly into the pipeline without a unary comma.
    # Callers wrap with @(...) to guarantee a flat 1D array across all cases
    # (0, 1, or multiple items), preventing nested array wrapping ([ [string[]]@() ]).
    return $CollectedList
}
