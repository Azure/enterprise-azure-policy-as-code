BeforeAll {
    foreach ($helper in @(
            'Confirm-ValidPolicyResourceName.ps1'
            'Confirm-ObjectValueEqualityDeep.ps1'
            'Get-DeepCloneAsOrderedHashtable.ps1'
            'Add-SelectedPacArray.ps1'
            'Build-AssignmentParameterObject.ps1'
            'Build-AssignmentDefinitionAtLeaf.ps1'
            'Build-AssignmentDefinitionNode.ps1'
        )) {
        . (Join-Path $PSScriptRoot "../../../Scripts/Helpers/$helper")
    }

    $script:testPolicyId = '/providers/Microsoft.Authorization/policyDefinitions/test-policy'
    $script:testScope = '/providers/Microsoft.Management/managementGroups/test-parent'
    $script:testChildScope = '/providers/Microsoft.Management/managementGroups/test-child'
    $script:testOutsideScope = '/providers/Microsoft.Management/managementGroups/test-outside'
    $script:testSubscription = '/subscriptions/test-subscription'
    $script:testGlobalNotScope = '/subscriptions/test-global'

    function New-TestScopeChildren {
        @{
            $script:testChildScope = @{
                id          = $script:testChildScope
                type        = 'Microsoft.Management/managementGroups'
                displayName = 'test-child'
            }
            $script:testSubscription = @{
                id          = $script:testSubscription
                type        = '/subscriptions'
                displayName = 'team-a'
            }
        }
    }

    function Invoke-TestAssignmentDefinitionNode {
        param (
            [string[]] $NotScopes,
            [bool] $KeepDeclaredNotScopes = $false
        )

        $pacEnvironment = @{
            pacSelector             = 'test'
            pacOwnerId              = 'test-owner'
            policyDefinitionsScopes = @('/providers/Microsoft.Management/managementGroups/test-parent', '')
        }
        if ($KeepDeclaredNotScopes) {
            $pacEnvironment.keepDeclaredNotScopes = $true
        }

        $assignmentDefinition = @{
            nodeName            = '/root'
            assignment          = @{ name = 'test-assignment'; displayName = 'Test assignment'; description = '' }
            definitionEntryList = @(
                @{
                    policyDefinitionId = $script:testPolicyId
                    isPolicySet        = $false
                    assignment         = @{ append = $false; name = ''; displayName = ''; description = '' }
                }
            )
            scopeCollection     = $null
            notScopesList       = [System.Collections.ArrayList]::new()
            metadata            = @{}
            parameters          = @{}
            enforcementMode     = 'Default'
        }

        $scopeDetails = @{
            childrenTable = New-TestScopeChildren
            notScopesList = [System.Collections.ArrayList]::new()
            notScopesTable = @{}
            isExcluded = $false
        }
        $scopeDetails.notScopesList.Add($script:testGlobalNotScope) | Out-Null
        $scopeTable = @{ $script:testScope = $scopeDetails }

        $definitionNode = @{
            nodeName = 'assignment'
            scope    = @{ test = @($script:testScope) }
            notScopes = @{ test = $NotScopes }
        }
        $combinedPolicyDetails = @{
            policies   = @{
                $script:testPolicyId = @{
                    name       = 'test-policy'
                    parameters = @{}
                }
            }
            policySets = @{}
        }

        Build-AssignmentDefinitionNode `
            -PacEnvironment $pacEnvironment `
            -ScopeTable $scopeTable `
            -ParameterFilesCsv @{} `
            -AssignmentFilePath '' `
            -DefinitionNode $definitionNode `
            -AssignmentDefinition $assignmentDefinition `
            -CombinedPolicyDetails $combinedPolicyDetails `
            -PolicyRoleIds @{} `
            -RoleDefinitions @{} `
            -DeprecatedHash @{}
    }
}

Describe 'Build-AssignmentDefinitionNode notScopes' {
    It 'keeps a declared notScope in the discovered scope tree' {
        Mock Write-Warning {}

        $hasErrors, $assignments = Invoke-TestAssignmentDefinitionNode -NotScopes @($script:testChildScope)

        $hasErrors | Should -BeFalse
        $assignments[0].notScopes | Should -Contain $script:testChildScope
        $assignments[0].notScopes | Should -Contain $script:testGlobalNotScope
        Should -Invoke Write-Warning -Times 0 -Exactly
    }

    It 'warns and omits a literal notScope outside the discovered scope tree by default' {
        Mock Write-Warning {}

        $hasErrors, $assignments = Invoke-TestAssignmentDefinitionNode -NotScopes @($script:testOutsideScope)

        $hasErrors | Should -BeFalse
        $assignments[0].notScopes | Should -Not -Contain $script:testOutsideScope
        $assignments[0].notScopes | Should -Contain $script:testGlobalNotScope
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like "*test-assignment*" -and
            $Message -like "*$script:testScope*" -and
            $Message -like "*$script:testOutsideScope*"
        }
    }

    It 'keeps a literal notScope outside the discovered scope tree when enabled' {
        Mock Write-Warning {}

        $hasErrors, $assignments = Invoke-TestAssignmentDefinitionNode `
            -NotScopes @($script:testOutsideScope) `
            -KeepDeclaredNotScopes $true

        $hasErrors | Should -BeFalse
        $assignments[0].notScopes | Should -Contain $script:testOutsideScope
        Should -Invoke Write-Warning -Times 0 -Exactly
    }

    It 'continues expanding wildcard and subscriptionsPattern entries with or without the setting' {
        Mock Write-Warning {}

        $wildcard = '/providers/Microsoft.Management/managementGroups/test-*'
        $subscriptionPattern = '/subscriptions/subscriptionsPattern/team-*'

        foreach ($keepDeclaredNotScopes in @($false, $true)) {
            $hasErrors, $assignments = Invoke-TestAssignmentDefinitionNode `
                -NotScopes @($wildcard, $subscriptionPattern) `
                -KeepDeclaredNotScopes $keepDeclaredNotScopes

            $hasErrors | Should -BeFalse
            $assignments[0].notScopes | Should -Contain $script:testChildScope
            $assignments[0].notScopes | Should -Contain $script:testSubscription
            $assignments[0].notScopes | Should -Contain $script:testGlobalNotScope
        }
        Should -Invoke Write-Warning -Times 0 -Exactly
    }
}
