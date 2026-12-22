BeforeAll {
    $helpers = Join-Path $PSScriptRoot '..\..\..\Scripts\Helpers'
    . (Join-Path $helpers 'Out-DocumentationForPolicyAssignments.ps1')
    . (Join-Path $helpers 'Out-DocumentationForPolicySets.ps1')
    . (Join-Path $helpers 'Get-AdoWikiRepositoryUrl.ps1')
    . (Join-Path $helpers 'ConvertTo-MarkdownCellText.ps1')
    . (Join-Path $helpers 'Convert-EffectToCsvString.ps1')
    . (Join-Path $helpers 'Write-ModernOutput.ps1')

    function Invoke-TestWikiPush {
        param ([string] $Kind)

        $specification = [pscustomobject]@{
            fileNameStem          = 'WikiTest'
            title                 = 'WikiTest'
            environmentCategories = @('test-env')
            markdownAdoWiki       = $true
            markdownAdoWikiConfig = [pscustomobject]@{
                adoOrganization = 'org'
                adoProject      = 'project'
                adoWiki         = 'EPAC'
            }
        }
        if ($Kind -eq 'Assignments') {
            $assignmentsByEnvironment = @{
                'test-env' = @{
                    pacEnvironmentSelector = 'test'
                    scopes                 = @()
                    itemList               = @()
                    assignmentsDetails     = @{}
                    flatPolicyList         = @{}
                }
            }
            Out-DocumentationForPolicyAssignments `
                -OutputPath 'out' `
                -OutputPathServices 'out/services' `
                -DocumentationSpecification $specification `
                -AssignmentsByEnvironment $assignmentsByEnvironment `
                -PacEnvironments @{ test = @{} } `
                -WikiClonePat 'test-pat'
        }
        else {
            Out-DocumentationForPolicySets `
                -OutputPath 'out' `
                -DocumentationSpecification $specification `
                -ItemList @() `
                -EnvironmentColumnsInCsv @() `
                -PolicySetDetails @{} `
                -FlatPolicyList @{} `
                -WikiClonePat 'test-pat'
        }
    }
}

Describe 'Wiki publishing for <Kind> documentation' -ForEach @(
    @{ Kind = 'Assignments' }
    @{ Kind = 'PolicySets' }
) {
    BeforeEach {
        Mock Write-ModernSection {}
        Mock Write-ModernStatus {}

        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $remote = Join-Path $root 'remote'
        $work = Join-Path $root 'work'
        $clone = Join-Path $work 'EPAC.wiki'
        $null = New-Item -Path (Join-Path $work 'out') -ItemType Directory -Force
        git init --quiet $remote
        git -C $remote -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit --quiet --allow-empty -m 'initial'

        $env:EPAC_TEST_WIKI_REMOTE = $remote
        Mock Get-AdoWikiRepositoryUrl {
            if ($WikiClonePat) {
                return $env:EPAC_TEST_WIKI_REMOTE
            }
            return 'https://dev.azure.com/org/project/_git/EPAC.wiki'
        }
        Push-Location $work
    }

    AfterEach {
        Pop-Location
        Remove-Item Env:EPAC_TEST_WIKI_REMOTE
    }

    It 'fails and keeps the clone without the PAT remote when the push is rejected' {
        # A non-bare repository rejects a push to its checked out branch
        { Invoke-TestWikiPush -Kind $Kind } | Should -Throw '*Failed to push to the Azure DevOps Wiki repository*'

        Test-Path -LiteralPath $clone | Should -BeTrue
        git -C $clone log -1 --format=%s | Should -Match '^Update wiki with'
        git -C $clone remote get-url origin | Should -Be 'https://dev.azure.com/org/project/_git/EPAC.wiki'
        (Get-Location).Path | Should -Be (Get-Item -LiteralPath $work).FullName
    }

    It 'removes the clone when the push succeeds' {
        git -C $remote config receive.denyCurrentBranch ignore

        Invoke-TestWikiPush -Kind $Kind

        Test-Path -LiteralPath $clone | Should -BeFalse
        git -C $remote log -1 --format=%s | Should -Match '^Update wiki with'
    }
}
