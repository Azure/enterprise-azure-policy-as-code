BeforeAll {
    . (Join-Path $PSScriptRoot '../../../Scripts/Helpers/Set-DefaultDeployedByMetadata.ps1')
}

Describe 'Set-DefaultDeployedByMetadata' {
    It 'sets the default when deployedBy is missing' {
        $metadata = @{}

        Set-DefaultDeployedByMetadata -Metadata $metadata -DefaultDeployedBy 'epac/test'

        $metadata.deployedBy | Should -Be 'epac/test'
    }

    It 'sets the default when deployedBy is null or empty' {
        $nullMetadata = @{ deployedBy = $null }
        $emptyMetadata = @{ deployedBy = '' }

        Set-DefaultDeployedByMetadata -Metadata $nullMetadata -DefaultDeployedBy 'epac/test'
        Set-DefaultDeployedByMetadata -Metadata $emptyMetadata -DefaultDeployedBy 'epac/test'

        $nullMetadata.deployedBy | Should -Be 'epac/test'
        $emptyMetadata.deployedBy | Should -Be 'epac/test'
    }

    It 'preserves a non-empty deployedBy value' {
        $metadata = @{ deployedBy = 'external-tool' }

        Set-DefaultDeployedByMetadata -Metadata $metadata -DefaultDeployedBy 'epac/test'

        $metadata.deployedBy | Should -Be 'external-tool'
    }
}
