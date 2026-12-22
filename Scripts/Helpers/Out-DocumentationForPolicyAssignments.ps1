function Out-DocumentationForPolicyAssignments {
    [CmdletBinding()]
    param (
        [string] $OutputPath,
        [string] $OutputPathServices,
        [switch] $WindowsNewLineCells,
        $DocumentationSpecification,
        [hashtable] $AssignmentsByEnvironment,
        [switch] $IncludeManualPolicies,
        [hashtable] $PacEnvironments,
        [string] $WikiClonePat,
        [switch] $WikiSPN
    )

    [string] $fileNameStem = $DocumentationSpecification.fileNameStem
    [string[]] $environmentCategories = $DocumentationSpecification.environmentCategories
    [string[]] $environmentColumnsInJson = $DocumentationSpecification.environmentColumnsInJson
    [string] $title = $DocumentationSpecification.title

    if ($null -eq $environmentColumnsInJson -or $environmentColumnsInJson.Count -eq 0) {
        $environmentColumnsInJson = $environmentCategories
    }

    Write-ModernSection -Title "Generating Policy Assignment documentation for '$title'" -Color Green
    Write-ModernStatus -Message "File Name: $fileNameStem" -Status "info" -Indent 2

    # Checking parameters
    if ($null -eq $fileNameStem -or $fileNameStem -eq "") {
        Write-Error "fileNameStem not specified" -ErrorAction Stop
    }
    if ($null -eq $title -or $title -eq "") {
        Write-Error "title not specified" -ErrorAction Stop
    }
    $environmentCategoriesAreValid = $null -ne $environmentCategories -and $environmentCategories.Length -gt 0
    if (-not $environmentCategoriesAreValid) {
        Write-Error "No environmentCategories '$environmentCategories' specified." -ErrorAction Stop
    }

    $null = New-Item -Path $OutputPathServices -ItemType Directory -Force -ErrorAction Stop
    Get-ChildItem -LiteralPath $OutputPathServices -File -ErrorAction Stop | Remove-Item -ErrorAction Stop

    #region Combine per environment flat lists into a single flat list ($flatPolicyListAcrossEnvironments)

    $flatPolicyListAcrossEnvironments = @{}
    foreach ($environmentCategory in $environmentCategories) {
        if (-not $AssignmentsByEnvironment.ContainsKey($environmentCategory)) {
            # Should never happen (programming bug)
            Write-Error "Unknown environmentCategory '$environmentCategory' encountered - bug in EPAC PowerShell code" -ErrorAction Stop
        }

        # Collate Policies
        $perEnvironment = $AssignmentsByEnvironment.$environmentCategory
        $flatPolicyList = $perEnvironment.flatPolicyList
        foreach ($policyTableId in $flatPolicyList.Keys) {

            $flatPolicyEntry = $flatPolicyList.$policyTableId
            $isEffectParameterized = $flatPolicyEntry.isEffectParameterized
            $policyDisplayName = $flatPolicyEntry.displayName -replace "\n\r", " " -replace "\n", " " -replace "\r", " "
            $policyDescription = $flatPolicyEntry.description -replace "\n\r", " " -replace "\n", " " -replace "\r", " "
            $effectValue = "Unknown"
            if ($null -ne $flatPolicyEntry.effectValue) {
                $effectValue = $flatPolicyEntry.effectValue
            }
            else {
                $effectValue = $flatPolicyEntry.effectDefault
            }

            if ($effectValue -ne "Manual" -or $IncludeManualPolicies) {

                $flatPolicyEntryAcrossEnvironments = @{}
                if ($flatPolicyListAcrossEnvironments.ContainsKey($policyTableId)) {
                    $flatPolicyEntryAcrossEnvironments = $flatPolicyListAcrossEnvironments.$policyTableId
                    if ($isEffectParameterized) {
                        $flatPolicyEntry.isEffectParameterized = $true
                    }
                }
                else {
                    $flatPolicyEntryAcrossEnvironments = @{
                        policyTableId          = $policyTableId
                        name                   = $flatPolicyEntry.name
                        referencePath          = $flatPolicyEntry.ReferencePath
                        displayName            = $policyDisplayName
                        description            = $policyDescription
                        policyType             = $flatPolicyEntry.policyType
                        category               = $flatPolicyEntry.category
                        isEffectParameterized  = $isEffectParameterized
                        ordinal                = 99
                        effectDefault          = $flatPolicyEntry.effectDefault
                        effectAllowedValues    = @{}
                        effectAllowedOverrides = $flatPolicyEntry.effectAllowedOverrides
                        parameters             = $flatPolicyEntry.parameters
                        environmentList        = @{}
                        groupNames             = [System.Collections.ArrayList]::new()
                        policySetList          = @{}
                        policySetEffectStrings = $flatPolicyEntry.policySetEffectStrings
                        isReferencePathMatch   = $false
                    }
                    $null = $flatPolicyListAcrossEnvironments.Add($policyTableId, $flatPolicyEntryAcrossEnvironments)
                }

                # Find out lowest ordinal for grouping (optional)
                if ($flatPolicyEntry.ordinal -lt $flatPolicyEntryAcrossEnvironments.ordinal) {
                    $flatPolicyEntryAcrossEnvironments.ordinal = $flatPolicyEntry.ordinal
                }

                # Collect union of all effect parameter allowed values
                $effectAllowedValues = $flatPolicyEntryAcrossEnvironments.effectAllowedValues
                foreach ($allowedValue in $flatPolicyEntry.effectAllowedValues.Keys) {
                    if (-not $effectAllowedValues.ContainsKey($allowedValue)) {
                        $null = $effectAllowedValues.Add($allowedValue, $allowedValue)
                    }
                }

                # Collect union of all group names
                $groupNamesList = $flatPolicyEntry.groupNamesList
                if ($null -ne $groupNamesList -and $groupNamesList.Count -gt 0) {
                    $existingGroupNames = $flatPolicyEntryAcrossEnvironments.groupNames
                    $existingGroupNames.AddRange($groupNamesList)
                }

                # Collect environment category specific items
                $environmentList = $flatPolicyEntryAcrossEnvironments.environmentList
                if ($environmentList.ContainsKey($environmentCategory)) {
                    Write-Error "Duplicate environmentCategory '$environmentCategory' encountered - bug in EPAC PowerShell code" -ErrorAction Stop
                }
                $environmentCategoryInfo = @{
                    environmentCategory = $environmentCategory
                    effectValue         = $effectValue
                    parameters          = $flatPolicyEntry.parameters

                    policySetList       = $flatPolicyEntry.policySetList
                }
                $null = $environmentList.Add($environmentCategory, $environmentCategoryInfo)

                # Collect policySet specific items
                $policySetList = $flatPolicyEntryAcrossEnvironments.policySetList
                $flatPolicyEntryPolicySetList = $flatPolicyEntry.policySetList
                foreach ($shortName in $flatPolicyEntryPolicySetList.Keys) {
                    $policySetInfo = $flatPolicyEntryPolicySetList.$shortName
                    if (-not $policySetList.ContainsKey($shortName)) {
                        $policySetDisplayName = $policySetInfo.displayName -replace "\n\r", " " -replace "\n", " " -replace "\r", " "
                        $policySetDescription = $policySetInfo.description -replace "\n\r", " " -replace "\n", " " -replace "\r", " "
                        $policySetEntry = @{
                            shortName              = $shortName
                            id                     = $policySetInfo.id
                            name                   = $policySetInfo.name
                            displayName            = $policySetDisplayName
                            description            = $policySetDescription
                            policyType             = $policySetInfo.policyType
                            effectParameterName    = $policySetInfo.effectParameterName
                            effectDefault          = $policySetInfo.effectDefault
                            effectAllowedValues    = $policySetInfo.effectAllowedValues
                            effectAllowedOverrides = $policySetInfo.effectAllowedOverrides
                            effectReason           = $policySetInfo.effectReason
                            isEffectParameterized  = $policySetInfo.isEffectParameterized
                            parameters             = $policySetInfo.parameters
                        }
                        $null = $policySetList.Add($shortName, $policySetEntry)
                    }
                }
            }
            else {
                Write-Verbose "Skipping Manual effect Policy '$($flatPolicyEntry.displayName)'"
            }
        }
    }

    #region Process Deprecated
    $deprecatedHash = @{}
    foreach ($key in $policyResourceDetails.policies.keys) {
        if ($true -eq $policyResourceDetails.policies.$key.isDeprecated) {
            $deprecatedHash[$policyResourceDetails.policies.$key.name] = $policyResourceDetails.policies.$key
        }
    }
    #region Review Duplicates

    # Iterate over each key-value pair in the hashtable
    foreach ($policyDef in $flatPolicyListAcrossEnvironments.Keys) {
        # Skip if policy is BuiltIn
        if ($flatPolicyListAcrossEnvironments[$policyDef].policyType -ne "BuiltIn") {
            # Compare the current key's value with every other key's value
            foreach ($policyDefCompare in $flatPolicyListAcrossEnvironments.Keys) {
                # Skip the comparison if it's the same key or the compare def is a BuiltIn
                if ($policyDef -ne $policyDefCompare -and $flatPolicyListAcrossEnvironments[$policyDefCompare].policyType -ne "BuiltIn") {
                    # Check if already been tagged as a match to another referencePathId
                    if ($flatPolicyListAcrossEnvironments[$policyDef].isReferencePathMatch -eq $false) {
                        # Check if the referencePath values match
                        if ($flatPolicyListAcrossEnvironments[$policyDef].referencePath -eq $flatPolicyListAcrossEnvironments[$policyDefCompare].referencePath) {
                            # Check if the Policy Assignment Display Name values match
                            if ($flatPolicyListAcrossEnvironments[$policyDef].displayName -eq $flatPolicyListAcrossEnvironments[$policyDefCompare].displayName) {
                                # Set variable for isReferencePatMatch to true
                                $flatPolicyListAcrossEnvironments[$policyDefCompare].isReferencePathMatch = $true
                                # Find which env category is missing, add it to $policyDef
                                foreach ($env in $flatPolicyListAcrossEnvironments[$policyDefCompare].environmentList.keys) {
                                    if (-not $flatPolicyListAcrossEnvironments[$policyDef].environmentList.ContainsKey($env)) {
                                        # Copy environment from match to original key
                                        $flatPolicyListAcrossEnvironments[$policyDef].environmentList[$env] = $flatPolicyListAcrossEnvironments[$policyDefCompare].environmentList[$env]
                                    }
                                }
                                break
                            }
                        }
                    }
                }
            }
        }
    }

    #endregion Combine per environment flat lists into a single flat list ($flatPolicyListAcrossEnvironments)

    #region Markdown

    [System.Collections.Generic.List[string]] $allLines = [System.Collections.Generic.List[string]]::new()
    [System.Collections.Generic.List[string]] $assignmentsByCategoryHeader = [System.Collections.Generic.List[string]]::new()
    $leadingHeadingHashtag = "#"
    if ($DocumentationSpecification.markdownAdoWiki) {
        $leadingHeadingHashtag = ""
        $null = $allLines.Add("[[_TOC_]]`n")
    }
    else {
        $null = $allLines.Add("# $title`n")
        if ($DocumentationSpecification.markdownAddToc) {
            $null = $allLines.Add("[[_TOC_]]`n")
        }
    }
    $null = $allLines.Add("Auto-generated Policy effect documentation across environments '$($environmentCategories -join "', '")' sorted by Policy category and Policy display name.")

    $inTableAfterDisplayNameBreak = "<br/>"
    $inTableBreak = "<br/>"
    if ($DocumentationSpecification.markdownNoEmbeddedHtml) {
        $inTableAfterDisplayNameBreak = ": "
        $inTableBreak = ", "
    }



    #region Environment Categories

    foreach ($environmentCategory in $environmentCategories) {
        $perEnvironment = $AssignmentsByEnvironment.$environmentCategory
        $itemList = $perEnvironment.itemList
        $assignmentsDetails = $perEnvironment.assignmentsDetails
        $scopes = $perEnvironment.scopes
        $null = $allLines.Add("`n$leadingHeadingHashtag# Environment Category ``$environmentCategory``")

        $null = $allLines.Add("`n$leadingHeadingHashtag## Scopes`n")
        foreach ($scope in $scopes) {
            $null = $allLines.Add("- $scope")
        }

        # Repeated display names get the scope name, then the assignment name, and finally the full ID if headings still collide.
        $headingCounts = @{}
        $assignmentHeadings = @{}
        $constructedHeadingCounts = @{}
        foreach ($item in $itemList) {
            if ($assignmentsDetails.ContainsKey($item.assignmentId)) {
                $assignment = $assignmentsDetails.($item.assignmentId).assignment
                $displayName = $assignment.properties.displayName
                $scopeName = if ($assignment.scopeDisplayName) { $assignment.scopeDisplayName } else { $assignment.scope }
                $headingCounts["$displayName"] = 1 + [int]$headingCounts["$displayName"]
                $headingCounts["$displayName`n$scopeName"] = 1 + [int]$headingCounts["$displayName`n$scopeName"]
            }
        }

        foreach ($item in $itemList) {
            $assignmentId = $item.assignmentId
            if ($assignmentsDetails.ContainsKey($assignmentId)) {
                $assignmentsDetail = $assignmentsDetails.$assignmentId
                $assignment = $assignmentsDetail.assignment
                $displayName = $assignment.properties.displayName
                $heading = "``$displayName``"
                if ($headingCounts["$displayName"] -gt 1) {
                    $scopeName = if ($assignment.scopeDisplayName) { $assignment.scopeDisplayName } else { $assignment.scope }
                    if ($headingCounts["$displayName`n$scopeName"] -gt 1) {
                        $heading += " ($scopeName, $($assignment.name))"
                    }
                    else {
                        $heading += " ($scopeName)"
                    }
                }
                $assignmentHeadings[$assignmentId] = $heading
                $constructedHeadingCounts[$heading] = 1 + [int]$constructedHeadingCounts[$heading]
            }
        }

        foreach ($item in $itemList) {
            $assignmentId = $item.assignmentId
            if ($assignmentsDetails.ContainsKey($assignmentId)) {
                $assignmentsDetail = $assignmentsDetails.$assignmentId
                $heading = $assignmentHeadings[$assignmentId]
                if ($constructedHeadingCounts[$heading] -gt 1) {
                    $heading += " ($assignmentId)"
                }
                # Azure treats a missing enforcementMode as Default
                $enforcementMode = $assignmentsDetail.assignment.properties.enforcementMode
                if ([string]::IsNullOrEmpty($enforcementMode)) {
                    $enforcementMode = "Default"
                }
                if ($assignmentsDetail.policySetId) {
                    $null = $allLines.Add("`n$leadingHeadingHashtag## Assignment: $heading`n")
                    $null = $allLines.Add("| Property | Value |")
                    $null = $allLines.Add("| :------- | :---- |")
                    $null = $allLines.Add("| Assignment Id | $($assignmentId) |")
                    $null = $allLines.Add("| Enforcement mode | $($enforcementMode) |")
                    $null = $allLines.Add("| Policy Set | ``$($assignmentsDetail.displayName)`` |")
                    $null = $allLines.Add("| Policy Set Id | $($assignmentsDetail.policySetId) |")
                    $null = $allLines.Add("| Type | $($assignmentsDetail.policyType) |")
                    $null = $allLines.Add("| Category | ``$($assignmentsDetail.category)`` |")
                    $null = $allLines.Add("| Description | $(ConvertTo-MarkdownCellText $assignmentsDetail.description) |")  
                }
                if (!$assignmentsDetail.policySetId -and $assignmentsDetail.policyDefinitionId) {
                    $null = $allLines.Add("`n$leadingHeadingHashtag## Assignment: $heading`n")
                    $null = $allLines.Add("| Property | Value |")
                    $null = $allLines.Add("| :------- | :---- |")
                    $null = $allLines.Add("| Assignment Id | $($assignmentId) |")
                    $null = $allLines.Add("| Enforcement mode | $($enforcementMode) |")
                    $null = $allLines.Add("| Policy | ``$($assignmentsDetail.displayName)`` |")
                    $null = $allLines.Add("| Policy Definition Id | $($assignmentsDetail.policyDefinitionId) |")
                    $null = $allLines.Add("| Type | $($assignmentsDetail.policyType) |")
                    $null = $allLines.Add("| Category | ``$($assignmentsDetail.category)`` |")
                    $null = $allLines.Add("| Description | $(ConvertTo-MarkdownCellText $assignmentsDetail.description) |")  
                }
            }
        }
    }

    #endregion Environment Categories

    #region Policy Effects

    # Initialize Hashtable to hold sub pages
    $assignmentsByCategory = @{}

    $addedTableHeader = ""
    $addedTableDivider = ""
    $addedTableDividerParameters = ""
    foreach ($environmentCategory in $environmentCategories) {
        # Calculate environment columns
        $addedTableHeader += " $environmentCategory |"
        $addedTableDivider += " :-----: |"
        $addedTableDividerParameters += " :----- |"
    }

    if ($DocumentationSpecification.markdownIncludeComplianceGroupNames) {
        $null = $allLines.Add("`n$leadingHeadingHashtag# Policy Effects by Policy`n")
        $null = $allLines.Add("| Category | Policy | Group Names |$addedTableHeader")
        $null = $allLines.Add("| :------- | :----- | :---------- |$addedTableDivider")
        $null = $assignmentsByCategoryHeader.Add("`n$leadingHeadingHashtag# Policy Effects by Policy`n")
        $null = $assignmentsByCategoryHeader.Add("| Category | Policy | Group Names |$addedTableHeader")
        $null = $assignmentsByCategoryHeader.Add("| :------- | :----- | :---------- |$addedTableDivider")
    }
    else {
        $null = $allLines.Add("`n$leadingHeadingHashtag# Policy Effects by Policy`n")
        $null = $allLines.Add("| Category | Policy |$addedTableHeader")
        $null = $allLines.Add("| :------- | :----- |$addedTableDivider")
        $null = $assignmentsByCategoryHeader.Add("`n$leadingHeadingHashtag# Policy Effects by Policy`n")
        $null = $assignmentsByCategoryHeader.Add("| Category | Policy |$addedTableHeader")
        $null = $assignmentsByCategoryHeader.Add("| :------- | :----- |$addedTableDivider")
    }
    
    $flatPolicyListAcrossEnvironments.Values | Sort-Object -Property { $_.category }, { $_.displayName }, { $_.name }, { $_.referencePath } | ForEach-Object -Process {
        # If statement to skip over duplicates
        if ( $true -ne $_.isReferencePathMatch) {
            # Build additional columns
            $addedEffectColumns = ""
            $environmentList = $_.environmentList
            foreach ($environmentCategory in $environmentCategories) {
                if ($environmentList.ContainsKey($environmentCategory)) {
                    $environmentCategoryValues = $environmentList.$environmentCategory
                    $effectValue = $environmentCategoryValues.effectValue
                    $effectAllowedValues = $_.effectAllowedValues
                    $text = Convert-EffectToMarkdownString `
                        -Effect $effectValue `
                        -AllowedValues ($effectAllowedValues.Keys | Sort-Object) `
                        -InTableBreak $inTableBreak
                    $addedEffectColumns += " $text |"
                }
                else {
                    $addedEffectColumns += " |"
                }

            }
            $groupNamesText = ""
            if ($DocumentationSpecification.markdownIncludeComplianceGroupNames) {
                $groupNames = $_.groupNames
                if ($groupNames.Count -gt 0) {
                    $sortedGroupNames = $groupNames | Sort-Object -Unique
                    $groupNamesText = "| $($sortedGroupNames -join $inTableBreak) "
                }
                else {
                    $groupNamesText = "| "
                }
            }
            $policyDisplayName = ConvertTo-MarkdownCellText $_.displayName
            $policyDescription = ConvertTo-MarkdownCellText $_.description
            # Add to Main Markdown
            $null = $allLines.Add("| $($_.category) | **$($policyDisplayName)**$($inTableAfterDisplayNameBreak)$($policyDescription) $($groupNamesText)|$($addedEffectColumns)")
            # Add to sub-page markdown
            if ($assignmentsByCategory.ContainsKey($_.category)) {   
                $assignmentsByCategory[$_.category].subLines += "| $($_.category) | **$($policyDisplayName)**$($inTableAfterDisplayNameBreak)$($policyDescription) $($groupNamesText)|$($addedEffectColumns)"
            }
            else {
                $assignmentsByCategory[$_.category] = @{}
                $assignmentsByCategory[$_.category].subLines = $assignmentsByCategoryHeader
                $assignmentsByCategory[$_.category].subLines += "| $($_.category) | **$($policyDisplayName)**$($inTableAfterDisplayNameBreak)$($policyDescription) $($groupNamesText)|$($addedEffectColumns)"
            }
        }
    }
    #endregion Policy Effects

    #region Parameters

    if ($DocumentationSpecification.markdownSuppressParameterSection) {
        Write-Verbose "Suppressing Parameters section in Markdown"
    }
    else {
        $null = $allLines.Add("`n$leadingHeadingHashtag# Policy Parameters by Policy`n")
        $null = $allLines.Add("| Category | Policy |$addedTableHeader")
        $null = $allLines.Add("| :------- | :----- |$addedTableDividerParameters")

        $flatPolicyListAcrossEnvironments.Values | Sort-Object -Property { $_.category }, { $_.displayName }, { $_.name }, { $_.referencePath } | ForEach-Object -Process {
            # If statement to skip over duplicates
            if ( $true -ne $_.isReferencePathMatch) {
                # Build additional columns
                $addedParametersColumns = ""
                $environmentList = $_.environmentList
                $hasParameters = $false
                foreach ($environmentCategory in $environmentCategories) {
                    if ($environmentList.ContainsKey($environmentCategory)) {
                        $environmentCategoryValues = $environmentList.$environmentCategory
                        $text = ""
                        $parameters = $environmentCategoryValues.parameters
                        $notFirst = $false
                        foreach ($parameterName in ($parameters.Keys | Sort-Object)) {
                            $parameter = $parameters.$parameterName
                            if (-not $parameter.isEffect) {
                                $hasParameters = $true
                                $markdownMaxParameterLength = 42
                                if ($DocumentationSpecification.markdownMaxParameterLength) {
                                    $markdownMaxParameterLength = [int]($DocumentationSpecification.markdownMaxParameterLength | Select-Object -First 1)
                                    if ($markdownMaxParameterLength -lt 16) {
                                        Write-Error "markdownMaxParameterLength must be at least 16; it is $markdownMaxParameterLength" -ErrorAction Stop
                                    }
                                }
                                if ($parameterName.length -gt $markdownMaxParameterLength) {
                                    $parameterName = $parameterName.substring(0, $markdownMaxParameterLength - 3) + "..."
                                }
                                # Check for null parameter
                                if ($null -eq $parameter.value) {
                                    # Parse through all assignments
                                    foreach ($assignment in $AssignmentsByEnvironment[$environmentCategory]["assignmentsDetails"].keys) {
                                        # For each policy definitions, look to see if it matches the current policy definition that has a parameter set to null
                                        foreach ($definition in $AssignmentsByEnvironment[$environmentCategory]["assignmentsDetails"][$assignment].policyDefinitions) {
                                            if ($definition.id -eq $_.policyTableId) {
                                                # Once a match is found, search all keys (which are parameter names) and see it matches the parameter we are looking for
                                                foreach ($key in $AssignmentsByEnvironment[$environmentCategory]["assignmentsDetails"][$assignment]["parameters"].keys) {
                                                    if ($key -eq $parameterName) {
                                                        # Use the key value over the $parameterName value due to possible case-sensitivity issues.
                                                        $value = $AssignmentsByEnvironment[$environmentCategory]["assignmentsDetails"][$assignment]["parameters"][$key].defaultValue
                                                        break
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                else {
                                    $value = $parameter.value
                                }
                                if ($notFirst) {
                                    $text += $inTableBreak
                                }
                                else {
                                    $notFirst = $true
                                }
                                if ($null -eq $value) {
                                    $value = $parameter.defaultValue
                                    if ($null -eq $value) {
                                        $value = "null"
                                    }
                                }
                                $valueString = ""
                                if ($value -is [string]) {
                                    $valueString = $value
                                }
                                else {
                                    $valueString = ConvertTo-SortedJson $value
                                }
                                if ($valueString -match '","') {
                                    $valueString = $valueString -replace '","', '", "'
                                }
                                if ($valueString.length -gt $markdownMaxParameterLength) {
                                    $valueString = $valueString.substring(0, $markdownMaxParameterLength - 3) + "..."
                                }
                                $text += "$($parameterName) = **``$valueString``**"
                            }
                        }
                        $addedParametersColumns += " $($text -replace '\|', '\|') |"
                    }
                    else {
                        $addedParametersColumns += " |"
                    }
                }
                if ($hasParameters) {
                    $policyDisplayName = ConvertTo-MarkdownCellText $_.displayName
                    $policyDescription = ConvertTo-MarkdownCellText $_.description
                    # Add to main markdown
                    $null = $allLines.Add("| $($_.category) | **$($policyDisplayName)**$($inTableAfterDisplayNameBreak)$($policyDescription) |$($addedParametersColumns)")
                    # Add to sub-page markdown
                    if ($assignmentsByCategory.ContainsKey($_.category)) {
                        if ($assignmentsByCategory[$_.category].subLines -match "Policy Parameters by Policy") {
                            $assignmentsByCategory[$_.category].subLines += "| $($_.category) | **$($policyDisplayName)**$($inTableAfterDisplayNameBreak)$($policyDescription) |$($addedParametersColumns)"
                        }
                        else {
                            $null = $assignmentsByCategory[$_.category].subLines += "`n$leadingHeadingHashtag# Policy Parameters by Policy`n"
                            $null = $assignmentsByCategory[$_.category].subLines += "| Category | Policy |$addedTableHeader"
                            $null = $assignmentsByCategory[$_.category].subLines += "| :------- | :----- |$addedTableDividerParameters"
                            $assignmentsByCategory[$_.category].subLines += "| $($_.category) | **$($policyDisplayName)**$($inTableAfterDisplayNameBreak)$($policyDescription) |$($addedParametersColumns)"
                        }
                    }
                    else {
                        $null = $assignmentsByCategory[$_.category].subLines += "`n$leadingHeadingHashtag# Policy Parameters by Policy`n"
                        $null = $assignmentsByCategory[$_.category].subLines += "| Category | Policy |$addedTableHeader"
                        $null = $assignmentsByCategory[$_.category].subLines += "| :------- | :----- |$addedTableDividerParameters"
                        $assignmentsByCategory[$_.category] = @{}
                        $assignmentsByCategory[$_.category].subLines = $assignmentsByCategoryHeader
                        $assignmentsByCategory[$_.category].subLines += "| $($_.category) | **$($policyDisplayName)**$($inTableAfterDisplayNameBreak)$($policyDescription) |$($addedParametersColumns)"
                    }
                }
            }
        }
    }

    #endregion Parameters

    # Output file
    $outputFilePath = "$($OutputPath -replace '[/\\]$', '')/$($fileNameStem).md"
    $allLines | Out-File "$outputFilePath" -Force

    # Output file
    foreach ($key in $assignmentsByCategory.keys | Sort-Object) {
        $fileName = $key -replace ' ', '-'
        $outputFilePath = "$($OutputPathServices -replace '[/\\]$', '')/$($fileName).md"
        $assignmentsByCategory[$key].subLines | Out-File $outputFilePath -Force
    }

    #endregion Markdown

    #region csv

    [System.Collections.ArrayList] $allRows = [System.Collections.ArrayList]::new()
    [System.Collections.ArrayList] $columnHeaders = [System.Collections.ArrayList]::new()

    # Create header rows for CSV
    $null = $columnHeaders.AddRange(@("name", "referencePath", "policyType", "category", "displayName", "description", "groupNames", "policySets", "allowedEffects" ))
    foreach ($environmentCategory in $environmentCategories) {
        $null = $columnHeaders.Add("$($environmentCategory)Effect")
    }
    foreach ($environmentCategory in $environmentCategories) {
        $null = $columnHeaders.Add("$($environmentCategory)Parameters")
    }

    # deal with multi value cells
    $inCellSeparator1 = ": "
    $inCellSeparator2 = ","
    $inCellSeparator3 = ","
    if ($WindowsNewLineCells) {
        $inCellSeparator1 = ":`n  "
        $inCellSeparator2 = ",`n  "
        $inCellSeparator3 = ",`n"
    }


    $allRows.Clear()

    # Process the table
    $flatPolicyListAcrossEnvironments.Values | Sort-Object -Property { $_.category }, { $_.displayName }, { $_.name }, { $_.referencePath } | ForEach-Object -Process {
        # If statement to skip over duplicates and ensure not to include Deprecated Policies
        if ( $true -ne $_.isReferencePathMatch) {
            # Initialize row - with empty strings
            $rowObj = [ordered]@{}
            foreach ($key in $columnHeaders) {
                $null = $rowObj.Add($key, "")
            }

            # Cache loop values
            # $effectAllowedValues = $_.effectAllowedValues
            # $groupNames = $_.groupNames
            # $policySetEffectStrings = $_.policySetEffectStrings
            $effectAllowedValues = $_.effectAllowedValues
            $isEffectParameterized = $_.isEffectParameterized
            $effectAllowedOverrides = $_.effectAllowedOverrides
            $groupNames = $_.groupNames
            $effectDefault = $_.effectDefault
            $policySetEffectStrings = $_.policySetEffectStrings

            # Build common columns
            $rowObj.name = $_.name
            $rowObj.referencePath = $_.referencePath
            $rowObj.policyType = $_.policyType
            $rowObj.category = $_.category
            $rowObj.displayName = $_.displayName
            $rowObj.description = $_.description
            $groupNames = $_.groupNames
            if ($groupNames.Count -gt 0) {
                $sortedGroupNameList = $groupNames | Sort-Object -Unique
                $rowObj.groupNames = $sortedGroupNameList -join $inCellSeparator3
            }
            if ($policySetEffectStrings.Count -gt 0) {
                $rowObj.policySets = $policySetEffectStrings -join $inCellSeparator3
            }
            $rowObj.allowedEffects = Convert-AllowedEffectsToCsvString `
                -DefaultEffect $effectDefault `
                -IsEffectParameterized $isEffectParameterized `
                -EffectAllowedValues ($effectAllowedValues.Keys | Sort-Object) `
                -EffectAllowedOverrides $effectAllowedOverrides `
                -InCellSeparator1 $inCellSeparator1 `
                -InCellSeparator2 $inCellSeparator2

            $environmentList = $_.environmentList
            # Build environmentCategory columns
            $doNotSkip = $false
            foreach ($environmentCategory in $environmentCategories) {
                if ($environmentList.ContainsKey($environmentCategory)) {
                    $perEnvironment = $environmentList.$environmentCategory

                    # Validate doNotDisableDeprecatedPolicies for env
                    $envPacSelector = $AssignmentsByEnvironment."$($perEnvironment.environmentCategory)".pacEnvironmentSelector
                    $doNotDisableDeprecatedPolicies = $PacEnvironments.$envPacSelector.doNotDisableDeprecatedPolicies

                    if (!$deprecatedHash.ContainsKey($_.name) -or $doNotDisableDeprecatedPolicies) {
                        if ($null -ne $perEnvironment.effectValue) {
                            $rowObj["$($environmentCategory)Effect"] = Convert-EffectToCsvString $perEnvironment.effectValue
                        }
                        else {
                            $rowObj["$($environmentCategory)Effect"] = Convert-EffectToCsvString $_.effectDefault
                        }

                        $text = Convert-ParametersToString -Parameters $perEnvironment.parameters -OutputType "csvValues"
                        $rowObj["$($environmentCategory)Parameters"] = $text
                        $doNotSkip = $true
                    }
                }
            }

            # Add row to spreadsheet
            if ($doNotSkip) {
                $null = $allRows.Add($rowObj)
            }
        }
    }

    # Output file
    $outputFilePath = "$($OutputPath -replace '[/\\]$','')/$($fileNameStem).csv"
    if ($WindowsNewLineCells) {
        $allRows | ConvertTo-Csv | Out-File $outputFilePath -Force -Encoding utf8BOM
    }
    else {
        # Mac or Linux
        $allRows | ConvertTo-Csv | Out-File $outputFilePath -Force -Encoding utf8NoBOM
    }

    #endregion csv

    #region Parameters JSON

    $sb = [System.Text.StringBuilder]::new()
    $null = $sb.Append("{")
    $null = $sb.Append("`n  `"parameters`": {")
    $selectedJsonEnvironmentCategories = @()
    if ($environmentColumnsInJson -and $environmentColumnsInJson.Count -gt 0) {
        $selectedJsonEnvironmentCategories = @($environmentColumnsInJson | Where-Object { $environmentCategories -contains $_ })
    }
    if ($selectedJsonEnvironmentCategories.Count -eq 0) {
        $selectedJsonEnvironmentCategories = @($environmentCategories)
    }

    $flatPolicyListAcrossEnvironments.Values | Sort-Object -Property { $_.category }, { $_.displayName }, { $_.name }, { $_.referencePath } | ForEach-Object -Process {
        if ($_.isEffectParameterized -or ($_.parameters -and $_.parameters.Keys.Count -gt 0)) {
            $referencePath = $_.referencePath
            $displayName = $_.displayName
            $category = $_.category
            $environmentList = $_.environmentList

            $null = $sb.Append("`n    // ")
            $null = $sb.Append("`n    // -----------------------------------------------------------------------------------------------------------------------------")
            $null = $sb.Append("`n    // $($category) -- $($displayName)")
            if ($referencePath -ne "") {
                $null = $sb.Append("`n    //     referencePath: $($referencePath)")
            }
            foreach ($environmentCategory in $selectedJsonEnvironmentCategories) {
                if ($environmentList.ContainsKey($environmentCategory)) {
                    $environmentCategoryValues = $environmentList.$environmentCategory
                    $effectValue = $environmentCategoryValues.effectValue
                    if ($null -eq $effectValue) {
                        $effectValue = $_.effectDefault
                    }
                    $null = $sb.Append("`n    //   $($environmentCategory): $($effectValue)")
                }
            }
            $null = $sb.Append("`n    // -----------------------------------------------------------------------------------------------------------------------------")

            $outputParameters = [ordered]@{}
            foreach ($parameterName in ($_.parameters.Keys | Sort-Object)) {
                $parameter = $_.parameters.$parameterName

                $environmentValues = [ordered]@{}
                foreach ($environmentCategory in $selectedJsonEnvironmentCategories) {
                    if ($environmentList.ContainsKey($environmentCategory)) {
                        $environmentCategoryValues = $environmentList.$environmentCategory
                        $envParameters = $environmentCategoryValues.parameters
                        if ($envParameters.ContainsKey($parameterName)) {
                            $envParameter = $envParameters.$parameterName
                            $envValue = $envParameter.value
                            if ($null -eq $envValue) {
                                $envValue = $envParameter.defaultValue
                            }
                            if ($null -ne $envValue) {
                                $environmentValues[$environmentCategory] = $envValue
                            }
                        }
                    }
                }

                if ($environmentValues.Count -eq 0) {
                    continue
                }

                $parameterValue = $environmentValues.Values | Select-Object -First 1
                if ($environmentValues.Count -gt 1) {
                    $parameterValue = [ordered]@{}
                    foreach ($key in $environmentValues.Keys) {
                        $parameterValue[$key] = $environmentValues[$key]
                    }
                }

                $outputParameters[$parameterName] = $parameterValue
            }

            foreach ($parameterName in $outputParameters.Keys) {
                $parameterValue = $outputParameters[$parameterName]
                $null = $sb.Append("`n    `"$($parameterName)`": $(ConvertTo-SortedJson $parameterValue), // '$($displayName)'")
            }
        }
    }
    $null = $sb.Append("`n  }")
    $null = $sb.Append("`n}")

    $outputFilePath = "$($OutputPath -replace '[/\\]$', '')/$($fileNameStem).jsonc"
    $sb.ToString() | Out-File $outputFilePath -Force

    #endregion Parameters JSON

    #region PushToWiki
    if ($WikiClonePat -or $WikiSPN) {
        Write-ModernStatus -Message "Attempting push to Azure DevOps Wiki (Policy Assignments)" -Status "info" -Indent 2
        # Normalize wiki config (support array or object)
        $wikiCfg = $DocumentationSpecification.markdownAdoWikiConfig
        if ($wikiCfg -is [array]) { $wikiCfg = $wikiCfg | Select-Object -First 1 }
        $adoOrg = $wikiCfg.adoOrganization
        $adoProj = $wikiCfg.adoProject
        $adoWiki = $wikiCfg.adoWiki

        if (Test-Path -LiteralPath "$adoWiki.wiki") {
            Write-Error "Cannot clone the Azure DevOps Wiki: '$adoWiki.wiki' already exists." -ErrorAction Stop
        }

        # Clone down wiki
        if ($WikiSPN) {
            Write-ModernStatus -Message "Using Service Principal for Wiki clone" -Status "info" -Indent 2
            $adoResource = "499b84ac-1321-427f-aa17-267ca6975798"  # ADO resource/App ID - THIS IS AN AZURE SPECIFIC GUID REQUIRED FOR ADO
            $tokenResult = Get-AzAccessToken -ResourceUrl $adoResource
            if (-not $tokenResult -or [string]::IsNullOrWhiteSpace($tokenResult.Token)) {
                Write-ModernStatus -Message "Failed to acquire Azure DevOps bearer token via Get-AzAccessToken." -Status "error" -Indent 4
            }
            Write-ModernStatus -Message "Acquired Azure DevOps bearer token" -Status "success" -Indent 4
            $AccessToken = $tokenResult.Token
            if ([string]::IsNullOrWhiteSpace($AccessToken)) {
                Write-ModernStatus -Message "Bearer token is empty. Ensure this script is running under AzurePowerShell@5 bound to your service connection." -Status "error" -Indent 4
            }
            if ($AccessToken -is [System.Security.SecureString]) {
                $AccessToken = [System.Net.NetworkCredential]::new('', $AccessToken).Password
            }
            Write-ModernStatus -Message "Acquired Access Token for Git Commands" -Status "success" -Indent 4

            #Clone Repo
            $wikiRepositoryUrl = Get-AdoWikiRepositoryUrl -Organization $adoOrg -Project $adoProj -Wiki $adoWiki
            git -c http.extraheader="AUTHORIZATION: bearer $AccessToken" clone $wikiRepositoryUrl "$adoWiki.wiki"
        }
        else {
            Write-ModernStatus -Message "Using Personal Access Token for Wiki clone" -Status "info" -Indent 2
            $wikiRepositoryUrl = Get-AdoWikiRepositoryUrl -Organization $adoOrg -Project $adoProj -Wiki $adoWiki -WikiClonePat $WikiClonePat
            git clone $wikiRepositoryUrl "$adoWiki.wiki"
        }
        if ($LASTEXITCODE -ne 0) {
            Write-Error "Failed to clone the Azure DevOps Wiki repository (exit code $LASTEXITCODE)." -ErrorAction Stop
        }
        $originalLocation = Get-Location
        $keepClone = $false
        try {
            Set-Location -Path "$adoWiki.wiki"
            $branch = git branch
            $branch = $branch.split(" ")[1]
            # Copy main markdown file into wiki
            Copy-Item -Path "../$OutputPath/$($DocumentationSpecification.fileNameStem).md"
            # Configure dummy email and user (required)
            git config user.email "epac-wiki@example.com"
            git config user.name "EPAC Wiki"
            # Add changes to commit
            git add .
            # Check if a folder exist that holds the sub pages
            if (-not (Test-Path -Path "$($DocumentationSpecification.fileNameStem)")) {
                # Create folder if does not exist
                New-Item -Path "$($DocumentationSpecification.fileNameStem)" -ItemType Directory
            }
            # Copy all individual services markdown files
            $services = Get-ChildItem -Path "../$OutputPathServices"
            # Move into folder
            Set-Location -Path "$($DocumentationSpecification.fileNameStem)"
            # Remove files that currently exist in file to ensure fresh updates
            Get-ChildItem -Path . -File | Remove-Item
            # Copy over new individual services markdown files
            foreach ($file in $services) {
                Copy-Item $file .
            }
            # Commit and push up to Wiki
            git add .
            git commit -m "Update wiki with the latest markdown files"
            if ($WikiSPN) {
                git -c http.extraheader="AUTHORIZATION: bearer $AccessToken" push origin "$branch"
            }
            else {
                git push origin "$branch"
            }
            if ($LASTEXITCODE -ne 0) {
                $pushExitCode = $LASTEXITCODE
                $keepClone = $true
                if (-not $WikiSPN) {
                    # Do not leave the PAT behind in the .git/config of the clone we keep
                    git remote set-url origin (Get-AdoWikiRepositoryUrl -Organization $adoOrg -Project $adoProj -Wiki $adoWiki)
                }
                $clonePath = Join-Path $originalLocation.Path "$adoWiki.wiki"
                Write-Error "Failed to push to the Azure DevOps Wiki repository (exit code $pushExitCode). The local clone with the unpublished commit was kept at '$clonePath'. Push or remove it before the next run." -ErrorAction Stop
            }
            Set-Location "../../"
        }
        finally {
            Set-Location -LiteralPath $originalLocation.Path -ErrorAction Stop
            if (-not $keepClone) {
                Remove-Item -LiteralPath (Join-Path $originalLocation.Path "$adoWiki.wiki") -Recurse -Force -ErrorAction Stop
            }
        }
    }
    Write-ModernStatus -Message "Complete" -Status "success" -Indent 2
}
