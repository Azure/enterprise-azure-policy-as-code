function Set-DefaultDeployedByMetadata {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary] $Metadata,

        [AllowNull()]
        [string] $DefaultDeployedBy
    )

    if ([string]::IsNullOrEmpty($Metadata.deployedBy)) {
        $Metadata.deployedBy = $DefaultDeployedBy
    }
}
