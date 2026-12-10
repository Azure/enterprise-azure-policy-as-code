BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/RestMethods/Get-AzResourceListRestMethod.ps1')
}

Describe 'Get-AzResourceListRestMethod paging' {
    BeforeAll {
        $subscriptionId = '00000000-0000-0000-0000-000000000000'
        $vmId = '/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg' +
            '/providers/Microsoft.Compute/virtualMachines/vm1'
    }

    BeforeEach {
        Mock Invoke-AzRestMethod {
            $vm = @{
                id   = '/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg' +
                    '/providers/Microsoft.Compute/virtualMachines/vm1'
                type = 'Microsoft.Compute/virtualMachines'
            }
            $nextLink = 'https://management.azure.com/subscriptions/00000000-0000-0000-0000-000000000000' +
                '/resources?api-version=2021-04-01&%24skiptoken=page2'
            [pscustomobject]@{
                StatusCode = 200
                Content    = @{ value = @($vm); nextLink = $nextLink } | ConvertTo-Json -Depth 5
            }
        } -ParameterFilter { $Path -like '*/resources?api-version=*' -and $Path -notlike '*skiptoken*' }

        Mock Invoke-AzRestMethod {
            [pscustomobject]@{
                StatusCode = 503
                Content    = '{"error":{"code":"ServiceUnavailable","message":"The service is unavailable."}}'
            }
        } -ParameterFilter { $Path -like '*skiptoken=page2' }
    }

    It 'warns with the path and status of a failed page' {
        $splat = @{
            SubscriptionId  = $subscriptionId
            WarningVariable = 'warnings'
            WarningAction   = 'SilentlyContinue'
        }
        $null = Get-AzResourceListRestMethod @splat

        $warnings | Should -HaveCount 1
        $pagePath = '/resources?api-version=2021-04-01&%24skiptoken=page2'
        $warnings[0].Message | Should -BeLike "*$pagePath* 503 *ServiceUnavailable*"
    }

    It 'returns the resources from earlier pages without a null entry for the failed page' {
        $resources = Get-AzResourceListRestMethod -SubscriptionId $subscriptionId -WarningAction SilentlyContinue

        $resources | Should -HaveCount 1
        $resources[0].id | Should -Be $vmId
    }
}
