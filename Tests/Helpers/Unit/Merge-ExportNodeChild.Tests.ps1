BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Confirm-ObjectValueEqualityDeep.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Merge-ExportNodeChild.ps1')

    function New-ExportNode {
        param($ParentNode, $PacSelector, $PropertyName, $PropertyValue)

        @{ $PropertyName = $PropertyValue }
    }
}

Describe 'Merge-ExportNodeChild parameter clustering' {
    It 'keeps assignments apart when their array parameters differ only in order' {
        $first = @{ parameters = @{ locations = @('eastus', 'westus') } }
        $parent = @{ children = [System.Collections.ArrayList]@($first) }

        $null = Merge-ExportNodeChild -ParentNode $parent -PacSelector 'test' -PropertyName 'parameters' `
            -PropertyValue @{ locations = @('westus', 'eastus') }

        $parent.children.Count | Should -Be 2
    }

    It 'merges assignments with identical array parameters' {
        $first = @{ parameters = @{ locations = @('eastus', 'westus') } }
        $parent = @{ children = [System.Collections.ArrayList]@($first) }

        $null = Merge-ExportNodeChild -ParentNode $parent -PacSelector 'test' -PropertyName 'parameters' `
            -PropertyValue @{ locations = @('eastus', 'westus') }

        $parent.children.Count | Should -Be 1
    }
}
