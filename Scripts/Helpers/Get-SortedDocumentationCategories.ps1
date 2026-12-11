function Get-SortedDocumentationCategories {
    [CmdletBinding()]
    param (
        [array] $EnvironmentCategories,
        [hashtable] $PolicyAssignments
    )

    # documentAllAssignments builds its categories and their assignments from hashtables, whose order changes from run to run.
    # Sort the categories by name, with the Tenant Root Group first, and each category's assignments by display name and id.
    $sortedCategories = @($EnvironmentCategories | Sort-Object -Property { $_.environmentCategory -ne "Tenant Root Group" }, { $_.environmentCategory })
    foreach ($category in $sortedCategories) {
        $category.representativeAssignments = @($category.representativeAssignments | Sort-Object -Property { $PolicyAssignments.($_.id).properties.displayName }, { $_.id })
    }
    return , $sortedCategories
}
