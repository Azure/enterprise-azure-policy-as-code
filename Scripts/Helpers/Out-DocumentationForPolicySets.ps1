function Out-DocumentationForPolicySets {
    [CmdletBinding()]
    param (
        [string] $OutputPath,
        [switch] $WindowsNewLineCells,
        $DocumentationSpecification,
        [array] $ItemList,
        [array] $EnvironmentColumnsInCsv,
        [hashtable] $PolicySetDetails,
        [hashtable] $FlatPolicyList,
        [switch] $IncludeManualPolicies,
        [string] $WikiClonePat,
        [switch] $WikiSPN
    )

    $fileNameStem = $DocumentationSpecification.fileNameStem
    $title = $DocumentationSpecification.title
    $environmentColumnsInCsv = $DocumentationSpecification.environmentColumnsInCsv

    Write-ModernSection -Title "Generating Policy Set documentation for '$title'" -Color Green
    Write-ModernStatus -Message "File Name: $fileNameStem" -Status "info" -Indent 2

    #region Markdown

    [System.Collections.Generic.List[string]] $allLines = [System.Collections.Generic.List[string]]::new()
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
    $null = $allLines.Add("Auto-generated Policy effect documentation for PolicySets grouped by Effect and sorted by Policy category and Policy display name.")
    $inTableAfterDisplayNameBreak = "<br/>"
    $inTableBreak = "<br/>"
    if ($DocumentationSpecification.markdownNoEmbeddedHtml) {
        $inTableAfterDisplayNameBreak = ": "
        $inTableBreak = ", "
    }

    #region Policy Set List
    if ($DocumentationSpecification.includePolicySetList -ne $null) {
        $includePolicySetList = $DocumentationSpecification.includePolicySetList
    }
    else {
        $includePolicySetList = $true # default to including the policy set list if not specified
    }
    if ($includePolicySetList) {
        $addedTableHeader = ""
        $addedTableDivider = ""
        $addedTableDividerParameters = ""
        $null = $allLines.Add("`n$leadingHeadingHashtag# Policy Set (Initiative) List`n")
        foreach ($item in $ItemList) {
            $shortName = $item.shortName
            $policySetId = $item.policySetId
            $policySetDetail = $PolicySetDetails.$policySetId
            $policySetDisplayName = ConvertTo-MarkdownCellText $policySetDetail.displayName
            $policySetDescription = ConvertTo-MarkdownCellText $policySetDetail.description
            $null = $allLines.Add("$leadingHeadingHashtag## $($shortName)`n")
            $null = $allLines.Add("- Display name: $($policySetDisplayName)`n")
            $null = $allLines.Add("- Type: $($policySetDetail.policyType)")
            $null = $allLines.Add("- Category: $($policySetDetail.category)`n")
            $null = $allLines.Add("$($policySetDescription)`n")

            $addedTableHeader += " $shortName |"
            $addedTableDivider += " :-------: |"
            $addedTableDividerParameters += " :------- |"
        }
    }
    #endregion Policy Set List

    if ($DocumentationSpecification.policySetEffectsOneColumn -ne $null) {
        $PolicySetEffectsOneColumn = $DocumentationSpecification.policySetEffectsOneColumn
    }
    else {
        $PolicySetEffectsOneColumn = $false # default to use classic multi-column layout for policy effects if not specified
    }

    #region Policy Effects Multi-Column
    if ( -not $PolicySetEffectsOneColumn) {
		
        if ($DocumentationSpecification.markdownIncludeComplianceGroupNames) {
            $null = $allLines.Add("`n$leadingHeadingHashtag# Policy Effects by Policy`n")
            $null = $allLines.Add("| Category | Policy | Compliance |$addedTableHeader")
            $null = $allLines.Add("| :------- | :----- | :----------|$addedTableDivider")
        }
        else {
            $null = $allLines.Add("`n$leadingHeadingHashtag# Policy Effects`n")
            $null = $allLines.Add("| Category | Policy |$addedTableHeader")
            $null = $allLines.Add("| :------- | :----- |$addedTableDivider")
        }

        $FlatPolicyList.Values | Sort-Object -Property { $_.category }, { $_.displayName }, { $_.name }, { $_.referencePath } | ForEach-Object -Process {
            $policySetList = $_.policySetList
            $addedEffectColumns = ""
            $effectValue = "Unknown"
            if ($null -ne $_.effectValue) {
                $effectValue = $_.effectValue
            }
            else {
                $effectValue = $_.effectDefault
            }

            if ($effectValue -ne "Manual" -or $IncludeManualPolicies) {
                $groupNamesList = [System.Collections.ArrayList]::new()
                foreach ($item in $ItemList) {
                    $shortName = $item.shortName
                    if ($policySetList.ContainsKey($shortName)) {
                        $perPolicySet = $policySetList.$shortName
                        $effectValue = $perPolicySet.effectValue
                        if ($effectValue.StartsWith("[if(contains(parameters('resourceTypeList')")) {
                            $effectValue = "SetByParameter"
                        }
                        $effectAllowedValues = $perPolicySet.effectAllowedValues
                        $text = Convert-EffectToMarkdownString `
                            -Effect $effectValue `
                            -AllowedValues $effectAllowedValues 1 `
                            -inTableBreak $inTableBreak
                        $addedEffectColumns += " $text |"

                        [array] $groupNames = $perPolicySet.groupNames
                        if ($groupNames.Count -gt 0) {
                            $groupNamesList.AddRange($groupNames)
                        }
                    }
                    else {
                        $addedEffectColumns += "  |"
                    }
                }
                $complianceText = ""
                if ($DocumentationSpecification.markdownIncludeComplianceGroupNames) {
                    if ($groupNamesList.Count -gt 0) {
                        $groupNamesList = $groupNamesList | Sort-Object -Unique
                        $complianceText = "| $($groupNamesList -join $inTableBreak) "
                    }
                    else {
                        $complianceText = "| "
                    }
                }
                $policyDisplayName = ConvertTo-MarkdownCellText $_.displayName
                $policyDescription = ConvertTo-MarkdownCellText $_.description
                $null = $allLines.Add("| $($_.category) | **$($policyDisplayName)**$($inTableAfterDisplayNameBreak)$($policyDescription) $complianceText|$addedEffectColumns")
            }
            else {
                Write-Verbose "Skipping manual policy: $($_.name)"
            }
        }
    }
        #endregion Policy Effects Multi-Column
	
        #region Policy Effects One Column
        if ($PolicySetEffectsOneColumn) {
            if ($DocumentationSpecification.markdownIncludeComplianceGroupNames) {
                $null = $allLines.Add("`n$leadingHeadingHashtag# Policy Effects by Policy`n")
                $null = $allLines.Add("| Category | Policy | Compliance | Effects |")
                $null = $allLines.Add("| :------- | :----- | :---------- | :------ |")
            }
            else {
                $null = $allLines.Add("`n$leadingHeadingHashtag# Policy Effects`n")
                $null = $allLines.Add("| Category | Policy | Effects |")
                $null = $allLines.Add("| :------- | :----- | :------ |")
            }

            $FlatPolicyList.Values | Sort-Object -Property { $_.category }, { $_.displayName }, { $_.name }, { $_.referencePath } | ForEach-Object -Process {
                $policySetList = $_.policySetList
                $effectsByPolicySet = [System.Collections.ArrayList]::new()
                $effectValue = "Unknown"
                if ($null -ne $_.effectValue) {
                    $effectValue = $_.effectValue
                }
                else {
                    $effectValue = $_.effectDefault
                }

                if ($effectValue -ne "Manual" -or $IncludeManualPolicies) {
                    $groupNamesList = [System.Collections.ArrayList]::new()
                    foreach ($item in $ItemList) {
                        $shortName = $item.shortName
                        if ($policySetList.ContainsKey($shortName)) {
                            $perPolicySet = $policySetList.$shortName
                            $perPolicySetEffectValue = $perPolicySet.effectValue
                            if ($null -eq $perPolicySetEffectValue -or [string]::IsNullOrWhiteSpace("$perPolicySetEffectValue")) {
                                $perPolicySetEffectValue = $perPolicySet.effectDefault
                            }
                            if ($perPolicySetEffectValue.StartsWith("[if(contains(parameters('resourceTypeList')")) {
                                $perPolicySetEffectValue = "SetByParameter"
                            }
                            $null = $effectsByPolicySet.Add("$shortName : **$perPolicySetEffectValue**")

                            [array] $groupNames = $perPolicySet.groupNames
                            if ($groupNames.Count -gt 0) {
                                $groupNamesList.AddRange($groupNames)
                            }
                        }
                    }
                    $effectsText = ""
                    if ($effectsByPolicySet.Count -gt 0) {
                        $effectsText = $effectsByPolicySet -join $inTableBreak
                    }
                    $complianceText = ""
                    if ($DocumentationSpecification.markdownIncludeComplianceGroupNames) {
                        if ($groupNamesList.Count -gt 0) {
                            $groupNamesList = $groupNamesList | Sort-Object -Unique
                            $complianceText = $groupNamesList -join $inTableBreak
                        }
                    }
                    $policyDisplayName = ConvertTo-MarkdownCellText $_.displayName
                    $policyDescription = ConvertTo-MarkdownCellText $_.description
                    if ($DocumentationSpecification.markdownIncludeComplianceGroupNames) {
                        $null = $allLines.Add("| $($_.category) | **$($policyDisplayName)**$($inTableAfterDisplayNameBreak)$($policyDescription) | $complianceText | $effectsText |")
                    }
                    else {
                        $null = $allLines.Add("| $($_.category) | **$($policyDisplayName)**$($inTableAfterDisplayNameBreak)$($policyDescription) | $effectsText |")
                    }
                }
                else {
                    Write-Verbose "Skipping manual policy: $($_.name)"
                }
            }
        }
        #endregion Policy Effects One Column	

        #region Policy Parameters
        if ($DocumentationSpecification.markdownSuppressParameterSection) {
            Write-Verbose "Suppressing Parameters section in Markdown"
        }
        else {
            $null = $allLines.Add("`n$leadingHeadingHashtag# Policy Parameters by Policy`n")
            $null = $allLines.Add("| Category | Policy |$addedTableHeader")
            $null = $allLines.Add("| :------- | :----- |$addedTableDividerParameters")

            $FlatPolicyList.Values | Sort-Object -Property { $_.category }, { $_.displayName }, { $_.name }, { $_.referencePath } | ForEach-Object -Process {
                $policySetList = $_.policySetList
                $addedParametersColumns = ""
                $effectValue = "Unknown"
                if ($null -ne $_.effectValue) {
                    $effectValue = $_.effectValue
                }
                else {
                    $effectValue = $_.effectDefault
                }
                if ($effectValue.StartsWith("[if(contains(parameters('resourceTypeList')")) {
                    $effectValue = "SetByParameter"
                }

                if ($effectValue -ne "Manual" -or $IncludeManualPolicies) {
                    $hasParameters = $false
                    foreach ($item in $ItemList) {
                        $shortName = $item.shortName
                        if ($policySetList.ContainsKey($shortName)) {
                            $perPolicySet = $policySetList.$shortName
                            $parameters = $perPolicySet.parameters
                            $text = ""
                            $notFirst = $false
                            foreach ($parameterName in ($parameters.Keys | Sort-Object)) {
                                $parameter = $parameters.$parameterName
                                if (-not $parameter.isEffect) {
                                    $hasParameters = $true
                                    $markdownMaxParameterLength = 42
                                    if ($DocumentationSpecification.markdownMaxParameterLength) {
                                        $markdownMaxParameterLength = $DocumentationSpecification.markdownMaxParameterLength
                                        if ($markdownMaxParameterLength -lt 16) {
                                            Write-Error "markdownMaxParameterLength must be at least 16; it is $markdownMaxParameterLength" -ErrorAction Stop
                                        }
                                    }
                                    if ($parameterName.length -gt $markdownMaxParameterLength) {
                                        $parameterName = $parameterName.substring(0, $markdownMaxParameterLength - 3) + "..."
                                    }
                                    $value = $parameter.value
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
                                    if ($valueString.length -gt $markdownMaxParameterLength) {
                                        $valueString = $valueString.substring(0, $markdownMaxParameterLength - 3) + "..."
                                    }
                                    $text += "$($parameterName) = **``$valueString``**"
                                }
                            }
                            $addedParametersColumns += " $($text -replace '\|', '\|') |"
                        }
                        else {
                            $addedParametersColumns += "  |"
                        }
                    }
                    if ($hasParameters) {
                        $policyDisplayName = ConvertTo-MarkdownCellText $_.displayName
                        $policyDescription = ConvertTo-MarkdownCellText $_.description
                        $null = $allLines.Add("| $($_.category) | **$($policyDisplayName)**$($inTableAfterDisplayNameBreak)$($policyDescription) |$addedParametersColumns")
                    }
                }
                else {
                    Write-Verbose "Skipping manual policy: $($_.name)"
                }
            }
        }
        #endregion Policy Parameters
    
        # Output file
        $outputFilePath = "$($OutputPath -replace '[/\\]$','')/$fileNameStem.md"
        $allLines | Out-File $outputFilePath -Force

        #endregion Markdown

        #region CSV

        $outputEnvironmentColumns = $null -ne $EnvironmentColumnsInCsv -and $EnvironmentColumnsInCsv.Length -gt 0
        if (!$outputEnvironmentColumns) {
            $EnvironmentColumnsInCsv = @( "default" )
        }

        [System.Collections.ArrayList] $allRows = [System.Collections.ArrayList]::new()
        [System.Collections.ArrayList] $columnHeaders = [System.Collections.ArrayList]::new()

        # Create header rows for CSV
        $null = $columnHeaders.AddRange(@("name", "referencePath", "policyType", "category", "displayName", "description", "groupNames", "policySets", "allowedEffects" ))
        foreach ($environmentCategory in $EnvironmentColumnsInCsv) {
            $null = $columnHeaders.Add("$($environmentCategory)Effect")
        }
        foreach ($environmentCategory in $EnvironmentColumnsInCsv) {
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

        # Content rows
        $FlatPolicyList.Values | Sort-Object -Property { $_.category }, { $_.displayName }, { $_.name }, { $_.referencePath } | ForEach-Object -Process {
            # Initialize row - with empty strings
            $rowObj = [ordered]@{}
            foreach ($key in $columnHeaders) {
                $null = $rowObj.Add($key, "")
            }

            # Cache loop values
            $effectAllowedValues = $_.effectAllowedValues
            $isEffectParameterized = $_.isEffectParameterized
            $effectAllowedOverrides = $_.effectAllowedOverrides
            $groupNamesList = $_.groupNamesList
            $effectDefault = $_.effectDefault
            $policySetEffectStrings = $_.policySetEffectStrings

            $effectValue = "Unknown"
            if ($null -ne $_.effectValue) {
                $effectValue = $_.effectValue
            }
            else {
                $effectValue = $_.effectDefault
            }
        
            # Check effectValue, effectDefault & policySetEffectString for SetByParameter
            if ($effectValue.StartsWith("[if(contains(parameters('resourceTypeList')")) {
                $effectValue = "SetByParameter"
            }
            if ($effectDefault.StartsWith("[if(contains(parameters('resourceTypeList')")) {
                $effectDefault = "SetByParameter"
            }
            $checkArray = $policySetEffectStrings.split(": ")
            if ($checkArray[1].StartsWith("[if(contains(parameters('resourceTypeList')")) {
                $checkArray[1] = "SetByParameter"
                $policySetEffectStrings = $checkArray[0] + ": " + $checkArray[1]
            }

            if ($effectValue -ne "Manual" -or $IncludeManualPolicies) {

                # Build common columns
                $rowObj.name = $_.name
                $rowObj.referencePath = $_.referencePath
                $rowObj.policyType = $_.policyType
                $rowObj.category = $_.category
                $rowObj.displayName = $_.displayName
                $rowObj.description = $_.description
                if ($groupNamesList.Count -gt 0) {
                    $rowObj.groupNames = $groupNamesList -join $inCellSeparator3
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

                # Per environment columns
                $parameters = $_.parameters
                $parametersValueString = Convert-ParametersToString -Parameters $parameters -OutputType "csvValues"
                $normalizedEffectDefault = Convert-EffectToCsvString -Effect $effectDefault
                foreach ($environmentCategory in $EnvironmentColumnsInCsv) {
                    $rowObj["$($environmentCategory)Effect"] = $normalizedEffectDefault
                    $rowObj["$($environmentCategory)Parameters"] = $parametersValueString
                }

                # Add row to spreadsheet
                $null = $allRows.Add($rowObj)
            }
            else {
                Write-Verbose "Skipping manual policy: $($_.name)"
            }
        }

        # Output file
        $outputFilePath = "$($OutputPath -replace '[/\\]$','')/$($FileNameStem).csv"
        if ($WindowsNewLineCells) {
            $allRows | ConvertTo-Csv | Out-File $outputFilePath -Force -Encoding utf8BOM
        }
        else {
            # Mac or Linux
            $allRows | ConvertTo-Csv | Out-File $outputFilePath -Force -Encoding utf8NoBOM
        }

        #endregion CSV

        #region Compliance CSV

        # Pivot the data by group name
        [hashtable] $perGroupNamePolicies = @{}
        $FlatPolicyList.Values | Sort-Object -Property { $_.category }, { $_.displayName }, { $_.name }, { $_.referencePath } | ForEach-Object -Process {
            $groupNamesList = $_.groupNamesList
            foreach ($groupName in $groupNamesList) {
                if (!$perGroupNamePolicies.ContainsKey($groupName)) {
                    $perGroupNamePolicies.Add($groupName, [System.Collections.ArrayList]::new())
                }
                $null = $perGroupNamePolicies.$groupName.Add($_)
            }
        }

        # Sort by groupName
        $complianceColumnHeaders = @( "groupName", "category", "policyDisplayName", "allowedEffects", "defaultEffect", "policyId" )
        $allRows.Clear()
        $perGroupNamePolicies.Keys | Sort-Object | ForEach-Object -Process {

            # Initialize row in te correct order - with empty strings
            $rowObj = [ordered]@{}
            foreach ($key in $complianceColumnHeaders) {
                $null = $rowObj.Add($key, "")
            }

            # Cache loop values
            $groupName = $_
            $policies = $perGroupNamePolicies.$groupName
            $categoryList = [System.Collections.ArrayList]::new()
            $displayNameList = [System.Collections.ArrayList]::new()
            $effectsList = [System.Collections.ArrayList]::new()
            $defaultEffectList = [System.Collections.ArrayList]::new()
            $policyIdList = [System.Collections.ArrayList]::new()
            foreach ($policy in $policies) {

                # collect Policy information
                $null = $categoryList.Add($policy.category)
                $null = $displayNameList.Add($policy.displayName)
                $null = $policyIdList.Add($policy.name)

                # Collect effects values
                $effectAllowedValues = $policy.effectAllowedValues
                $isEffectParameterized = $policy.isEffectParameterized
                $effectAllowedOverrides = $policy.effectAllowedOverrides
                $effectDefault = $policy.effectDefault
                $allowedEffects = $effectDefault
                if ($isEffectParameterized -and $effectAllowedValues.Count -gt 1) {
                    $allowedEffects = "param:$(($effectAllowedValues.Keys | Sort-Object) -join '|')"
                }
                elseif ($effectAllowedOverrides.Count -gt 0) {
                    $allowedEffects = "overr:$($effectAllowedOverrides -join '|')"
                }
                $null = $effectsList.Add($allowedEffects)
                $null = $defaultEffectList.Add($effectDefault)
            }

            # Build a row
            $rowObj.groupName = $groupName
            $rowObj.category = $categoryList -join $inCellSeparator3
            $rowObj.policyDisplayName = $displayNameList -join $inCellSeparator3
            $rowObj.allowedEffects = $effectsList -join $inCellSeparator3
            $rowObj.defaultEffect = $defaultEffectList -join $inCellSeparator3
            $rowObj.policyId = $policyIdList -join $inCellSeparator3

            # Add row to spreadsheet
            $null = $allRows.Add($rowObj)
        }

        # Output file
        $outputFilePath = "$($OutputPath -replace '[/\\]$','')/$($FileNameStem)-compliance.csv"
        if ($WindowsNewLineCells) {
            $allRows | ConvertTo-Csv | Out-File $outputFilePath -Force -Encoding utf8BOM
        }
        else {
            # Mac or Linux
            $allRows | ConvertTo-Csv | Out-File $outputFilePath -Force -Encoding utf8NoBOM
        }

        #endregion Compliance CSV

        #region Parameters JSON

        $sb = [System.Text.StringBuilder]::new()
        $null = $sb.Append("{")
        $null = $sb.Append("`n  `"parameters`": {")
        $FlatPolicyList.Values | Sort-Object -Property { $_.category }, { $_.displayName }, { $_.name }, { $_.referencePath } | ForEach-Object -Process {
            if ($_.isEffectParameterized) {

                $policySetList = $_.policySetList
                $referencePath = $_.referencePath
                $displayName = $_.displayName
                $category = $_.category

                $null = $sb.Append("`n    // ")
                $null = $sb.Append("`n    // -----------------------------------------------------------------------------------------------------------------------------")
                $null = $sb.Append("`n    // $($category) -- $($displayName)")
                if ($referencePath -ne "") {
                    $null = $sb.Append("`n    //     referencePath: $($referencePath)")
                }
                foreach ($item in $ItemList) {
                    $shortName = $item.shortName
                    if ($policySetList.ContainsKey($shortName)) {
                        $perPolicySet = $policySetList.$shortName
                        $policySetDisplayName = $perPolicySet.displayName
                        if ($perPolicySet.isEffectParameterized) {
                            $null = $sb.Append("`n    //   $($policySetDisplayName): $($perPolicySet.effectDefault) ($($perPolicySet.effectParameterName))")
                        }
                        else {
                            $null = $sb.Append("`n    //   $($policySetDisplayName): $($perPolicySet.effectDefault) ($($perPolicySet.effectReason))")
                        }
                    }
                }
                $null = $sb.Append("`n    // -----------------------------------------------------------------------------------------------------------------------------")
                $parameterText = Convert-ParametersToString -Parameters $_.parameters -OutputType "jsonc"
                $null = $sb.Append($parameterText)
            }
        }
        $null = $sb.Append("`n  }")
        $null = $sb.Append("`n}")

        # Output file
        $outputFilePath = "$($OutputPath -replace '[/\\]$', '')/$FileNameStem.jsonc"
        $sb.ToString() | Out-File $outputFilePath -Force

        #region PushToWiki
        if ($WikiClonePat -or $WikiSPN) {
            # Normalize wiki config (support array or object)
            $wikiCfg = $DocumentationSpecification.markdownAdoWikiConfig
            if ($wikiCfg -is [array]) { $wikiCfg = $wikiCfg | Select-Object -First 1 }
            $adoOrg = $wikiCfg.adoOrganization
            $adoProj = $wikiCfg.adoProject
            $adoWiki = $wikiCfg.adoWiki

            # $adoConfigured = { "$adoOrg" -eq "" -and "$adoProj" -eq "" -and "$adoWiki" -eq "" }
            $adoConfigured = -not [string]::IsNullOrWhiteSpace($adoOrg) -and -not [string]::IsNullOrWhiteSpace($adoProj) -and -not [string]::IsNullOrWhiteSpace($adoWiki)

            # Clone down wiki
            if ($adoConfigured) {
                Write-ModernStatus -Message "Attempting push to Azure DevOps Wiki (Policy Sets)" -Status "info" -Indent 2
                if (Test-Path -LiteralPath "$adoWiki.wiki") {
                    Write-Error "Cannot clone the Azure DevOps Wiki: '$adoWiki.wiki' already exists." -ErrorAction Stop
                }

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
                    Copy-Item -Path "../$OutputPath/$($DocumentationSpecification.fileNameStem).md"
                    git config user.email "epac-wiki@example.com"
                    git config user.name "EPAC Wiki"
                    git add .
                    git commit -m "Update wiki with policy set documentation"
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
                    Set-Location "../"
                }
                finally {
                    Set-Location -LiteralPath $originalLocation.Path -ErrorAction Stop
                    if (-not $keepClone) {
                        Remove-Item -LiteralPath (Join-Path $originalLocation.Path "$adoWiki.wiki") -Recurse -Force -ErrorAction Stop
                    }
                }
            }
            else {
                Write-ModernStatus -Message "Policy Set created and pushing to ADO Wiki is enabled, however configurations are missing or incorrect. Skipping Wiki push." -Status "warning" -Indent 2
            }
        }
        Write-ModernStatus -Message "Complete" -Status "success" -Indent 2
}