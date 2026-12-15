BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Build-AssignmentIdentityChanges.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Get-PolicyResourceProperties.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Build-AssignmentPlan.ps1')

    function Build-AssignmentDefinitionNode {}
    function Confirm-ObjectValueEqualityDeep {}
    function Confirm-ParametersUsageMatches {}
    function Confirm-MetadataMatches {}
    function Write-AssignmentDetails {}
    function Write-ModernStatus {}
    function Write-ModernSection {}
}

Describe 'Build-AssignmentPlan existing location' {
    BeforeEach {
        $script:assignmentId = '/providers/Microsoft.Management/managementGroups/test/providers/Microsoft.Authorization/policyAssignments/assignment'
        $script:policyDefinitionId = '/providers/Microsoft.Management/managementGroups/test/providers/Microsoft.Authorization/policyDefinitions/policy'
        $script:definedAssignment = @{
            id                    = $script:assignmentId
            name                  = 'assignment'
            displayName           = 'Updated assignment'
            description           = 'Description'
            metadata              = @{}
            parameters            = @{}
            policyDefinitionId    = $script:policyDefinitionId
            scope                 = '/providers/Microsoft.Management/managementGroups/test'
            notScopes             = @()
            enforcementMode       = 'Default'
            nonComplianceMessages = @()
            overrides             = @()
            resourceSelectors     = @()
            identityRequired      = $false
        }
        $script:existingAssignment = @{
            id       = $script:assignmentId
            name     = 'assignment'
            identity = @{ type = 'None' }
            location = 'australiaeast'
            properties = @{
                policyDefinitionId    = $script:policyDefinitionId
                displayName           = 'Existing assignment'
                description           = 'Description'
                metadata              = @{}
                parameters            = @{}
                notScopes             = @()
                enforcementMode       = 'Default'
                nonComplianceMessages = @()
                overrides             = @()
                resourceSelectors     = @()
            }
        }

        '{}' | Set-Content -Path (Join-Path $TestDrive 'assignment.json')

        Mock Build-AssignmentDefinitionNode {
            return $false, (, @($script:definedAssignment))
        }
        Mock Confirm-ObjectValueEqualityDeep { return $true }
        Mock Confirm-ParametersUsageMatches { return $true }
        Mock Confirm-MetadataMatches { return $true, $false }
        Mock Write-AssignmentDetails
        Mock Write-ModernStatus
        Mock Write-ModernSection
    }

    It 'carries the deployed location into the update plan without replacing the assignment' {
        $assignments = @{
            new             = @{}
            update          = @{}
            replace         = @{}
            delete          = @{}
            numberUnchanged = 0
            numberOfChanges = 0
        }
        $deployedPolicyResources = @{
            policyassignments = @{ managed = @{ $script:assignmentId = $script:existingAssignment } }
            roleAssignmentsByPrincipalId = @{}
            roleDefinitions = @{}
            policydefinitions = @{ all = @{} }
            policysetdefinitions = @{ all = @{} }
        }
        $roleAssignments = @{
            added = [System.Collections.ArrayList]::new()
            updated = [System.Collections.ArrayList]::new()
            removed = [System.Collections.ArrayList]::new()
            numberOfChanges = 0
        }

        Build-AssignmentPlan `
            -AssignmentsRootFolder $TestDrive `
            -PacEnvironment @{
                desiredState = @{
                    strategy = 'full'
                    keepDfcSecurityAssignments = $false
                    keepDfcPlanAssignments = $false
                }
            } `
            -ScopeTable @{} `
            -DeployedPolicyResources $deployedPolicyResources `
            -Assignments $assignments `
            -RoleAssignments $roleAssignments `
            -AllAssignments @{} `
            -ReplaceDefinitions @{} `
            -PolicyRoleIds @{} `
            -CombinedPolicyDetails @{} `
            -DeprecatedHash @{} `
            -SuppressVersionUpdateInformation

        $assignments.update[$script:assignmentId].existingLocation | Should -Be 'australiaeast'
        $assignments.replace.ContainsKey($script:assignmentId) | Should -BeFalse
    }
}
