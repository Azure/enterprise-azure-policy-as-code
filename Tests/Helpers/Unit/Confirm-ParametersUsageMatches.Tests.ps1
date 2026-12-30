BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/ConvertTo-HashTable.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Confirm-ObjectValueEqualityDeep.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Confirm-ParametersUsageMatches.ps1')
}

Describe 'Confirm-ParametersUsageMatches' {
    It 'compares an object parameter payload without unwrapping its value property' {
        $payload = @{ enabled = $true; value = 'Audit' }
        $existing = @{ settings = @{ value = $payload } }
        $desired = @{ settings = $payload }

        Confirm-ParametersUsageMatches `
            -ExistingParametersObj $existing `
            -DefinedParametersObj $desired `
            -CompareValueEntryForExistingParametersObj | Should -BeTrue
    }

    It 'unwraps Azure value envelopes on both sides when requested' {
        $payload = @{ enabled = $true; value = 'Audit' }
        $existing = @{ settings = @{ value = $payload } }
        $desired = @{ settings = @{ value = $payload } }

        Confirm-ParametersUsageMatches `
            -ExistingParametersObj $existing `
            -DefinedParametersObj $desired `
            -CompareValueEntryForExistingParametersObj `
            -CompareValueEntryForDefinedParametersObj | Should -BeTrue
    }

    It 'compares OrderedHashtable envelopes created from deployment JSON' {
        $json = '{"effect":{"value":"[parameters(''effect'')]"}}'
        $existing = ConvertFrom-Json -InputObject $json -AsHashtable
        $desired = ConvertFrom-Json -InputObject $json -AsHashtable

        Confirm-ParametersUsageMatches `
            -ExistingParametersObj $existing `
            -DefinedParametersObj $desired `
            -CompareValueEntryForExistingParametersObj `
            -CompareValueEntryForDefinedParametersObj | Should -BeTrue
    }

    It 'unwraps a PSCustomObject value envelope when explicitly requested' {
        $existing = @{ effect = @{ value = "[parameters('effect')]" } }
        $desired = [pscustomobject]@{
            effect = [pscustomobject]@{ value = "[parameters('effect')]" }
        }

        Confirm-ParametersUsageMatches `
            -ExistingParametersObj $existing `
            -DefinedParametersObj $desired `
            -CompareValueEntryForExistingParametersObj `
            -CompareValueEntryForDefinedParametersObj | Should -BeTrue
    }

    It 'detects different object parameter payloads' {
        $existing = @{ settings = @{ value = @{ enabled = $true; value = 'Audit' } } }
        $desired = @{ settings = @{ enabled = $false; value = 'Audit' } }

        Confirm-ParametersUsageMatches `
            -ExistingParametersObj $existing `
            -DefinedParametersObj $desired `
            -CompareValueEntryForExistingParametersObj | Should -BeFalse
    }

    It 'detects reordered elements in an array parameter' {
        $existing = @{ locations = @{ value = @('eastus', 'westus') } }
        $desired = @{ locations = @('westus', 'eastus') }

        Confirm-ParametersUsageMatches `
            -ExistingParametersObj $existing `
            -DefinedParametersObj $desired `
            -CompareValueEntryForExistingParametersObj | Should -BeFalse
    }

    It 'detects reordered elements in an array nested inside a parameter value' {
        $existing = @{ settings = @{ value = @{ rules = @(@{ zones = @('1', '2') }) } } }
        $desired = @{ settings = @{ rules = @(@{ zones = @('2', '1') }) } }

        Confirm-ParametersUsageMatches `
            -ExistingParametersObj $existing `
            -DefinedParametersObj $desired `
            -CompareValueEntryForExistingParametersObj | Should -BeFalse
    }

    It 'detects reordered objects in an array parameter' {
        $existing = @{ rules = @{ value = @(@{ name = 'a' }, @{ name = 'b' }) } }
        $desired = @{ rules = @(@{ name = 'b' }, @{ name = 'a' }) }

        Confirm-ParametersUsageMatches `
            -ExistingParametersObj $existing `
            -DefinedParametersObj $desired `
            -CompareValueEntryForExistingParametersObj | Should -BeFalse
    }

    It 'accepts arrays in the same order when object keys are ordered differently' {
        $existing = ConvertFrom-Json -InputObject '{"rules":{"value":[{"name":"a","zones":["1","2"]},{"name":"b","zones":[]}]}}' -AsHashtable
        $desired = ConvertFrom-Json -InputObject '{"rules":[{"zones":["1","2"],"name":"a"},{"zones":[],"name":"b"}]}' -AsHashtable

        Confirm-ParametersUsageMatches `
            -ExistingParametersObj $existing `
            -DefinedParametersObj $desired `
            -CompareValueEntryForExistingParametersObj | Should -BeTrue
    }

    It 'leaves other array comparisons independent of order' {
        $existing = @('/subscriptions/one', '/subscriptions/two')
        $desired = @('/subscriptions/two', '/subscriptions/one')

        Confirm-ObjectValueEqualityDeep $existing $desired | Should -BeTrue
    }
}
