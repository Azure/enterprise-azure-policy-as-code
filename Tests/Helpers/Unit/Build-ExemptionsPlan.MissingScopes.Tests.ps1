BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Add-HelperScripts.ps1')

    $script:rootScope = '/providers/Microsoft.Management/managementGroups/mg-root'
    $script:subscriptionId = '00000000-0000-0000-0000-000000000001'
    $script:subscriptionScope = "/subscriptions/$script:subscriptionId"
    $script:rgScope = "$script:subscriptionScope/resourceGroups/rg-app"
    $script:resourceScope = "$script:rgScope/providers/Microsoft.Storage/storageAccounts/stapp01"
    $script:assignmentId = "$script:rootScope/providers/Microsoft.Authorization/policyAssignments/st-deny"
    $script:exemptionId = "$script:resourceScope/providers/Microsoft.Authorization/policyExemptions/st-deny-exemption"

    function Invoke-ExemptionsPlan {
        param (
            [object[]] $ExemptionRows,
            [bool] $FailOnExemptionError = $false,
            [bool] $AllowMissingExemptionScopes = $false,
            [hashtable] $ScopeTable = (New-ScopeTable),
            [hashtable] $DeployedManagedExemptions = @{}
        )
        $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $null = New-Item -ItemType Directory -Path $folder
        @{ exemptions = $ExemptionRows } | ConvertTo-Json -Depth 10 | Set-Content -Path (Join-Path $folder 'exemptions.jsonc')

        $exemptions = @{
            new             = @{}
            update          = @{}
            replace         = @{}
            delete          = @{}
            numberOfOrphans = 0
            numberOfExpired = 0
            numberOfChanges = 0
            numberUnchanged = 0
        }
        $assignment = @{
            id         = $script:assignmentId
            name       = 'st-deny'
            scope      = $script:rootScope
            properties = @{
                displayName        = 'Storage deny'
                policyDefinitionId = '/providers/Microsoft.Authorization/policyDefinitions/00000000-0000-0000-0000-0000000000aa'
                notScopes          = @()
            }
        }
        $pacEnvironment = @{
            pacSelector             = 'tenant'
            pacOwnerId              = 'pac-owner'
            deployedBy              = 'epac/pac-owner/tenant'
            deploymentRootScope     = $script:rootScope
            policyDefinitionsScopes = @($script:rootScope, '')
            desiredState            = @{ strategy = 'full' }
        }
        Build-ExemptionsPlan `
            -ExemptionsRootFolder $folder `
            -ExemptionsAreNotManagedMessage '' `
            -PacEnvironment $pacEnvironment `
            -ScopeTable $ScopeTable `
            -AllDefinitions @{ policydefinitions = @{}; policysetdefinitions = @{} } `
            -AllAssignments @{ $script:assignmentId = $assignment } `
            -CombinedPolicyDetails @{ policies = @{}; policySets = @{} } `
            -Assignments @{ replace = @{} } `
            -DeployedExemptions @{ managed = $DeployedManagedExemptions } `
            -Exemptions $exemptions `
            -FailOnExemptionError $FailOnExemptionError `
            -AllowMissingExemptionScopes $AllowMissingExemptionScopes `
            -WarningAction SilentlyContinue `
            -InformationAction SilentlyContinue 6>$null 2>$null
        $exemptions
    }

    function New-ScopeTable {
        param ([switch] $WithoutResourceGroup)
        $table = @{
            root                     = @{ childrenTable = @{} }
            $script:rootScope         = @{ isExcluded = $false; parentTable = @{} }
            $script:subscriptionScope = @{ isExcluded = $false; parentTable = @{ $script:rootScope = $true } }
        }
        if (-not $WithoutResourceGroup) {
            $table[$script:rgScope] = @{ isExcluded = $false; parentTable = @{ $script:rootScope = $true; $script:subscriptionScope = $true } }
        }
        $table
    }

    function New-ExemptionRow {
        param ([string] $PolicyAssignmentId = $script:assignmentId, [string] $Scope = $script:resourceScope)
        @{
            name               = 'st-deny-exemption'
            displayName        = 'Storage deny exemption'
            exemptionCategory  = 'Waiver'
            scopes             = @($Scope)
            policyAssignmentId = $PolicyAssignmentId
        }
    }

    function New-DeployedExemption {
        @{
            $script:exemptionId = @{
                id                 = $script:exemptionId
                name               = 'st-deny-exemption'
                displayName        = 'Storage deny exemption - stapp01'
                exemptionCategory  = 'Waiver'
                scope              = $script:resourceScope
                policyAssignmentId = $script:assignmentId
                metadata           = @{ pacOwnerId = 'pac-owner' }
                pacOwner           = 'thisPaC'
                status             = 'owned'
            }
        }
    }
}

Describe 'Build-ExemptionsPlan with resources that do not exist' {
    BeforeEach {
        # The subscription's resource list does not contain the exempted storage account.
        Mock Get-AzResourceListRestMethod { , @() }
    }

    It 'keeps the deployed exemption and plans no create when FailOnExemptionError is off' {
        $plan = Invoke-ExemptionsPlan -ExemptionRows @(New-ExemptionRow) -DeployedManagedExemptions (New-DeployedExemption)

        $plan.delete.Keys | Should -Not -Contain $script:exemptionId
        $plan.new.Count | Should -Be 0
        $plan.numberOfOrphans | Should -Be 1
    }

    It 'fails the plan when FailOnExemptionError is on' {
        { Invoke-ExemptionsPlan -ExemptionRows @(New-ExemptionRow) -FailOnExemptionError $true } |
            Should -Throw '*errors in 1 file*'
    }

    It 'skips the row and keeps the deployed exemption when FailOnExemptionError and AllowMissingExemptionScopes are on' {
        $plan = Invoke-ExemptionsPlan -ExemptionRows @(New-ExemptionRow) -FailOnExemptionError $true -AllowMissingExemptionScopes $true -DeployedManagedExemptions (New-DeployedExemption)

        $plan.new.Count | Should -Be 0
        $plan.delete.Keys | Should -Not -Contain $script:exemptionId
        $plan.numberOfOrphans | Should -Be 1
    }

    It 'skips the row when the resource group is gone too' {
        $plan = Invoke-ExemptionsPlan -ExemptionRows @(New-ExemptionRow) -FailOnExemptionError $true -AllowMissingExemptionScopes $true -ScopeTable (New-ScopeTable -WithoutResourceGroup)

        $plan.new.Count | Should -Be 0
    }

    It 'still fails on a resource group scope outside the scope tree without AllowMissingExemptionScopes' {
        { Invoke-ExemptionsPlan -ExemptionRows @(New-ExemptionRow -Scope $script:rgScope) -FailOnExemptionError $true -ScopeTable (New-ScopeTable -WithoutResourceGroup) } |
            Should -Throw '*errors in 1 file*'
    }
}

Describe 'Build-ExemptionsPlan with an assignment that does not exist' {
    BeforeEach {
        Mock Get-AzResourceListRestMethod { , @(@{ id = $script:resourceScope }) }
        $script:renamedAssignmentId = "$script:rootScope/providers/Microsoft.Authorization/policyAssignments/st-deny-renamed"
    }

    It 'plans the deployed exemption for deletion when FailOnExemptionError is off' {
        $plan = Invoke-ExemptionsPlan -ExemptionRows @(New-ExemptionRow -PolicyAssignmentId $script:renamedAssignmentId) -DeployedManagedExemptions (New-DeployedExemption)

        $plan.delete.Keys | Should -Contain $script:exemptionId
    }

    It 'still fails the plan when AllowMissingExemptionScopes is on' {
        { Invoke-ExemptionsPlan -ExemptionRows @(New-ExemptionRow -PolicyAssignmentId $script:renamedAssignmentId) -FailOnExemptionError $true -AllowMissingExemptionScopes $true } |
            Should -Throw '*errors in 1 file*'
    }
}

Describe 'Build-ExemptionsPlan with a resource that exists' {
    It 'plans a new exemption when FailOnExemptionError and AllowMissingExemptionScopes are on' {
        Mock Get-AzResourceListRestMethod { , @(@{ id = $script:resourceScope }) }

        $plan = Invoke-ExemptionsPlan -ExemptionRows @(New-ExemptionRow) -FailOnExemptionError $true -AllowMissingExemptionScopes $true

        $plan.new.Keys | Should -Contain $script:exemptionId
    }
}
