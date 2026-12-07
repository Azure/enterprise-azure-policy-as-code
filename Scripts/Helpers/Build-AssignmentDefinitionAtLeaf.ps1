function Build-AssignmentDefinitionAtLeaf {
    # Recursive Function
    param(
        $PacEnvironment,
        [hashtable] $AssignmentDefinition,
        [hashtable] $CombinedPolicyDetails,
        [hashtable] $PolicyRoleIds,
        [hashtable] $RoleDefinitions

        # Returns a list of completed assignment definitions (each a hashtable)
    )

    #region Validate required fields

    # Must contain a definitionEntry or definitionEntryList
    $definitionEntryList = $AssignmentDefinition.definitionEntryList
    $hasErrors = $false
    $nodeName = $AssignmentDefinition.nodeName
    if ($definitionEntryList.Count -eq 0) {
        Write-Error "    Leaf Node $($nodeName): each tree branch must define either a definitionEntry or a non-empty definitionEntryList." -ErrorAction Continue
        $hasErrors = $true
    }
    $multipleDefinitionEntries = $definitionEntryList.Count -gt 1

    # Must contain a scopeCollection
    $scopeCollection = $AssignmentDefinition.scopeCollection
    if ($null -eq $scopeCollection) {
        Write-Error "    Leaf Node $($nodeName): each tree branch requires exactly one scope definition resulting in a scope collection after notScope calculations." -ErrorAction Continue
        $hasErrors = $true
    }

    # Azure limits Policy Assignment names to 24 characters when the assignment scope is a Management Group;
    # at Subscription or Resource Group scope, the limit is 64 characters.
    $maxAssignmentNameLength = 64
    if ($null -ne $scopeCollection) {
        foreach ($scopeDefinition in $scopeCollection) {
            if ($scopeDefinition.scope -like "/providers/Microsoft.Management/managementGroups/*") {
                $maxAssignmentNameLength = 24
                break
            }
        }
    }

    #endregion Validate required fields

    #region cache frequently used fields

    $assignmentInDefinition = $AssignmentDefinition.assignment
    $parameterFileName = $AssignmentDefinition.parameterFileName
    $parameterSelector = $AssignmentDefinition.parameterSelector
    $parameterInstructions = @{
        csvParameterArray          = $AssignmentDefinition.csvParameterArray
        effectColumn               = $AssignmentDefinition.effectColumn
        parametersColumn           = $AssignmentDefinition.parametersColumn
        nonComplianceMessageColumn = $AssignmentDefinition.nonComplianceMessageColumn
    }

    $overrides = $AssignmentDefinition.overrides
    $nonComplianceMessageColumn = $AssignmentDefinition.nonComplianceMessageColumn
    $nonComplianceMessages = $AssignmentDefinition.nonComplianceMessages
    $hasPolicySets = $AssignmentDefinition.hasPolicySets
    $perEntryNonComplianceMessages = $AssignmentDefinition.perEntryNonComplianceMessages
    $flatPolicyList = $AssignmentDefinition.flatPolicyList
    $thisPacOwnerId = $PacEnvironment.pacOwnerId

    #endregion cache frequently used fields

    #region Validate optional parameterFileName, parameterSelector, nonComplianceMessageColumn

    $useCsv = $false
    $parameterFileType = if ($null -ne $parameterFileName) { [System.IO.Path]::GetExtension($parameterFileName).ToLowerInvariant() } else { $null }
    $isJsonParameterFile = $parameterFileType -in @('.json','.jsonc')
    if ($null -ne $parameterFileName) {
        if (!$hasPolicySets) {
            Write-Error "    Leaf Node $($nodeName): parameterFileName ($parameterFileName) can only be applied to Policy Set(s). This tree branch ($nodeName) does not contain definitionEntries for Policy Sets."
            $hasErrors = $true
        }
        if ($overrides.Count -gt 0) {
            Write-Error "    Leaf Node $($nodeName): parameterFileName ($parameterFileName) usage and explicit overrides are not allowed in the same branch." -ErrorAction Continue
            $hasErrors = $true
        }
        if ($null -ne $nonComplianceMessageColumn) {
            if ($nonComplianceMessages.Count -gt 0 -or $perEntryNonComplianceMessages) {
                Write-Error "    Leaf Node $($nodeName): parameterFileName ($parameterFileName) usage of nonComplianceMessageColumn ($nonComplianceMessageColumn) and explicit nonComplianceMessages are not allowed in the same branch." -ErrorAction Continue
                $hasErrors = $true
            }
        }
        if ($null -ne $parameterSelector) {
            if ($isJsonParameterFile) {
                Write-Error "    Leaf Node $($nodeName): parameterSelector ($parameterSelector) cannot be used with a JSON parameter file ($parameterFileName)." -ErrorAction Continue
                $hasErrors = $true
            }
            else {
                $useCsv = $true
            }
        }
        elseif (-not $isJsonParameterFile) {
            Write-Error "    Leaf Node $($nodeName): parameterFileName ($parameterFileName) is a CSV file and requires a parameterSelector (missing)." -ErrorAction Continue
            $hasErrors = $true
        }
    }
    else {
        if ($null -ne $parameterSelector) {
            Write-Error "    Leaf Node $($nodeName): parameterSelector ($parameterSelector) usage requires a parameterFileName (missing)." -ErrorAction Continue
            $hasErrors = $true
        }
        if ($null -ne $nonComplianceMessageColumn) {
            Write-Error "    Leaf Node $($nodeName): nonComplianceMessageColumn ($nonComplianceMessageColumn) usage requires a parameterFileName (missing)." -ErrorAction Continue
            $hasErrors = $true
        }
    }
    if ($hasErrors) {
        return $true, $null
    }

    #endregion Validate optional parameterFileName, parameterSelector, nonComplianceMessageColumn

    #region Validate CSV columns data

    $csvParameterArray = $AssignmentDefinition.csvParameterArray
    $effectColumn = $AssignmentDefinition.effectColumn
    $parametersColumn = $AssignmentDefinition.parametersColumn
    if ($useCsv) {
        # Validate column names
        $row = $csvParameterArray[0]
        if (-not ($row.ContainsKey("name") -and $row.ContainsKey("referencePath") -and $row.ContainsKey($effectColumn) -and $row.ContainsKey($parametersColumn))) {
            Write-Error "    Leaf Node $($nodeName): CSV parameter file ($parameterFileName) must contain the following columns: name, referencePath, $effectColumn, $parametersColumn."
            return $true, $null
        }

    }
    if ($hasErrors) {
        return $true, $null
    }

    #endregion Validate CSV data

    $assignmentsList = [System.Collections.ArrayList]::new()
    $policiesDetails = $CombinedPolicyDetails.policies
    $policySetsDetails = $CombinedPolicyDetails.policySets
    $effectProcessedForPolicy = @{}
    foreach ($definitionEntry in $definitionEntryList) {

        #region Policy definition

        $policyDefinitionId = $definitionEntry.policyDefinitionId
        $isPolicySet = $definitionEntry.isPolicySet
        $policySetDetails = $null
        $policyDetails = $null
        if ($isPolicySet) {
            $policySetDetails = $policySetsDetails.$policyDefinitionId
        }
        else {
            $policyDetails = $policiesDetails.$policyDefinitionId
        }
        # $definitionVersion = $definitionEntry.definitionVersion

        #endregion Policy definition

        #region assignment name, displayName, description, metadata, enforcementMode

        $assignmentInDefinitionEntry = $definitionEntry.assignment
        $name = ""
        $displayName = ""
        $description = ""
        if ($assignmentInDefinitionEntry.append) {
            $name = $assignmentInDefinition.name + $assignmentInDefinitionEntry.name
            $displayName = $assignmentInDefinition.displayName + $assignmentInDefinitionEntry.displayName
            $description = $assignmentInDefinition.description + $assignmentInDefinitionEntry.description
        }
        else {
            $name = $assignmentInDefinitionEntry.name + $assignmentInDefinition.name
            $displayName = $assignmentInDefinitionEntry.displayName + $assignmentInDefinition.displayName
            $description = $assignmentInDefinitionEntry.description + $assignmentInDefinition.description
        }
        if ($name.Length -eq 0 -or $displayName.Length -eq 0) {
            Write-Error "    Leaf Node $($nodeName): each tree branch must define an Assignment name and displayName.`n    name='$name'`n    displayName='$displayName'`n    description=$description"
            $hasErrors = $true
            continue
        }
        elseif (-not (Confirm-ValidPolicyResourceName -Name $name)) {
            Write-Error "    Leaf Node $($nodeName): Assignment name '$name' contains invalid characters '%, &, \, ?, /, <, >, :, #, *, +' or control characters, or ends with a space."
            $hasErrors = $true
            continue
        }
        elseif ($name.Length -gt $maxAssignmentNameLength) {
            Write-Error "    Leaf Node $($nodeName): Assignment name '$name' is $($name.Length) characters long; Azure limits Policy Assignment names to $maxAssignmentNameLength characters at this scope. Shorten the concatenated assignment name."
            $hasErrors = $true
            continue
        }
        $lengthErrors = Get-PolicyResourceLengthError -DisplayName $displayName -Description $description
        if ($lengthErrors.Count -gt 0) {
            Write-Error "    Leaf Node $($nodeName): Assignment '$name' exceeds Azure length limits: $($lengthErrors -join '; '). Shorten the concatenated assignment displayName or description."
            $hasErrors = $true
            continue
        }
        $enforcementMode = $AssignmentDefinition.enforcementMode
        $metadata = Get-DeepCloneAsOrderedHashtable $AssignmentDefinition.metadata
        if ($metadata.ContainsKey("pacOwnerId")) {
            Write-Error "    Leaf Node $($nodeName): metadata.pacOwnerId ($($metadata.pacOwnerId)) may not be set explicitly; it is reserved for EPAC usage."
            $hasErrors = $true
            continue
        }
        if ($metadata.ContainsKey("roles")) {
            Write-Error "    Leaf Node $($nodeName): metadata.roles ($($metadata.roles)) may not be set explicitly; it is reserved for EPAC usage."
            $hasErrors = $true
            continue
        }
        $metadata.pacOwnerId = $thisPacOwnerId

        #endregion assignment name, displayName, description, metadata, enforcementMode
        if ($AssignmentDefinition.definitionVersion) {
            $definitionVersion = $AssignmentDefinition.definitionVersion
        }

        if ($definitionEntry.definitionVersion) {
            $definitionVersion = $definitionEntry.definitionVersion
        }
        #region nonComplianceMessages in two variants

        $nonComplianceMessagesList = [System.Collections.ArrayList]::new()
        if ($null -ne $definitionEntry.nonComplianceMessages -and $definitionEntry.nonComplianceMessages.Count -gt 0) {
            $nonComplianceMessages = $definitionEntry.nonComplianceMessages
            $null = $nonComplianceMessagesList.AddRange($nonComplianceMessages)
        }
        if ($null -ne $AssignmentDefinition.nonComplianceMessages -and $AssignmentDefinition.nonComplianceMessages.Count -gt 0) {
            if ($multipleDefinitionEntries) {
                Write-Error "    Leaf Node $($nodeName): nonComplianceMessage for an assignment file with a definitionEntryList must be contained in each definitionEntry or specified in a CSV file"
                $hasErrors = $true
            }
            $nonComplianceMessages = $AssignmentDefinition.nonComplianceMessages
            $null = $nonComplianceMessagesList.AddRange($nonComplianceMessages)
        }
        foreach ($nonComplianceMessageRaw in $nonComplianceMessagesList) {
            if ($null -eq $nonComplianceMessageRaw.message -or $nonComplianceMessageRaw.message -eq "") {
                Write-Error "    Leaf Node $($nodeName): each nonComplianceMessage must contain a message string: $($nonComplianceMessageRaw | ConvertTo-Json -Depth 100 -Compress)"
                $hasErrors = $true
            }
        }

        foreach ($referenceId in $nonComplianceMessagesList.policyDefinitionReferenceId) {
            if ($referenceId -notin $CombinedPolicyDetails.policySets[$definitionEntry.policyDefinitionId].policyDefinitions.policyDefinitionReferenceId) {
                Write-Error "   Reference Id $referenceId in nonComplianceMessages is not found in the policy definition: $($definitionEntry.policyDefinitionId)"
                $hasErrors = $true
            }
        }

        #endregion nonComplianceMessages in two variants

        #region resourceSelectors

        # resourceSelectors are similar in behavior to parameters and overrides

        $resourceSelectors = @()
        if ($definitionEntry.resourceSelectors) {
            $resourceSelectors += $definitionEntry.resourceSelectors
        }
        if ($AssignmentDefinition.resourceSelectors) {
            $resourceSelectors += $AssignmentDefinition.resourceSelectors
        }

        $resourceSelectorsList = [System.Collections.ArrayList]::new()
        if ($resourceSelectors.Count -gt 0) {
            # resourceSelectors are similar in behavior to parameters
            foreach ($resourceSelector in $resourceSelectors) {
                $belongsToThisDefinitionEntry = $false
                if ($isPolicySet) {
                    $policySetName = $resourceSelector.policySetName
                    $policySetId = $resourceSelector.policySetId
                    if ($null -ne $policySetName) {
                        if ($name -eq $policySetName) {
                            $belongsToThisDefinitionEntry = $true
                        }
                    }
                    elseif ($null -ne $policySetId) {
                        if ($policyDefinitionId -eq $policySetId) {
                            $belongsToThisDefinitionEntry = $true
                        }
                    }
                    else {
                        $belongsToThisDefinitionEntry = $true
                    }
                }
                else {
                    $policyName = $resourceSelector.policyName
                    $policyId = $resourceSelector.policyId
                    if ($null -ne $policyName) {
                        if ($name -eq $policyName) {
                            $belongsToThisDefinitionEntry = $true
                        }
                    }
                    elseif ($null -ne $policyId) {
                        if ($policyDefinitionId -eq $policyId) {
                            $belongsToThisDefinitionEntry = $true
                        }
                    }
                    else {
                        $belongsToThisDefinitionEntry = $true
                    }
                }
                if ($belongsToThisDefinitionEntry) {
                    $resourceSelectorName = $resourceSelector.name
                    $selectors = $resourceSelector.selectors
                    if ($null -ne $resourceSelectorName -and $null -ne $selectors) {
                        $resourceSelectorFinal = @{
                            name      = $resourceSelectorName
                            selectors = $selectors
                        }
                        $null = $resourceSelectorsList.Add($resourceSelectorFinal)
                    }
                    else {
                        Write-Error "    Leaf Node $($nodeName): resourceSelector is invalid: $($resourceSelector | ConvertTo-Json -Depth 100 -Compress)"
                        $hasErrors = $true
                    }
                }
            }
        }

        #endregion resourceSelectors

        #region overrides

        $overridesList = [System.Collections.ArrayList]::new()
        if ($overrides.Count -gt 0) {
            # overrides are similar in behavior to parameters
            foreach ($effectOverride in $overrides) {
                $belongsToThisDefinitionEntry = $false
                if ($isPolicySet) {
                    $policySetName = $effectOverride.policySetName
                    $policySetId = $effectOverride.policySetId
                    if ($multipleDefinitionEntries) {
                        if ($null -ne $policySetName) {
                            if ($name -eq $policySetName) {
                                $belongsToThisDefinitionEntry = $true
                            }
                        }
                        elseif ($null -ne $policySetId) {
                            if ($policyDefinitionId -eq $policySetId) {
                                $belongsToThisDefinitionEntry = $true
                            }
                        }
                        else {
                            Write-Error "    Leaf Node $($nodeName): overrides must specify which Policy Set in the definitionEntryList they belong to by either using policySetName or policySetId: $($effectOverride | ConvertTo-Json -Depth 100 -Compress)"
                            $hasErrors = $true
                        }
                    }
                    elseif ($null -ne $policySetName -or $null -ne $policySetId) {
                        Write-Error "    Leaf Node $($nodeName): overrides must NOT specify which Policy Set for a single definitionEntry it belongs to by using policySetName or policySetId: $($effectOverride | ConvertTo-Json -Depth 100 -Compress)"
                        $hasErrors = $true
                    }
                    else {
                        $belongsToThisDefinitionEntry = $true
                    }
                }
                else {
                    $policyName = $effectOverride.policyName
                    $policyId = $effectOverride.policyId
                    if ($multipleDefinitionEntries) {
                        if ($null -ne $policyName) {
                            if ($name -eq $policyName) {
                                $belongsToThisDefinitionEntry = $true
                            }
                        }
                        elseif ($null -ne $policyId) {
                            if ($policyDefinitionId -eq $policyId) {
                                $belongsToThisDefinitionEntry = $true
                            }
                        }
                        else {
                            Write-Error "    Leaf Node $($nodeName): overrides must specify which Policy in the definitionEntryList they belong to by either using policyName or policyId: $($effectOverride | ConvertTo-Json -Depth 100 -Compress)"
                            $hasErrors = $true
                        }
                    }
                    elseif ($null -ne $policyName -or $null -ne $policyId) {
                        Write-Error "    Leaf Node $($nodeName): overrides must NOT specify which Policy for a single definitionEntry it belongs to by using policyName or policyId: $($effectOverride | ConvertTo-Json -Depth 100 -Compress)"
                        $hasErrors = $true
                    }
                    else {
                        $belongsToThisDefinitionEntry = $true
                    }
                }
                if ($belongsToThisDefinitionEntry) {
                    $override = $null
                    $kind = $effectOverride.kind
                    $value = $effectOverride.value
                    $selectors = $effectOverride.selectors
                    if ($null -ne $kind -and $null -ne $value) {
                        # raw override
                        if ($isPolicySet) {
                            if ($null -ne $selectors) {
                                $override = @{
                                    kind      = $kind
                                    value     = $value
                                    selectors = $selectors
                                }
                            }
                            else {
                                Write-Error "    Leaf Node $($nodeName): overrides must specify a selectors element for an assignment of a Policy Set: $($effectOverride | ConvertTo-Json -Depth 100 -Compress)"
                                $hasErrors = $true
                            }
                        }
                        else {
                            if ($null -eq $selectors) {
                                $effectAllowedOverrides = $policyDetails.effectAllowedOverrides
                                if ($effectAllowedOverrides -contains $value) {
                                    $override = @{
                                        kind  = "policyEffect"
                                        value = $value
                                    }
                                }
                                else {
                                    Write-Error "    Leaf Node $($nodeName): overrides must specify a valid effect ($($effectAllowedOverrides -join ",")): $($effectOverride | ConvertTo-Json -Depth 100 -Compress)"
                                    $hasErrors = $true
                                }
                            }
                            else {
                                Write-Error "    Leaf Node $($nodeName): overrides must NOT specify a selectors element for an assignment of a Policy: $($effectOverride | ConvertTo-Json -Depth 100 -Compress)"
                                $hasErrors = $true
                            }
                        }
                        if ($null -ne $override) {
                            $null = $overridesList.Add($override)
                        }
                    }
                    else {
                        Write-Error "    Leaf Node $($nodeName): overrides must specify a kind and value element: $($effectOverride | ConvertTo-Json -Depth 100 -Compress)"
                        $hasErrors = $true
                    }
                }
            }
        }

        #endregion overrides

        #region identity (location, user-assigned, additionalRoleAssignments)

        $identityRequired = $false
        $managedIdentityLocation = $null
        $identitySpec = $null
        if ($PolicyRoleIds.ContainsKey($policyDefinitionId)) {

            # calculate identity
            $identity = $null
            if ($AssignmentDefinition.userAssignedIdentity) {
                $userAssignedIdentityRaw = $AssignmentDefinition.userAssignedIdentity
                if ($userAssignedIdentityRaw -is [string]) {
                    $identity = $userAssignedIdentityRaw
                }
                elseif ($userAssignedIdentityRaw -is [array]) {
                    $entryPolicyName = $definitionEntry.policyName
                    $entryPolicySetName = $definitionEntry.policySetName
                    foreach ($item in $userAssignedIdentityRaw) {
                        $itemPolicySetName = $item.policySetName
                        $itemPolicySetId = $item.policySetId
                        $itemPolicyName = $item.policyName
                        $itemPolicyId = $item.policyId
                        if ($null -eq $itemPolicySetName -and $null -eq $itemPolicySetId -and $null -eq $itemPolicyName -and $null -eq $itemPolicyId) {
                            Write-Error "    Leaf Node $($nodeName): each userAssignedIdentity entry must specify which definition in the definitionEntryList it belongs to by using one of policySetName, policySetId, policyName or policyId: $($userAssignedIdentityRaw | ConvertTo-Json -Depth 100 -Compress)"
                            $hasErrors = $true
                            continue
                        }
                        # an entry targeting a Policy Set never matches a Policy definitionEntry and vice versa
                        if ($isPolicySet) {
                            if ($null -ne $itemPolicySetName) {
                                if ($entryPolicySetName -eq $itemPolicySetName) {
                                    $identity = $item.identity
                                }
                            }
                            elseif ($null -ne $itemPolicySetId) {
                                if ($policyDefinitionId -eq $itemPolicySetId) {
                                    $identity = $item.identity
                                }
                            }
                        }
                        else {
                            if ($null -ne $itemPolicyName) {
                                if ($entryPolicyName -eq $itemPolicyName) {
                                    $identity = $item.identity
                                }
                            }
                            elseif ($null -ne $itemPolicyId) {
                                if ($policyDefinitionId -eq $itemPolicyId) {
                                    $identity = $item.identity
                                }
                            }
                        }
                    }
                }
                else {
                    Write-Error "    Leaf Node $($nodeName): userAssignedIdentity is not valid: $($userAssignedIdentityRaw | ConvertTo-Json -Depth 100 -Compress)" -ErrorAction Stop
                }
            }
            $identityRequired = $true
            if ($null -ne $AssignmentDefinition.managedIdentityLocation) {
                $managedIdentityLocation = $AssignmentDefinition.managedIdentityLocation
            }
            else {
                Write-Error "    Leaf Node $($nodeName): Assignment requires an identity and the definition does not define a managedIdentityLocation" -ErrorAction Stop
            }

            if ($null -eq $identity) {
                $identitySpec = @{
                    type = "SystemAssigned"
                }
            }
            else {
                $identitySpec = @{
                    type                   = "UserAssigned"
                    userAssignedIdentities = @{
                        $identity = @{}
                    }
                }
            }
        }
        else {
            $identitySpec = @{
                type = "None"
            }
        }

        #endregion identity (location, user-assigned, additionalRoleAssignments)


        #region baseAssignment

        $baseAssignment = @{
            name               = $name
            identity           = $identitySpec
            identityRequired   = $identityRequired
            policyDefinitionId = $policyDefinitionId
            displayName        = $displayName
            enforcementMode    = $enforcementMode
            metadata           = $metadata
            parameters         = $AssignmentDefinition.parameters
        }

        if ($identityRequired) {
            $baseAssignment.managedIdentityLocation = $managedIdentityLocation
        }
        # if ($null -ne $definitionVersion) {
        #     $baseAssignment.definitionVersion = $definitionVersion
        # }
        if ($description -ne "") {
            $baseAssignment.description = $description
        }
        if ($resourceSelectorsList.Count -gt 0) {
            $baseAssignment.resourceSelectors = $resourceSelectorsList.ToArray()
        }
        if ($overridesList.Count -gt 0) {
            $baseAssignment.overrides = $overridesList.ToArray()
        }
        $baseAssignment.nonComplianceMessages = $nonComplianceMessagesList

        if ($definitionVersion) {
            $baseAssignment.definitionVersion = $definitionVersion
            $definitionVersion = $null
        }

        #endregion baseAssignment

        #region Reconcile and deduplicate: CSV, parameters, nonComplianceMessages, and overrides

        $parameterObject = $null
        $parametersInPolicyDefinition = @{}
        if ($isPolicySet) {
            $parametersInPolicyDefinition = $policySetDetails.parameters
            if ($useCsv) {
                $localHasErrors = Merge-AssignmentParametersEx `
                    -NodeName $nodeName `
                    -PolicySetId $policyDefinitionId `
                    -BaseAssignment $baseAssignment `
                    -ParameterInstructions $parameterInstructions `
                    -FlatPolicyList $flatPolicyList `
                    -CombinedPolicyDetails $CombinedPolicyDetails `
                    -EffectProcessedForPolicy $effectProcessedForPolicy
                if ($localHasErrors) {
                    $hasErrors = $true
                    continue
                }
            }
        }
        else {
            $parametersInPolicyDefinition = $policyDetails.parameters
        }

        $parameterObject = Build-AssignmentParameterObject `
            -AssignmentParameters $baseAssignment.parameters `
            -ParametersInPolicyDefinition $parametersInPolicyDefinition `
            -KeepDefaultParameterValues:$PacEnvironment.keepDefaultParameterValues

        if ($parameterObject.psbase.Count -gt 0) {
            $baseAssignment.parameters = $parameterObject
        }
        else {
            $baseAssignment.Remove("parameters")
        }
        if ($baseAssignment.overrides.Count -eq 0) {
            $baseAssignment.Remove("overrides")
        }
        if ($baseAssignment.resourceSelectors.Count -eq 0) {
            $baseAssignment.Remove("resourceSelectors")
        }
        if ($nonComplianceMessagesList.Count -eq 0) {
            $baseAssignment.Remove("nonComplianceMessages")
        }
        else {
            $baseAssignment.nonComplianceMessages = $nonComplianceMessagesList.ToArray()
        }

        #endregion Reconcile and deduplicate: CSV, parameters, nonComplianceMessages, and overrides

        #region required roleDefinitionIds

        # Calculated after overrides are reconciled, since a CSV effect column replaces the
        # overrides built from the assignment JSON.
        $policyRoleDefinitionIds = $PolicyRoleIds.$policyDefinitionId
        if ($identityRequired -and $isPolicySet) {
            $effectivePolicySetDetails = $policySetDetails

            # Roles are calculated from the latest version of a Policy Set. When the assignment pins
            # definitionVersion, the deployed Policy Set is a different version whose members and
            # hard-coded member effects can differ, so resolve that version instead.
            if ($baseAssignment.definitionVersion) {
                if ($null -eq $script:policySetVersionCache) {
                    $script:policySetVersionCache = @{}
                }
                $versioned = Get-PolicySetVersionedDetails `
                    -PolicySetId $policyDefinitionId `
                    -DefinitionVersion $baseAssignment.definitionVersion `
                    -PacEnvironment $PacEnvironment `
                    -PolicyDetails $policiesDetails `
                    -PolicyRoleIds $PolicyRoleIds `
                    -Cache $script:policySetVersionCache
                if ($null -ne $versioned) {
                    $effectivePolicySetDetails = $versioned.policySetDetails
                    $policyRoleDefinitionIds = $versioned.policyRoleDefinitionIds
                }
            }

            if ($PacEnvironment.filterRoleAssignmentsByEffect) {
                # Drop the roles only contributed by members the Policy Set pins to a non-deploying
                # effect, unless an override raises those members back to a deploying effect.
                $policyRoleDefinitionIds = Get-FilteredPolicySetRoleDefinitionIds `
                    -PolicySetId $policyDefinitionId `
                    -PolicySetDetails $effectivePolicySetDetails `
                    -PolicyRoleIds $PolicyRoleIds `
                    -OverridesList $baseAssignment.overrides `
                    -UnfilteredRoleDefinitionIds $policyRoleDefinitionIds
            }
        }

        #endregion required roleDefinitionIds

        #region scopeCollection

        foreach ($scopeEntry in $scopeCollection) {

            # Clone hashtable
            [hashtable] $scopedAssignment = Get-DeepCloneAsOrderedHashtable $baseAssignment

            # Add scope and if defined notScopes()
            $scope = $scopeEntry.scope
            $id = "$scope/providers/Microsoft.Authorization/policyAssignments/$($baseAssignment.name)"
            $scopedAssignment.id = $id
            $scopedAssignment.scope = $scope
            $notScopesList = $scopeEntry.notScopesList
            $scopedAssignment.notScopes = $notScopesList

            if ($identityRequired) {
                # Add required roleDefinitions (required by Policy definitions)
                $requiredRoleAssignments = [System.Collections.ArrayList]::new()

                foreach ($roleDefinitionId in $policyRoleDefinitionIds) {
                    $roleDisplayName = "Unknown"
                    if ($RoleDefinitions.ContainsKey($roleDefinitionId)) {
                        $roleDisplayName = $RoleDefinitions.$roleDefinitionId
                    }
                    # else {
                    #     $null = $null
                    # }
                    $requiredRoleAssignment = @{
                        scope            = $scope
                        roleDefinitionId = $roleDefinitionId
                        roleDisplayName  = $roleDisplayName
                        description      = "Policy Assignment '$id': Role Assignment required by Policy, deployed by: '$($PacEnvironment.deployedBy)'"
                        crossTenant      = $false
                    }
                    $null = $requiredRoleAssignments.Add($requiredRoleAssignment)
                }
                # Add required roleDefinitions from additionalRoleAssignments
                $additionalRoleAssignments = $AssignmentDefinition.additionalRoleAssignments
                if ($additionalRoleAssignments) {
                    foreach ($additionalRoleAssignment in $additionalRoleAssignments) {
                        $roleDefinitionId = $additionalRoleAssignment.roleDefinitionId
                        $roleAssignmentScope = $additionalRoleAssignment.scope
                        $roleDisplayName = "Unknown"
                        if ($RoleDefinitions.ContainsKey($roleDefinitionId)) {
                            $roleDisplayName = $RoleDefinitions.$roleDefinitionId
                        }
                        $requiredRoleAssignment = $null
                        if ($additionalRoleAssignment.crossTenant -eq $true) {
                            $requiredRoleAssignment = @{
                                scope            = $roleAssignmentScope
                                roleDefinitionId = $roleDefinitionId
                                roleDisplayName  = $roleDisplayName
                                description      = "Policy Assignment '$id': additional cross tenant Role Assignment deployed by: '$($PacEnvironment.deployedBy)'"
                                crossTenant      = $true
                            }
                        }
                        else {
                            $requiredRoleAssignment = @{
                                scope            = $roleAssignmentScope
                                roleDefinitionId = $roleDefinitionId
                                roleDisplayName  = $roleDisplayName
                                description      = "Policy Assignment '$id': additional Role Assignment deployed by: '$($PacEnvironment.deployedBy)'"
                                crossTenant      = $false
                            }
                        }
                        $null = $requiredRoleAssignments.Add($requiredRoleAssignment)
                    }
                }

                $scopedAssignment.requiredRoleAssignments = $requiredRoleAssignments
            }

            # Add completed hashtable to collection
            $null = $assignmentsList.Add($scopedAssignment)
        }

        #endregion scopeCollection

    }
    return $hasErrors, $assignmentsList
}
