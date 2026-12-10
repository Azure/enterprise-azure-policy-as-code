BeforeAll {
    $helpers = Join-Path $PSScriptRoot '..\..\..\Scripts\Helpers'
    . (Join-Path $helpers 'Out-DocumentationForPolicyAssignments.ps1')
    . (Join-Path $helpers 'ConvertTo-MarkdownCellText.ps1')
    . (Join-Path $helpers 'Write-ModernOutput.ps1')

    function Get-AssignmentTables {
        param ([hashtable[]] $Assignments)

        $itemList = @()
        $assignmentsDetails = @{}
        foreach ($assignment in $Assignments) {
            $itemList += @{ shortName = $assignment.name; itemId = $assignment.id; assignmentId = $assignment.id; policySetId = $assignment.properties.policyDefinitionId }
            $assignmentsDetails[$assignment.id] = @{
                assignmentId = $assignment.id
                assignment   = $assignment
                policySetId  = $assignment.properties.policyDefinitionId
                displayName  = 'Microsoft cloud security benchmark'
                policyType   = 'BuiltIn'
                category     = 'Security Center'
                description  = 'The Microsoft cloud security benchmark initiative'
            }
        }
        $outputPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Out-DocumentationForPolicyAssignments `
            -OutputPath $outputPath `
            -OutputPathServices (Join-Path $outputPath 'services') `
            -DocumentationSpecification ([pscustomobject]@{ fileNameStem = 'assignments'; title = 'Assignments'; environmentCategories = @('prod') }) `
            -AssignmentsByEnvironment @{
                prod = @{
                    pacEnvironmentSelector = 'tenant'
                    scopes                 = @('Management Group: Landing Zones')
                    itemList               = $itemList
                    assignmentsDetails     = $assignmentsDetails
                    flatPolicyList         = @{}
                }
            } `
            -PacEnvironments @{ tenant = @{} }
        Get-Content -LiteralPath (Join-Path $outputPath 'assignments.md') -Raw
    }

    function New-Assignment {
        param ([string] $Name, [string] $EnforcementMode)
        $properties = @{
            displayName        = $Name
            policyDefinitionId = '/providers/Microsoft.Authorization/policySetDefinitions/1f3afdf9-d0c9-4c3d-847f-89da613e70a8'
        }
        if ($EnforcementMode) {
            $properties.enforcementMode = $EnforcementMode
        }
        @{
            id         = "/providers/Microsoft.Management/managementGroups/landing-zones/providers/Microsoft.Authorization/policyAssignments/$Name"
            name       = $Name
            properties = $properties
        }
    }
}

Describe 'Out-DocumentationForPolicyAssignments enforcement mode' {
    BeforeEach {
        Mock Write-ModernSection {}
        Mock Write-ModernStatus {}
    }

    It 'shows DoNotEnforce after the assignment id' {
        $assignment = New-Assignment -Name 'mcsb' -EnforcementMode 'DoNotEnforce'

        $markdown = Get-AssignmentTables -Assignments @($assignment)

        $markdown | Should -Match ([regex]::Escape("| Assignment Id | $($assignment.id) |") + '\r?\n' + [regex]::Escape('| Enforcement mode | DoNotEnforce |'))
    }

    It 'shows Default when the assignment does not set enforcementMode' {
        $markdown = Get-AssignmentTables -Assignments @(New-Assignment -Name 'mcsb')

        $markdown | Should -Match ([regex]::Escape('| Enforcement mode | Default |'))
    }
}
