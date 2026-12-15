BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/ConvertTo-HashTable.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Confirm-ObjectValueEqualityDeep.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Compare-SemanticVersion.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Get-PolicyResourceProperties.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Confirm-ParametersUsageMatches.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Confirm-PolicyDefinitionsInPolicySetMatch.ps1')

    $script:policyId = '/providers/Microsoft.Authorization/policyDefinitions/sample'
    $script:definition = @{ $script:policyId = @{ properties = @{ version = '2.4.0' } } }

    function New-PolicySetMember {
        param([string] $DefinitionVersion)
        @{
            policyDefinitionReferenceId = 'sample-member'
            policyDefinitionId = $script:policyId
            definitionVersion = $DefinitionVersion
            groupNames = @()
            parameters = @{}
        }
    }
}

Describe 'Confirm-PolicyDefinitionsInPolicySetMatch definitionVersion comparison' {
    It 'detects a changed initiative member version pin' {
        $deployed = @(New-PolicySetMember '1.*.*')
        $desired = @(New-PolicySetMember '2.*.*')

        Confirm-PolicyDefinitionsInPolicySetMatch $deployed $desired $script:definition | Should -BeFalse
    }

    It 'accepts identical initiative member version pins' {
        $deployed = @(New-PolicySetMember '2.*.*')
        $desired = @(New-PolicySetMember '2.*.*')

        Confirm-PolicyDefinitionsInPolicySetMatch $deployed $desired $script:definition | Should -BeTrue
    }

    It 'accepts identical member parameters wrapped in Azure value envelopes' {
        $deployed = @(New-PolicySetMember '2.*.*')
        $deployed[0].parameters = @{ effect = @{ value = "[parameters('effect')]" } }
        $desired = @(New-PolicySetMember '2.*.*')
        $desired[0].parameters = @{ effect = @{ value = "[parameters('effect')]" } }

        Confirm-PolicyDefinitionsInPolicySetMatch $deployed $desired $script:definition | Should -BeTrue
    }

    It 'treats a wildcard pin as matching a resolved version in that range' {
        $deployed = @(New-PolicySetMember '2.4.0')
        $desired = @(New-PolicySetMember '2.*.*')

        Confirm-PolicyDefinitionsInPolicySetMatch $deployed $desired $script:definition | Should -BeTrue
    }

    It 'detects changed member parameters independently of the version pin' {
        $deployed = @(New-PolicySetMember '2.*.*')
        $deployed[0].parameters = @{ enabled = @{ value = $true } }
        $desired = @(New-PolicySetMember '2.*.*')
        $desired[0].parameters = @{ enabled = @{ value = $false } }

        Confirm-PolicyDefinitionsInPolicySetMatch $deployed $desired $script:definition | Should -BeFalse
    }
}
