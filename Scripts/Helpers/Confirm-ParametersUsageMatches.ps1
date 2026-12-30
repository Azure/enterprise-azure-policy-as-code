function Confirm-ParametersUsageMatches {
    [CmdletBinding()]
    param(
        $ExistingParametersObj,
        $DefinedParametersObj,
        [switch] $CompareValueEntryForExistingParametersObj,
        [switch] $CompareValueEntryForDefinedParametersObj
    )

    $existingParameters = ConvertTo-HashTable $ExistingParametersObj
    $definedParameters = ConvertTo-HashTable $DefinedParametersObj

    $allKeys = $existingParameters.Keys + $definedParameters.Keys
    if ($existingParameters.psbase.Count -ne $definedParameters.psbase.Count) {
        # parameter count changed
        return $false
    }
    $uniqueKeys = $allKeys | Sort-Object -Unique
    if ($existingParameters.psbase.Count -ne $uniqueKeys.Count -or $definedParameters.psbase.Count -ne $uniqueKeys.Count) {
        # parameter names do not match
        return $false
    }
    foreach ($existingParameterName in $existingParameters.Keys) {
        $existingParameter = $existingParameters.$existingParameterName
        $definedParameter = $definedParameters.$existingParameterName
        if ($null -eq $definedParameter) {
            $definedParameterNameArray = $definedParameters.Keys -eq $existingParameterName
            if ($definedParameterNameArray.Count -eq 0) {
                # No matching parameter name found (case insensitive)
                return $false
            }
            $definedParameterName = $definedParameterNameArray[0]
            $definedParameter = $definedParameters.$definedParameterName
        }

        $existingHasValueEntry = $false
        if ($existingParameter -is [System.Collections.IDictionary]) {
            $existingHasValueEntry = $existingParameter.Contains("value")
        }
        elseif ($null -ne $existingParameter.PSObject.Properties["value"]) {
            $existingHasValueEntry = $true
        }
        if ($CompareValueEntryForExistingParametersObj -and $existingHasValueEntry) {
            $existingParameterValue = $existingParameter.value
        }
        else {
            $existingParameterValue = $existingParameter
        }

        $definedParameterValue = $definedParameter
        $definedHasValueEntry = $false
        if ($definedParameterValue -is [System.Collections.IDictionary]) {
            $definedHasValueEntry = $definedParameterValue.Contains("value")
        }
        elseif ($null -ne $definedParameterValue.PSObject.Properties["value"]) {
            $definedHasValueEntry = $true
        }
        $compareDefinedValueEntry = $CompareValueEntryForDefinedParametersObj `
            -and $definedHasValueEntry `
            -and ((-not($uniqueKeys -contains "maintenanceConfigurationResourceId")) -or (-not($uniqueKeys -contains "AzurePatchRingmaintenanceConfigurationResourceId")))
        if ($compareDefinedValueEntry) {
            $definedParameterValue = $definedParameter.value
        }
        
        # array order matters in parameter values, a policy rule can index into them
        if (!(Confirm-ObjectValueEqualityDeep $existingParameterValue $definedParameterValue -OrderSensitiveArrays)) {
            return $false
        }
    }
    return $true
}
