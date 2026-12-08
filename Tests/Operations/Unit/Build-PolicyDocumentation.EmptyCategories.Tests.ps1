BeforeAll {
    # Load the helpers so they can be mocked; the script dot-sources them again, and the mocks take precedence
    $repoRoot = Join-Path $PSScriptRoot '../../..'
    . (Join-Path $repoRoot 'Scripts/Helpers/Add-HelperScripts.ps1')
    $script:buildPolicyDocumentation = Join-Path $repoRoot 'Scripts/Operations/Build-PolicyDocumentation.ps1'

    $script:policySetId = '/providers/Microsoft.Authorization/policySetDefinitions/' +
    '1f3afdf9-d0c9-4c3d-847f-89da613e70a8'
    $script:landingZonesScope = '/providers/Microsoft.Management/managementGroups/landing-zones'
    $script:sandboxScope = '/subscriptions/00000000-0000-0000-0000-000000000001'

    function New-Assignment {
        param ([string] $Scope, [string] $ScopeType, [string] $ScopeDisplayName, [string] $PacOwner)
        @{
            id               = "$Scope/providers/Microsoft.Authorization/policyAssignments/mcsb"
            name             = 'mcsb'
            scope            = $Scope
            scopeType        = $ScopeType
            scopeDisplayName = $ScopeDisplayName
            pacOwner         = $PacOwner
            properties       = @{
                displayName        = 'Microsoft cloud security benchmark'
                policyDefinitionId = $script:policySetId
            }
        }
    }

    function Invoke-BuildPolicyDocumentation {
        param ([hashtable[]] $Assignments)

        $definitionsFolder = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $documentationsFolder = Join-Path $definitionsFolder 'policyDocumentations'
        $null = New-Item -Path $documentationsFolder -ItemType Directory -Force
        $documentationSpec = @{
            documentAssignments = @{
                documentAllAssignments      = @(@{ pacEnvironment = 'tenant' })
                documentationSpecifications = @(@{ fileNameStem = 'all-assignments'; title = 'All assignments' })
            }
        }
        $documentationSpec | ConvertTo-Json -Depth 5 |
            Set-Content -Path (Join-Path $documentationsFolder 'all-assignments.jsonc')

        $policyAssignments = @{}
        foreach ($assignment in $Assignments) {
            $policyAssignments[$assignment.id] = $assignment
        }

        # The mocks run in the script's own scope, so they read their data from a global rather than $script:
        $global:buildPolicyDocumentationTest = @{
            globalSettings        = @{
                pacEnvironments            = @{
                    tenant = @{ pacSelector = 'tenant'; deploymentRootScope = $script:landingZonesScope }
                }
                outputFolder               = Join-Path $definitionsFolder 'Output'
                telemetryEnabled           = $false
                policyDocumentationsFolder = $documentationsFolder
            }
            pacEnvironment        = @{ pacSelector = 'tenant'; deploymentRootScope = $script:landingZonesScope }
            policyResourceDetails = @{
                policyAssignments = $policyAssignments
                policySets        = @{
                    $script:policySetId = @{
                        id          = $script:policySetId
                        displayName = 'Microsoft cloud security benchmark'
                        policyType  = 'BuiltIn'
                        category    = 'Security Center'
                    }
                }
                policies          = @{}
            }
        }

        Mock Get-GlobalSettings { $global:buildPolicyDocumentationTest.globalSettings }
        Mock Switch-PacEnvironment { $global:buildPolicyDocumentationTest.pacEnvironment }
        Mock Get-AzPolicyResourcesDetails { $global:buildPolicyDocumentationTest.policyResourceDetails }
        Mock Convert-PolicyResourcesDetailsToFlatList-Documentation { @{} }
        Mock Out-DocumentationForPolicyAssignments {}
        Mock Write-ModernStatus {}

        $parameters = @{
            DefinitionsRootFolder       = $definitionsFolder
            Interactive                 = $false
            PacSelector                 = 'tenant'
            OnlyCheckManagedAssignments = $true
            InformationAction           = 'SilentlyContinue'
        }
        & $script:buildPolicyDocumentation @parameters 6>$null
    }
}

AfterAll {
    Remove-Variable -Name buildPolicyDocumentationTest -Scope Global -ErrorAction SilentlyContinue
}

Describe 'Build-PolicyDocumentation with documentAllAssignments and OnlyCheckManagedAssignments' {
    It 'skips a category with no EPAC owned assignments and documents the others' {
        $assignments = @(
            New-Assignment $script:landingZonesScope 'managementGroups' 'Landing Zones' 'thisPaC'
            New-Assignment $script:sandboxScope 'subscriptions' 'Sandbox' 'unknownOwner'
        )
        { Invoke-BuildPolicyDocumentation -Assignments $assignments -ErrorAction Stop } | Should -Not -Throw

        Should -Invoke Out-DocumentationForPolicyAssignments -Times 1 -Exactly -ParameterFilter {
            ($DocumentationSpecification.environmentCategories -join ',') -eq 'Landing Zones' -and
            $AssignmentsByEnvironment.Keys.Count -eq 1
        }
    }

    It 'finishes without documentation when no category has EPAC owned assignments' {
        $assignments = @(
            New-Assignment $script:sandboxScope 'subscriptions' 'Sandbox' 'unknownOwner'
        )
        { Invoke-BuildPolicyDocumentation -Assignments $assignments -ErrorAction Stop } | Should -Not -Throw

        Should -Invoke Out-DocumentationForPolicyAssignments -Times 0 -Exactly
        Should -Invoke Write-ModernStatus -Times 1 -Exactly -ParameterFilter {
            $Message -like "No environment categories with assignments to document for 'all-assignments'*"
        }
    }
}
