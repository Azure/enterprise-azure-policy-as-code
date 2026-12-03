function Get-AzResourceListRestMethod {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        $SubscriptionId,

        [switch]$CheckCustomRoleDefinitions
    )

    function Invoke-AzRestMethodCustom {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory = $true)]
            $path,
            [Parameter(Mandatory = $true)]
            $method
        )

        $response = Invoke-AzRestMethod -Path $path -Method $method

        # Process response
        $statusCode = $response.StatusCode
        if ($statusCode -lt 200 -or $statusCode -ge 300) {
            $content = $response.Content
            Write-Warning "Policy Exemption error for scope '$Scope' $($statusCode) -- $($content)"
            return @{ value = @() }
        }

        $content = $response.Content
        $resources = $content | ConvertFrom-Json -Depth 100 -AsHashtable
        $nextLink = ($response.Content | ConvertFrom-Json -Depth 100 -AsHashtable).nextLink
        while ($null -ne $nextLink) {
            $appendURL = (([uri]$nextlink).Query -split '&')[-1]
            $pagePath = $path + '&' + $appendURL
            $response = Invoke-AzRestMethod -Path $pagePath -Method GET
            $statusCode = $response.StatusCode
            if ($statusCode -lt 200 -or $statusCode -ge 300) {
                Write-Warning "Resource list error for page '$pagePath' $($statusCode) -- $($response.Content)"
                break
            }
            $page = $response.Content | ConvertFrom-Json -Depth 100 -AsHashtable
            $resources.value += $page.value
            $nextLink = $page.nextLink
        }
        return $resources
    }

    # Get the basic resources
    $ApiVersion = "2021-04-01"
    $path = "/subscriptions/$SubscriptionId/resources?api-version=$ApiVersion"
    $resources = Invoke-AzRestMethodCustom -path $path -method GET

    # Get the Subnets for all the Vnets found in the basic resources
    $snets = $($resources.value | Where-Object { $_.type -eq 'Microsoft.Network/virtualNetworks' })
    foreach ($snet in $snets) {
        $ApiVersion = "2024-01-01"
        $path = "$($snet.id)/subnets?api-version=$ApiVersion"
        $subnetResources = Invoke-AzRestMethodCustom -path $path -method GET
        if ($null -ne $subnetResources.value) {
            $resources.value += $subnetResources.value
        }
    }

    # Get the automation account variables for all the automation accounts found in the basic resources
    $automationAccounts = $($resources.value | Where-Object { $_.type -eq 'Microsoft.Automation/automationAccounts' })
    foreach ($account in $automationAccounts) {
        $ApiVersion = "2023-11-01"
        $path = "$($account.id)/variables?api-version=$ApiVersion"
        $variableResources = Invoke-AzRestMethodCustom -path $path -method GET
        if ($null -ne $variableResources.value) {
            $resources.value += $variableResources.value
        }
    }

    # Get APIM APIs for all API Management services found in the basic resources
    # AIGateway SKU does not support the APIs or Named Values operations (MethodNotAllowedInPricingTier), so exclude it
    $apiManagementServices = $($resources.value | Where-Object { $_.type -eq 'Microsoft.ApiManagement/service' -and $_.sku.name -ne 'AIGateway' })
    foreach ($apiManagementService in $apiManagementServices) {
        $ApiVersion = "2024-05-01"
        $path = "$($apiManagementService.id)/apis?api-version=$ApiVersion"
        $apiResources = Invoke-AzRestMethodCustom -path $path -method GET
        if ($null -ne $apiResources.value) {
            $resources.value += $apiResources.value
        }
    }

    # Get APIM named values for all API Management services found in the basic resources
    foreach ($apiManagementService in $apiManagementServices) {
        $ApiVersion = "2024-05-01"
        $path = "$($apiManagementService.id)/namedValues?api-version=$ApiVersion"
        $namedValueResources = Invoke-AzRestMethodCustom -path $path -method GET
        if ($null -ne $namedValueResources.value) {
            $resources.value += $namedValueResources.value
        }
    }

    # Get the custom role definitions if requested
    if ($CheckCustomRoleDefinitions) {
        $ApiVersion = "2022-04-01"
        $path = "/subscriptions/$SubscriptionId/providers/Microsoft.Authorization/roleDefinitions?api-version=$ApiVersion&`$filter=type eq 'CustomRole'"
        $customRoleDefinitions = Invoke-AzRestMethodCustom -path $path -method GET
        if ($null -ne $customRoleDefinitions.value) {
            $resources.value += $customRoleDefinitions.value
        }
    }

    Write-Output $resources.value -NoEnumerate
}
