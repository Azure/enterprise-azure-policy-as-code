function Confirm-ParametersDefinitionMatch {
    [CmdletBinding()]
    param(
        $ExistingParametersObj,
        $DefinedParametersObj
    )
    $match = $true
    $incompatible = $false

    $addedParameters = @{}
    if ($null -eq $ExistingParametersObj) {
        $existingParameters = @{}
    }
    else {
        $existingParameters = Get-DeepCloneAsOrderedHashtable $ExistingParametersObj
    }
    if ($null -eq $DefinedParametersObj) {
        $definedParameters = @{}
    }
    else {
        $definedParameters = Get-DeepCloneAsOrderedHashtable $DefinedParametersObj
        foreach ($definedParameterName in $definedParameters.Keys) {
            $addedParameters.Add($definedParameterName, $definedParameters.$definedParameterName)
        }
    }
    foreach ($existingParameterName in $existingParameters.Keys) {
        # ignore parameter name case
        $definedParameterNameArray = $definedParameters.Keys -eq $existingParameterName
        if ($definedParameterNameArray.Count -gt 0) {
            # found a matching parameter name (case insensitive)
            $definedParameterName = $definedParameterNameArray[0]
            $addedParameters.Remove($definedParameterName)
            $existing = $existingParameters.$existingParameterName
            $defined = $definedParameters.$definedParameterName
            $thisMatch = Confirm-ObjectValueEqualityDeep $existing $defined
            # Azure compares allowedValues case-sensitively when assigning, the deep compare does not
            $allowedValuesMatch = Confirm-AllowedValuesMatch $existing.allowedValues $defined.allowedValues
            if ($thisMatch -and $allowedValuesMatch) {
                continue
            }
            $match = $false

            # analyze parameter type
            if ($existing.type -ne $defined.type) {
                $incompatible = $true
                break
            }

            # analyze parameter metadata strongType
            $existingMetadata = $existing.metadata
            $definedMetadata = $defined.metadata
            if ($existingMetadata.strongType -ne $definedMetadata.strongType) {
                $incompatible = $true
                break
            }

            # analyze parameter allowedValues
            if (!$allowedValuesMatch) {
                $incompatible = $true
                break
            }
        }
        else {
            # parameter deleted, this is an incompatible change
            $match = $false
            $incompatible = $true
            break
        }
    }
    
    if ($match -and !$incompatible -and ($addedParameters.psbase.Count -gt 0)) {
        $match = $false
        # added parameter without defaultValue is and incompatible change
        foreach ($addedParameterName in $addedParameters.Keys) {
            $added = $addedParameters.$addedParameterName
            if ($null -eq $added.defaultValue) {
                $incompatible = $true
                break
            }
        }
    }

    if (!$match) {
        Write-Verbose "Parameters definition mismatch detected, incompatible: $incompatible"
    }

    return $match, $incompatible
}

function Confirm-AllowedValuesMatch {
    [CmdletBinding()]
    param(
        $ExistingAllowedValues,
        $DefinedAllowedValues
    )

    if (-not (Confirm-ObjectValueEqualityDeep $ExistingAllowedValues $DefinedAllowedValues)) {
        return $false
    }

    # The deep compare ignores case; compare the string values ordinally (order-insensitive)
    $existingStrings = [System.Collections.Generic.List[string]]::new()
    $definedStrings = [System.Collections.Generic.List[string]]::new()
    foreach ($value in @($ExistingAllowedValues)) {
        if ($value -is [string]) {
            $existingStrings.Add($value)
        }
    }
    foreach ($value in @($DefinedAllowedValues)) {
        if ($value -is [string]) {
            $definedStrings.Add($value)
        }
    }
    if ($existingStrings.Count -ne $definedStrings.Count) {
        return $false
    }

    $existingStrings.Sort([System.StringComparer]::Ordinal)
    $definedStrings.Sort([System.StringComparer]::Ordinal)
    for ($i = 0; $i -lt $existingStrings.Count; $i++) {
        if (-not [string]::Equals($existingStrings[$i], $definedStrings[$i], [System.StringComparison]::Ordinal)) {
            return $false
        }
    }

    return $true
}
