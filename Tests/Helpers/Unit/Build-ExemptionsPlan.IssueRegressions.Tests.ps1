BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Add-HelperScripts.ps1')

    function Invoke-TestExemptionPlan {
        param(
            [hashtable] $Exemption,
            [hashtable] $DeployedExemptions = @{},
            [switch] $DetailedOutput
        )

        $file = Join-Path $TestDrive 'exemptions.json'
        @{ exemptions = @($Exemption) } | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $file
        $plan = @{
            new = @{}
            update = @{}
            replace = @{}
            delete = @{}
            numberOfChanges = 0
            numberUnchanged = 0
            numberOfOrphans = 0
            numberOfExpired = 0
        }

        Build-ExemptionsPlan `
            -ExemptionsRootFolder $TestDrive `
            -PacEnvironment $script:pacEnvironment `
            -ScopeTable $script:scopeTable `
            -AllDefinitions @{ policydefinitions = @{}; policysetdefinitions = @{} } `
            -AllAssignments $script:assignments `
            -CombinedPolicyDetails $script:combinedPolicyDetails `
            -Assignments @{ replace = @{} } `
            -DeployedExemptions @{ managed = $DeployedExemptions } `
            -Exemptions $plan `
            -FailOnExemptionError $true `
            -DetailedOutput:$DetailedOutput

        $plan
    }
}

Describe 'Build-ExemptionsPlan issue regressions' {
    BeforeEach {
        $script:scope = '/providers/Microsoft.Management/managementGroups/epac-test'
        $script:policyId = '/providers/Microsoft.Authorization/policyDefinitions/sample-policy'
        $script:policySetId = "$script:scope/providers/Microsoft.Authorization/policySetDefinitions/sample-set"
        $script:assignmentId = "$script:scope/providers/Microsoft.Authorization/policyAssignments/sample-assignment"
        $script:scopeTable = @{
            $script:scope = @{
                id = $script:scope
                isExcluded = $false
                parentTable = @{}
                childrenTable = @{}
                notScopesList = @()
                notScopesTable = @{}
            }
        }
        $script:pacEnvironment = @{
            pacOwnerId = 'epac-test'
            pacSelector = 'test'
            deployedBy = 'Pester'
            deploymentRootScope = $script:scope
            policyDefinitionsScopes = @($script:scope, '')
            desiredState = @{ strategy = 'ownedOnly' }
        }
        $script:assignments = @{
            $script:assignmentId = @{
                id = $script:assignmentId
                name = 'sample-assignment'
                scope = $script:scope
                properties = @{
                    displayName = 'Sample assignment'
                    policyDefinitionId = $script:policySetId
                    notScopes = @()
                }
            }
        }
        $script:combinedPolicyDetails = @{
            policySets = @{
                $script:policySetId = @{
                    policyDefinitions = @(
                        @{
                            id = $script:policyId
                            policyDefinitionReferenceId = 'sample-member'
                        }
                    )
                }
            }
        }
        $script:expirationDiff = $null

        Mock Write-ModernSection {}
        Mock Write-ModernStatus {}
        Mock Write-ColoredOutput {}
        Mock Write-SimplePropertyDiff {
            if ($PropertyName -eq 'Expiration Date') {
                $script:expirationDiff = $NewValue
            }
        }
    }

    It 'resolves a full built-in policy ID to its initiative member reference ID' {
        $exemption = @{
            name = 'sample-exemption'
            displayName = 'Sample exemption'
            exemptionCategory = 'Waiver'
            scope = $script:scope
            policyAssignmentId = $script:assignmentId
            policyDefinitionReferenceIds = @($script:policyId)
        }

        $plan = Invoke-TestExemptionPlan $exemption

        $plan.new.Count | Should -Be 1
        $plan.new.Values[0].policyDefinitionReferenceIds | Should -Be @('sample-member')
    }

    It 'accepts a member reference ID and rejects an ID outside the initiative' {
        $exemption = @{
            name = 'sample-exemption'
            displayName = 'Sample exemption'
            exemptionCategory = 'Waiver'
            scope = $script:scope
            policyAssignmentId = $script:assignmentId
            policyDefinitionReferenceIds = @('sample-member')
        }

        (Invoke-TestExemptionPlan $exemption).new.Count | Should -Be 1
        $exemption.policyDefinitionReferenceIds = @('not-a-member')
        { Invoke-TestExemptionPlan $exemption } | Should -Throw '*There were errors in 1 file(s).*'
    }

    It 'shows the new expiry in detailed output and preserves it in the update plan' {
        $exemption = @{
            name = 'sample-exemption'
            displayName = 'Sample exemption'
            exemptionCategory = 'Waiver'
            expiresOn = '2098-12-31T23:59:59Z'
            scope = $script:scope
            policyAssignmentId = $script:assignmentId
        }
        $initialPlan = Invoke-TestExemptionPlan $exemption
        $deployed = $initialPlan.new.Clone()
        $exemptionId = "$script:scope/providers/Microsoft.Authorization/policyExemptions/$($exemption.name)"
        $deployed[$exemptionId].pacOwner = 'thisPaC'
        $exemption.expiresOn = '2099-12-31T23:59:59Z'

        $plan = Invoke-TestExemptionPlan $exemption $deployed -DetailedOutput

        $plan.update.Count | Should -Be 1
        $plan.update.Values[0].expiresOn | Should -Be (([datetimeoffset] '2099-12-31T23:59:59Z').UtcDateTime)
        $script:expirationDiff | Should -Be (([datetimeoffset] '2099-12-31T23:59:59Z').UtcDateTime)
    }
}
