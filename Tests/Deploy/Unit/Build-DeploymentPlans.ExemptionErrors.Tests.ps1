Describe 'Build-DeploymentPlans exemption error switches' {
    BeforeAll {
        $script:scriptPath = Join-Path $PSScriptRoot '../../../Scripts/Deploy/Build-DeploymentPlans.ps1'
    }

    It 'rejects FailOnExemptionError combined with <Switch>' -ForEach @(
        @{ Switch = 'FailOnMissingExemptionAssignment' }
        @{ Switch = 'FailOnMissingExemptionScope' }
    ) {
        # An empty definitions folder makes the script fail fast, with a different error, if the check is missing.
        $arguments = @{ FailOnExemptionError = $true; $Switch = $true; PacEnvironmentSelector = 'tenant'; DefinitionsRootFolder = $TestDrive; OutputFolder = $TestDrive }

        { & $script:scriptPath @arguments } | Should -Throw "*can't be combined*"
    }
}
