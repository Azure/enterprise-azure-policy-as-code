BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Get-GlobalSettings.ps1')

    function Get-PacFolders {}
    function New-ErrorInfo {}
    function Add-ErrorMessage {}
    function Write-ErrorsFromErrorInfo {}
    function Write-ModernSection {}
    function Write-ModernStatus {}
}

Describe 'Get-GlobalSettings keepDefaultParameterValues' {
    BeforeEach {
        $script:settingsFile = Join-Path $TestDrive 'global-settings.json'
        Mock Get-PacFolders {
            @{
                definitionsRootFolder = $TestDrive
                outputFolder = $TestDrive
                inputFolder = $TestDrive
                globalSettingsFile = $script:settingsFile
            }
        }
        Mock New-ErrorInfo { @{ errors = @() } }
        Mock Add-ErrorMessage
        Mock Write-ErrorsFromErrorInfo
        Mock Write-ModernSection
        Mock Write-ModernStatus
    }

    It 'defaults the setting to false' {
        $settings = @{
            pacOwnerId = 'test-owner'
            pacEnvironments = @(
                @{
                    pacSelector = 'test'
                    cloud = 'AzureCloud'
                    tenantId = 'test-tenant'
                    managedIdentityLocation = 'eastus'
                    deploymentRootScope = '/providers/Microsoft.Management/managementGroups/test'
                    desiredState = @{
                        strategy = 'ownedOnly'
                        keepDfcSecurityAssignments = $true
                    }
                }
            )
        }
        $settings | ConvertTo-Json -Depth 20 | Set-Content -Path $script:settingsFile

        $result = Get-GlobalSettings

        $result.pacEnvironments.test.keepDefaultParameterValues | Should -BeFalse
    }

    It 'reads the setting from the environment configuration' {
        $settings = @{
            pacOwnerId = 'test-owner'
            pacEnvironments = @(
                @{
                    pacSelector = 'test'
                    cloud = 'AzureCloud'
                    tenantId = 'test-tenant'
                    managedIdentityLocation = 'eastus'
                    deploymentRootScope = '/providers/Microsoft.Management/managementGroups/test'
                    keepDefaultParameterValues = $true
                    desiredState = @{
                        strategy = 'ownedOnly'
                        keepDfcSecurityAssignments = $true
                    }
                }
            )
        }
        $settings | ConvertTo-Json -Depth 20 | Set-Content -Path $script:settingsFile

        $result = Get-GlobalSettings

        $result.pacEnvironments.test.keepDefaultParameterValues | Should -BeTrue
    }
}
