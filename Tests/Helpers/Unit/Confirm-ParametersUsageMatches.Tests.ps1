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
}
