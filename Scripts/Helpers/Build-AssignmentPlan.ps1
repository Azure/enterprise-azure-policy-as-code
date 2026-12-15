function Build-AssignmentPlan {
    [CmdletBinding()]
    param (
        [string] $AssignmentsRootFolder,
        [hashtable] $PacEnvironment,
        [hashtable] $ScopeTable,
        [hashtable] $DeployedPolicyResources,
        [hashtable] $Assignments,
        [hashtable] $RoleAssignments,
        [hashtable] $AllAssignments,
        [hashtable] $ReplaceDefinitions,
        [hashtable] $PolicyRoleIds,
        [hashtable] $CombinedPolicyDetails,
        [hashtable] $DeprecatedHash,
        [switch] $DetailedOutput,
        [Parameter(HelpMessage = "If set, suppress informational reporting about built-in definition version updates.")]
        [switch] $SuppressVersionUpdateInformation,
        [Parameter(HelpMessage = "If set, upgrade built-in assignments without a definitionVersion in the assignment files to the latest major version.")]
        [switch] $AutoUpgradeMajorVersions
    )

    Write-ModernSection -Title "Processing Policy Assignments" -Color Blue
    Write-ModernStatus -Message "Source folder: $AssignmentsRootFolder" -Status "info" -Indent 2

    $assignmentFiles = @()
    $assignmentFiles += Get-ChildItem -Path $AssignmentsRootFolder -Recurse -File -Filter "*.json"
    $assignmentFiles += Get-ChildItem -Path $AssignmentsRootFolder -Recurse -File -Filter "*.jsonc"
    $jsonFiles = @(Get-ChildItem -Path $AssignmentsRootFolder -Recurse -File -Filter "*.json")
    $jsoncFiles = @(Get-ChildItem -Path $AssignmentsRootFolder -Recurse -File -Filter "*.jsonc")
    $csvFiles = @(Get-ChildItem -Path $AssignmentsRootFolder -Recurse -File -Filter "*.csv")

    $parameterFilesToIgnore = [System.Collections.ArrayList]::new()
    $collectParameterFileReferences = {
        param(
            [Parameter(Mandatory = $false)] $Node,
            [Parameter(Mandatory = $true)] [string] $BasePath,
            [Parameter(Mandatory = $true)] [string] $AssignmentsRootFolder
        )

        if ($null -eq $Node) {
            return
        }

        if ($Node -is [System.Collections.IDictionary]) {
            foreach ($key in $Node.Keys) {
                $value = $Node[$key]
                if ($key -ieq 'parameterFile' -and $null -ne $value) {
                    $parameterFileValue = [string]$value
                    if (-not [string]::IsNullOrWhiteSpace($parameterFileValue)) {
                        $candidatePath = $parameterFileValue
                        if (-not [System.IO.Path]::IsPathRooted($candidatePath)) {
                            $candidatePath = Join-Path -Path $BasePath -ChildPath $candidatePath
                        }
                        try {
                            $resolvedPath = (Resolve-Path -Path $candidatePath -ErrorAction Stop).Path
                        }
                        catch {
                            $resolvedPath = [System.IO.Path]::GetFullPath($candidatePath)
                        }
                        $rootRelativePath = [System.IO.Path]::GetRelativePath($AssignmentsRootFolder, $resolvedPath)
                        foreach ($entry in @($resolvedPath, $rootRelativePath, (Split-Path -Leaf $resolvedPath), (Split-Path -Leaf $candidatePath))) {
                            if (-not [string]::IsNullOrWhiteSpace($entry) -and -not $parameterFilesToIgnore.Contains($entry)) {
                                $null = $parameterFilesToIgnore.Add($entry)
                            }
                        }
                    }
                }
                & $collectParameterFileReferences $value $BasePath $AssignmentsRootFolder
            }
            return
        }

        if ($Node -is [System.Collections.IEnumerable] -and -not ($Node -is [string])) {
            foreach ($item in $Node) {
                & $collectParameterFileReferences $item $BasePath $AssignmentsRootFolder
            }
        }
    }

    foreach ($assignmentFile in $assignmentFiles) {
        try {
            $assignmentObject = (Get-Content -Path $assignmentFile.FullName -Raw -ErrorAction Stop) | ConvertFrom-Json -Depth 100 -AsHashtable
            & $collectParameterFileReferences $assignmentObject (Split-Path -Parent $assignmentFile.FullName) $AssignmentsRootFolder
        }
        catch {
            continue
        }
    }

    $assignmentFiles = @(
        $assignmentFiles | Where-Object {
            $fullName = $_.FullName
            $relativePath = [System.IO.Path]::GetRelativePath($AssignmentsRootFolder, $fullName)
            foreach ($ignored in $parameterFilesToIgnore) {
                if ($ignored -and (($ignored -eq $fullName) -or ($ignored -eq $_.Name) -or ($ignored -eq $relativePath))) {
                    return $false
                }
            }
            return $true
        }
    )

    $parameterFilesCsv = @{}
    foreach ($jsonFile in @($jsonFiles + $jsoncFiles)) {
        if (-not $parameterFilesCsv.ContainsKey($jsonFile.Name)) {
            $parameterFilesCsv.Add($jsonFile.Name, $jsonFile.FullName)
        }
    }
    foreach ($csvFile in $csvFiles) {
        if (-not $parameterFilesCsv.ContainsKey($csvFile.Name)) {
            $parameterFilesCsv.Add($csvFile.Name, $csvFile.FullName)
        }
    }
    if ($assignmentFiles.Length -gt 0) {
        Write-ModernStatus -Message "Found $($assignmentFiles.Length) assignment files" -Status "success" -Indent 2
    }
    else {
        Write-Warning "No Policy Assignment files found! Deleting any Policy Assignments."
    }

    # Cache role assignments and definitions
    $deployedPolicyAssignments = $deployedPolicyResources.policyassignments.managed
    $deployedRoleAssignmentsByPrincipalId = $DeployedPolicyResources.roleAssignmentsByPrincipalId
    $deleteCandidates = $deployedPolicyAssignments.Clone()
    $roleDefinitions = $DeployedPolicyResources.roleDefinitions
    $allDeployedDefinitions = @{}
    foreach ($definitionId in $DeployedPolicyResources.policydefinitions.all.Keys) {
        $allDeployedDefinitions[$definitionId] = $DeployedPolicyResources.policydefinitions.all.$definitionId
    }
    foreach ($definitionId in $DeployedPolicyResources.policysetdefinitions.all.Keys) {
        $allDeployedDefinitions[$definitionId] = $DeployedPolicyResources.policysetdefinitions.all.$definitionId
    }
    $versionStatuses = [System.Collections.ArrayList]::new()
    $excludedPolicyAssignmentFiles = if ($null -ne $PacEnvironment.desiredState.excludedPolicyAssignmentFiles) {
        @($PacEnvironment.desiredState.excludedPolicyAssignmentFiles)
    } else { @() }
    $excludedAssignmentFiles = @($assignmentFiles | Where-Object { $_.Name -in $excludedPolicyAssignmentFiles })
    $assignmentFilesToProcess = @($assignmentFiles | Where-Object { $_.Name -notin $excludedPolicyAssignmentFiles })

    foreach ($excludedAssignmentFile in $excludedAssignmentFiles) {
        Write-ModernStatus -Message "Excluded by configuration: $($excludedAssignmentFile.FullName)" -Status "skip" -Indent 4
    }

    # Process each assignment file
    foreach ($assignmentFile in $assignmentFilesToProcess) {

        $Json = Get-Content -Path $assignmentFile.FullName -Raw -ErrorAction Stop
        $includedCloudEnvironments = ($Json | ConvertFrom-Json).epacCloudEnvironments
        if ($includedCloudEnvironments) {
            if ($pacEnvironment.cloud -notIn $includedCloudEnvironments) {
                continue
            }
        }

        $assignmentObject = $null
        try {
            $assignmentObject = $Json | ConvertFrom-Json -Depth 100 -AsHashtable
        }
        catch {
            Write-Error "Assignment JSON file '$($assignmentFile.FullName)' is not valid." -ErrorAction Stop
        }
        # Remove-NullFields $assignmentObject

        # Collect all assignment definitions (values)
        $rootAssignmentDefinition = @{
            nodeName                       = "/"
            metadata                       = @{
                assignedBy = $PacEnvironment.deployedBy
            }
            assignment                     = @{
                append      = $false
                name        = ""
                displayName = ""
                description = ""
            }
            enforcementMode                = "Default"
            parameters                     = @{}
            additionalRoleAssignments      = [System.Collections.ArrayList]::new()
            requiredRoleAssignments        = $null
            nonComplianceMessages          = [System.Collections.ArrayList]::new()
            overrides                      = [System.Collections.ArrayList]::new()
            resourceSelectors              = [System.Collections.ArrayList]::new()
            hasErrors                      = $false
            hasOnlyNotSelectedEnvironments = $false
            ignoreBranch                   = $false
            managedIdentityLocation        = $PacEnvironment.managedIdentityLocation
            notScopesList                  = [System.Collections.ArrayList]::new()
            csvRowsValidated               = $false
        }

        $hasErrors, $assignmentsList = Build-AssignmentDefinitionNode `
            -PacEnvironment $PacEnvironment `
            -ScopeTable $ScopeTable `
            -ParameterFilesCsv $parameterFilesCsv `
            -AssignmentFilePath $assignmentFile.FullName `
            -DefinitionNode $assignmentObject `
            -AssignmentDefinition $rootAssignmentDefinition `
            -CombinedPolicyDetails $CombinedPolicyDetails `
            -PolicyRoleIds $PolicyRoleIds `
            -RoleDefinitions $roleDefinitions `
            -DeprecatedHash $DeprecatedHash

        if ($hasErrors) {
            Write-Error "Assignment definitions content errors" -ErrorAction Stop
        }

        $isUserAssignedAny = $false
        foreach ($assignment in $assignmentsList) {

            # Remove-NullFields $assignment
            $id = $assignment.id
            $AllAssignments[$id] = $assignment
            $displayName = $assignment.displayName
            $description = $assignment.description
            $metadata = $assignment.metadata
            $parameters = $assignment.parameters
            $policyDefinitionId = $assignment.policyDefinitionId
            $definitionVersion = $assignment.definitionVersion
            $scope = $assignment.scope
            $notScopes = $assignment.notScopes
            $enforcementMode = $assignment.enforcementMode
            $nonComplianceMessages = $assignment.nonComplianceMessages
            $overrides = $assignment.overrides
            $resourceSelectors = $assignment.resourceSelectors

            if (-not $SuppressVersionUpdateInformation -or $AutoUpgradeMajorVersions) {
                # Evaluate every assignment, not only the ones pinning a version in the definition
                # files: Azure stamps '{latestMajor}.*.*' on assignments created without a version,
                # so an unpinned assignment silently stops at that major version.
                $deployedDefinitionVersion = $null
                if ($deployedPolicyAssignments.ContainsKey($id)) {
                    $deployedAssignmentProperties = Get-PolicyResourceProperties $deployedPolicyAssignments.$id
                    if ($deployedAssignmentProperties.policyDefinitionId -eq $policyDefinitionId) {
                        $deployedDefinitionVersion = $deployedAssignmentProperties.definitionVersion
                    }
                }
                $versionStatus = Get-BuiltInVersionStatus `
                    -PolicyDefinitionId $policyDefinitionId `
                    -DefinitionVersion $definitionVersion `
                    -DeployedDefinitionVersion $deployedDefinitionVersion `
                    -PolicyDefinition $allDeployedDefinitions[$policyDefinitionId]
                $versionStatus.assignmentId = $id
                $versionStatus.assignmentDisplayName = $displayName
                $versionStatus.scope = $scope
                $versionStatus.isNewAssignment = -not $deployedPolicyAssignments.ContainsKey($id)
                if ($AutoUpgradeMajorVersions) {
                    $autoUpgradePlanned = Set-BuiltInMajorVersionAutoUpgrade `
                        -Assignment $assignment `
                        -VersionStatus $versionStatus
                    if ($autoUpgradePlanned) {
                        $definitionVersion = $assignment.definitionVersion
                    }
                }
                $null = $versionStatuses.Add($versionStatus)
            }

            if ($deployedPolicyAssignments.ContainsKey($id)) {
                # Update and replace scenarios
                $deployedPolicyAssignment = $deployedPolicyAssignments[$id]
                $deployedPolicyAssignmentProperties = Get-PolicyResourceProperties $deployedPolicyAssignment
                $deleteCandidates.Remove($id) # do not delete

                $replacedDefinition = $ReplaceDefinitions.ContainsKey($policyDefinitionId)
                $changedPolicyDefinitionId = $policyDefinitionId -ne $deployedPolicyAssignmentProperties.policyDefinitionId
                $definitionVersionMatches = $true
                if ($definitionVersion) {
                    $definitionVersionMatches = $definitionVersion -eq $deployedPolicyAssignmentProperties.definitionVersion
                }
                $displayNameMatches = $displayName -eq $deployedPolicyAssignmentProperties.displayName
                $descriptionMatches = $description -eq $deployedPolicyAssignmentProperties.description
                $notScopesMatch = Confirm-ObjectValueEqualityDeep `
                    $deployedPolicyAssignmentProperties.notScopes `
                    $notScopes
                $parametersMatch = Confirm-ParametersUsageMatches `
                    -ExistingParametersObj $deployedPolicyAssignmentProperties.parameters `
                    -DefinedParametersObj $parameters `
                    -CompareValueEntryForExistingParametersObj
                $metadataMatches, $changePacOwnerId = Confirm-MetadataMatches `
                    -ExistingMetadataObj $deployedPolicyAssignmentProperties.metadata `
                    -DefinedMetadataObj $metadata `
                    -SuppressPacOwnerIdMessage:$DetailedOutput
                $enforcementModeMatches = $enforcementMode -eq $deployedPolicyAssignmentProperties.enforcementMode
                $nonComplianceMessagesMatches = Confirm-ObjectValueEqualityDeep `
                    $deployedPolicyAssignmentProperties.nonComplianceMessages `
                    $nonComplianceMessages
                $overridesMatch = Confirm-ObjectValueEqualityDeep `
                    $deployedPolicyAssignmentProperties.overrides `
                    $overrides
                $resourceSelectorsMatch = Confirm-ObjectValueEqualityDeep `
                    $deployedPolicyAssignmentProperties.resourceSelectors `
                    $resourceSelectors
                $identityStatus = Build-AssignmentIdentityChanges `
                    -Existing $deployedPolicyAssignment `
                    -Assignment $assignment `
                    -ReplacedAssignment ($replacedDefinition -or $changedPolicyDefinitionId) `
                    -DeployedRoleAssignmentsByPrincipalId $deployedRoleAssignmentsByPrincipalId
                if ($identityStatus.requiresRoleChanges) {
                    $null = $RoleAssignments.added.AddRange($identityStatus.added)
                    $null = $RoleAssignments.updated.AddRange($identityStatus.updated)
                    $null = $RoleAssignments.removed.AddRange($identityStatus.removed)
                    $RoleAssignments.numberOfChanges += ($identityStatus.numberOfChanges)
                }
                if ($identityStatus.isUserAssigned) {
                    $isUserAssignedAny = $true
                }

                # Check if Policy assignment in Azure is the same as in the JSON file
                $changesStrings = @()
                $match = $displayNameMatches -and $descriptionMatches -and $parametersMatch -and $metadataMatches -and $definitionVersionMatches -and !$changePacOwnerId `
                    -and $enforcementModeMatches -and $notScopesMatch -and $nonComplianceMessagesMatches -and $overridesMatch -and $resourceSelectorsMatch -and !$identityStatus.replaced
                if ($match) {
                    # no Assignment properties changed
                    $Assignments.numberUnchanged++
                    if ($identityStatus.requiresRoleChanges) {
                        # role assignments for Managed Identity changed - caused by a mangedIdentityLocation changed or a previously failed role assignment failure
                        Write-AssignmentDetails -DisplayName $displayName -Scope $scope -Prefix "Update($($identityStatus.changedIdentityStrings -join ','))" -IdentityStatus $identityStatus -ScopeTable $ScopeTable
                    }
                    else {
                        # Write-AssignmentDetails -DisplayName $displayName -Scope $scope -Prefix "Unchanged" -IdentityStatus $identityStatus
                    }
                }
                else {
                    # One or more properties have changed
                    if ($identityStatus.replaced) {
                        # Assignment must be deleted and recreated (new)
                        if ($changedPolicyDefinitionId) {
                            $changesStrings += "definitionId"
                        }
                        if ($replacedDefinition) {
                            $changesStrings += "replacedDefinition"
                        }
                        $changesStrings += ($identityStatus.changedIdentityStrings)
                    }
                    elseif ($identityStatus.requiresRoleChanges) {
                        $changesStrings += ($identityStatus.changedIdentityStrings)
                    }

                    if (!$displayNameMatches) {
                        $changesStrings += "displayName"
                    }
                    if (!$descriptionMatches) {
                        $changesStrings += "description"
                    }
                    if ($changePacOwnerId) {
                        $changesStrings += "owner"
                    }
                    if (!$metadataMatches) {
                        $changesStrings += "metadata"
                    }
                    if (!$definitionVersionMatches) {
                        $changesStrings += "definitionVersion"
                    }
                    if (!$parametersMatch) {
                        $changesStrings += "parameters"
                    }
                    if (!$enforcementModeMatches) {
                        $changesStrings += "enforcementMode"
                    }
                    if (!$notScopesMatch) {
                        $changesStrings += "notScopes"
                    }
                    if (!$nonComplianceMessagesMatches) {
                        $changesStrings += "nonComplianceMessages"
                    }
                    if (!$overridesMatch) {
                        $changesStrings += "overrides"
                    }
                    if (!$resourceSelectorsMatch) {
                        $changesStrings += "resourceSelectors"
                    }

                    $changesString = $changesStrings -join ","
                    $updateCollection = $Assignments.update
                    $prefixText = "Update($changesString)"
                    if ($identityStatus.replaced) {
                        $prefixText = "Replace($changesString)"
                        $updateCollection = $Assignments.replace
                    }
                    if ($Assignments.update.ContainsKey($id) -or $Assignments.replace.ContainsKey($id)) {
                        Write-Error "Duplicate Policy Assignment ID '$id' found in the JSON files." -ErrorAction Stop
                    }
                    if ($null -ne $identityStatus.existingLocation) {
                        if ($assignment -is [System.Collections.IDictionary]) {
                            $assignment['existingLocation'] = $identityStatus.existingLocation
                        }
                        else {
                            $assignment | Add-Member -MemberType NoteProperty -Name existingLocation -Value $identityStatus.existingLocation -Force
                        }
                    }
                    $null = $updateCollection.Add($id, $assignment)
                    Write-AssignmentDetails `
                        -DisplayName $displayName `
                        -Scope $scope `
                        -Prefix $prefixText `
                        -IdentityStatus $identityStatus `
                        -ScopeTable $ScopeTable `
                        -DetailedOutput:$DetailedOutput `
                        -DeployedAssignment $deployedPolicyAssignment `
                        -DesiredAssignment $assignment `
                        -ChangedProperties $changesStrings
                    $Assignments.numberOfChanges++
                }
            }
            else {
                # New Assignment
                $null = $Assignments.new.Add($id, $assignment)
                $Assignments.numberOfChanges++
                $identityStatus = Build-AssignmentIdentityChanges `
                    -Existing $null `
                    -Assignment $assignment `
                    -ReplacedAssignment $false `
                    -DeployedRoleAssignmentsByPrincipalId $deployedRoleAssignmentsByPrincipalId
                if ($identityStatus.requiresRoleChanges) {
                    $null = $RoleAssignments.added.AddRange($identityStatus.added)
                    $RoleAssignments.numberOfChanges += ($identityStatus.numberOfChanges)
                }
                if ($identityStatus.isUserAssigned) {
                    $isUserAssignedAny = $true
                }
                Write-AssignmentDetails `
                    -DisplayName $displayName `
                    -Scope $scope `
                    -Prefix "New" `
                    -IdentityStatus $identityStatus `
                    -ScopeTable $ScopeTable `
                    -DetailedOutput:$DetailedOutput `
                    -DeployedAssignment $null `
                    -DesiredAssignment $assignment
            }
        }
    }

    $strategy = $PacEnvironment.desiredState.strategy
    $keepDfcSecurityAssignments = $PacEnvironment.desiredState.keepDfcSecurityAssignments
    $keepDfcPlanAssignments = $PacEnvironment.desiredState.keepDfcPlanAssignments
    if ($deleteCandidates.psbase.Count -gt 0) {
        foreach ($id in $deleteCandidates.Keys) {
            $deleteCandidate = $deleteCandidates.$id
            $deleteCandidateProperties = Get-PolicyResourceProperties $deleteCandidate
            $name = $deleteCandidate.name
            $displayName = $deleteCandidateProperties.displayName
            $scope = $deleteCandidateProperties.scope
            $pacOwner = $deleteCandidate.pacOwner
            $shallDelete = Confirm-DeleteForStrategy `
                -PacOwner $pacOwner `
                -Strategy $strategy `
                -KeepDfcSecurityAssignments $keepDfcSecurityAssignments `
                -KeepDfcPlanAssignments $keepDfcPlanAssignments
            # Check if this Policy Assignment type is "SystemHidden" and skip deletion - this seems to be only the case from Microsoft Managed Policies
            if ( $deleteCandidateProperties.assignmentType -eq "SystemHidden") {
                $shallDelete = $false
                # Commented out for now - Check if these are the 2 required MFA Policies and ignore them
                # if ( ($id.split("/"))[-1] -in @("sys.mfa-write", "sys.mfa-delete")) {
                #     $shallDelete = $false
                # }
            }
            if ($shallDelete) {
                # always delete if owned by this Policy as Code solution
                # never delete if owned by another Policy as Code solution
                # if strategy is "full", delete with unknown owner (missing pacOwnerId)
                $identityStatus = Build-AssignmentIdentityChanges `
                    -Existing $deleteCandidate `
                    -Assignment $null `
                    -ReplacedAssignment $false `
                    -DeployedRoleAssignmentsByPrincipalId $deployedRoleAssignmentsByPrincipalId
                if ($identityStatus.requiresRoleChanges) {
                    $null = $RoleAssignments.removed.AddRange($identityStatus.removed)
                    $RoleAssignments.numberOfChanges += ($identityStatus.numberOfChanges)
                }
                if ($identityStatus.isUserAssigned) {
                    $isUserAssignedAny = $true
                }
                Write-AssignmentDetails -DisplayName $displayName -Scope $scope -Prefix "Delete" -IdentityStatus $identityStatus -ScopeTable $ScopeTable -DetailedOutput:$DetailedOutput -DeployedAssignment $deleteCandidate
                
                # Detailed context is now handled in Write-AssignmentDetails
                
                $splat = @{
                    id          = $id
                    name        = $name
                    scopeId     = $scope
                    displayName = $displayName
                }

                $AllAssignments.Remove($id)
                $Assignments.delete.Add($id, $splat)
                $Assignments.numberOfChanges++

            }
            else {
                $identityStatus = @{
                    requiresRoleChanges    = $false
                    numberOfChanges        = 0
                    added                  = @()
                    removed                = @()
                    changedIdentityStrings = @()
                    replaced               = $false
                    isUserAssigned         = $false
                }
                $shortScope = $scope -replace "/providers/Microsoft.Management", ""
                switch ($pacOwner) {
                    thisPaC { 
                        Write-Error "Policy Assignment '$displayName' at $shortScope owned by this Policy as Code solution should have been deleted." -ErrorAction Stop
                    }
                    otherPaC {
                        if ($VerbosePreference -eq "Continue") {
                            Write-AssignmentDetails -DisplayName $displayName -Scope $shortScope -Prefix "Skipping delete (owned by other PaC):" -IdentityStatus $identityStatus -ScopeTable $ScopeTable
                        }
                    }
                    unknownOwner {
                        if ($VerbosePreference -eq "Continue") {
                            Write-AssignmentDetails -DisplayName $displayName -Scope $shortScope -Prefix "Skipping delete owned by unknown (strategy $strategy):" -IdentityStatus $identityStatus -ScopeTable $ScopeTable
                        }
                    }
                    managedByDfcSecurityPolicies {
                        if ($VerbosePreference -eq "Continue") {
                            Write-AssignmentDetails -DisplayName $displayName -Scope $shortScope -Prefix "Skipping delete (DfC Security Policies):" -IdentityStatus $identityStatus -ScopeTable $ScopeTable
                        }
                    }
                    managedByDfcDefenderPlans {
                        if ($VerbosePreference -eq "Continue") {
                            Write-AssignmentDetails -DisplayName $displayName -Scope $shortScope -Prefix "Skipping delete (DfC Defender Plans):" -IdentityStatus $identityStatus -ScopeTable $ScopeTable
                        }
                    }
                }
            } 
        }
    }

    if (-not $SuppressVersionUpdateInformation) {
        $majorVersionUpdates = @($versionStatuses | Where-Object { $_.updateAvailable })

        Write-ModernStatus -Message "Checked $($versionStatuses.Count) assignment(s) for built-in major version updates" -Status "info" -Indent 2
        $counts = [ordered]@{
            current      = @($versionStatuses | Where-Object { $_.status -eq "current" }).Count
            tracksLatest = @($versionStatuses | Where-Object { $_.status -eq "tracksLatest" }).Count
            custom       = @($versionStatuses | Where-Object { $_.status -eq "custom" }).Count
            unknown      = @($versionStatuses | Where-Object { $_.status -eq "unknown" }).Count
        }
        Write-ModernStatus -Message "On latest major: $($counts.current), tracking latest: $($counts.tracksLatest), custom definitions: $($counts.custom), undetermined: $($counts.unknown)" -Status "info" -Indent 2

        if ($majorVersionUpdates.Count -gt 0) {
            Write-ModernStatus -Message "Major version updates available for built-in definitions used by $($majorVersionUpdates.Count) assignment(s)" -Status "info" -Indent 2
            $groupedUpdates = $majorVersionUpdates | Group-Object -Property { "$($_.policyDefinitionId)|$($_.assignedVersion)" }
            foreach ($groupedUpdate in $groupedUpdates) {
                $first = $groupedUpdate.Group[0]
                Write-ModernStatus -Message "Built-in '$($first.displayName)' has version $($first.latestVersion) available; $($groupedUpdate.Count) assignment(s) effectively on major version $($first.assignedMajor) ('$($first.assignedVersion)')" -Status "info" -Indent 4
                foreach ($update in $groupedUpdate.Group) {
                    # An assignment which pins nothing in the definition files is held at this major
                    # version by the value Azure stamped when the assignment was created.
                    $sourceText = if ($update.assignedVersionFrom -eq "deployed") { " (pinned by Azure, not by the definition files)" } else { "" }
                    Write-ModernStatus -Message "$($update.assignmentDisplayName) at $($update.scope): '$($update.assignedVersion)' -> major version $($update.latestMajor) available$sourceText" -Status "info" -Indent 6
                }
            }
        }
        else {
            Write-ModernStatus -Message "No major version updates available for built-in definitions used by assignments" -Status "info" -Indent 2
        }
    }

    if ($AutoUpgradeMajorVersions) {
        $autoUpgrades = @($versionStatuses | Where-Object { $_.autoUpgradePlanned })
        if ($autoUpgrades.Count -gt 0) {
            Write-Warning "Automatically upgrading $($autoUpgrades.Count) assignment(s) without a definitionVersion in the assignment files to the latest built-in major version."
            foreach ($autoUpgrade in $autoUpgrades) {
                Write-ModernStatus -Message "$($autoUpgrade.assignmentDisplayName) at $($autoUpgrade.scope): '$($autoUpgrade.assignedVersion)' -> '$($autoUpgrade.autoUpgradeVersion)'" -Status "warning" -Indent 4
            }
        }
        else {
            Write-ModernStatus -Message "No unversioned assignments require an automatic major version upgrade" -Status "info" -Indent 2
        }
    }

    if ($isUserAssignedAny) {
        Write-ModernStatus -Message "User-assigned Managed Identities detected - EPAC does not manage their role assignments" -Status "warning" -Indent 2
    }
    Write-ModernStatus -Message "Unchanged assignments: $($Assignments.numberUnchanged)" -Status "info" -Indent 2
}
