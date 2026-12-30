BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Confirm-ObjectValueEqualityDeep.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/ConvertTo-HashTable.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Confirm-ParametersUsageMatches.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Build-AssignmentParameterObject.ps1')
}

Describe 'Build-AssignmentParameterObject' {
    It 'omits values equal to defaults by default and keeps different or undefined defaults' {
        $assignmentParameters = @{
            omitted = 'Audit'
            changed = 'Deny'
            noDefault = 'value'
        }
        $definitionParameters = @{
            omitted   = @{ defaultValue = 'Audit' }
            changed   = @{ defaultValue = 'Audit' }
            noDefault = @{ type = 'String' }
        }

        $result = Build-AssignmentParameterObject `
            -AssignmentParameters $assignmentParameters `
            -ParametersInPolicyDefinition $definitionParameters

        $result.ContainsKey('omitted') | Should -BeFalse
        $result.changed | Should -Be 'Deny'
        $result.noDefault | Should -Be 'value'
    }

    It 'keeps an array value that differs from the default only in order' {
        $result = Build-AssignmentParameterObject `
            -AssignmentParameters @{ locations = @('westus', 'eastus'); zones = @('1', '2') } `
            -ParametersInPolicyDefinition @{
                locations = @{ defaultValue = @('eastus', 'westus') }
                zones     = @{ defaultValue = @('1', '2') }
            }

        $result.Keys | Should -Be @('locations')
        $result.locations | Should -Be @('westus', 'eastus')
    }

    It 'keeps values equal to scalar, array, and object defaults when enabled' {
        $assignmentParameters = @{
            effect = 'Audit'
            tags   = @('one', 'two')
            config = @{ enabled = $true; levels = @(1, 2) }
        }
        $definitionParameters = @{
            effect = @{ defaultValue = 'Audit' }
            tags   = @{ defaultValue = @('one', 'two') }
            config = @{ defaultValue = @{ enabled = $true; levels = @(1, 2) } }
        }

        $result = Build-AssignmentParameterObject `
            -AssignmentParameters $assignmentParameters `
            -ParametersInPolicyDefinition $definitionParameters `
            -KeepDefaultParameterValues

        $result.Keys.Count | Should -Be 3
        $result.effect | Should -Be 'Audit'
        (Confirm-ObjectValueEqualityDeep $result.tags @('one', 'two')) | Should -BeTrue
        (Confirm-ObjectValueEqualityDeep $result.config @{ enabled = $true; levels = @(1, 2) }) | Should -BeTrue
    }

    It 'drops assignment parameters not defined by the policy' {
        $result = Build-AssignmentParameterObject `
            -AssignmentParameters @{ effect = 'Audit'; extra = 'value' } `
            -ParametersInPolicyDefinition @{ effect = @{ defaultValue = 'Audit' } } `
            -KeepDefaultParameterValues

        $result.Keys | Should -Contain 'effect'
        $result.Keys | Should -Not -Contain 'extra'
    }

    It 'resolves a case-mismatched parameter name' {
        $assignmentParameters = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
        $assignmentParameters['EFFECT'] = 'Audit'
        $definitionParameters = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
        $definitionParameters['effect'] = @{ defaultValue = 'Deny' }

        $result = Build-AssignmentParameterObject `
            -AssignmentParameters $assignmentParameters `
            -ParametersInPolicyDefinition $definitionParameters

        $result.effect | Should -Be 'Audit'
    }

    It 'plans one change for a pinned default and settles after the value is deployed' {
        $definedParameters = @{ effect = 'Audit' }
        $deployedWithoutPin = @{}
        $deployedWithPin = @{ effect = @{ value = 'Audit' } }

        (Confirm-ParametersUsageMatches -ExistingParametersObj $deployedWithoutPin -DefinedParametersObj $definedParameters) |
            Should -BeFalse
        (Confirm-ParametersUsageMatches -ExistingParametersObj $deployedWithPin -DefinedParametersObj $definedParameters) |
            Should -BeTrue
    }
}
