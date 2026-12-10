BeforeAll {
    $helpers = Join-Path $PSScriptRoot '..\..\..\Scripts\Helpers'
    . (Join-Path $helpers 'Out-DocumentationForPolicyAssignments.ps1')
    . (Join-Path $helpers 'ConvertTo-MarkdownCellText.ps1')
    . (Join-Path $helpers 'Get-SortedDocumentationCategories.ps1')
    . (Join-Path $helpers 'Write-ModernOutput.ps1')

    function New-Assignment {
        param ([string] $Name, [string] $DisplayName, [string] $Scope, [string] $ScopeDisplayName)
        @{
            id               = "$Scope/providers/Microsoft.Authorization/policyAssignments/$Name"
            name             = $Name
            scope            = $Scope
            scopeDisplayName = $ScopeDisplayName
            properties       = @{ displayName = $DisplayName }
        }
    }

    function Get-AssignmentHeadings {
        param ([hashtable[]] $Assignments)

        $itemList = @()
        $assignmentsDetails = @{}
        foreach ($assignment in $Assignments) {
            $itemList += @{ shortName = $assignment.name; itemId = $assignment.id; assignmentId = $assignment.id; policySetId = '/providers/Microsoft.Authorization/policySetDefinitions/tags' }
            $assignmentsDetails[$assignment.id] = @{
                assignmentId = $assignment.id
                assignment   = $assignment
                policySetId  = '/providers/Microsoft.Authorization/policySetDefinitions/tags'
                displayName  = 'Tags'
                policyType   = 'Custom'
                category     = 'Tags'
                description  = 'Tag policies'
            }
        }
        $outputPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Out-DocumentationForPolicyAssignments `
            -OutputPath $outputPath `
            -OutputPathServices (Join-Path $outputPath 'services') `
            -DocumentationSpecification ([pscustomobject]@{ fileNameStem = 'assignments'; title = 'Assignments'; environmentCategories = @('Subscriptions'); markdownAdoWiki = $true }) `
            -AssignmentsByEnvironment @{
                Subscriptions = @{
                    pacEnvironmentSelector = 'tenant'
                    scopes                 = @('Subscription: Prod', 'Subscription: Dev')
                    itemList               = $itemList
                    assignmentsDetails     = $assignmentsDetails
                    flatPolicyList         = @{}
                }
            } `
            -PacEnvironments @{ tenant = @{} }
        @(Get-Content -LiteralPath (Join-Path $outputPath 'assignments.md') | Where-Object { $_ -like '## Assignment: *' })
    }
}

Describe 'Get-SortedDocumentationCategories' {
    BeforeAll {
        $mg = '/providers/Microsoft.Management/managementGroups'
        $script:policyAssignments = @{
            "$mg/landing-zones/providers/Microsoft.Authorization/policyAssignments/tags"     = @{ properties = @{ displayName = 'Require tags' } }
            "$mg/landing-zones/providers/Microsoft.Authorization/policyAssignments/location" = @{ properties = @{ displayName = 'Allowed locations' } }
            "$mg/landing-zones/providers/Microsoft.Authorization/policyAssignments/mcsb"     = @{ properties = @{ displayName = 'Microsoft cloud security benchmark' } }
        }
        function New-Category {
            param ([string] $Name, [string[]] $AssignmentIds = @())
            New-Object PSObject -Property @{
                pacEnvironment            = 'tenant'
                environmentCategory       = $Name
                scopes                    = @("Management Group: $Name")
                representativeAssignments = @($AssignmentIds | ForEach-Object { New-Object PSObject -Property @{ shortName = "short_$_"; id = $_ } })
                scopeid                   = "$mg/$Name"
            }
        }
    }

    It 'puts the Tenant Root Group first and sorts the other categories by name' {
        $categories = @(
            New-Category -Name 'Platform'
            New-Category -Name 'Tenant Root Group'
            New-Category -Name 'Landing Zones'
            New-Category -Name 'Decommissioned'
        )

        $sorted = Get-SortedDocumentationCategories -EnvironmentCategories $categories -PolicyAssignments $script:policyAssignments

        $sorted.environmentCategory | Should -Be @('Tenant Root Group', 'Decommissioned', 'Landing Zones', 'Platform')
    }

    It 'sorts the assignments in each category by display name' {
        $ids = @($script:policyAssignments.Keys | Sort-Object -Descending)
        $categories = @(New-Category -Name 'Landing Zones' -AssignmentIds $ids)

        $sorted = Get-SortedDocumentationCategories -EnvironmentCategories $categories -PolicyAssignments $script:policyAssignments

        $sortedNames = @($sorted[0].representativeAssignments | ForEach-Object { $script:policyAssignments.($_.id).properties.displayName })
        $sortedNames | Should -Be @('Allowed locations', 'Microsoft cloud security benchmark', 'Require tags')
    }
}

Describe 'Out-DocumentationForPolicyAssignments assignment headings' {
    BeforeEach {
        Mock Write-ModernSection {}
        Mock Write-ModernStatus {}
        $script:prod = '/subscriptions/00000000-0000-0000-0000-000000000001'
        $script:dev = '/subscriptions/00000000-0000-0000-0000-000000000002'
    }

    It 'keeps unique display names as they are' {
        $headings = Get-AssignmentHeadings -Assignments @(
            New-Assignment -Name 'tags' -DisplayName 'Require tags' -Scope $script:prod -ScopeDisplayName 'Prod'
            New-Assignment -Name 'location' -DisplayName 'Allowed locations' -Scope $script:prod -ScopeDisplayName 'Prod'
        )

        $headings | Should -Be @('## Assignment: `Require tags`', '## Assignment: `Allowed locations`')
    }

    It 'adds the scope name to display names repeated across scopes' {
        $headings = Get-AssignmentHeadings -Assignments @(
            New-Assignment -Name 'tags' -DisplayName 'Require tags' -Scope $script:prod -ScopeDisplayName 'Prod'
            New-Assignment -Name 'tags' -DisplayName 'Require tags' -Scope $script:dev -ScopeDisplayName 'Dev'
            New-Assignment -Name 'location' -DisplayName 'Allowed locations' -Scope $script:prod -ScopeDisplayName 'Prod'
        )

        $headings | Should -Be @('## Assignment: `Require tags` (Prod)', '## Assignment: `Require tags` (Dev)', '## Assignment: `Allowed locations`')
    }

    It 'adds the assignment name when the scope name repeats too' {
        $headings = Get-AssignmentHeadings -Assignments @(
            New-Assignment -Name 'tags-rg' -DisplayName 'Require tags' -Scope $script:prod -ScopeDisplayName 'Prod'
            New-Assignment -Name 'tags-resource' -DisplayName 'Require tags' -Scope $script:prod -ScopeDisplayName 'Prod'
        )

        $headings | Should -Be @('## Assignment: `Require tags` (Prod, tags-rg)', '## Assignment: `Require tags` (Prod, tags-resource)')
    }

    It 'adds full assignment IDs when the scope and assignment names repeat across subscriptions' {
        $headings = Get-AssignmentHeadings -Assignments @(
            New-Assignment -Name 'tags' -DisplayName 'Require tags' -Scope $script:prod -ScopeDisplayName 'Prod'
            New-Assignment -Name 'tags' -DisplayName 'Require tags' -Scope $script:dev -ScopeDisplayName 'Prod'
        )

        $prodId = "$script:prod/providers/Microsoft.Authorization/policyAssignments/tags"
        $devId = "$script:dev/providers/Microsoft.Authorization/policyAssignments/tags"
        $headings | Should -Be @("## Assignment: ``Require tags`` (Prod, tags) ($prodId)", "## Assignment: ``Require tags`` (Prod, tags) ($devId)")
        @($headings | Select-Object -Unique).Count | Should -Be 2
    }

    It 'detects collisions between constructed headings with different scope and name combinations' {
        $headings = Get-AssignmentHeadings -Assignments @(
            New-Assignment -Name 'tags-rg' -DisplayName 'Require tags' -Scope $script:prod -ScopeDisplayName 'Prod'
            New-Assignment -Name 'tags-resource' -DisplayName 'Require tags' -Scope $script:prod -ScopeDisplayName 'Prod'
            New-Assignment -Name 'tags' -DisplayName 'Require tags' -Scope $script:dev -ScopeDisplayName 'Prod, tags-rg'
        )

        $prodId = "$script:prod/providers/Microsoft.Authorization/policyAssignments/tags-rg"
        $devId = "$script:dev/providers/Microsoft.Authorization/policyAssignments/tags"
        $headings | Should -Be @(
            "## Assignment: ``Require tags`` (Prod, tags-rg) ($prodId)"
            '## Assignment: `Require tags` (Prod, tags-resource)'
            "## Assignment: ``Require tags`` (Prod, tags-rg) ($devId)"
        )
        @($headings | Select-Object -Unique).Count | Should -Be 3
    }
}
