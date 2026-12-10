BeforeAll {
    $helpers = Join-Path $PSScriptRoot '../../../Scripts/Helpers'
    . (Join-Path $helpers 'Search-AzGraphAllItems.ps1')
    . (Join-Path $helpers 'Build-ScopeTableForDeploymentRootScope.ps1')
    . (Join-Path $helpers 'Get-AzPolicyAssignments.ps1')
    . (Join-Path $helpers 'Get-AzPolicyEnrollments.ps1')
    . (Join-Path $helpers 'Get-AzPolicyExemptions.ps1')
    . (Join-Path $helpers 'Get-AzPolicyOrSetDefinitions.ps1')
    . (Join-Path $helpers 'Find-AzNonCompliantResources.ps1')

    function Write-ModernSection { param($Title, $Color, $Indent) }
    function Write-ModernStatus { param($Message, $Status, $Indent) }
    function Get-AzManagementGroupRestMethod { param($GroupId, [switch] $Expand, [switch] $Recurse) }
    function Build-ScopeTableForManagementGroup {
        param($ManagementGroup, $ResourceGroupsBySubscriptionId, $PacEnvironment, $ScopeTable)
    }

    $script:pacEnvironment = @{
        cloud               = 'AzureCloud'
        tenantId            = '00000000-0000-0000-0000-000000000000'
        pacOwnerId          = 'test-owner'
        pacSelector         = 'test'
        deploymentRootScope = '/providers/Microsoft.Management/managementGroups/test-root'
        desiredState        = @{}
    }
    $scopeTable = @{ root = @{ excludedScopesTable = @{} } }
    $script:deployedArgs = @{
        DeployedPolicyResources = @{
            policyassignments            = @{ managed = @{}; counters = @{} }
            policyenrollments            = @{ managed = @{}; counters = @{} }
            policyexemptions             = @{ managed = @{}; counters = @{ managedBy = @{} } }
            roleAssignmentsByPrincipalId = @{}
        }
        PacEnvironment          = $script:pacEnvironment
        ScopeTable              = $scopeTable
    }
    $script:definitionArgs = @{
        PolicyResourcesTable = @{}
        PacEnvironment       = $script:pacEnvironment
        ScopeTable           = $scopeTable
    }
}

# Resource Graph only pages consistently when the query is sorted. Unsorted pages can overlap, which
# returns a row twice (and drops another), and the readers then fail on a duplicate dictionary key.
Describe 'Resource Graph queries that page through policy resources' {
    BeforeEach {
        $script:queries = [System.Collections.ArrayList]::new()
        Mock Search-AzGraphAllItems {
            $null = $script:queries.Add($Query)
            Write-Output ([System.Collections.ArrayList]::new()) -NoEnumerate
        }
    }

    It 'sorts the <Name> query by id' -TestCases @(
        @{
            Name    = 'resource group'
            Read    = {
                Mock Build-ScopeTableForManagementGroup { @{ id = $PacEnvironment.deploymentRootScope } }
                Build-ScopeTableForDeploymentRootScope -PacEnvironment $script:pacEnvironment
            }
            Queries = 1
        }
        @{
            Name    = 'policy assignment and role'
            Read    = { Get-AzPolicyAssignments @script:deployedArgs }
            Queries = 3
        }
        @{
            Name    = 'policy enrollment'
            Read    = { Get-AzPolicyEnrollments @script:deployedArgs }
            Queries = 1
        }
        @{
            Name    = 'policy exemption'
            Read    = { Get-AzPolicyExemptions @script:deployedArgs }
            Queries = 1
        }
        @{
            Name    = 'policy definition'
            Read    = { Get-AzPolicyOrSetDefinitions -DefinitionType policyDefinitions @script:definitionArgs }
            Queries = 1
        }
        @{
            Name    = 'policy set definition'
            Read    = { Get-AzPolicyOrSetDefinitions -DefinitionType policySetDefinitions @script:definitionArgs }
            Queries = 1
        }
        @{
            Name    = 'non-compliant policy state'
            Read    = { Find-AzNonCompliantResources -PacEnvironment $script:pacEnvironment }
            Queries = 1
        }
        @{
            Name    = 'remediation policy state'
            Read    = { Find-AzNonCompliantResources -RemediationOnly -PacEnvironment $script:pacEnvironment }
            Queries = 1
        }
        @{
            Name    = 'remediation policy state in Default enforcement'
            Read    = {
                $splat = @{ RemediationOnly = $true; OnlyDefaultEnforcementMode = 'Default' }
                Find-AzNonCompliantResources @splat -PacEnvironment $script:pacEnvironment
            }
            Queries = 1
        }
    ) {
        param($Name, $Read, $Queries)

        $null = & $Read

        $script:queries.Count | Should -Be $Queries
        foreach ($query in $script:queries) {
            $query | Should -Match '\| order by id asc$'
        }
    }
}
