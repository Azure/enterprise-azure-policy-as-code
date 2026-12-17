BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Add-HelperScripts.ps1')

    $script:scope = '/providers/Microsoft.Management/managementGroups/epac-test'
    $script:policyId = "$script:scope/providers/Microsoft.Authorization/policyDefinitions/sample-policy"
    $script:policySetId = "$script:scope/providers/Microsoft.Authorization/policySetDefinitions/sample-set"
    $script:pacEnvironment = @{
        pacOwnerId = 'epac-test'
        pacSelector = 'test'
        deployedBy = 'Pester'
        cloud = 'AzureCloud'
        deploymentRootScope = $script:scope
        policyDefinitionsScopes = @($script:scope, '')
        desiredState = @{ strategy = 'ownedOnly' }
    }

    function New-TestParameters {
        param([string[]] $AllowedValues)

        [ordered]@{
            environment = [ordered]@{
                type = 'String'
                metadata = [ordered]@{ displayName = 'Environment' }
                defaultValue = 'Dev'
                allowedValues = $AllowedValues
            }
        }
    }

    function New-TestPolicy {
        param([string[]] $AllowedValues)

        [ordered]@{
            name = 'sample-policy'
            properties = [ordered]@{
                displayName = 'Sample policy'
                description = 'Sample policy'
                mode = 'All'
                metadata = [ordered]@{ category = 'Test'; pacOwnerId = 'epac-test'; deployedBy = 'Pester' }
                parameters = New-TestParameters -AllowedValues $AllowedValues
                policyRule = [ordered]@{
                    if = [ordered]@{ field = 'tags.environment'; notIn = "[parameters('environment')]" }
                    then = [ordered]@{ effect = 'Audit' }
                }
            }
        }
    }

    function New-TestPolicySet {
        param([string[]] $AllowedValues)

        [ordered]@{
            name = 'sample-set'
            properties = [ordered]@{
                displayName = 'Sample set'
                description = 'Sample set'
                metadata = [ordered]@{ category = 'Test'; pacOwnerId = 'epac-test'; deployedBy = 'Pester' }
                parameters = New-TestParameters -AllowedValues $AllowedValues
                policyDefinitions = @(
                    [ordered]@{
                        policyDefinitionReferenceId = 'sample-policy'
                        policyDefinitionId = $script:policyId
                        parameters = [ordered]@{ environment = [ordered]@{ value = "[parameters('environment')]" } }
                    }
                )
            }
        }
    }

    function New-TestPlan {
        @{
            new = @{}
            update = @{}
            replace = @{}
            delete = @{}
            numberOfChanges = 0
            numberUnchanged = 0
        }
    }

    function ConvertTo-Deployed {
        param($Definition, [string] $Id)

        # deployed definitions come back from Azure as JSON
        $deployed = $Definition | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100 -AsHashtable
        $deployed.id = $Id
        $deployed
    }

    function Invoke-TestPolicyPlan {
        param([string[]] $DeployedAllowedValues, [string[]] $DesiredAllowedValues)

        $folder = Join-Path $TestDrive "policies-$([guid]::NewGuid())"
        $null = New-Item -ItemType Directory -Path $folder
        New-TestPolicy -AllowedValues $DesiredAllowedValues | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath (Join-Path $folder 'policy.json')

        $plan = New-TestPlan
        $replaceDefinitions = @{}
        Build-PolicyPlan `
            -DefinitionsRootFolder $folder `
            -PacEnvironment $script:pacEnvironment `
            -DeployedDefinitions @{ managed = @{ $script:policyId = (ConvertTo-Deployed (New-TestPolicy -AllowedValues $DeployedAllowedValues) $script:policyId) } } `
            -Definitions $plan `
            -AllDefinitions @{ policydefinitions = @{}; policysetdefinitions = @{} } `
            -ReplaceDefinitions $replaceDefinitions `
            -PolicyRoleIds @{} 6>$null

        @{ plan = $plan; replaceDefinitions = $replaceDefinitions }
    }

    function Invoke-TestPolicySetPlan {
        param([string[]] $DeployedAllowedValues, [string[]] $DesiredAllowedValues)

        $folder = Join-Path $TestDrive "policySets-$([guid]::NewGuid())"
        $null = New-Item -ItemType Directory -Path $folder
        New-TestPolicySet -AllowedValues $DesiredAllowedValues | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath (Join-Path $folder 'policySet.json')

        $policy = New-TestPolicy -AllowedValues $DesiredAllowedValues
        $allDefinitions = @{
            policydefinitions = @{
                $script:policyId = @{
                    id = $script:policyId
                    name = 'sample-policy'
                    properties = $policy.properties
                }
            }
            policysetdefinitions = @{}
        }

        $plan = New-TestPlan
        $replaceDefinitions = @{}
        Build-PolicySetPlan `
            -DefinitionsRootFolder $folder `
            -PacEnvironment $script:pacEnvironment `
            -DeployedDefinitions @{ managed = @{ $script:policySetId = (ConvertTo-Deployed (New-TestPolicySet -AllowedValues $DeployedAllowedValues) $script:policySetId) }; readOnly = @{} } `
            -Definitions $plan `
            -AllDefinitions $allDefinitions `
            -ReplaceDefinitions $replaceDefinitions `
            -PolicyRoleIds @{} 6>$null

        @{ plan = $plan; replaceDefinitions = $replaceDefinitions }
    }
}

Describe 'Definition plans for allowedValues changes' {
    Context 'policy definitions' {
        It 'plans a Replace for a case-only allowedValues change' {
            $result = Invoke-TestPolicyPlan -DeployedAllowedValues @('Prod', 'Dev') -DesiredAllowedValues @('PROD', 'Dev')

            $result.plan.replace.Keys | Should -Be @($script:policyId)
            $result.plan.update.Count | Should -Be 0
            $result.replaceDefinitions.ContainsKey($script:policyId) | Should -BeTrue
        }

        It 'plans a Replace for a changed allowed value' {
            $result = Invoke-TestPolicyPlan -DeployedAllowedValues @('Prod', 'Dev') -DesiredAllowedValues @('Test', 'Dev')

            $result.plan.replace.Keys | Should -Be @($script:policyId)
            $result.plan.update.Count | Should -Be 0
        }

        It 'leaves the definition unchanged when allowedValues match' {
            $result = Invoke-TestPolicyPlan -DeployedAllowedValues @('Prod', 'Dev') -DesiredAllowedValues @('Prod', 'Dev')

            $result.plan.replace.Count | Should -Be 0
            $result.plan.update.Count | Should -Be 0
            $result.plan.numberOfChanges | Should -Be 0
        }
    }

    Context 'policy set definitions' {
        It 'plans a Replace for a case-only allowedValues change' {
            $result = Invoke-TestPolicySetPlan -DeployedAllowedValues @('Prod', 'Dev') -DesiredAllowedValues @('PROD', 'Dev')

            $result.plan.replace.Keys | Should -Be @($script:policySetId)
            $result.plan.update.Count | Should -Be 0
            $result.replaceDefinitions.ContainsKey($script:policySetId) | Should -BeTrue
        }

        It 'plans a Replace for a changed allowed value' {
            $result = Invoke-TestPolicySetPlan -DeployedAllowedValues @('Prod', 'Dev') -DesiredAllowedValues @('Test', 'Dev')

            $result.plan.replace.Keys | Should -Be @($script:policySetId)
            $result.plan.update.Count | Should -Be 0
        }

        It 'leaves the definition unchanged when allowedValues match' {
            $result = Invoke-TestPolicySetPlan -DeployedAllowedValues @('Prod', 'Dev') -DesiredAllowedValues @('Prod', 'Dev')

            $result.plan.replace.Count | Should -Be 0
            $result.plan.update.Count | Should -Be 0
            $result.plan.numberUnchanged | Should -Be 1
        }
    }
}
