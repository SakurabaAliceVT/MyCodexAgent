BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $root 'scripts/TemplateApplicationEvidence.psm1') -Force -Global
    Import-Module (Join-Path $root 'scripts/TemplateConsumerEvidence.psm1') -Force -Global
    Import-Module (Join-Path $root 'scripts/TemplateConfigurationEvidence.psm1') -Force -Global
}

Describe 'Application evidence report validation' {
    It 'rejects invalid NUnit reports for <name>' -ForEach @(
        @{ name='root'; xml='<wrong />'; error='unexpected root' }
        @{ name='missing counters'; xml='<test-results total="1" />'; error='missing required counters' }
        @{ name='invalid counters'; xml='<test-results total="x" failures="0" errors="0" not-run="0" />'; error='non-integer' }
        @{ name='discovery mismatch'; xml='<test-results total="2" failures="0" errors="0" not-run="0" />'; error='do not agree' }
        @{ name='unrun mismatch'; xml='<test-results total="0" failures="0" errors="0" not-run="1" />'; error='inconsistent' }
    ) {
        $path = Join-Path $TestDrive 'nunit.xml'
        [IO.File]::WriteAllText($path, $xml)
        { InModuleScope TemplateApplicationEvidence -Parameters @{ p=$path } { param($p) Get-ApplicationTestMetricsFromNUnit -Path $p } } | Should -Throw "*$error*"
    }

    It 'counts failed, skipped and unrun NUnit cases' {
        $path = Join-Path $TestDrive 'nunit.xml'
        [IO.File]::WriteAllText($path, '<test-results total="3" failures="1" errors="0" not-run="0" skipped="1" ignored="0" inconclusive="0"><test-case executed="True" success="True" result="Success"/><test-case executed="True" success="False" result="Failure"/><test-case executed="False" success="False" result="Skipped"/></test-results>')
        $metrics = InModuleScope TemplateApplicationEvidence -Parameters @{ p=$path } { param($p) Get-ApplicationTestMetricsFromNUnit -Path $p }
        $metrics.TestsRun | Should -Be 2
        $metrics.TestsPassed | Should -Be 1
        $metrics.TestsFailed | Should -Be 1
        $metrics.TestsSkipped | Should -Be 1
        $metrics.TestsNotRun | Should -Be 0
    }

    It 'rejects invalid JaCoCo reports for <name>' -ForEach @(
        @{ name='root'; xml='<wrong />'; error='report root' }
        @{ name='duplicate'; xml='<report><counter type="LINE" missed="0" covered="1"/><counter type="LINE" missed="0" covered="1"/></report>'; error='duplicate' }
        @{ name='bad counter'; xml='<report><counter type="LINE" missed="-1" covered="1"/></report>'; error='invalid' }
        @{ name='missing counter'; xml='<report><counter type="LINE" missed="0" covered="1"/></report>'; error='missing' }
        @{ name='missing file counters'; xml='<report><counter type="INSTRUCTION" missed="0" covered="1"/><counter type="LINE" missed="0" covered="1"/><counter type="METHOD" missed="0" covered="1"/></report>'; error='no source-file' }
        @{ name='empty counter'; xml='<report><sourcefile><counter type="INSTRUCTION" missed="0" covered="1"/></sourcefile><counter type="INSTRUCTION" missed="0" covered="1"/><counter type="LINE" missed="0" covered="0"/><counter type="METHOD" missed="0" covered="1"/></report>'; error='empty measurable' }
    ) {
        $path = Join-Path $TestDrive 'jacoco.xml'
        [IO.File]::WriteAllText($path, $xml)
        { InModuleScope TemplateApplicationEvidence -Parameters @{ p=$path } { param($p) Get-ApplicationCoverageMetricsFromJaCoCo -Path $p } } | Should -Throw "*$error*"
    }

    It 'rejects inconsistent Playwright stats and accounts for retries and skips' {
        $json = '{"config":{"version":"1"},"stats":{"expected":1,"unexpected":0,"skipped":1,"flaky":1},"suites":[{"suites":[{"specs":[{"tests":[{"status":"expected","expectedStatus":"passed","results":[{"status":"passed"}]},{"status":"skipped","results":[]},{"status":"flaky","results":[{"status":"failed"},{"status":"passed"}]}]}]}]}]}'
        $metrics = InModuleScope TemplateApplicationEvidence -Parameters @{ j=$json } { param($j) Get-PlaywrightTestMetricsFromJson -Json $j }
        $metrics.TestsDiscovered | Should -Be 3
        $metrics.TestsRun | Should -Be 3
        $metrics.TestsFailed | Should -Be 1
        $metrics.TestsSkipped | Should -Be 1
        { InModuleScope TemplateApplicationEvidence -Parameters @{ j=$json.Replace('"flaky":1','"flaky":0') } { param($j) Get-PlaywrightTestMetricsFromJson -Json $j } } | Should -Throw '*inconsistent*'
    }

    It 'rejects unsafe evidence destinations and invalid identifiers' {
        $root = Split-Path -Parent $PSScriptRoot
        Import-Module (Join-Path $root 'scripts/TemplateApplicationEvidence.psm1') -Force
        $result = Invoke-TemplateApplicationEvidence -Kind Pester -RepositoryRoot $root -ConfigurationPath 'missing' -FixturePath 'missing' -ExpectedCommit ('a' * 40) -ExpectedRunId 'valid' -EvidenceDirectory $root
        $result.status | Should -Be 'failed'
        $result.reasons -join ' ' | Should -Match 'outside the repository'
        Import-Module (Join-Path $root 'scripts/TemplateApplicationEvidence.psm1') -Force
        $result = Invoke-TemplateApplicationEvidence -Kind Pester -RepositoryRoot $root -ConfigurationPath 'missing' -FixturePath 'missing' -ExpectedCommit 'bad' -ExpectedRunId 'valid' -EvidenceDirectory $TestDrive
        $result.reasons -join ' ' | Should -Match 'full lowercase commit'
    }
}

Describe 'Consumer measurement helpers' {
    It 'derives probes for directory, glob and character-class patterns' {
        $values = InModuleScope TemplateConsumerEvidence {
            Get-IgnorePatternProbePath -Pattern '# comment'
            Get-IgnorePatternProbePath -Pattern '!keep.txt'
            Get-IgnorePatternProbePath -Pattern 'build/'
            Get-IgnorePatternProbePath -Pattern '*.log'
            Get-IgnorePatternProbePath -Pattern '[ab]?.txt'
        }
        @($values | Where-Object { $null -ne $_ }) | Should -Be @('build/__consumer_probe__.tmp','sample.log','ax.txt')
    }

    It 'checks Markdown links against tracked files and rejects paths outside the root' {
        $path = Join-Path $TestDrive 'readme.md'
        [IO.File]::WriteAllText($path, "# Heading`n`n[local](present.txt) [missing](missing.txt) [outside](../outside.txt) [web](https://example.com) [anchor](#heading)")
        [IO.File]::WriteAllText((Join-Path $TestDrive 'present.txt'), 'fixture')
        $result = InModuleScope TemplateConsumerEvidence -Parameters @{ dir=$TestDrive } {
            param($dir)
            $tracked = [Collections.Generic.HashSet[string]]::new()
            $null = $tracked.Add('present.txt')
            Get-TemplateMarkdownMeasurement -RepositoryRoot $dir -RelativePath 'readme.md' -TrackedPaths $tracked
        }
        $result.MarkdownHeadingsFound | Should -Be 1
        $result.LocalLinksChecked | Should -Be 3
        $result.LocalLinksBroken | Should -Be 2
    }

    It 'measures Git ignore behavior against disposable repository' {
        $path = Join-Path $TestDrive 'ignore'
        [IO.File]::WriteAllText($path, "*.log`n!important.log`nbuild/`n")
        $result = InModuleScope TemplateConsumerEvidence -Parameters @{ p=$path; scratch=(Join-Path $TestDrive 'git') } { param($p,$scratch) Get-GitIgnoreMeasurement -FragmentPath $p -ScratchRoot $scratch }
        $result.IgnoredPathsObserved | Should -Be $result.IgnoredPathsExpected
        $result.RetainedPathsObserved | Should -Be $result.RetainedPathsExpected
        $result.UnexpectedTrackedPaths | Should -Be 0
    }

    It 'rejects text fixtures without the required content' {
        $path = Join-Path $TestDrive 'text.txt'
        [IO.File]::WriteAllText($path, 'private content')
        { InModuleScope TemplateConsumerEvidence -Parameters @{ p=$path } { param($p) Get-TextFixtureMeasurement -Path $p } } | Should -Throw '*consumer assertion*'
        [IO.File]::WriteAllText($path, 'public fixture')
        $result = InModuleScope TemplateConsumerEvidence -Parameters @{ p=$path } { param($p) Get-TextFixtureMeasurement -Path $p }
        $result.ConsumerAssertionsPassed | Should -Be 1
    }

    It 'rejects invalid repository evidence identity' {
        { Invoke-TemplateConsumerEvidence -RepositoryRoot $TestDrive -EvidenceDirectory $TestDrive -ExpectedCommit 'bad' -ExpectedRunId 'run' } | Should -Throw '*full lowercase commit*'
    }
}


Describe 'Consumer evidence report integration' {
    It 'binds successful measurements and failures to the selected commit' {
        $repo = Join-Path $TestDrive 'repository'
        $evidence = Join-Path $TestDrive 'evidence'
        $null = New-Item -ItemType Directory -Path (Join-Path $repo 'docs/verification') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $repo 'templates/common') -Force
        [IO.File]::WriteAllText((Join-Path $repo 'readme.md'), "# Heading`n`n[local](fixture.txt)")
        [IO.File]::WriteAllText((Join-Path $repo 'fixture.txt'), 'public fixture')
        [IO.File]::WriteAllText((Join-Path $repo '.gitignore'), "*.log`n")
        Copy-Item -LiteralPath (Join-Path $root 'templates/common/.gitattributes') -Destination (Join-Path $repo 'templates/common/.gitattributes')
        $contracts = @(
            [pscustomobject]@{ path='readme.md'; method_id='markdown-reference' }
            [pscustomobject]@{ path='fixture.txt'; method_id='fixture-consumer' }
            [pscustomobject]@{ path='.gitignore'; method_id='ignore-semantics' }
            [pscustomobject]@{ path='templates/common/.gitattributes'; method_id='consumer-configuration' }
        )
        $contracts | Export-Csv -LiteralPath (Join-Path $repo 'docs/verification/templateVerificationContracts.csv')
        & git -C $repo init --quiet
        & git -C $repo add --all
        & git -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m fixture
        $commit = (& git -C $repo rev-parse HEAD).Trim()
        $paths = @($contracts.path)
        $result = InModuleScope TemplateConsumerEvidence -Parameters @{
            repo=$repo; evidence=$evidence; commit=$commit; paths=$paths
        } {
            param($repo,$evidence,$commit,$paths)
            Invoke-TemplateConsumerEvidence -RepositoryRoot $repo -EvidenceDirectory $evidence -ExpectedCommit $commit -ExpectedRunId 'fixture-run' -ExpectedPaths $paths
        }
        $result.Report.status | Should -Be 'complete'
        $result.VerifiedCount | Should -Be 4
        foreach ($row in $result.Results) {
            $rawPath = Join-Path $evidence $row.rawReport.path
            (Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() | Should -Be $row.rawReport.sha256
        }
        { InModuleScope TemplateConsumerEvidence -Parameters @{ repo=$repo; evidence=$evidence } {
            param($repo,$evidence)
            Invoke-TemplateConsumerEvidence -RepositoryRoot $repo -EvidenceDirectory $evidence -ExpectedCommit ('a' * 40) -ExpectedRunId 'wrong'
        } } | Should -Throw '*HEAD does not match*'
        [IO.File]::WriteAllText((Join-Path $repo 'fixture.txt'), 'changed')
        { InModuleScope TemplateConsumerEvidence -Parameters @{ repo=$repo; evidence=$evidence; commit=$commit } {
            param($repo,$evidence,$commit)
            Invoke-TemplateConsumerEvidence -RepositoryRoot $repo -EvidenceDirectory $evidence -ExpectedCommit $commit -ExpectedRunId 'dirty'
        } } | Should -Throw '*clean worktree*'
    }
}

Describe 'Configuration consumer failure reporting' {
    It 'requires compiled evidence for CMake presets' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=$root; scratch=$TestDrive } {
            param($root,$scratch)
            $arguments = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            { Get-TemplateConfigurationEvidence @arguments -RelativePath 'docs/verification/samples/languages/c/CMakePresets.json' } | Should -Throw '*compiled configure, build and test artifact*'
        }
    }

    It 'rejects Git initialization failures before checking attributes' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=$root; scratch=(Join-Path $TestDrive 'git-failure') } {
            param($root,$scratch)
            Mock Get-CommonTemplateVerification { throw 'init failed' }
            $arguments = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            { Get-TemplateConfigurationEvidence @arguments -RelativePath 'templates/common/.gitattributes' } | Should -Throw '*init failed*'
        }
    }

    It 'rejects invalid state and variable catalogs before accepting evidence' {
        $fixture = Join-Path $TestDrive 'invalid-catalog'
        $null = New-Item -ItemType Directory -Path (Join-Path $fixture 'templates/state') -Force
        [IO.File]::WriteAllText((Join-Path $fixture 'templates/variables.json'), '{"schemaVersion":2,"variables":[]}')
        { Get-TemplateConfigurationEvidence -RepositoryRoot $fixture -RelativePath 'templates/variables.json' -ScratchRoot $TestDrive } | Should -Throw '*invalid schema*'
        [IO.File]::WriteAllText((Join-Path $fixture 'templates/variables.json'), '{"schemaVersion":1,"variables":[{"name":"duplicate","purpose":"test"},{"name":"duplicate","purpose":"test"}]}')
        { Get-TemplateConfigurationEvidence -RepositoryRoot $fixture -RelativePath 'templates/variables.json' -ScratchRoot $TestDrive } | Should -Throw '*duplicate entry*'
        [IO.File]::WriteAllText((Join-Path $fixture 'templates/state/currentTask.json'), '{"branch":null,"commit":"unexpected","remoteCommit":null,"policyRevision":null,"applicablePolicies":[],"phase":null,"tasks":[],"nextAction":null}')
        { Get-TemplateConfigurationEvidence -RepositoryRoot $fixture -RelativePath 'templates/state/currentTask.json' -ScratchRoot $TestDrive } | Should -Throw '*real commit*'
    }
}

Describe 'SDK selector evidence' {
    It 'requires compiled evidence for SDK selection' {
        $fixture = Join-Path $TestDrive 'sdk'
        $null = New-Item -ItemType Directory -Path $fixture -Force
        [IO.File]::WriteAllText((Join-Path $fixture 'global.json'), '{"sdk":{"version":"9.0.100"}}')
        InModuleScope TemplateConfigurationEvidence -Parameters @{ fixture=$fixture; scratch=$TestDrive } {
            param($fixture,$scratch)
            $arguments = @{ RepositoryRoot=$fixture; ScratchRoot=$scratch }
            { Get-TemplateConfigurationEvidence @arguments -RelativePath 'global.json' } | Should -Throw '*compiled restore, build and test artifact*'
        }
    }
}
