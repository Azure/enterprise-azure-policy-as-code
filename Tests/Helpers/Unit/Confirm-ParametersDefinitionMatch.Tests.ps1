BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Get-DeepCloneAsOrderedHashtable.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Confirm-ObjectValueEqualityDeep.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Confirm-ParametersDefinitionMatch.ps1')

    function New-TestParameters {
        param(
            [string] $Name = 'environment',
            [object[]] $AllowedValues
        )

        @{ $Name = @{ type = 'String'; allowedValues = $AllowedValues } }
    }
}

Describe 'Confirm-ParametersDefinitionMatch' {
    It 'flags a case-only change to allowedValues as an incompatible mismatch' {
        $existing = New-TestParameters -AllowedValues @('Prod', 'Dev')
        $defined = New-TestParameters -AllowedValues @('PROD', 'Dev')

        $match, $incompatible = Confirm-ParametersDefinitionMatch $existing $defined

        $match | Should -BeFalse
        $incompatible | Should -BeTrue
    }

    It 'flags a changed allowed value as an incompatible mismatch' {
        $existing = New-TestParameters -AllowedValues @('Prod', 'Dev')
        $defined = New-TestParameters -AllowedValues @('Test', 'Dev')

        $match, $incompatible = Confirm-ParametersDefinitionMatch $existing $defined

        $match | Should -BeFalse
        $incompatible | Should -BeTrue
    }

    It 'accepts identical allowedValues' {
        $existing = New-TestParameters -AllowedValues @('Prod', 'Dev')
        $defined = New-TestParameters -AllowedValues @('Prod', 'Dev')

        $match, $incompatible = Confirm-ParametersDefinitionMatch $existing $defined

        $match | Should -BeTrue
        $incompatible | Should -BeFalse
    }

    It 'ignores the order of allowedValues' {
        $existing = New-TestParameters -AllowedValues @('Prod', 'Dev')
        $defined = New-TestParameters -AllowedValues @('Dev', 'Prod')

        $match, $incompatible = Confirm-ParametersDefinitionMatch $existing $defined

        $match | Should -BeTrue
        $incompatible | Should -BeFalse
    }

    It 'accepts identical non-string allowedValues' {
        $existing = New-TestParameters -AllowedValues @(1, 2, 3)
        $defined = New-TestParameters -AllowedValues @(1, 2, 3)

        $match, $incompatible = Confirm-ParametersDefinitionMatch $existing $defined

        $match | Should -BeTrue
        $incompatible | Should -BeFalse
    }

    It 'keeps matching parameter names case-insensitively' {
        $existing = New-TestParameters -Name 'environment' -AllowedValues @('Prod', 'Dev')
        $defined = New-TestParameters -Name 'Environment' -AllowedValues @('Prod', 'Dev')

        $match, $incompatible = Confirm-ParametersDefinitionMatch $existing $defined

        $match | Should -BeTrue
        $incompatible | Should -BeFalse
    }
}
