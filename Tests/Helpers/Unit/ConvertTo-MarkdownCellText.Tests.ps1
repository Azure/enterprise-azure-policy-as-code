BeforeAll {
    $helpers = Join-Path $PSScriptRoot '..\..\..\Scripts\Helpers'
    . (Join-Path $helpers 'ConvertTo-MarkdownCellText.ps1')
    . (Join-Path $helpers 'Out-DocumentationForPolicyAssignments.ps1')
    . (Join-Path $helpers 'Out-DocumentationForPolicySets.ps1')
    . (Join-Path $helpers 'Convert-EffectToMarkdownString.ps1')
    . (Join-Path $helpers 'Convert-AllowedEffectsToCsvString.ps1')
    . (Join-Path $helpers 'Convert-EffectToCsvString.ps1')
    . (Join-Path $helpers 'Convert-ParametersToString.ps1')
    . (Join-Path $helpers 'Write-ModernOutput.ps1')

    # Text as it comes back from Azure: a multi-line description with a placeholder in angle brackets and a "|"
    $script:description = "Requires the CostCentre tag in the format <team>-<number>.`r`nAllowed environments: Prod | NonProd"
    $script:escaped = 'Requires the CostCentre tag in the format &lt;team&gt;-&lt;number&gt;. Allowed environments: Prod \| NonProd'
}

Describe 'ConvertTo-MarkdownCellText' {
    It 'escapes table and HTML characters and joins lines' {
        ConvertTo-MarkdownCellText $script:description | Should -BeExactly $script:escaped
    }

    It 'joins LF line endings' {
        ConvertTo-MarkdownCellText "First line`nSecond line" | Should -BeExactly 'First line Second line'
    }

    It 'returns an empty string for a missing description' {
        ConvertTo-MarkdownCellText $null | Should -BeExactly ''
    }
}

Describe 'Policy documentation escaping' {
    BeforeEach {
        Mock Write-ModernSection {}
        Mock Write-ModernStatus {}
        $outputPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    }

    It 'escapes the assignment description and the policy description in the effects table' {
        $assignmentId = '/providers/Microsoft.Management/managementGroups/landing-zones/providers/Microsoft.Authorization/policyAssignments/cost-centre'
        $policyId = '/providers/Microsoft.Management/managementGroups/landing-zones/providers/Microsoft.Authorization/policyDefinitions/cost-centre-tag'
        $flatPolicyList = @{
            $policyId = @{
                name                   = 'cost-centre-tag'
                displayName            = 'Require a CostCentre tag'
                description            = $script:description
                policyType             = 'Custom'
                category               = 'Tags'
                referencePath          = ''
                isEffectParameterized  = $false
                ordinal                = 1
                effectValue            = 'Deny'
                effectDefault          = 'Deny'
                effectAllowedValues    = @{ Deny = 'Deny' }
                effectAllowedOverrides = @()
                parameters             = @{}
                groupNamesList         = @()
                policySetList          = @{}
                policySetEffectStrings = @()
            }
        }
        Out-DocumentationForPolicyAssignments `
            -OutputPath $outputPath `
            -OutputPathServices (Join-Path $outputPath 'services') `
            -DocumentationSpecification ([pscustomobject]@{ fileNameStem = 'assignments'; title = 'Assignments'; environmentCategories = @('prod') }) `
            -AssignmentsByEnvironment @{
                prod = @{
                    pacEnvironmentSelector = 'tenant'
                    scopes                 = @('Management Group: Landing Zones')
                    itemList               = @(@{ shortName = 'cost-centre'; itemId = $assignmentId; assignmentId = $assignmentId; policyDefinitionId = $policyId; policySetId = 'N/A' })
                    assignmentsDetails     = @{
                        $assignmentId = @{
                            assignmentId       = $assignmentId
                            assignment         = @{ name = 'cost-centre'; properties = @{ displayName = 'Require a CostCentre tag' } }
                            policyDefinitionId = $policyId
                            displayName        = 'Require a CostCentre tag'
                            policyType         = 'Custom'
                            category           = 'Tags'
                            description        = $script:description
                        }
                    }
                    flatPolicyList         = $flatPolicyList
                }
            } `
            -PacEnvironments @{ tenant = @{} }

        $lines = Get-Content -LiteralPath (Join-Path $outputPath 'assignments.md')
        $lines | Should -Contain "| Description | $script:escaped |"
        $effectRow = @($lines | Where-Object { $_ -like '| Tags | **Require a CostCentre tag**<br/>*' })
        $effectRow.Count | Should -Be 1
        $effectRow[0] | Should -BeLike '*<br/>Requires the CostCentre tag in the format &lt;team&gt;-&lt;number&gt;.*Allowed environments: Prod \| NonProd | `*`*Deny`*`* |'
    }

    It 'escapes the Policy Set description in the Policy Set list' {
        $policySetId = '/providers/Microsoft.Management/managementGroups/landing-zones/providers/Microsoft.Authorization/policySetDefinitions/tagging'
        $null = New-Item -Path $outputPath -ItemType Directory
        Out-DocumentationForPolicySets `
            -OutputPath $outputPath `
            -DocumentationSpecification ([pscustomobject]@{ fileNameStem = 'policy-sets'; title = 'Policy Sets'; environmentColumnsInCsv = @() }) `
            -ItemList @(@{ shortName = 'tagging'; itemId = $policySetId; policySetId = $policySetId }) `
            -PolicySetDetails @{ $policySetId = @{ displayName = 'Tagging'; description = $script:description; policyType = 'Custom'; category = 'Tags' } } `
            -FlatPolicyList @{}

        Get-Content -LiteralPath (Join-Path $outputPath 'policy-sets.md') | Should -Contain $script:escaped
    }
}
