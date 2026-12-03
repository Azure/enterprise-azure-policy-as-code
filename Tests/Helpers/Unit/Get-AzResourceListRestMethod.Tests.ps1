BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/RestMethods/Get-AzResourceListRestMethod.ps1')
}

Describe 'Get-AzResourceListRestMethod' {
    BeforeAll {
        $subscriptionId = '00000000-0000-0000-0000-000000000000'
        $apimId = '/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg' +
            '/providers/Microsoft.ApiManagement/service/apim1'
    }

    BeforeEach {
        Mock Invoke-AzRestMethod {
            $apim = @{
                id   = '/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg' +
                    '/providers/Microsoft.ApiManagement/service/apim1'
                type = 'Microsoft.ApiManagement/service'
                sku  = @{ name = 'Developer' }
            }
            [pscustomobject]@{
                StatusCode = 200
                Content    = @{ value = @($apim) } | ConvertTo-Json -Depth 5
            }
        } -ParameterFilter { $Path -like '*/resources?api-version=*' }

        # A VNet-injected APIM returns 422 for its child resources while its management endpoint is unreachable
        Mock Invoke-AzRestMethod {
            [pscustomobject]@{
                StatusCode = 422
                Content    = '{"error":{"code":"ManagementApiRequestFailed",' +
                    '"message":"Failed to connect to management endpoint apim1.management.azure-api.net:3443"}}'
            }
        } -ParameterFilter { $Path -like '*/service/apim1/*' }
    }

    It 'names the failing request path in the warning' {
        $splat = @{
            SubscriptionId  = $subscriptionId
            WarningVariable = 'warnings'
            WarningAction   = 'SilentlyContinue'
        }
        $null = Get-AzResourceListRestMethod @splat

        $warnings | Should -HaveCount 2
        $warnings[0].Message | Should -BeLike "*'$apimId/apis?api-version=*' 422 *ManagementApiRequestFailed*"
        $warnings[1].Message | Should -BeLike "*'$apimId/namedValues?api-version=*' 422 *"
    }

    It 'still returns the resources listed before the failed request' {
        $resources = Get-AzResourceListRestMethod -SubscriptionId $subscriptionId -WarningAction SilentlyContinue

        $resources.id | Should -Be $apimId
    }
}
