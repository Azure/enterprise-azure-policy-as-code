<#
.SYNOPSIS 
    Builds documentation from instructions in policyDocumentations folder reading the deployed Policy Resources from the EPAC environment.   

.PARAMETER DefinitionsRootFolder
    Definitions folder path. Defaults to environment variable `$env:PAC_DEFINITIONS_FOLDER or './Definitions'.

.PARAMETER OutputFolder
    Output Folder. Defaults to environment variable `$env:PAC_OUTPUT_FOLDER or './Outputs'.

.PARAMETER WindowsNewLineCells
    Formats CSV multi-object cells to use new lines and saves it as UTF-8 with BOM - works only fro Excel in Windows. Default uses commas to separate array elements within a cell

.PARAMETER Interactive
    Set to false if used non-interactive

.PARAMETER SuppressConfirmation
    Suppresses prompt for confirmation to delete existing file in interactive mode

.PARAMETER IncludeManualPolicies
    Include Policies with effect Manual. Default: do not include Policies with effect Manual.

.PARAMETER StrictMode
    When enabled (default), the script will fail with an error if Policy Definitions referenced by assignments are not found. When disabled, shows warnings and continues.

.PARAMETER FileName
    Optional documentation definition file name or array of names to process. Accepts a single file, a relative path, or an array of files. When supplied, the script skips per-file confirmation prompts.

.EXAMPLE
    Build-PolicyDocumentation.ps1 -DefinitionsRootFolder "C:\PAC\Definitions" -OutputFolder "C:\PAC\Output" -Interactive
    Builds documentation from instructions in policyDocumentations folder reading the deployed Policy Resources from the EPAC environment.

.EXAMPLE
    Build-PolicyDocumentation.ps1 -Interactive
    Builds documentation from instructions in policyDocumentations folder reading the deployed Policy Resources from the EPAC environment. The script prompts for the PAC environment and uses the default definitions and output folders.

.EXAMPLE
    Build-PolicyDocumentation.ps1 -DefinitionsRootFolder "C:\PAC\Definitions" -OutputFolder "C:\PAC\Output" -Interactive -SuppressConfirmation
    Builds documentation from instructions in policyDocumentations folder reading the deployed Policy Resources from the EPAC environment. The script prompts for the PAC environment and uses the default definitions and output folders. It suppresses prompt for confirmation to delete existing file in interactive mode.

.EXAMPLE
Build-PolicyDocumentation.ps1 -DefinitionsRootFolder "C:\PAC\Definitions" -OutputFolder "C:\PAC\Output" -FileName "general-report.jsonc"
Builds documentation for only the specified documentation definition file without prompting for each file in the folder.

.EXAMPLE
Build-PolicyDocumentation.ps1 -DefinitionsRootFolder "C:\PAC\Definitions" -OutputFolder "C:\PAC\Output" -FileName @("general-report.jsonc", "security-report.json")
Builds documentation for multiple specific documentation definition files without prompting for each file.

.EXAMPLE
Build-PolicyDocumentation.ps1 -StrictMode:$false
Builds documentation in non-strict mode. The script will show warnings and continue if any Policy Definitions referenced by assignments are not found, instead of failing with an error.

.LINK
    https://azure.github.io/enterprise-azure-policy-as-code/#deployment-scripts
    https://azure.github.io/enterprise-azure-policy-as-code/operational-scripts/#build-policyassignmentdocumentationps1
#>

[CmdletBinding()]
param (
    [Parameter(Mandatory = $false, HelpMessage = "Definitions folder path. Defaults to environment variable `$env:PAC_DEFINITIONS_FOLDER or './Definitions'.")]
    [string]$DefinitionsRootFolder,

    [Parameter(Mandatory = $false, HelpMessage = "Output Folder. Defaults to environment variable `$env:PAC_OUTPUT_FOLDER or './Outputs'.")]
    [string] $OutputFolder,

    [Parameter(Mandatory = $false, HelpMessage = "Formats CSV multi-object cells to use new lines and saves it as UTF-8 with BOM - works only fro Excel in Windows. Default uses commas to separate array elements within a cell")]
    [switch] $WindowsNewLineCells,

    [Parameter(Mandatory = $false, HelpMessage = "Set to false if used non-interactive")]
    [bool] $Interactive = $true,

    [Parameter(Mandatory = $false, HelpMessage = "Suppresses prompt for confirmation of each file in interactive mode")]
    [switch] $SuppressConfirmation,

    [Parameter(Mandatory = $false, HelpMessage = "Include Policies with effect Manual. Default: do not include Policies with effect Manual.")]
    [switch] $IncludeManualPolicies,

    [Parameter(Mandatory = $false, HelpMessage = "Include if using a PAT token for pushing to ADO Wiki.")]
    [string] $WikiClonePat,

    [Parameter(Mandatory = $false, HelpMessage = "Include if using a pre configured SPN for pushing to ADO Wiki.")]
    [switch] $WikiSPN,

    [parameter(Mandatory = $false, HelpMessage = "Defines which Policy as Code (PAC) environment we are using, if omitted, the script prompts for a value. The values are read from `$DefinitionsRootFolder/global-settings.jsonc.", Position = 0)]
    [string] $pacSelector,

    [parameter(Mandatory = $false, HelpMessage = "Optional documentation definition file name or array of names to process. Values can be a file name, relative path, or full path and, when supplied, the script skips per-file confirmation prompts.")]
    [Alias('FileNames', 'Files', 'DocumentationFiles')]
    [string[]] $FileName,

    [parameter(Mandatory = $false, HelpMessage = "Will only document assignments that are managed by your defined PAC Owner", Position = 0)]
    [switch] $OnlyCheckManagedAssignments,

    [parameter(Mandatory = $false, HelpMessage = "When enabled, the script will fail with an error if Policy Definitions referenced by assignments are not found. When disabled, shows warnings and continues.")]
    [switch] $StrictMode = $false
)

# Dot Source Helper Scripts
. "$PSScriptRoot/../Helpers/Add-HelperScripts.ps1"

#region Initialize

$InformationPreference = 'Continue'
$globalSettings = Get-GlobalSettings -DefinitionsRootFolder $DefinitionsRootFolder -OutputFolder $OutputFolder
$definitionsFolder = $globalSettings.policyDocumentationsFolder
$selectedDocumentationFolder = $definitionsFolder
$documentationSubfolders = Get-ChildItem -Path $definitionsFolder -Directory -ErrorAction SilentlyContinue
$pacEnvironments = $globalSettings.pacEnvironments
$outputPath = "$($globalSettings.outputFolder)/policy-documentation"
if (-not (Test-Path $outputPath)) {
    New-Item $outputPath -Force -ItemType directory
}
$outputPathServices = "$($globalSettings.outputFolder)/policy-documentation/services"
if (-not (Test-Path $outputPathServices)) {
    New-Item $outputPathServices -Force -ItemType directory
}
else {
    Get-ChildItem -Path $outputPathServices -File | Remove-Item
}

# Telemetry
if ($globalSettings.telemetryEnabled) {
    Write-ModernStatus -Message "Telemetry is enabled" -Status "info" -Indent 2
    Submit-EPACTelemetry -Cuapid "pid-2dc29bae-2448-4d7f-b911-418421e83900" -DeploymentRootScope $pacEnvironment.deploymentRootScope
}
else {
    Write-ModernStatus -Message "Telemetry is disabled" -Status "info" -Indent 2
}

# Caching information to optimize different outputs
$cachedPolicyResourceDetails = @{}
$cachedAssignmentsDetails = @{}
$currentPacEnvironmentSelector = ""
$pacEnvironment = $null

#endregion Initialize

Write-ModernSection -Title "Processing Documentation Definitions" -Color Blue
if ($documentationSubfolders -and $documentationSubfolders.Count -gt 0) {
    if ($documentationSubfolders.Count -eq 1 -and -not $pacSelector) {
        $selectedDocumentationFolder = $documentationSubfolders[0].FullName
        Write-ModernStatus -Message "Found one subfolder; selecting '$($documentationSubfolders[0].Name)'" -Status "info" -Indent 2
    }
    elseif ($pacSelector) {
        $matchFolder = $documentationSubfolders | Where-Object { $_.Name -eq $pacSelector }
        if ($null -ne $matchFolder) {
            $selectedDocumentationFolder = $matchFolder.FullName
            Write-ModernStatus -Message "Selecting subfolder '$pacSelector' for documentation" -Status "info" -Indent 2
        }
        else {
            Write-Error "pacSelector '$pacSelector' does not match any subfolder under policyDocumentations." -ErrorAction Stop
        }
    }
    else {
        Write-Error "Multiple documentation subfolders found. Provide -PacSelector to choose one." -ErrorAction Stop
    }
}

Write-ModernStatus -Message "Source folder: $selectedDocumentationFolder" -Status "info" -Indent 2
if (!(Test-Path $selectedDocumentationFolder -PathType Container)) {
    Write-Error "Policy documentation specification folder 'policyDocumentations not found.  This EPAC instance cannot generate documentation." -ErrorAction Stop
}

$filesRaw = @()
$filesRaw += Get-ChildItem -Path $selectedDocumentationFolder -Recurse -File -Filter "*.jsonc"
$filesRaw += Get-ChildItem -Path $selectedDocumentationFolder -Recurse -File -Filter "*.json"
$files = @()
$files += ($filesRaw  | Sort-Object -Property Name)
if ($files.Length -gt 0) {
    Write-ModernStatus -Message "Found $($files.Length) documentation definition files" -Status "success" -Indent 2
}
else {
    Write-Error "No documentation definition files found!" -ErrorAction Stop
}

if ($FileName) {
    $requestedFiles = @($FileName)
    $matchedFiles = @()
    foreach ($requestedFile in $requestedFiles) {
        $requestRelativePath = $requestedFile
        $resolvedFile = $null

        if ([System.IO.Path]::IsPathRooted($requestedFile)) {
            $resolvedFile = (Resolve-Path -Path $requestedFile -ErrorAction SilentlyContinue)
        }
        else {
            $candidatePaths = @(
                (Join-Path -Path $selectedDocumentationFolder -ChildPath $requestedFile),
                (Join-Path -Path (Get-Location).Path -ChildPath $requestedFile),
                $requestedFile
            )
            foreach ($candidatePath in $candidatePaths) {
                $resolvedFile = Resolve-Path -Path $candidatePath -ErrorAction SilentlyContinue
                if ($resolvedFile) {
                    break
                }
            }
        }

        $match = $files | Where-Object {
            $_.Name -eq $requestRelativePath -or
            $_.FullName -eq $resolvedFile.Path -or
            $_.FullName -eq (Join-Path $selectedDocumentationFolder $requestRelativePath) -or
            $_.FullName -like "*$([System.Text.RegularExpressions.Regex]::Escape($requestRelativePath))"
        } | Select-Object -First 1

        if (-not $match) {
            Write-Error "Documentation file '$requestedFile' was not found in '$selectedDocumentationFolder'." -ErrorAction Stop
        }

        $matchedFiles += $match
    }

    $files = @($matchedFiles | Sort-Object -Property FullName -Unique)
    $selectedFileNames = ($files | ForEach-Object { $_.Name }) -join ', '
    Write-ModernStatus -Message "Processing selected file(s): $selectedFileNames" -Status "info" -Indent 2
}

$processAllFiles = $FileName -or (-not $Interactive) -or $SuppressConfirmation -or $files.Length -eq 1
foreach ($file in $files) {

    $processThisFile = $processAllFiles
    if (-not $processAllFiles) {
        $title = "Process documentation definition file '$($file.Name)'"
        $message = "Do you want to process the file?"

        $yes = New-Object System.Management.Automation.Host.ChoiceDescription "&Yes", `
            "Process the current file."
        $all = New-Object System.Management.Automation.Host.ChoiceDescription "&All", `
            "Process remaining files files in folder '$definitionsFolder'."
        $skip = New-Object System.Management.Automation.Host.ChoiceDescription "&Skip", `
            "Skip processing this file."
        $options = [System.Management.Automation.Host.ChoiceDescription[]]($yes, $skip, $all)
        $result = $Host.UI.PromptForChoice($title, $message, $options, 0)
        switch ($result) {
            0 {
                $processThisFile = $true
            }
            1 {
                $processThisFile = $false
                Write-ModernStatus -Message "Skipping file: $($file.Name)" -Status "skip" -Indent 4
            }
            2 {
                $processThisFile = $true
                $processAllFiles = $true
            }
        }
    }

    if ($processThisFile) {
        Write-ModernStatus -Message "Reading and processing: $($file.Name)" -Status "info" -Indent 4
        $json = Get-Content -Path $file.FullName -Raw -ErrorAction Stop
        try {
            $documentationSpec = $json | ConvertFrom-Json
        }
        catch {
            Write-Error "Assignment JSON file '$($file.Name)' is not valid." -ErrorAction Stop
        }
        
        if (-not ($documentationSpec.documentAssignments -or $documentationSpec.documentPolicySets)) {
            Write-Error "JSON document must contain 'documentAssignments' and/or 'documentPolicySets' element(s)." -ErrorAction Stop
        }

        # If processing a documentation subfolder, filter entries to matching pacEnvironment
        $selectedFolderName = (Split-Path -Leaf $selectedDocumentationFolder)
        $inSubfolder = ($selectedDocumentationFolder -ne $definitionsFolder)
        if ($inSubfolder) {
            # Filter documentPolicySets to only entries where pacEnvironment matches folder name
            if ($null -ne $documentationSpec.documentPolicySets) {
                $origCount = $documentationSpec.documentPolicySets.Count
                $documentationSpec.documentPolicySets = $documentationSpec.documentPolicySets | Where-Object { $_.pacEnvironment -eq $selectedFolderName }
                $newCount = if ($documentationSpec.documentPolicySets) { $documentationSpec.documentPolicySets.Count } else { 0 }
                if ($newCount -ne $origCount) {
                    Write-ModernStatus -Message "Filtered documentPolicySets by folder '$selectedFolderName' (kept $newCount of $origCount)" -Status "info" -Indent 4
                }
            }

            # Filter documentAllAssignments to only entries where pacEnvironment matches folder name
            if ($null -ne $documentationSpec.documentAssignments -and $null -ne $documentationSpec.documentAssignments.documentAllAssignments) {
                $docAll = $documentationSpec.documentAssignments.documentAllAssignments
                if ($docAll -is [array]) {
                    $origCount = $docAll.Count
                    $docAll = $docAll | Where-Object { $_.pacEnvironment -eq $selectedFolderName }
                    $newCount = $docAll.Count
                    if ($newCount -ne $origCount) {
                        Write-ModernStatus -Message "Filtered documentAllAssignments by folder '$selectedFolderName' (kept $newCount of $origCount)" -Status "info" -Indent 4
                    }
                }
                else {
                    if ($docAll.pacEnvironment -ne $selectedFolderName) {
                        Write-ModernStatus -Message "documentAllAssignments pacEnvironment '$($docAll.pacEnvironment)' does not match folder '$selectedFolderName'; skipping." -Status "skip" -Indent 4
                        $docAll = @()
                    }
                    else {
                        # Normalize to array for downstream processing consistency
                        $docAll = @($docAll)
                        Write-ModernStatus -Message "documentAllAssignments matches folder '$selectedFolderName'" -Status "info" -Indent 4
                    }
                }
                $documentationSpec.documentAssignments.documentAllAssignments = $docAll
            }
        }
        elseif ($pacSelector) {
            # Filter entries to matching pacEnvironment when not in a subfolder but selector provided
            if ($null -ne $documentationSpec.documentPolicySets) {
                $origCount = $documentationSpec.documentPolicySets.Count
                $documentationSpec.documentPolicySets = $documentationSpec.documentPolicySets | Where-Object { $_.pacEnvironment -eq $pacSelector }
                $newCount = if ($documentationSpec.documentPolicySets) { $documentationSpec.documentPolicySets.Count } else { 0 }
                Write-ModernStatus -Message "Filtered documentPolicySets by selector '$pacSelector' (kept $newCount of $origCount)" -Status "info" -Indent 4
            }

            if ($null -ne $documentationSpec.documentAssignments -and $null -ne $documentationSpec.documentAssignments.documentAllAssignments) {
                $docAll = $documentationSpec.documentAssignments.documentAllAssignments
                if ($docAll -is [array]) {
                    $origCount = $docAll.Count
                    $docAll = $docAll | Where-Object { $_.pacEnvironment -eq $pacSelector }
                    $newCount = $docAll.Count
                    if ($newCount -ne $origCount) {
                        Write-ModernStatus -Message "Filtered documentAllAssignments by selector '$pacSelector' (kept $newCount of $origCount)" -Status "info" -Indent 4
                    }
                }
                else {
                    if ($docAll.pacEnvironment -ne $pacSelector) {
                        Write-ModernStatus -Message "documentAllAssignments pacEnvironment '$($docAll.pacEnvironment)' does not match selector '$pacSelector'; skipping." -Status "skip" -Indent 4
                        $docAll = @()
                    }
                    else {
                        # Normalize to array for downstream processing consistency
                        $docAll = @($docAll)
                        Write-ModernStatus -Message "documentAllAssignments matches selector '$pacSelector'" -Status "info" -Indent 4
                    }
                }
                $documentationSpec.documentAssignments.documentAllAssignments = $docAll
            }
        }

        # Capture optional global documentation defaults
        $globalDocDefaults = $documentationSpec.globalDocumentationSpecifications

        $documentPolicySets = $documentationSpec.documentPolicySets
        if ($documentPolicySets -and $documentPolicySets.Count -gt 0) {
            $pacEnvironment = $null
            foreach ($documentPolicySetEntry in $documentPolicySets) {
                $pacEnvironmentSelector = $documentPolicySetEntry.pacEnvironment
                if (-not $pacEnvironmentSelector) {
                    Write-Error "documentPolicySet entry does not specify pacEnvironment." -ErrorAction Stop
                }

                $fileNameStem = $documentPolicySetEntry.fileNameStem
                if (-not $fileNameStem) {
                    Write-Error "documentPolicySet entry does not specify fileNameStem." -ErrorAction Stop
                }

                $title = $documentPolicySetEntry.title
                if (-not $title) {
                    Write-Error "documentPolicySet entry does not specify title." -ErrorAction Stop
                }

                if ($documentPolicySetEntry.initiatives) {
                    Write-Error "Legacy field `"initiatives`" used, change to `"policySets`"." -ErrorAction Stop
                }
                $policySets = $documentPolicySetEntry.policySets
                if (-not $policySets -or $policySets.Count -eq 0) {
                    Write-Error "documentPolicySet entry does not specify required policySets array entry." -ErrorAction Stop
                }

                # Load pacEnvironment if not already loaded
                if (-not $cachedPolicyResourceDetails.ContainsKey($pacEnvironmentSelector)) {
                    if ($currentPacEnvironmentSelector -ne $pacEnvironmentSelector) {
                        $currentPacEnvironmentSelector = $pacEnvironmentSelector
                        $pacEnvironment = Switch-PacEnvironment `
                            -PacEnvironmentSelector $currentPacEnvironmentSelector `
                            -PacEnvironments $pacEnvironments `
                            -Interactive $Interactive
                    }
                }

                # Retrieve Policies and PolicySets for current pacEnvironment from cache or from Azure
                $policyResourceDetails = Get-AzPolicyResourcesDetails `
                    -PacEnvironmentSelector $pacEnvironmentSelector `
                    -PacEnvironment $pacEnvironment `
                    -CachedPolicyResourceDetails $cachedPolicyResourceDetails
                $policySetDetails = $policyResourceDetails.policySets

                # Calculate itemList
                $itemArrayList = [System.Collections.ArrayList]::new()
                if ($null -ne $policySets -and $policySets.Count -gt 0) {
                    foreach ($policySet in $policySets) {
                        $id = $policySet.id
                        $name = $policySet.name
                        if ($null -eq $id -xor $null -eq $name) {
                            $id = Confirm-PolicySetDefinitionUsedExists `
                                -Id $id `
                                -Name $name `
                                -PolicyDefinitionsScopes $PacEnvironment.policyDefinitionsScopes `
                                -AllPolicySetDefinitions $policySetDetails
                        }
                        else {
                            Write-Error "documentPolicySet:policySet entry must contain a name or an id field and not both" -ErrorAction Stop
                        }
                        $itemEntry = @{
                            shortName    = $policySet.shortName
                            itemId       = $id
                            policySetId  = $id
                            assignmentId = $null
                        }
                        $null = $itemArrayList.Add($itemEntry)
                    }
                }
                else {
                    Write-Error "documentPolicySet entry does not specify a policySets array or policySets array is empty" -ErrorAction Stop
                }
                $itemList = $itemArrayList.ToArray()

                # flatten structure and reconcile most restrictive effect for each policy
                $flatPolicyList = Convert-PolicyResourcesDetailsToFlatList-Documentation `
                    -ItemList $itemList `
                    -Details $policySetDetails

                # Apply global defaults for shared documentation properties (specific entry overrides)
                if ($null -ne $globalDocDefaults) {
                    $sharedProps = @(
                        'markdownAddToc',
                        'markdownAdoWiki',
                        'markdownAdoWikiConfig',
                        'markdownNoEmbeddedHtml',
                        'markdownIncludeComplianceGroupNames',
                        'markdownSuppressParameterSection',
                        'markdownMaxParameterLength'
                    )
                    foreach ($prop in $sharedProps) {
                        $hasMember = $null -ne ($documentPolicySetEntry | Get-Member -Name $prop -MemberType NoteProperty)
                        $currentVal = if ($hasMember) { $documentPolicySetEntry.$prop } else { $null }
                        if ($null -eq $currentVal -and $null -ne $globalDocDefaults.$prop) {
                            if ($hasMember) {
                                $documentPolicySetEntry.$prop = $globalDocDefaults.$prop
                            }
                            else {
                                $documentPolicySetEntry | Add-Member -MemberType NoteProperty -Name $prop -Value $globalDocDefaults.$prop
                            }
                        }
                    }
                }

                # Print documentation
                Out-DocumentationForPolicySets `
                    -OutputPath $outputPath `
                    -WindowsNewLineCells:$WindowsNewLineCells `
                    -DocumentationSpecification $documentPolicySetEntry `
                    -ItemList $itemList `
                    -EnvironmentColumnsInCsv $environmentColumnsInCsv `
                    -PolicySetDetails $policySetDetails `
                    -FlatPolicyList $flatPolicyList `
                    -IncludeManualPolicies:$IncludeManualPolicies `
                    -WikiClonePat:$WikiClonePat `
                    -WikiSPN:$WikiSPN
            }
        }

        # Process instructions to document Assignments
        if ($documentationSpec.documentAssignments -and !$documentationSpec.documentAssignments.documentAllAssignments) {
            $documentAssignments = $documentationSpec.documentAssignments
            $environmentCategories = $documentAssignments.environmentCategories

            # Process assignments for every environmentCategory specified
            [hashtable] $assignmentsByEnvironment = @{}
            foreach ($environmentCategoryEntry in $environmentCategories) {
                if (-not $environmentCategoryEntry.pacEnvironment) {
                    Write-Error "JSON document does not contain the required 'pacEnvironment' element." -ErrorAction Stop
                }
                # Load pacEnvironment
                $pacEnvironmentSelector = $environmentCategoryEntry.pacEnvironment
                if ($currentPacEnvironmentSelector -ne $pacEnvironmentSelector) {
                    $currentPacEnvironmentSelector = $pacEnvironmentSelector
                    $pacEnvironment = Switch-PacEnvironment `
                        -PacEnvironmentSelector $currentPacEnvironmentSelector `
                        -PacEnvironments $pacEnvironments `
                        -Interactive $Interactive
                }

                # Retrieve Policies and PolicySets for current pacEnvironment from cache or from Azure
                $policyResourceDetails = Get-AzPolicyResourcesDetails `
                    -PacEnvironmentSelector $currentPacEnvironmentSelector `
                    -PacEnvironment $pacEnvironment `
                    -CachedPolicyResourceDetails $cachedPolicyResourceDetails

                # Retrieve assignments and process information or retrieve from cache is assignment previously processed
                $assignmentArray = $environmentCategoryEntry.representativeAssignments

                $itemList, $assignmentsDetails = Get-PolicyAssignmentsDetails `
                    -PacEnvironmentSelector $currentPacEnvironmentSelector `
                    -AssignmentArray $assignmentArray `
                    -PolicyResourceDetails $policyResourceDetails `
                    -CachedAssignmentsDetails $cachedAssignmentsDetails `
                    -StrictMode:$StrictMode

                # Flatten Policy lists in Assignments and reconcile the most restrictive effect for each Policy
                $flatPolicyList = Convert-PolicyResourcesDetailsToFlatList-Documentation `
                    -ItemList $itemList `
                    -Details $assignmentsDetails

                # Store results of processing and flattening for use in document generation
                $null = $assignmentsByEnvironment.Add($environmentCategoryEntry.environmentCategory, @{
                        pacEnvironmentSelector = $currentPacEnvironmentSelector
                        scopes                 = $environmentCategoryEntry.scopes
                        itemList               = $itemList
                        assignmentsDetails     = $assignmentsDetails
                        flatPolicyList         = $flatPolicyList
                    }
                )
            }
            # Build documents
            $documentationSpecifications = $documentAssignments.documentationSpecifications
            # Fallback: synthesize specification from global defaults when missing
            if (-not $documentationSpecifications) {
                if ($null -ne $globalDocDefaults) {
                    $envCategoriesArray = @()
                    foreach ($categoryName in $assignmentsByEnvironment.Keys) {
                        $envCategoriesArray += $categoryName
                    }
                    $generatedSpec = New-Object PSObject -Property @{
                        fileNameStem                        = $globalDocDefaults.fileNameStem
                        environmentCategories               = $envCategoriesArray
                        title                               = $globalDocDefaults.title
                        markdownAddToc                      = if ($null -ne $globalDocDefaults.markdownAddToc) { $globalDocDefaults.markdownAddToc } else { $null }
                        markdownAdoWiki                     = if ($null -ne $globalDocDefaults.markdownAdoWiki) { $globalDocDefaults.markdownAdoWiki } else { $null }
                        markdownAdoWikiConfig               = if ($null -ne $globalDocDefaults.markdownAdoWikiConfig) { $globalDocDefaults.markdownAdoWikiConfig } else { $null }
                        markdownNoEmbeddedHtml              = if ($null -ne $globalDocDefaults.markdownNoEmbeddedHtml) { $globalDocDefaults.markdownNoEmbeddedHtml } else { $null }
                        markdownIncludeComplianceGroupNames = if ($null -ne $globalDocDefaults.markdownIncludeComplianceGroupNames) { $globalDocDefaults.markdownIncludeComplianceGroupNames } else { $null }
                        markdownSuppressParameterSection    = if ($null -ne $globalDocDefaults.markdownSuppressParameterSection) { $globalDocDefaults.markdownSuppressParameterSection } else { $null }
                        markdownMaxParameterLength          = if ($null -ne $globalDocDefaults.markdownMaxParameterLength) { $globalDocDefaults.markdownMaxParameterLength } else { $null }
                    }
                    if (-not $generatedSpec.fileNameStem -or -not $generatedSpec.title) {
                        Write-Error "When documentationSpecifications is omitted, globalDocumentationSpecifications must provide fileNameStem and title." -ErrorAction Stop
                    }
                    $documentationSpecifications = @($generatedSpec)
                }
                else {
                    Write-Error "documentationSpecifications is required unless globalDocumentationSpecifications is provided." -ErrorAction Stop
                }
            }
            foreach ($documentationSpecification in $documentationSpecifications) {
                # Apply global defaults for shared documentation properties (specific entry overrides)
                if ($null -ne $globalDocDefaults) {
                    $sharedProps = @(
                        'markdownAddToc',
                        'markdownAdoWiki',
                        'markdownAdoWikiConfig',
                        'markdownNoEmbeddedHtml',
                        'markdownIncludeComplianceGroupNames',
                        'markdownSuppressParameterSection',
                        'markdownMaxParameterLength'
                    )
                    foreach ($prop in $sharedProps) {
                        $hasMember = $null -ne ($documentationSpecification | Get-Member -Name $prop -MemberType NoteProperty)
                        $currentVal = if ($hasMember) { $documentationSpecification.$prop } else { $null }
                        if ($null -eq $currentVal -and $null -ne $globalDocDefaults.$prop) {
                            if ($hasMember) {
                                $documentationSpecification.$prop = $globalDocDefaults.$prop
                            }
                            else {
                                $documentationSpecification | Add-Member -MemberType NoteProperty -Name $prop -Value $globalDocDefaults.$prop
                            }
                        }
                    }
                }
                $documentationType = $documentationSpecification.type
                if ($null -ne $documentationType) {
                    Write-ModernStatus -Message "Field documentationType ($documentationType) is deprecated" -Status "warning" -Indent 6
                }
                Out-DocumentationForPolicyAssignments `
                    -OutputPath $outputPath `
                    -OutputPathServices $outputPathServices `
                    -WindowsNewLineCells:$WindowsNewLineCells `
                    -DocumentationSpecification $documentationSpecification `
                    -AssignmentsByEnvironment $assignmentsByEnvironment `
                    -IncludeManualPolicies:$IncludeManualPolicies `
                    -PacEnvironments $pacEnvironments ` `
                    -WikiClonePat:$WikiClonePat `
                    -WikiSPN:$WikiSPN
            }
        }

        if ($documentationSpec.documentAssignments -and $documentationSpec.documentAssignments.documentAllAssignments) {
            # Guard: if filtered to empty, skip documentAllAssignments processing
            $docAllGuard = $documentationSpec.documentAssignments.documentAllAssignments
            if ($docAllGuard -is [array] -and $docAllGuard.Count -eq 0) {
                Write-ModernStatus -Message "No documentAllAssignments entries to process after filtering; skipping." -Status "skip" -Indent 4
                continue
            }
            # Load pacEnvironments from policy documentations folder
            $pacEnvironmentSelector = $documentationSpec.documentAssignments.documentAllAssignments.pacEnvironment

            # Check to see if PacSelector was passed as a parameter
            if ($pacSelector) {
                $pacEnvironmentSelector = $pacSelector
                $pacSelectorDocumentAllAssignments = $documentationSpec.documentAssignments.documentAllAssignments | Where-Object { $_.pacEnvironment -eq "$pacSelector" }
                $documentationSpec.documentAssignments.documentAllAssignments = $pacSelectorDocumentAllAssignments

                if ($null -eq $documentationSpec.documentAssignments.documentAllAssignments) {
                    Write-Error "Provided PacSelector '$pacSelector' not found in $($file.Name)!" -ErrorAction Stop
                }
            }

            # Check to see if PacSelector was not passed as a parameter but there are multiple pacEnvironments configured within documentAllAssignments
            if ($pacEnvironmentSelector.count -gt 1 -and $pacSelector -eq "") {
                Write-Error "Multiple 'pacEnvironments' found in $($file.Name) - Please provide parameter -PacSelector to specify the documentation needed to be created" -ErrorAction Stop
            }
            $pacEnvironment = Switch-PacEnvironment `
                -PacEnvironmentSelector $pacEnvironmentSelector `
                -PacEnvironments $pacEnvironments `
                -Interactive $Interactive

            # Retrieve Policies and PolicySets for current pacEnvironment from cache or from Azure
            $policyResourceDetails = Get-AzPolicyResourcesDetails `
                -PacEnvironmentSelector $pacEnvironmentSelector `
                -PacEnvironment $pacEnvironment `
                -CachedPolicyResourceDetails $cachedPolicyResourceDetails `
                -CollectAllPolicies

            # Create artificial Environment Categories based on Assignment Scope
            $environmentCategories = @()
            
            # Get the current documentAllAssignments configuration (could be object or array)
            $currentConfig = $documentationSpec.documentAssignments.documentAllAssignments
            if ($currentConfig -is [array]) {
                $excludeScopeTypes = $currentConfig[0].excludeScopeTypes
            }
            else {
                $excludeScopeTypes = $currentConfig.excludeScopeTypes
            }
            
            foreach ($key in $policyResourceDetails.policyAssignments.keys) {
                $scopeType = $policyResourceDetails.policyAssignments.$key.scopeType
                
                # Check if this scopeType should be excluded
                $shouldExcludeScope = $false
                if ($null -ne $excludeScopeTypes -and $scopeType -in $excludeScopeTypes) {
                    $shouldExcludeScope = $true
                }
                
                if (-not $shouldExcludeScope -and $environmentCategories.environmentCategory -notContains ($policyResourceDetails.policyAssignments.$key.scopeDisplayName)) {
                    $environmentCategories += New-Object PSObject -Property @{
                        pacEnvironment            = $pacEnvironmentSelector
                        environmentCategory       = $policyResourceDetails.policyAssignments.$key.scopeDisplayName
                        scopes                    = @($policyResourceDetails.policyAssignments.$key.scopeType + ": " + $policyResourceDetails.policyAssignments.$key.scopeDisplayName)
                        representativeAssignments = @()
                        scopeid                   = $policyResourceDetails.policyAssignments.$key.scope
                    }
                }
            }
            
            # Assignment by environmentCategory
            foreach ($environment in $environmentCategories) {
                foreach ($key in $policyResourceDetails.policyAssignments.keys) {
                    $scopeType = $policyResourceDetails.policyAssignments.$key.scopeType
                    
                    # Get the current documentAllAssignments configuration (could be object or array)
                    $currentConfig = $documentationSpec.documentAssignments.documentAllAssignments
                    if ($currentConfig -is [array]) {
                        $excludeScopeTypes = $currentConfig[0].excludeScopeTypes
                        $skipPolicyAssignments = $currentConfig[0].skipPolicyAssignments
                        $skipPolicyDefinitions = $currentConfig[0].skipPolicyDefinitions
                    }
                    else {
                        $excludeScopeTypes = $currentConfig.excludeScopeTypes
                        $skipPolicyAssignments = $currentConfig.skipPolicyAssignments
                        $skipPolicyDefinitions = $currentConfig.skipPolicyDefinitions
                    }
                    
                    # Check if this scopeType should be excluded
                    $shouldExcludeScope = $false
                    if ($null -ne $excludeScopeTypes -and $scopeType -in $excludeScopeTypes) {
                        $shouldExcludeScope = $true
                    }
                    
                    # Validate the categories match to the populate with an assignment
                    if (-not $shouldExcludeScope -and $environment.environmentCategory -eq $policyResourceDetails.policyAssignments.$key.scopeDisplayName) {   
                        # Validate it is not in our list of skipAssignments
                        if ($key -notin $skipPolicyAssignments) {
                            $defID = $policyResourceDetails.policyAssignments.$key.properties.policyDefinitionId
                            # Validate it is not in our list of skipPolicyDefinitions
                            if ($defID -notin $skipPolicyDefinitions) {
                                $suffix = [guid]::NewGuid().Guid.split("-")[0]
                                $environment.representativeAssignments += New-Object PSObject -Property @{
                                    shortName = $policyResourceDetails.policyAssignments.$key.name + "_" + $suffix
                                    id        = $policyResourceDetails.policyAssignments.$key.id
                                }
                            }
                        }
                    }
                }
            }

            # Set overrideEnvironmentCategory to false if does not exist
            if ($null -eq $documentationSpec.documentAssignments.documentAllAssignments.overrideEnvironmentCategory) {
                $overrideEnvironmentCategory = ""
            }
            else {
                $overrideEnvironmentCategory = $documentationSpec.documentAssignments.documentAllAssignments.overrideEnvironmentCategory 
            }

            # Update overrideEnvironmentCategory where applicable
            if (!$overrideEnvironmentCategory -eq "") {
                foreach ($environment in $environmentCategories) {
                    foreach ($category in $overrideEnvironmentCategory.PSObject.Properties) {
                        if ($environment.scopeid -in $category.Value) {
                            $environment.environmentCategory = $category.Name
                        }
                    }
                }
                $tempEnvironmentCategory = @()
                foreach ($envCategory in $environmentCategories) {
                    if ($envCategory.environmentCategory -notin $tempEnvironmentCategory.environmentCategory) {
                        $tempEnvironmentCategory += New-Object PSObject -Property @{
                            pacEnvironment            = $envCategory.pacEnvironment
                            environmentCategory       = $envCategory.environmentCategory
                            scopes                    = $envCategory.scopes
                            representativeAssignments = $envCategory.representativeAssignments
                            scopeid                   = $envCategory.scopeid
                        }
                    }
                    else {
                        $tempEnvironmentCategory | Where-Object { $_.environmentCategory -eq $envCategory.environmentCategory } | ForEach-Object { $_.scopes += $envCategory.scopes }
                        $tempEnvironmentCategory | Where-Object { $_.environmentCategory -eq $envCategory.environmentCategory } | ForEach-Object { $_.representativeAssignments += $envCategory.representativeAssignments }
                        $tempEnvironmentCategory | Where-Object { $_.environmentCategory -eq $envCategory.environmentCategory } | ForEach-Object { $_.scopeid = "Multiple" }
                    }
                }

                $environmentCategories = $tempEnvironmentCategory
            }

            # Logic to move Tenant Root group to the first entry / column on Markdown
            $tenantRootCategory = $environmentCategories | Where-Object { $_.environmentCategory -eq "Tenant Root Group" }
            if ($null -ne $tenantRootCategory) {
                $environmentCategories = $environmentCategories | Where-Object { $_.environmentCategory -ne "Tenant Root Group" }
                $environmentCategories = , $tenantRootCategory + $environmentCategories
            }

            $documentAssignments = $documentationSpec.documentAssignments
            # Check if the member already exists
            if ($documentAssignments | Get-Member -Name "environmentCategories" -MemberType NoteProperty) {
                $documentAssignments.environmentCategories = $environmentCategories
            }
            else {
                $documentAssignments | Add-Member -MemberType NoteProperty -Name "environmentCategories" -Value $environmentCategories
            }

            $envCategoriesArray = @()
            foreach ($category in $environmentCategories.environmentCategory) {
                $envCategoriesArray += $category
            }

            $tempDocumentationSpecifications = @()
            if ($null -ne $documentAssignments.documentationSpecifications) {
                $tempDocumentationSpecifications += New-Object PSObject -Property @{
                    fileNameStem               = $documentAssignments.documentationSpecifications.fileNameStem
                    environmentCategories      = $envCategoriesArray
                    title                      = $documentAssignments.documentationSpecifications.title
                    markdownAdoWiki            = $documentAssignments.documentationSpecifications.markdownAdoWiki
                    markdownAdoWikiConfig      = if ($null -ne $documentAssignments.documentationSpecifications.markdownAdoWikiConfig) { $documentAssignments.documentationSpecifications.markdownAdoWikiConfig }else { $null }
                    markdownMaxParameterLength = if ($null -ne $documentAssignments.documentationSpecifications.markdownMaxParameterLength) { $documentAssignments.documentationSpecifications.markdownMaxParameterLength }else { $null }
                }
            }
            else {
                # Synthesize from global defaults
                if ($null -ne $globalDocDefaults) {
                    $tempDocumentationSpecifications += New-Object PSObject -Property @{
                        fileNameStem               = $globalDocDefaults.fileNameStem
                        environmentCategories      = $envCategoriesArray
                        title                      = $globalDocDefaults.title
                        markdownAdoWiki            = if ($null -ne $globalDocDefaults.markdownAdoWiki) { $globalDocDefaults.markdownAdoWiki } else { $null }
                        markdownAdoWikiConfig      = if ($null -ne $globalDocDefaults.markdownAdoWikiConfig) { $globalDocDefaults.markdownAdoWikiConfig } else { $null }
                        markdownMaxParameterLength = if ($null -ne $globalDocDefaults.markdownMaxParameterLength) { $globalDocDefaults.markdownMaxParameterLength } else { $null }
                    }
                    if (-not $tempDocumentationSpecifications[0].fileNameStem -or -not $tempDocumentationSpecifications[0].title) {
                        Write-Error "When documentationSpecifications is omitted, globalDocumentationSpecifications must provide fileNameStem and title." -ErrorAction Stop
                    }
                }
                else {
                    Write-Error "documentationSpecifications is required unless globalDocumentationSpecifications is provided." -ErrorAction Stop
                }
            }

            if ($documentAssignments | Get-Member -Name "documentationSpecifications" -MemberType NoteProperty) {
                $documentAssignments.documentationSpecifications = $tempDocumentationSpecifications
            }
            else {
                $documentAssignments | Add-Member -MemberType NoteProperty -Name "documentationSpecifications" -Value $tempDocumentationSpecifications
            }

            [hashtable] $assignmentsByEnvironment = @{}
            foreach ($environmentCategoryEntry in $environmentCategories) {
                if (-not $environmentCategoryEntry.pacEnvironment) {
                    Write-Error "JSON document does not contain the required 'pacEnvironment' element." -ErrorAction Stop
                }

                # Retrieve assignments and process information or retrieve from cache is assignment previously processed
                $assignmentArray = $environmentCategoryEntry.representativeAssignments

                $itemList, $assignmentsDetails = Get-PolicyAssignmentsDetails `
                    -PacEnvironmentSelector $currentPacEnvironmentSelector `
                    -AssignmentArray $assignmentArray `
                    -PolicyResourceDetails $policyResourceDetails `
                    -CachedAssignmentsDetails $cachedAssignmentsDetails `
                    -StrictMode:$StrictMode

                # Remove entries if not managed by PAC
                if ($OnlyCheckManagedAssignments) {
    
                    # Collect keys to remove
                    $keysToRemove = @()
                    foreach ($key in $assignmentsDetails.Keys) {
                        $pacOwner = $assignmentsDetails[$key].assignment.pacOwner
                        if ($pacOwner -eq "unknownOwner" -or $pacOwner -eq "otherPac") {
                            $keysToRemove += $key
                        }
                    }

                    # Remove the entries from assignmentsDetails
                    foreach ($key in $keysToRemove) {
                        $assignmentsDetails.Remove($key)
                    }

                    # Remove the entries from ItemList
                    $itemList = $itemList | Where-Object { $_.assignmentId -notin $keysToRemove }
                }

                # $assignmentsDetails is shared by all categories of the pacEnvironment; $itemList holds this category's assignments
                If (@($itemList).Count -eq 0) {
                    Write-ModernStatus -Message "No assignments left to document for pacEnvironment '$($environmentCategoryEntry.pacEnvironment)' in environment category '$($environmentCategoryEntry.environmentCategory)'. Skipping this category." -Status "warning" -Indent 4
                    continue
                }

                # Flatten Policy lists in Assignments and reconcile the most restrictive effect for each Policy
                $flatPolicyList = Convert-PolicyResourcesDetailsToFlatList-Documentation `
                    -ItemList $itemList `
                    -Details $assignmentsDetails

                # Store results of processing and flattening for use in document generation
                $null = $assignmentsByEnvironment.Add($environmentCategoryEntry.environmentCategory, @{
                        pacEnvironmentSelector = $currentPacEnvironmentSelector
                        scopes                 = $environmentCategoryEntry.scopes
                        itemList               = $itemList
                        assignmentsDetails     = $assignmentsDetails
                        flatPolicyList         = $flatPolicyList
                    }
                )
            }
            # Build documents
            $documentationSpecifications = $documentAssignments.documentationSpecifications
            foreach ($documentationSpecification in $documentationSpecifications) {
                # Check to see if naming contains prefix for file name
                if ($documentationSpec.documentAssignments.documentAllAssignments.fileNameStemPrefix) {
                    $documentationSpecification.fileNameStem = $documentationSpec.documentAssignments.documentAllAssignments.fileNameStemPrefix + "-" + $documentationSpecification.fileNameStem
                }

                # Apply global defaults for shared documentation properties (specific entry overrides)
                if ($null -ne $globalDocDefaults) {
                    $sharedProps = @(
                        'markdownAddToc',
                        'markdownAdoWiki',
                        'markdownAdoWikiConfig',
                        'markdownNoEmbeddedHtml',
                        'markdownIncludeComplianceGroupNames',
                        'markdownSuppressParameterSection',
                        'markdownMaxParameterLength'
                    )
                    foreach ($prop in $sharedProps) {
                        $hasMember = $null -ne ($documentationSpecification | Get-Member -Name $prop -MemberType NoteProperty)
                        $currentVal = if ($hasMember) { $documentationSpecification.$prop } else { $null }
                        if ($null -eq $currentVal -and $null -ne $globalDocDefaults.$prop) {
                            if ($hasMember) {
                                $documentationSpecification.$prop = $globalDocDefaults.$prop
                            }
                            else {
                                $documentationSpecification | Add-Member -MemberType NoteProperty -Name $prop -Value $globalDocDefaults.$prop
                            }
                        }
                    }
                }

                $documentationType = $documentationSpecification.type
                if ($null -ne $documentationType) {
                    Write-ModernStatus -Message "Field documentationType ($documentationType) is deprecated" -Status "warning" -Indent 6
                }

                # Leave out the categories skipped above for having no assignments to document
                $documentationSpecification.environmentCategories = @($documentationSpecification.environmentCategories | Where-Object { $assignmentsByEnvironment.ContainsKey($_) })
                if ($documentationSpecification.environmentCategories.Count -eq 0) {
                    Write-ModernStatus -Message "No environment categories with assignments to document for '$($documentationSpecification.fileNameStem)'. Skipping this documentation." -Status "warning" -Indent 4
                    continue
                }
                Out-DocumentationForPolicyAssignments `
                    -OutputPath $outputPath `
                    -OutputPathServices $outputPathServices `
                    -WindowsNewLineCells:$WindowsNewLineCells `
                    -DocumentationSpecification $documentationSpecification `
                    -AssignmentsByEnvironment $assignmentsByEnvironment `
                    -IncludeManualPolicies:$IncludeManualPolicies `
                    -PacEnvironments $pacEnvironments  `
                    -WikiClonePat:$WikiClonePat `
                    -WikiSPN:$WikiSPN
            }
        }
    }
    Write-Information ""
}
