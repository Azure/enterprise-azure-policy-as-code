BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/ConvertTo-HashTable.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Get-CustomMetadata.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Remove-NullFields.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Out-PolicyExemptions.ps1')

    function Write-ModernSection {}
    function Write-ModernStatus {}
}

Describe 'Out-PolicyExemptions null metadata' {
    BeforeEach {
        Mock Write-ModernSection
        Mock Write-ModernStatus
    }

    It 'omits null metadata keys from regular and EPAC-ready JSON exports' {
        $exemptions = @{
            exemption = @{
                name                          = 'exemption'
                displayName                   = 'Exemption'
                description                   = 'Example exemption'
                exemptionCategory             = 'Waiver'
                scope                         = '/providers/Microsoft.Management/managementGroups/test'
                policyAssignmentId            = '/providers/Microsoft.Authorization/policyAssignments/test'
                status                        = 'active'
                metadata                      = [ordered]@{
                    deployedBy = $null
                    epacMetadata = @{}
                    customNull = $null
                }
                policyDefinitionReferenceIds  = @()
                resourceSelectors             = @()
            }
        }

        Out-PolicyExemptions `
            -Exemptions $exemptions `
            -Assignments @{} `
            -PacEnvironment @{ pacSelector = 'test' } `
            -PolicyExemptionsFolder $TestDrive `
            -OutputJson `
            -ActiveExemptionsOnly `
            -ExportForEpac

        $regularExport = Get-Content -Raw -Path (Join-Path $TestDrive 'test/active-exemptions.json') | ConvertFrom-Json
        $regularMetadataKeys = $regularExport.exemptions[0].metadata.PSObject.Properties.Name
        $regularMetadataKeys | Should -Not -Contain 'deployedBy'

        $epacExport = Get-Content -Raw -Path (Join-Path $TestDrive 'test/epac-exemptions.json') | ConvertFrom-Json
        $epacExport.exemptions[0].PSObject.Properties.Name | Should -Not -Contain 'metadata'
    }

    It 'preserves null array entries in EPAC-ready custom metadata' {
        $exemptions = @{
            exemption = @{
                name               = 'exemption'
                exemptionCategory  = 'Waiver'
                scope              = '/providers/Microsoft.Management/managementGroups/test'
                policyAssignmentId = '/providers/Microsoft.Authorization/policyAssignments/test'
                status             = 'active'
                metadata           = @{
                    custom     = @('first', $null, 'last')
                    customNull = $null
                }
            }
        }

        Out-PolicyExemptions `
            -Exemptions $exemptions `
            -Assignments @{} `
            -PacEnvironment @{ pacSelector = 'test' } `
            -PolicyExemptionsFolder $TestDrive `
            -ActiveExemptionsOnly `
            -ExportForEpac `
            -ErrorAction Stop

        $epacExport = Get-Content -Raw -Path (Join-Path $TestDrive 'test/epac-exemptions.json') | ConvertFrom-Json
        $metadata = $epacExport.exemptions[0].metadata
        $metadata.custom.Count | Should -Be 3
        $metadata.custom[0] | Should -BeExactly 'first'
        ($null -eq $metadata.custom[1]) | Should -BeTrue
        $metadata.custom[2] | Should -BeExactly 'last'
        $metadata.PSObject.Properties.Name | Should -Not -Contain 'customNull'
    }
}

Describe 'Out-PolicyExemptions resourceSelectors in <file>' -ForEach @(
    @{ file = 'active-exemptions'; activeOnly = $true }
    @{ file = 'all-exemptions'; activeOnly = $false }
) {
    BeforeAll {
        $exemptions = @{}
        foreach ($name in 'withSelector', 'withoutSelector') {
            $exemptions[$name] = @{
                name               = $name
                exemptionCategory  = 'Waiver'
                scope              = '/providers/Microsoft.Management/managementGroups/test'
                policyAssignmentId = '/providers/Microsoft.Authorization/policyAssignments/test'
                status             = 'active'
            }
        }
        $exemptions.withSelector.resourceSelectors = @(
            @{ name = 'location'; selectors = @(@{ kind = 'resourceLocation'; in = @('westeurope') }) }
        )

        Out-PolicyExemptions `
            -Exemptions $exemptions `
            -Assignments @{} `
            -PacEnvironment @{ pacSelector = 'test' } `
            -PolicyExemptionsFolder $TestDrive `
            -OutputJson `
            -OutputCsv `
            -ActiveExemptionsOnly:$activeOnly

        $jsonExport = Get-Content -Raw -Path (Join-Path $TestDrive "test/$file.json") | ConvertFrom-Json
        $csvExport = Import-Csv -Path (Join-Path $TestDrive "test/$file.csv")
    }

    It 'writes a single resource selector as a JSON array' {
        $expected = '[{"name":"location","selectors":[{"kind":"resourceLocation","in":["westeurope"]}]}]'
        $jsonRow = $jsonExport.exemptions | Where-Object name -eq 'withSelector'
        ConvertTo-Json $jsonRow.resourceSelectors -Depth 100 -Compress | Should -BeExactly $expected
        $csvRow = $csvExport | Where-Object name -eq 'withSelector'
        $csvRow.resourceSelectors | Should -BeExactly $expected
    }

    It 'leaves the CSV cell empty without resource selectors' {
        $csvRow = $csvExport | Where-Object name -eq 'withoutSelector'
        $csvRow.resourceSelectors | Should -BeExactly ''
    }
}
