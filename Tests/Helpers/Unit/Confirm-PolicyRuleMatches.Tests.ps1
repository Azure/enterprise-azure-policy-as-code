BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Confirm-ObjectValueEqualityDeep.ps1')
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Confirm-PolicyRuleMatches.ps1')
}

Describe 'Confirm-PolicyRuleMatches' {
    It 'detects case-only changes to <Operator>' -ForEach @(
        @{ Operator = 'match'; Desired = 'Example'; Deployed = 'example' }
        @{ Operator = 'notMatch'; Desired = 'Excluded'; Deployed = 'excluded' }
    ) {
        $desired = @{ if = @{ allOf = @(@{ field = 'name'; $Operator = $Desired }) }; then = @{ effect = 'Audit' } }
        $deployed = @{ if = @{ allOf = @(@{ field = 'name'; $Operator = $Deployed }) }; then = @{ effect = 'Audit' } }

        Confirm-PolicyRuleMatches $deployed $desired | Should -BeFalse
    }

    It 'accepts identical policy rules' {
        $rule = @{ if = @{ allOf = @(@{ field = 'name'; match = 'Example' }) }; then = @{ effect = 'Audit' } }

        Confirm-PolicyRuleMatches $rule $rule.Clone() | Should -BeTrue
    }

    It 'retains case-insensitive comparison for non-pattern values' {
        $deployed = @{ if = @{ field = 'name'; match = 'Example' }; then = @{ effect = 'Audit' } }
        $desired = @{ if = @{ field = 'name'; match = 'Example' }; then = @{ effect = 'audit' } }

        Confirm-PolicyRuleMatches $deployed $desired | Should -BeTrue
    }

    It 'detects changes to pattern values beyond casing' {
        $deployed = @{ if = @{ field = 'name'; notMatch = 'Excluded' }; then = @{ effect = 'Audit' } }
        $desired = @{ if = @{ field = 'name'; notMatch = 'Other' }; then = @{ effect = 'Audit' } }

        Confirm-PolicyRuleMatches $deployed $desired | Should -BeFalse
    }
}
