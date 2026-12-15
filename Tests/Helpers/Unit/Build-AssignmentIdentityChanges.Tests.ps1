BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Build-AssignmentIdentityChanges.ps1')
}

Describe 'Build-AssignmentIdentityChanges' {
    It 'ignores location differences when neither assignment has a managed identity' {
        $existing = @{
            identity = @{ type = 'None' }
            location = 'australiaeast'
        }
        $assignment = @{ identityRequired = $false }

        $result = Build-AssignmentIdentityChanges `
            -Existing $existing `
            -Assignment $assignment `
            -ReplacedAssignment $false `
            -DeployedRoleAssignmentsByPrincipalId @{}

        $result.replaced | Should -BeFalse
        $result.changedIdentityStrings | Should -BeNullOrEmpty
        $result.existingLocation | Should -Be 'australiaeast'
    }

    It 'still reports adding and removing a managed identity as a replacement' {
        $existingWithoutIdentity = @{
            identity = @{ type = 'None' }
            location = 'australiaeast'
        }
        $assignmentWithIdentity = @{
            identityRequired          = $true
            identity                  = @{ type = 'SystemAssigned' }
            managedIdentityLocation   = 'westus'
            requiredRoleAssignments   = @()
        }
        $existingWithIdentity = @{
            identity = @{ type = 'SystemAssigned'; principalId = 'principal' }
            location = 'westus'
        }
        $assignmentWithoutIdentity = @{ identityRequired = $false }

        $added = Build-AssignmentIdentityChanges `
            -Existing $existingWithoutIdentity `
            -Assignment $assignmentWithIdentity `
            -ReplacedAssignment $false `
            -DeployedRoleAssignmentsByPrincipalId @{}
        $removed = Build-AssignmentIdentityChanges `
            -Existing $existingWithIdentity `
            -Assignment $assignmentWithoutIdentity `
            -ReplacedAssignment $false `
            -DeployedRoleAssignmentsByPrincipalId @{}

        $added.replaced | Should -BeTrue
        $added.changedIdentityStrings | Should -Contain 'addedIdentity'
        $removed.replaced | Should -BeTrue
        $removed.changedIdentityStrings | Should -Contain 'removedIdentity'
    }

    It 'does not carry the existing location when another change already requires replacement' {
        $existing = @{
            identity = @{ type = 'None' }
            location = 'australiaeast'
        }

        $result = Build-AssignmentIdentityChanges `
            -Existing $existing `
            -Assignment @{ identityRequired = $false } `
            -ReplacedAssignment $true `
            -DeployedRoleAssignmentsByPrincipalId @{}

        $result.replaced | Should -BeTrue
        $result.existingLocation | Should -BeNullOrEmpty
    }

    It 'still replaces an assignment when managed identity locations differ' {
        $existing = @{
            identity = @{ type = 'SystemAssigned'; principalId = 'principal' }
            location = 'australiaeast'
        }
        $assignment = @{
            identityRequired        = $true
            identity                = @{ type = 'SystemAssigned' }
            managedIdentityLocation = 'westus'
            requiredRoleAssignments = @()
        }

        $result = Build-AssignmentIdentityChanges `
            -Existing $existing `
            -Assignment $assignment `
            -ReplacedAssignment $false `
            -DeployedRoleAssignmentsByPrincipalId @{}

        $result.replaced | Should -BeTrue
        $result.changedIdentityStrings | Should -Contain 'identityLocation australiaeast->westus'
    }
}
