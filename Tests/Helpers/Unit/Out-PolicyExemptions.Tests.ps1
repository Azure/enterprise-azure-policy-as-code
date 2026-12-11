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
