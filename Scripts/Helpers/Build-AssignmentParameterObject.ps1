function Build-AssignmentParameterObject {
    # Recursive Function
    param(
        [hashtable] $AssignmentParameters,
        [hashtable] $ParametersInPolicyDefinition,
        [switch] $KeepDefaultParameterValues
    )

    $parameterObject = @{}
    if ($ParametersInPolicyDefinition -and $AssignmentParameters -and $ParametersInPolicyDefinition.psbase.Count -gt 0 -and $AssignmentParameters.psbase.Count -gt 0) {
        foreach ($parameterName in $ParametersInPolicyDefinition.Keys) {
            if ($AssignmentParameters.Keys -contains $parameterName) {
                $assignmentParameterValue = $AssignmentParameters.$parameterName
                if ($null -eq $assignmentParameterValue) {
                    # Incorrect case last chance to match
                    $assignmentParameterValue = $AssignmentParameters.Keys | Where-Object { $_ -eq $parameterName } | ForEach-Object { $AssignmentParameters.$_ }
                }
                $parameterDefinition = $ParametersInPolicyDefinition.$parameterName
                $defaultValue = $parameterDefinition.defaultValue
                if ($KeepDefaultParameterValues -or $null -eq $defaultValue -or (-not (Confirm-ObjectValueEqualityDeep $defaultValue $assignmentParameterValue -OrderSensitiveArrays))) {
                    # Keep explicit values when enabled, when no default is defined, or when the value differs from the default.
                    $parameterObject[$parameterName] = $assignmentParameterValue
                }
            }
        }
    }
    return $parameterObject
}
