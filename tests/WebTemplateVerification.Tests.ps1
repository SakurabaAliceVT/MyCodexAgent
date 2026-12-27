BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../scripts/WebTemplateVerification.psm1') -Force
}

Describe 'Web template verification' {
    It 'resolves known manifest variables and rejects unknown variables' {
        InModuleScope WebTemplateVerification {
            $result = Resolve-WebTemplateManifest -Content '{"name":"@packageName@"}' -Values @{ packageName='fixture' }
            ($result | ConvertFrom-Json).name | Should -Be 'fixture'
            { Resolve-WebTemplateManifest -Content '{"name":"@unknown@"}' -Values @{} } | Should -Throw '*Unknown web template variable*'
            { Resolve-WebTemplateManifest -Content '{bad json}' -Values @{} } | Should -Throw
        }
    }

    It 'executes a child process and captures failure output' {
        InModuleScope WebTemplateVerification -Parameters @{ directory=$TestDrive } {
            param($directory)
            $pwsh = (Get-Command pwsh).Source
            $result = Invoke-WebToolProcess -Command $pwsh -Arguments @('-NoProfile','-Command','[Console]::Error.Write("fixture failure"); exit 7') -WorkingDirectory $directory
            $result.exitCode | Should -Be 7
            $result.error | Should -Be 'fixture failure'
        }
    }

    It 'binds reports to a clean repository and records consumer failures' {
        $repo = Join-Path $TestDrive 'repo'
        $evidence = Join-Path $TestDrive 'evidence'
        $null = New-Item -ItemType Directory -Path $repo -Force
        & git -C $repo init --quiet
        [IO.File]::WriteAllText((Join-Path $repo 'fixture.txt'), 'fixture')
        & git -C $repo add --all
        & git -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m fixture
        $commit = (& git -C $repo rev-parse HEAD).Trim()
        InModuleScope WebTemplateVerification -Parameters @{ repo=$repo; evidence=$evidence; commit=$commit } {
            param($repo,$evidence,$commit)
            Mock Invoke-WebTemplateCheck { [ordered]@{ target='fixture'; check='test'; exitCode=0; passed=$true } }
            $result = Invoke-WebTemplateVerification -RepositoryRoot $repo -EvidenceDirectory $evidence -ExpectedCommit $commit -ExpectedRunId 'fixture'
            $result.status | Should -Be 'pass'
            (Get-Content $result.reportPath -Raw | ConvertFrom-Json).commit | Should -Be $commit
            Mock Invoke-WebTemplateCheck { throw 'consumer failed' }
            $result = Invoke-WebTemplateVerification -RepositoryRoot $repo -EvidenceDirectory $evidence -ExpectedCommit $commit -ExpectedRunId 'fixture'
            $result.status | Should -Be 'fail'
            $result.error | Should -Match 'consumer failed'
            { Invoke-WebTemplateVerification -RepositoryRoot $repo -EvidenceDirectory $repo -ExpectedCommit $commit -ExpectedRunId 'fixture' } | Should -Throw '*outside*'
            [IO.File]::WriteAllText((Join-Path $repo 'fixture.txt'), 'dirty')
            { Invoke-WebTemplateVerification -RepositoryRoot $repo -EvidenceDirectory $evidence -ExpectedCommit $commit -ExpectedRunId 'fixture' } | Should -Throw '*clean worktree*'
        }
    }
}

Describe 'Web verification artifact adapter' {
    It 'validates actual template hashes and rejects incomplete or altered reports' {
        $root = Split-Path -Parent $PSScriptRoot
        $commit = 'a' * 40
        $reportPath = Join-Path $TestDrive 'web.json'
        $checks = @()
        foreach ($language in @('javaScript','typeScript','html','css')) {
            $directory = Join-Path $root "templates/languages/$language"
            $files = @(Get-ChildItem -LiteralPath $directory -Force -File | ForEach-Object {
                @{ path="templates/languages/$language/$($_.Name)"; sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
            })
            $names = if ($language -in @('javaScript','typeScript')) { @('gitignore','format:check','lint','test') } else { @('format:check','lint') }
            if ($language -eq 'typeScript') { $names += 'build' }
            foreach ($name in $names) {
                $allowed = InModuleScope WebTemplateVerification -Parameters @{ name=$name } { param($name) Get-WebCheckFileName -Check $name }
                $selected = @($files | Where-Object { [IO.Path]::GetFileName($_.path) -in $allowed })
                $check = @{ target=$language; check=$name; exitCode=0; passed=$true; templateFiles=$selected; toolVersion='Node fixture'; output='fixture'; error='' }
                $negativeName = switch ("$language/$name") {
                    'html/lint' { '.htmlvalidate.json' }
                    'css/lint' { '.stylelintrc.json' }
                    'javaScript/format:check' { '.prettierrc.json' }
                    'typeScript/build' { 'tsconfig.json' }
                }
                if ($language -eq 'javaScript' -and $name -eq 'format:check') {
                    $check.prettierQuoteProbe = @{ singleQuoteApplied=$true; changedSettingApplied=$true }
                }
                if ($language -eq 'typeScript' -and $name -eq 'format:check') {
                    $check.typeScriptFormatProbe = @{ singleQuoteApplied=$true; widthApplied=$true; changedSettingsApplied=$true }
                }
                if ($language -eq 'typeScript' -and $name -eq 'build') {
                    $options = Get-Content (Join-Path $root 'templates/languages/typeScript/tsconfig.json') -Raw | ConvertFrom-Json -AsHashtable
                    $check.typeScriptExecution = @{
                        compilerOptions=$options.compilerOptions; packageType='module'; emitExitCode=0; runtimeExitCode=0
                        packageNegativeExitCode=1; packageNegativeDiagnostic="Named export 'add' not found"; relaxedOption='noUnusedLocals'; relaxedRejected=$true
                    }
                }
                if ($name -eq 'gitignore') { $check.ignoredExitCode = 0; $check.retainedExitCode = 1 }
                if ($negativeName) { $check.configurationNegativeControl = @{ name=$negativeName; check=$name; exitCode=1; diagnostic=($negativeName -eq '.htmlvalidate.json' ? 'mycodexagent-invalid-rule' : $negativeName); expectedDiagnostic=($negativeName -eq '.htmlvalidate.json' ? 'mycodexagent-invalid-rule' : $negativeName) } }
                if ($name -eq 'lint' -and $language -in @('javaScript','typeScript')) {
                    $check.eslintProbe = @{ ruleId=($language -eq 'typeScript' ? '@typescript-eslint/no-explicit-any' : 'no-var'); violations=1; exitCode=1 }
                }
                $checks += $check
            }
            if ($language -in @('javaScript','typeScript')) {
                $checks += @{
                    target=$language; check='jest-config-coverage'; exitCode=0; passed=$true; toolVersion='Node fixture'
                    templateFiles=@($files | Where-Object { $_.path.EndsWith('/jest.config.cjs') })
                    coverageEvidence=@{
                        testsDiscovered=1; testsRun=1; testsPassed=1; testsFailed=0
                        coverageStatementsCovered=1; coverageStatementsTotal=1; testSuccess=$true
                        coverage=@{ s=@{ '0'=1 }; f=@{}; b=@{} }; unmeasurableDimensions=@('branches','functions')
                    }
                }
            }
        }
        $config = Join-Path $root 'templates/frameworks/playwright/playwright.config.ts'
        $checks += @{
            target='playwright'; check='chromium'; exitCode=0; passed=$true; testsPassed=1; version='1.66.0'
            templateFiles=@(@{ path='templates/frameworks/playwright/playwright.config.ts'; sha256=(Get-FileHash -LiteralPath $config -Algorithm SHA256).Hash.ToLowerInvariant() })
            report=@{ config=@{ version='1.66.0' }; stats=@{ expected=1; unexpected=0; flaky=0; skipped=0 } }
        }
        $packageFiles = @('package.json','package-lock.json') | ForEach-Object {
            $relative = "docs/verification/samples/frameworks/playwright/$_"
            @{ path=$relative; sha256=(Get-FileHash -LiteralPath (Join-Path $root $relative) -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
        $checks += @{
            target='playwright'; check='package-consumer'; exitCode=0; passed=$true; testsPassed=1
            version='1.66.0'; toolVersion='Node fixture'; output='npm ci'; error=''; templateFiles=@($packageFiles)
            report=@{ config=@{ version='1.66.0' }; stats=@{ expected=1; unexpected=0; flaky=0; skipped=0 } }
        }
        $report = @{ schemaVersion=1; status='pass'; commit=$commit; runId='fixture'; error=$null; checks=$checks }
        [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $report -Depth 12))
        $result = Test-WebTemplateVerificationReport -ReportPath $reportPath -RepositoryRoot $root -ExpectedCommit $commit -ExpectedRunId 'fixture'
        $result.Errors | Should -BeNullOrEmpty
        $result.IsValid | Should -BeTrue
        foreach ($mutation in @('lint','coverage','negative','typescript','prettier','ts-format')) {
            $invalid = $report | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
            if ($mutation -eq 'lint') {
                ($invalid.checks | Where-Object { $_.target -eq 'javaScript' -and $_.check -eq 'lint' }).eslintProbe.violations = 0
            }
            elseif ($mutation -eq 'coverage') {
                ($invalid.checks | Where-Object { $_.target -eq 'javaScript' -and $_.check -eq 'jest-config-coverage' }).coverageEvidence.coverage.s['0'] = 0
            }
            elseif ($mutation -eq 'ts-format') {
                ($invalid.checks | Where-Object { $_.target -eq 'typeScript' -and $_.check -eq 'format:check' }).typeScriptFormatProbe.widthApplied = $false
            }
            elseif ($mutation -eq 'typescript') {
                ($invalid.checks | Where-Object { $_.target -eq 'typeScript' -and $_.check -eq 'build' }).typeScriptExecution.runtimeExitCode = 1
            }
            elseif ($mutation -eq 'prettier') {
                ($invalid.checks | Where-Object { $_.target -eq 'javaScript' -and $_.check -eq 'format:check' }).prettierQuoteProbe.changedSettingApplied = $false
            }
            else { ($invalid.checks | Where-Object { $_.target -eq 'html' -and $_.check -eq 'lint' }).configurationNegativeControl.exitCode = 0 }
            [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $invalid -Depth 20))
            $rejected = Test-WebTemplateVerificationReport -ReportPath $reportPath -RepositoryRoot $root -ExpectedCommit $commit -ExpectedRunId 'fixture'
            $rejected.IsValid | Should -BeFalse
            $rejected.Errors -join ' ' | Should -Match 'Invalid (ESLint|Jest|configuration negative control|TypeScript execution|TypeScript format|Prettier quote)'
        }
        foreach ($case in @('missing','null','boolean','string','float','zero','negative','positive')) {
            $candidate = $report | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
            $execution = ($candidate.checks | Where-Object { $_.target -eq 'typeScript' -and $_.check -eq 'build' }).typeScriptExecution
            switch ($case) {
                missing { $execution.Remove('packageNegativeExitCode') }
                null { $execution.packageNegativeExitCode = $null }
                boolean { $execution.packageNegativeExitCode = $true }
                string { $execution.packageNegativeExitCode = '1' }
                float { $execution.packageNegativeExitCode = 1.5 }
                zero { $execution.packageNegativeExitCode = 0 }
                negative { $execution.packageNegativeExitCode = -1 }
                positive { $execution.packageNegativeExitCode = 1 }
            }
            [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $candidate -Depth 20))
            $checked = Test-WebTemplateVerificationReport -ReportPath $reportPath -RepositoryRoot $root -ExpectedCommit $commit -ExpectedRunId 'fixture'
            if ($case -in @('negative','positive')) { $checked.IsValid | Should -BeTrue -Because $case }
            else { $checked.IsValid | Should -BeFalse -Because $case; $checked.Errors -join ' ' | Should -Match 'Invalid TypeScript execution' }
        }
        foreach ($field in @('check','emitExitCode','runtimeExitCode','eslintProbe','configurationNegativeControl')) {
            foreach ($case in @('missing','null','false','true','string','float','fraction','wrong','valid','long','negative')) {
                $candidate = $report | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
                $holder = switch ($field) {
                    'check' { $candidate.checks | Where-Object { $_.target -eq 'html' -and $_.check -eq 'format:check' } }
                    'emitExitCode' { ($candidate.checks | Where-Object { $_.target -eq 'typeScript' -and $_.check -eq 'build' }).typeScriptExecution }
                    'runtimeExitCode' { ($candidate.checks | Where-Object { $_.target -eq 'typeScript' -and $_.check -eq 'build' }).typeScriptExecution }
                    'eslintProbe' { ($candidate.checks | Where-Object { $_.target -eq 'javaScript' -and $_.check -eq 'lint' }).eslintProbe }
                    'configurationNegativeControl' { ($candidate.checks | Where-Object { $_.target -eq 'html' -and $_.check -eq 'lint' }).configurationNegativeControl }
                }
                $property = if ($field -in @('emitExitCode','runtimeExitCode')) { $field } else { 'exitCode' }
                $expected = if ($field -in @('eslintProbe','configurationNegativeControl')) { 1 } else { 0 }
                switch ($case) {
                    missing { $holder.Remove($property) }
                    null { $holder[$property] = $null }
                    false { $holder[$property] = $false }
                    true { $holder[$property] = $true }
                    string { $holder[$property] = [string]$expected }
                    float { $holder[$property] = [double]$expected }
                    fraction { $holder[$property] = 0.5 }
                    wrong { $holder[$property] = if ($expected -eq 0) { 1 } else { 0 } }
                    valid { $holder[$property] = $expected }
                    long { $holder[$property] = if ($field -eq 'configurationNegativeControl') { [long]2147483648 } else { [long]$expected } }
                    negative { $holder[$property] = -1 }
                }
                [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $candidate -Depth 20))
                $checked = Test-WebTemplateVerificationReport -ReportPath $reportPath -RepositoryRoot $root -ExpectedCommit $commit -ExpectedRunId 'fixture'
                if ($case -in @('valid','long') -or ($case -eq 'negative' -and $field -eq 'configurationNegativeControl')) { $checked.IsValid | Should -BeTrue -Because "$field $case" }
                else {
                    $checked.IsValid | Should -BeFalse -Because "$field $case"
                    $message = switch ($field) {
                        check { 'Web check did not pass' }
                        eslintProbe { 'Invalid ESLint' }
                        configurationNegativeControl { 'Invalid configuration negative control' }
                        default { 'Invalid TypeScript execution' }
                    }
                    $checked.Errors -join ' ' | Should -Match $message -Because "$field $case"
                }
            }
        }
        foreach ($field in @('schemaVersion','ignoredExitCode','retainedExitCode','violations','testsDiscovered','testsRun','testsPassed','testsFailed','coverageStatementsTotal','coverageStatementsCovered','statementCount','playwrightPassed','expected','unexpected','flaky','skipped')) {
            foreach ($case in @('missing','null','false','true','string','float','wrong','valid')) {
                $candidate = $report | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
                $property = $field
                $holder = switch ($field) {
                    schemaVersion { $candidate }
                    { $_ -in @('ignoredExitCode','retainedExitCode') } { $candidate.checks | Where-Object { $_.target -eq 'javaScript' -and $_.check -eq 'gitignore' } }
                    violations { ($candidate.checks | Where-Object { $_.target -eq 'javaScript' -and $_.check -eq 'lint' }).eslintProbe }
                    { $_ -in @('testsDiscovered','testsRun','testsPassed','testsFailed','coverageStatementsTotal','coverageStatementsCovered') } { ($candidate.checks | Where-Object { $_.target -eq 'javaScript' -and $_.check -eq 'jest-config-coverage' }).coverageEvidence }
                    statementCount { $property = '0'; ($candidate.checks | Where-Object { $_.target -eq 'javaScript' -and $_.check -eq 'jest-config-coverage' }).coverageEvidence.coverage.s }
                    playwrightPassed { $property = 'testsPassed'; $candidate.checks | Where-Object { $_.target -eq 'playwright' -and $_.check -eq 'chromium' } }
                    default { ($candidate.checks | Where-Object { $_.target -eq 'playwright' -and $_.check -eq 'chromium' }).report.stats }
                }
                $expected = $holder[$property]
                switch ($case) {
                    missing { $holder.Remove($property) }
                    null { $holder[$property] = $null }
                    false { $holder[$property] = $false }
                    true { $holder[$property] = $true }
                    string { $holder[$property] = [string]$expected }
                    float { $holder[$property] = [double]$expected }
                    wrong { $holder[$property] = if ($expected -eq 0) { -1 } else { 0 } }
                    valid { $holder[$property] = $expected }
                }
                [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $candidate -Depth 20))
                $checked = Test-WebTemplateVerificationReport -ReportPath $reportPath -RepositoryRoot $root -ExpectedCommit $commit -ExpectedRunId 'fixture'
                if ($case -eq 'valid') { $checked.IsValid | Should -BeTrue -Because "$field $case" }
                else { $checked.IsValid | Should -BeFalse -Because "$field $case" }
            }
        }
        foreach ($field in @('status','commit','runId','target','check','path','sha256','packageType','packageNegativeDiagnostic','relaxedOption','ruleId','name','negativeCheck','expectedDiagnostic','diagnostic','version','reportVersion','module','moduleResolution','targetOption','toolVersion')) {
            foreach ($case in @('missing','null','false','true','array','number','valid')) {
                if ($field -eq 'toolVersion' -and $case -eq 'missing') { continue }
                $candidate = $report | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
                $property = $field
                $holder = switch ($field) {
                    toolVersion { $candidate.checks[0] }
                    { $_ -in @('status','commit','runId') } { $candidate }
                    { $_ -in @('target','check') } { $candidate.checks[0] }
                    { $_ -in @('path','sha256') } { $candidate.checks[0].templateFiles[0] }
                    { $_ -in @('packageType','packageNegativeDiagnostic','relaxedOption') } { ($candidate.checks | Where-Object { $_.target -eq 'typeScript' -and $_.check -eq 'build' }).typeScriptExecution }
                    ruleId { ($candidate.checks | Where-Object { $_.target -eq 'javaScript' -and $_.check -eq 'lint' }).eslintProbe }
                    { $_ -in @('name','negativeCheck','expectedDiagnostic','diagnostic') } { if ($field -eq 'negativeCheck') { $property='check' }; ($candidate.checks | Where-Object { $_.target -eq 'html' -and $_.check -eq 'lint' }).configurationNegativeControl }
                    version { $candidate.checks | Where-Object { $_.target -eq 'playwright' -and $_.check -eq 'chromium' } }
                    reportVersion { $property='version'; ($candidate.checks | Where-Object { $_.target -eq 'playwright' -and $_.check -eq 'chromium' }).report.config }
                    default { if ($field -eq 'targetOption') { $property='target' }; ($candidate.checks | Where-Object { $_.target -eq 'typeScript' -and $_.check -eq 'build' }).typeScriptExecution.compilerOptions }
                }
                $original = $holder[$property]
                switch ($case) {
                    missing { $holder.Remove($property) }
                    null { $holder[$property]=$null }
                    false { $holder[$property]=$false }
                    true { $holder[$property]=$true }
                    array { $holder[$property]=@() }
                    number { $holder[$property]=1 }
                    valid { $holder[$property]=$original }
                }
                [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $candidate -Depth 20))
                $checked = Test-WebTemplateVerificationReport -ReportPath $reportPath -RepositoryRoot $root -ExpectedCommit $commit -ExpectedRunId 'fixture'
                if ($case -eq 'valid') { $checked.IsValid | Should -BeTrue -Because "$field $case" }
                else { $checked.IsValid | Should -BeFalse -Because "$field $case" }
            }
        }
        [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $report -Depth 20))
        $allContracts = @(Import-Csv (Join-Path $root 'docs/verification/templateVerificationContracts.csv'))
        $prior = @($allContracts | ForEach-Object { @{ path=$_.path } })
        $eligiblePath = 'templates/languages/javaScript/package.json'
        $complete = Merge-WebTemplateEvidence -Report @{
            results=$prior; failures=@(@{ Path=$eligiblePath }); status='partial'
        } -ReportPath $reportPath -RepositoryRoot $root -EvidenceDirectory (Join-Path $TestDrive 'complete') -ExpectedCommit $commit -ExpectedRunId 'fixture'
        $complete.status | Should -Be 'complete'
        $complete.failures.Count | Should -Be 0
        @($complete.results | Where-Object { $_.path -eq $eligiblePath }).Count | Should -Be 1
        $noVersion = (ConvertTo-Json -InputObject $report -Depth 20) | ConvertFrom-Json -AsHashtable
        foreach ($check in $noVersion.checks) { $check.toolVersion = '' }
        [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $noVersion -Depth 20))
        { Merge-WebTemplateEvidence -Report @{} -ReportPath $reportPath -RepositoryRoot $root -EvidenceDirectory (Join-Path $TestDrive 'no-version') -ExpectedCommit $commit -ExpectedRunId 'fixture' } | Should -Throw '*tool version is missing*'
        [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $report -Depth 20))
        $baseline = ConvertTo-Json -InputObject $report -Depth 20
        # A same-named nested configuration must not stand in for the shipped file.
        $fixtureRoot = Join-Path $TestDrive 'nested-config-fixture'
        foreach ($file in @($checks | ForEach-Object { $_.templateFiles })) {
            $target = Join-Path $fixtureRoot $file.path
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force
            Copy-Item -LiteralPath (Join-Path $root $file.path) -Destination $target -Force
        }
        $nested = Join-Path $fixtureRoot 'templates/frameworks/playwright/nested/playwright.config.ts'
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $nested) -Force
        Copy-Item -LiteralPath $config -Destination $nested
        $nestedReport = $baseline | ConvertFrom-Json -AsHashtable
        ($nestedReport.checks | Where-Object check -CEQ 'chromium').templateFiles[0].path = 'templates/frameworks/playwright/nested/playwright.config.ts'
        [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $nestedReport -Depth 20))
        $invalidNested = Test-WebTemplateVerificationReport -ReportPath $reportPath -RepositoryRoot $fixtureRoot -ExpectedCommit $commit -ExpectedRunId 'fixture'
        $invalidNested.Errors -join ' ' | Should -Match 'Playwright configuration has no browser check'

        foreach ($scenario in @('status','duplicate','failed','no-files','wrong-name','unsafe-path','browser','no-output','uncovered','missing-package')) {
            $bad = $baseline | ConvertFrom-Json -AsHashtable
            switch ($scenario) {
                'status' { $bad.status = 'fail' }
                'duplicate' { $bad.checks += $bad.checks[0] }
                'failed' { $bad.checks[0].passed = $false }
                'no-files' { $bad.checks[0].templateFiles = @() }
                'wrong-name' { $bad.checks[0].templateFiles[0].path = 'templates/languages/javaScript/wrong.txt' }
                'unsafe-path' { $bad.checks[1].templateFiles[0].path = 'templates/languages/javaScript/../package.json' }
                'browser' { $bad.checks[-1].report.stats.unexpected = 1 }
                'no-output' { $bad.checks[1].output = $null }
                'missing-package' { $bad.checks[-1].templateFiles = @($bad.checks[-1].templateFiles | Select-Object -First 1) }
                'uncovered' {
                    foreach ($check in $bad.checks) {
                        $check.templateFiles = @($check.templateFiles | Where-Object { -not $_.path.EndsWith('/.prettierrc.json') })
                    }
                }
            }
            [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $bad -Depth 20))
            $invalid = Test-WebTemplateVerificationReport -ReportPath $reportPath -RepositoryRoot $root -ExpectedCommit $commit -ExpectedRunId 'fixture'
            $invalid.IsValid | Should -BeFalse -Because $scenario
        }
        [IO.File]::WriteAllText($reportPath, $baseline)
        { Merge-WebTemplateEvidence -Report @{} -ReportPath $reportPath -RepositoryRoot $root -EvidenceDirectory (Join-Path $TestDrive 'invalid') -ExpectedCommit $commit -ExpectedRunId 'wrong' } | Should -Throw '*Invalid web verification artifact*'
        $evidence = Join-Path $TestDrive 'merged'
        $merged = Merge-WebTemplateEvidence -Report @{ results=@(); failures=@(); status='partial' } -ReportPath $reportPath -RepositoryRoot $root -EvidenceDirectory $evidence -ExpectedCommit $commit -ExpectedRunId 'fixture'
        $merged.results.Count | Should -BeGreaterThan 0
        $playwrightRows = @($merged.results | Where-Object { $_.path -like '*playwright*' })
        $playwrightRows.Count | Should -Be 2
        @($playwrightRows | Where-Object { $_.path -notin @(
            'docs/verification/samples/frameworks/playwright/package.json',
            'docs/verification/samples/frameworks/playwright/package-lock.json'
        ) }).Count | Should -Be 0
        foreach ($row in $merged.results) {
            if ($row.path -match '^templates/languages/(javaScript|typeScript)/jest\.config\.cjs$') {
                $row.methodId | Should -Be 'application-quality'
                $row.metrics.coverageStatementsCovered | Should -Be 1
                $row.metrics.coverageStatementsTotal | Should -Be 1
            }
            else { $row.methodId | Should -Be 'consumer-configuration' }
            $rawPath = Join-Path $evidence $row.rawReport.path
            (Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() | Should -Be $row.rawReport.sha256
        }
        $result = Test-WebTemplateVerificationReport -ReportPath $reportPath -RepositoryRoot $root -ExpectedCommit $commit -ExpectedRunId 'other'
        $result.IsValid | Should -BeFalse
        $report.checks = @($checks | Select-Object -Skip 1)
        [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $report -Depth 12))
        (Test-WebTemplateVerificationReport -ReportPath $reportPath -RepositoryRoot $root -ExpectedCommit $commit -ExpectedRunId 'fixture').IsValid | Should -BeFalse
        $report.checks = $checks
        $checks[0].templateFiles[0].sha256 = 'b' * 64
        [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $report -Depth 12))
        (Test-WebTemplateVerificationReport -ReportPath $reportPath -RepositoryRoot $root -ExpectedCommit $commit -ExpectedRunId 'fixture').IsValid | Should -BeFalse
        # The merge adapter also rejects a missing check if its validator returns an inconsistent result.
        InModuleScope WebTemplateVerification -Parameters @{ root=$root; reportPath=$reportPath; commit=$commit; output=(Join-Path $TestDrive 'missing-check') } {
            param($root,$reportPath,$commit,$output)
            Mock Test-WebTemplateVerificationReport { [pscustomobject]@{ IsValid=$true; Errors=@() } }
            [IO.File]::WriteAllText($reportPath, '{"checks":[]}')
            $message = $null
            try {
                $null = Merge-WebTemplateEvidence -Report @{ results=@(); failures=@() } -ReportPath $reportPath -RepositoryRoot $root -EvidenceDirectory $output -ExpectedCommit $commit -ExpectedRunId 'fixture'
            }
            catch { $message = $_.Exception.Message }
            $message | Should -BeLike '*No consumer check*'
        }
    }
}


Describe 'Isolated web consumer orchestration' {
    It 'applies the real templates and validates each tool result without network access' {
        $root = Split-Path -Parent $PSScriptRoot
        $scratch = Join-Path $TestDrive 'web-scratch'
        $tools = Join-Path $TestDrive 'tools'
        $null = New-Item -ItemType Directory -Path (Join-Path $tools 'node_modules/npm/bin') -Force
        [IO.File]::WriteAllText((Join-Path $tools 'node_modules/npm/bin/npm-cli.js'), '')
        InModuleScope WebTemplateVerification -Parameters @{ root=$root; scratch=$scratch; tools=$tools } {
            param($root,$scratch,$tools)
            $toolPath = Join-Path $tools 'npm.cmd'
            Mock Get-Command { [pscustomobject]@{ Source=$toolPath } }
            Mock Invoke-WebEslintConfigurationProbe {
                @{ ruleId=($Language -eq 'typeScript' ? '@typescript-eslint/no-explicit-any' : 'no-var'); violations=1; exitCode=1 }
            }
            Mock Invoke-WebPrettierQuoteProbe { @{ singleQuoteApplied=$true; changedSettingApplied=$true } }
            Mock Invoke-WebTypeScriptFormatProbe { @{ singleQuoteApplied=$true; widthApplied=$true; changedSettingsApplied=$true } }
            Mock Invoke-WebTypeScriptExecutionProbe { @{} }
            Mock Invoke-WebConfigurationNegativeControl { @{ name=$Name; check=$Check; exitCode=1; diagnostic=($Name -eq '.htmlvalidate.json' ? 'mycodexagent-invalid-rule' : $Name); expectedDiagnostic=($Name -eq '.htmlvalidate.json' ? 'mycodexagent-invalid-rule' : $Name) } }
            Mock Invoke-WebJestConfigurationCoverage {
                @{ testsDiscovered=1; testsRun=1; testsPassed=1; testsFailed=0; coverageStatementsCovered=1; coverageStatementsTotal=1 }
            }
            Mock Invoke-WebToolProcess {
                if ($Arguments -contains 'ci' -and (Split-Path -Leaf $WorkingDirectory) -eq 'shared') {
                    $null = New-Item -ItemType Directory -Path (Join-Path $WorkingDirectory 'node_modules') -Force
                }
                if ($Arguments -contains '--version') {
                    return [pscustomobject]@{ exitCode=0; output='1.0.0'; error='' }
                }
                if ($Arguments -contains 'check-ignore' -and $Arguments -contains 'src/add.js') {
                    return [pscustomobject]@{ exitCode=1; output=''; error='' }
                }
                if ($Arguments -contains 'test' -and $Arguments -contains '--reporter=json') {
                    $json = @{ config=@{ version='1.66.0' }; stats=@{ expected=1; unexpected=0; flaky=0; skipped=0 }; suites=@() }
                    [IO.File]::WriteAllText($Environment.PLAYWRIGHT_JSON_OUTPUT_FILE, (ConvertTo-Json $json -Depth 10))
                }
                return [pscustomobject]@{ exitCode=0; output='consumer output'; error='' }
            }
            $checks = @(Invoke-WebTemplateCheck -RepositoryRoot $root -ScratchRoot $scratch)
            $checks.Count | Should -Be 17
            @($checks | Where-Object { -not $_.passed }).Count | Should -Be 0
            @($checks | Where-Object { $_.target -eq 'playwright' -and $_.check -eq 'chromium' -and $_.testsPassed -eq 1 }).Count | Should -Be 1
            (Test-Path (Join-Path $scratch 'shared/typeScript/tsconfig.json')) | Should -BeTrue
            (Test-Path (Join-Path $scratch 'shared/javaScript/.gitignore')) | Should -BeTrue
            (Test-Path (Join-Path $scratch 'playwright/playwright.config.ts')) | Should -BeTrue
        }
    }

    It 'fails closed when dependency installation or a consumer fails' {
        $root = Split-Path -Parent $PSScriptRoot
        $scratch = Join-Path $TestDrive 'web-fail'
        $tools = Join-Path $TestDrive 'failure-tools'
        $null = New-Item -ItemType Directory -Path (Join-Path $tools 'node_modules/npm/bin') -Force
        [IO.File]::WriteAllText((Join-Path $tools 'node_modules/npm/bin/npm-cli.js'), '')
        InModuleScope WebTemplateVerification -Parameters @{ root=$root; scratch=$scratch; tools=$tools } {
            param($root,$scratch,$tools)
            $toolPath = Join-Path $tools 'npm.cmd'
            $arguments = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Get-Command { [pscustomobject]@{ Source=$toolPath } }
            Mock Invoke-WebEslintConfigurationProbe { @{ ruleId='no-var'; violations=1; exitCode=1 } }
            Mock Invoke-WebPrettierQuoteProbe { @{ singleQuoteApplied=$true; changedSettingApplied=$true } }
            Mock Invoke-WebTypeScriptFormatProbe { @{ singleQuoteApplied=$true; widthApplied=$true; changedSettingsApplied=$true } }
            Mock Invoke-WebTypeScriptExecutionProbe { @{} }
            Mock Invoke-WebConfigurationNegativeControl { @{ name=$Name; check=$Check; exitCode=1; diagnostic=($Name -eq '.htmlvalidate.json' ? 'mycodexagent-invalid-rule' : $Name); expectedDiagnostic=($Name -eq '.htmlvalidate.json' ? 'mycodexagent-invalid-rule' : $Name) } }
            Mock Invoke-WebJestConfigurationCoverage {
                @{ testsDiscovered=1; testsRun=1; testsPassed=1; testsFailed=0; coverageStatementsCovered=1; coverageStatementsTotal=1 }
            }
            Mock Invoke-WebToolProcess {
                if ($Arguments -contains 'install') {
                    return [pscustomobject]@{ exitCode=1; output=''; error='registry unavailable' }
                }
                return [pscustomobject]@{ exitCode=0; output='1.0'; error='' }
            }
            { Invoke-WebTemplateCheck @arguments } | Should -Throw '*dependency lock failed*'
            Mock Invoke-WebToolProcess {
                if ($Arguments -contains 'ci') {
                    return [pscustomobject]@{ exitCode=1; output=''; error='install failed' }
                }
                return [pscustomobject]@{ exitCode=0; output='1.0'; error='' }
            }
            { Invoke-WebTemplateCheck @arguments } | Should -Throw '*dependency installation failed*'
        }
    }
}

Describe 'Web tool failure boundaries' {
    It 'rejects <scenario> before reporting a pass' -ForEach @(
        @{ scenario='version'; message='version could not be determined' }
        @{ scenario='format'; message='Unable to format' }
        @{ scenario='git-init'; message='Git fixture initialization failed' }
        @{ scenario='git-ignore'; message='Git ignore rules failed' }
        @{ scenario='lint'; message='lint failed' }
        @{ scenario='playwright-ci'; message='Playwright dependency installation failed' }
        @{ scenario='browser-install'; message='Chromium installation failed' }
        @{ scenario='browser-run'; message='Playwright browser test failed' }
        @{ scenario='browser-stats'; message='unsuccessful tests' }
        @{ scenario='package-version'; message='package and lock do not match' }
    ) {
        $root = Split-Path -Parent $PSScriptRoot
        $scratch = Join-Path $TestDrive ('scratch-' + $scenario)
        $tools = Join-Path $TestDrive 'tools'
        $null = New-Item -ItemType Directory -Path (Join-Path $tools 'node_modules/npm/bin') -Force
        [IO.File]::WriteAllText((Join-Path $tools 'node_modules/npm/bin/npm-cli.js'), '')
        InModuleScope WebTemplateVerification -Parameters @{ root=$root; scratch=$scratch; tools=$tools; scenario=$scenario; message=$message } {
            param($root,$scratch,$tools,$scenario,$message)
            $toolPath = Join-Path $tools 'npm.cmd'
            $arguments = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            $script:webFailureScenario = $scenario
            Mock Get-Command { [pscustomobject]@{ Source=$toolPath } }
            Mock Invoke-WebEslintConfigurationProbe { @{ ruleId='no-var'; violations=1; exitCode=1 } }
            Mock Invoke-WebPrettierQuoteProbe { @{ singleQuoteApplied=$true; changedSettingApplied=$true } }
            Mock Invoke-WebTypeScriptFormatProbe { @{ singleQuoteApplied=$true; widthApplied=$true; changedSettingsApplied=$true } }
            Mock Invoke-WebTypeScriptExecutionProbe { @{} }
            Mock Invoke-WebConfigurationNegativeControl { @{ name=$Name; check=$Check; exitCode=1; diagnostic=($Name -eq '.htmlvalidate.json' ? 'mycodexagent-invalid-rule' : $Name); expectedDiagnostic=($Name -eq '.htmlvalidate.json' ? 'mycodexagent-invalid-rule' : $Name) } }
            Mock Invoke-WebJestConfigurationCoverage {
                @{ testsDiscovered=1; testsRun=1; testsPassed=1; testsFailed=0; coverageStatementsCovered=1; coverageStatementsTotal=1 }
            }
            Mock Invoke-WebToolProcess {
                if ($Arguments -contains 'ci' -and (Split-Path -Leaf $WorkingDirectory) -eq 'shared') {
                    $null = New-Item -ItemType Directory -Path (Join-Path $WorkingDirectory 'node_modules') -Force
                }
                $failed = switch ($script:webFailureScenario) {
                    'version' { $Arguments -contains '--version' }
                    'format' { $Arguments -contains '--write' }
                    'git-init' { $Arguments -contains 'init' }
                    'git-ignore' { $Arguments -contains 'check-ignore' }
                    'lint' { $Arguments -contains 'lint' }
                    'playwright-ci' { $Arguments -contains 'ci' -and $WorkingDirectory -like '*playwright' }
                    'browser-install' { $Arguments -contains 'chromium' }
                    'browser-run' { $Arguments -contains '--reporter=json' }
                    default { $false }
                }
                if ($failed) { return [pscustomobject]@{ exitCode=1; output=''; error='consumer failure' } }
                if ($Arguments -contains '--reporter=json') {
                    $version = if ($script:webFailureScenario -eq 'package-version') { '9.9.9' } else { '1.66.0' }
                    $stats = if ($script:webFailureScenario -eq 'package-version') { @{ expected=1; unexpected=0; flaky=0; skipped=0 } } else { @{ expected=0; unexpected=1; flaky=0; skipped=0 } }
                    $json = @{ config=@{ version=$version }; stats=$stats }
                    [IO.File]::WriteAllText($Environment.PLAYWRIGHT_JSON_OUTPUT_FILE, (ConvertTo-Json $json -Depth 10))
                }
                if ($Arguments -contains 'check-ignore' -and $Arguments -contains 'src/add.js') {
                    return [pscustomobject]@{ exitCode=1; output=''; error='' }
                }
                return [pscustomobject]@{ exitCode=0; output='1.0.0'; error='' }
            }
            try {
                { Invoke-WebTemplateCheck @arguments } | Should -Throw "*$message*"
            }
            finally { Remove-Variable -Name webFailureScenario -Scope Script -ErrorAction SilentlyContinue }
        }
    }
}

Describe 'Web repository and process boundaries' {
    It 'passes environment values to the child process' {
        InModuleScope WebTemplateVerification -Parameters @{ directory=$TestDrive } {
            param($directory)
            $result = Invoke-WebToolProcess -Command (Get-Command pwsh).Source -Arguments @(
                '-NoProfile','-Command','[Console]::Write($env:WEB_FIXTURE)'
            ) -WorkingDirectory $directory -Environment @{ WEB_FIXTURE='isolated value' }
            $result.exitCode | Should -Be 0
            $result.output | Should -Be 'isolated value'
        }
    }

    It 'rejects invalid identity and changes made while checking' {
        $repo = Join-Path $TestDrive 'changing-repo'
        $evidence = Join-Path $TestDrive 'changing-evidence'
        $null = New-Item -ItemType Directory -Path $repo -Force
        & git -C $repo init --quiet
        & git -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet --allow-empty -m initial
        $commit = (& git -C $repo rev-parse HEAD).Trim()
        InModuleScope WebTemplateVerification -Parameters @{ repo=$repo; evidence=$evidence; commit=$commit } {
            param($repo,$evidence,$commit)
            { Invoke-WebTemplateVerification -RepositoryRoot $repo -EvidenceDirectory $evidence -ExpectedCommit 'invalid' -ExpectedRunId 'fixture' } | Should -Throw '*full commit*'
            { Invoke-WebTemplateVerification -RepositoryRoot $repo -EvidenceDirectory $evidence -ExpectedCommit ('a' * 40) -ExpectedRunId 'fixture' } | Should -Throw '*HEAD does not match*'
            Mock Invoke-WebTemplateCheck {
                $null = New-Item -ItemType Directory -Path $ScratchRoot -Force
                & git -C $RepositoryRoot -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet --allow-empty -m changed
            }
            $result = Invoke-WebTemplateVerification -RepositoryRoot $repo -EvidenceDirectory $evidence -ExpectedCommit $commit -ExpectedRunId 'fixture'
            $result.status | Should -Be 'fail'
            $result.error | Should -Match 'HEAD changed'
            $newCommit = (& git -C $repo rev-parse HEAD).Trim()
            Mock Invoke-WebTemplateCheck {
                $null = New-Item -ItemType Directory -Path $ScratchRoot -Force
                [IO.File]::WriteAllText((Join-Path $RepositoryRoot 'changed.txt'), 'changed')
            }
            $result = Invoke-WebTemplateVerification -RepositoryRoot $repo -EvidenceDirectory $evidence -ExpectedCommit $newCommit -ExpectedRunId 'fixture'
            $result.status | Should -Be 'fail'
            $result.error | Should -Match 'worktree changed'
        }
    }

    It 'rejects a missing npm CLI and malformed artifact identity' {
        InModuleScope WebTemplateVerification -Parameters @{ root=(Split-Path -Parent $PSScriptRoot); scratch=$TestDrive } {
            param($root,$scratch)
            $toolPath = Join-Path $scratch 'missing/npm.cmd'
            $arguments = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Get-Command { [pscustomobject]@{ Source=$toolPath } }
            { Invoke-WebTemplateCheck @arguments } | Should -Throw '*npm CLI is unavailable*'
        }
        $result = Test-WebTemplateVerificationReport -ReportPath (Join-Path $TestDrive 'missing.json') -RepositoryRoot $TestDrive -ExpectedCommit 'bad' -ExpectedRunId 'fixture'
        $result.IsValid | Should -BeFalse
        $result.Errors -join ' ' | Should -Match 'identifier is invalid'
    }
}

Describe 'Web executable configuration evidence' {
    It 'restores configuration bytes after negative controls succeed or fail' {
        InModuleScope WebTemplateVerification -Parameters @{ directory=$TestDrive } {
            param($directory)
            $path = Join-Path $directory 'tsconfig.json'
            [IO.File]::WriteAllText($path, '{"original":true}')
            Mock Invoke-WebToolProcess { [pscustomobject]@{ exitCode=1; output='tsconfig.json invalid'; error='' } }
            $result = Invoke-WebConfigurationNegativeControl -Node 'node' -NpmCli 'npm' -Project $directory -Name 'tsconfig.json' -Check 'build' -Environment @{}
            $result.exitCode | Should -Be 1
            [IO.File]::ReadAllText($path) | Should -Be '{"original":true}'
            $htmlPath = Join-Path $directory '.htmlvalidate.json'
            [IO.File]::WriteAllText($htmlPath, '{"original":true}')
            Mock Invoke-WebToolProcess { [pscustomobject]@{ exitCode=1; output='mycodexagent-invalid-rule'; error='' } }
            $html = Invoke-WebConfigurationNegativeControl -Node 'node' -NpmCli 'npm' -Project $directory -Name '.htmlvalidate.json' -Check 'lint' -Environment @{}
            $html.expectedDiagnostic | Should -Be 'mycodexagent-invalid-rule'
            [IO.File]::ReadAllText($htmlPath) | Should -Be '{"original":true}'
            Mock Invoke-WebToolProcess { [pscustomobject]@{ exitCode=0; output='ignored'; error='' } }
            { Invoke-WebConfigurationNegativeControl -Node 'node' -NpmCli 'npm' -Project $directory -Name 'tsconfig.json' -Check 'build' -Environment @{} } | Should -Throw '*did not reject invalid*'
            [IO.File]::ReadAllText($path) | Should -Be '{"original":true}'
            Mock Invoke-WebToolProcess { [pscustomobject]@{ exitCode=1; output='unrelated failure'; error='' } }
            { Invoke-WebConfigurationNegativeControl -Node 'node' -NpmCli 'npm' -Project $directory -Name 'tsconfig.json' -Check 'build' -Environment @{} } | Should -Throw '*did not reject invalid*'
            [IO.File]::ReadAllText($path) | Should -Be '{"original":true}'
        }
    }
    It 'counts only required successful consumer assertions for each configuration' {
        InModuleScope WebTemplateVerification {
            $path = 'templates/languages/javaScript/package.json'
            $checks = @(
                @{ target='javaScript'; check='lint'; passed=$true; exitCode=0; templateFiles=@(@{ path=$path }) }
                @{ target='javaScript'; check='test'; passed=$true; exitCode=0; templateFiles=@(@{ path=$path }) }
                @{ target='javaScript'; check='format:check'; passed=$true; exitCode=0; templateFiles=@(@{ path=$path }) }
            )
            $assertions = @(Get-WebConfigurationAssertion -Path $path -Checks $checks)
            $assertions.Count | Should -Be 2
            $assertions.check | Should -Contain 'lint'
            $assertions.check | Should -Contain 'test'
            $checks[1].exitCode = 1
            { Get-WebConfigurationAssertion -Path $path -Checks $checks } | Should -Throw '*assertion failed*'
            { Get-WebConfigurationAssertion -Path 'templates/languages/javaScript/unknown' -Checks $checks } | Should -Throw '*No configuration assertion*'
        }
    }
    It 'rejects missing Jest coverage or an unsupported measurement contract' {
        InModuleScope WebTemplateVerification -Parameters @{ directory=$TestDrive } {
            param($directory)
            $path = 'templates/languages/javaScript/jest.config.cjs'
            $reportPath = Join-Path $directory 'merge-web.json'
            $web = @{ checks=@(@{ check='test'; toolVersion='fixture'; templateFiles=@(@{ path=$path }) }) }
            [IO.File]::WriteAllText($reportPath, (ConvertTo-Json $web -Depth 8))
            Mock Test-WebTemplateVerificationReport { [pscustomobject]@{ IsValid=$true; Errors=@() } }
            Mock Import-Csv { @{ path='templates/languages/javaScript/jest.config.cjs'; method_id='application-quality'; required_metrics='unsupported' } }
            $arguments = @{ Report=@{ results=@(); failures=@() }; ReportPath=$reportPath; RepositoryRoot=$directory
                EvidenceDirectory=(Join-Path $directory 'merge-output'); ExpectedCommit=('a' * 40); ExpectedRunId='fixture' }
            { Merge-WebTemplateEvidence @arguments } | Should -Throw '*Missing Jest configuration coverage*'
            $web.checks[0].check = 'jest-config-coverage'
            $web.checks[0].coverageEvidence = @{ testsDiscovered=1; testsRun=1; testsPassed=1; testsFailed=0; coverageStatementsCovered=1; coverageStatementsTotal=1 }
            [IO.File]::WriteAllText($reportPath, (ConvertTo-Json $web -Depth 8))
            { Merge-WebTemplateEvidence @arguments } | Should -Throw '*Unsupported Jest configuration coverage contract*'
        }
    }
    It 'records the Jest result and measured configuration statements' {
        InModuleScope WebTemplateVerification -Parameters @{ directory=$TestDrive } {
            param($directory)
            Mock Invoke-WebToolProcess {
                if ($Arguments -contains '--require') {
                    [IO.File]::WriteAllText($Environment.WEB_CONFIG_COVERAGE_PATH, '{"s":{"0":2},"f":{},"b":{}}')
                    [IO.File]::WriteAllText($Arguments[-1], '{"numTotalTests":2,"numPassedTests":2,"numFailedTests":0,"success":true}')
                }
                return [pscustomobject]@{ exitCode=0; output=''; error='' }
            }
            $result = Invoke-WebJestConfigurationCoverage -Node 'node' -Project $directory -Environment @{}
            $result.testsPassed | Should -Be 2
            $result.coverageStatementsCovered | Should -Be 1
            $result.coverageStatementsTotal | Should -Be 1
            $result.unmeasurableDimensions | Should -Contain 'branches'
        }
    }

    It 'records the expected ESLint rule and removes the probe' {
        InModuleScope WebTemplateVerification -Parameters @{ directory=$TestDrive } {
            param($directory)
            Mock Invoke-WebToolProcess {
                [pscustomobject]@{ exitCode=1; output='[{"messages":[{"ruleId":"no-var","severity":2}]}]'; error='' }
            }
            $result = Invoke-WebEslintConfigurationProbe -Node 'node' -Project $directory -Language 'javaScript' -Environment @{}
            $result.ruleId | Should -Be 'no-var'
            $result.violations | Should -Be 1
            (Test-Path (Join-Path $directory 'src/config-probe.js')) | Should -BeFalse
        }
    }
    It 'rejects failed Jest instrumentation and invalid measured results for <scenario>' -ForEach @(
        @{ scenario='instrument'; expected='*instrumentation failed*' }
        @{ scenario='run'; expected='*consumer failed*' }
        @{ scenario='tests'; expected='*did not pass its tests*' }
        @{ scenario='coverage'; expected='*statement coverage is incomplete*' }
    ) {
        InModuleScope WebTemplateVerification -Parameters @{ directory=(Join-Path $TestDrive $scenario); scenario=$scenario; expected=$expected } {
            param($directory,$scenario,$expected)
            $null = New-Item -ItemType Directory -Path $directory -Force
            $script:coverageScenario = $scenario
            Mock Invoke-WebToolProcess {
                if ($Arguments -notcontains '--require') {
                    return [pscustomobject]@{ exitCode=($script:coverageScenario -eq 'instrument' ? 1 : 0); error='fixture'; output='' }
                }
                if ($script:coverageScenario -eq 'run') { return [pscustomobject]@{ exitCode=1; error='fixture'; output='' } }
                $coverage = @{ s=@{ '0'=($script:coverageScenario -eq 'coverage' ? 0 : 1) }; f=@{}; b=@{} }
                [IO.File]::WriteAllText($Environment.WEB_CONFIG_COVERAGE_PATH, (ConvertTo-Json $coverage -Depth 5))
                $testResult = @{ numTotalTests=1; numPassedTests=1; numFailedTests=0; success=($script:coverageScenario -ne 'tests') }
                [IO.File]::WriteAllText($Arguments[-1], (ConvertTo-Json $testResult))
                return [pscustomobject]@{ exitCode=0; error=''; output='' }
            }
            try {
                { Invoke-WebJestConfigurationCoverage -Node 'node' -Project $directory -Environment @{} } | Should -Throw $expected
            }
            finally { Remove-Variable -Name coverageScenario -Scope Script -ErrorAction SilentlyContinue }
        }
    }

    It 'rejects ESLint probes with missing violations or unexpected exit codes' {
        InModuleScope WebTemplateVerification -Parameters @{ directory=$TestDrive } {
            param($directory)
            Mock Invoke-WebToolProcess { [pscustomobject]@{ exitCode=0; output='[]'; error='' } }
            { Invoke-WebEslintConfigurationProbe -Node 'node' -Project $directory -Language 'javaScript' -Environment @{} } | Should -Throw '*did not reject*'
            Mock Invoke-WebToolProcess { [pscustomobject]@{ exitCode=1; output='[{"messages":[]}]'; error='' } }
            { Invoke-WebEslintConfigurationProbe -Node 'node' -Project $directory -Language 'typeScript' -Environment @{} } | Should -Throw '*did not apply*'
            (Test-Path (Join-Path $directory 'src/config-probe.ts')) | Should -BeFalse
        }
    }
}

Describe 'TypeScript effective configuration contract' {
    It 'rejects every relaxed required option and incompatible module setting' {
        InModuleScope WebTemplateVerification {
            $enabled = @(
                'strict','noImplicitAny','strictNullChecks','strictFunctionTypes','strictPropertyInitialization',
                'useUnknownInCatchVariables','noUncheckedIndexedAccess','exactOptionalPropertyTypes','noImplicitReturns',
                'noFallthroughCasesInSwitch','noUnusedLocals','noUnusedParameters','noImplicitOverride',
                'forceConsistentCasingInFileNames','noEmitOnError','isolatedModules','verbatimModuleSyntax','sourceMap',
                'noImplicitThis','strictBindCallApply','strictBuiltinIteratorReturn','alwaysStrict'
            )
            $options = @{ allowJs=$false; skipLibCheck=$false; module='nodenext'; moduleResolution='nodenext'; target='es2022' }
            foreach ($name in $enabled) { $options[$name] = $true }
            { Assert-WebTypeScriptConfiguration -Configuration @{ compilerOptions=$options } } | Should -Not -Throw
            foreach ($name in $enabled) {
                $options[$name] = $false
                { Assert-WebTypeScriptConfiguration -Configuration @{ compilerOptions=$options } } | Should -Throw "*$name*"
                $options[$name] = $true
            }
            foreach ($name in @('allowJs','skipLibCheck')) {
                $options[$name] = $true
                { Assert-WebTypeScriptConfiguration -Configuration @{ compilerOptions=$options } } | Should -Throw "*$name*"
                $options[$name] = $false
            }
            foreach ($name in @('module','moduleResolution','target')) {
                $original = $options[$name]
                $options[$name] = 'commonjs'
                { Assert-WebTypeScriptConfiguration -Configuration @{ compilerOptions=$options } } | Should -Throw
                $options[$name] = $original
            }
            $options.Remove('noUnusedLocals')
            { Assert-WebTypeScriptConfiguration -Configuration @{ compilerOptions=$options } } | Should -Throw '*noUnusedLocals*'
        }
    }
}

Describe 'TypeScript execution probe boundaries' {
    It 'TS-EXEC-01 <scenario> restores inputs and enforces the consumer result' -ForEach @(
        @{ scenario='success'; expected='' }
        @{ scenario='show-fail'; expected='*effective configuration failed*' }
        @{ scenario='invalid-config'; expected='*effective option must be true: strict*' }
        @{ scenario='package-type'; expected='*package must declare type module*' }
        @{ scenario='emit-fail'; expected='*ESM emit failed*' }
        @{ scenario='runtime-fail'; expected='*Node ESM execution failed*' }
        @{ scenario='negative-pass'; expected='*did not reject the incorrect*' }
        @{ scenario='negative-unrelated'; expected='*did not reject the incorrect*' }
        @{ scenario='relaxed-show-fail'; expected='*could not read the relaxed*' }
        @{ scenario='relaxed-accepted'; expected='*accepted the relaxed*' }
        @{ scenario='relaxed-unexpected'; expected='*effective option must be true: strict*' }
    ) {
        $root = Split-Path -Parent $PSScriptRoot
        $directory = Join-Path $TestDrive $scenario
        $null = New-Item -ItemType Directory -Path $directory -Force
        Copy-Item (Join-Path $root 'templates/languages/typeScript/tsconfig.json') (Join-Path $directory 'tsconfig.json')
        Copy-Item (Join-Path $root 'templates/languages/typeScript/package.json') (Join-Path $directory 'package.json')
        $packagePath = Join-Path $directory 'package.json'
        $configPath = Join-Path $directory 'tsconfig.json'
        if ($scenario -eq 'package-type') {
            [IO.File]::WriteAllText($packagePath, '{"type":"commonjs"}')
        }
        $packageBefore = [Convert]::ToBase64String([IO.File]::ReadAllBytes($packagePath))
        $configBefore = [Convert]::ToBase64String([IO.File]::ReadAllBytes($configPath))
        InModuleScope WebTemplateVerification -Parameters @{
            directory=$directory; scenario=$scenario; expected=$expected
            packagePath=$packagePath; configPath=$configPath; packageBefore=$packageBefore; configBefore=$configBefore
        } {
            param($directory,$scenario,$expected,$packagePath,$configPath,$packageBefore,$configBefore)
            $script:probeScenario = $scenario
            $script:probePackagePath = $packagePath
            $script:probeConfigPath = $configPath
            Mock Invoke-WebToolProcess {
                $options = (Get-Content $script:probeConfigPath -Raw | ConvertFrom-Json -AsHashtable).compilerOptions
                if ($Arguments -contains '--showConfig') {
                    $isRelaxed = -not $options.noUnusedLocals
                    if (($script:probeScenario -eq 'show-fail' -and -not $isRelaxed) -or
                        ($script:probeScenario -eq 'relaxed-show-fail' -and $isRelaxed)) {
                        return [pscustomobject]@{ exitCode=1; output=''; error='fixture compiler failure' }
                    }
                    if ($script:probeScenario -eq 'invalid-config' -or
                        ($script:probeScenario -eq 'relaxed-unexpected' -and $isRelaxed)) { $options.strict = $false }
                    if ($script:probeScenario -eq 'relaxed-accepted' -and $isRelaxed) { $options.noUnusedLocals = $true }
                    return [pscustomobject]@{
                        exitCode=0; output=(ConvertTo-Json @{ compilerOptions=$options } -Depth 10); error=''
                    }
                }
                if ($Arguments -contains '--outDir') {
                    return [pscustomobject]@{ exitCode=($script:probeScenario -eq 'emit-fail' ? 1 : 0); output=''; error='fixture emit' }
                }
                $package = Get-Content $script:probePackagePath -Raw | ConvertFrom-Json
                if ($package.type -eq 'commonjs') {
                    if ($script:probeScenario -eq 'negative-pass') { return [pscustomobject]@{ exitCode=0; output=''; error='' } }
                    $diagnostic = if ($script:probeScenario -eq 'negative-unrelated') { 'unrelated error' } else { "Named export 'add' not found" }
                    return [pscustomobject]@{ exitCode=1; output=''; error=$diagnostic }
                }
                return [pscustomobject]@{ exitCode=($script:probeScenario -eq 'runtime-fail' ? 1 : 0); output=''; error='fixture runtime' }
            }
            try {
                if ($expected) {
                    { Invoke-WebTypeScriptExecutionProbe -Node 'node' -Project $directory -Environment @{} } | Should -Throw $expected
                }
                else {
                    $result = Invoke-WebTypeScriptExecutionProbe -Node 'node' -Project $directory -Environment @{}
                    $result.runtimeExitCode | Should -Be 0
                    $result.emitExitCode | Should -Be 0
                    $result.packageNegativeExitCode | Should -Be 1
                    $result.relaxedRejected | Should -BeTrue
                }
                [Convert]::ToBase64String([IO.File]::ReadAllBytes($packagePath)) | Should -Be $packageBefore
                [Convert]::ToBase64String([IO.File]::ReadAllBytes($configPath)) | Should -Be $configBefore
            }
            finally {
                Remove-Variable -Name probeScenario,probePackagePath,probeConfigPath -Scope Script -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Prettier quote probe boundaries' {
    It 'WEB-PRETTIER-01 <scenario> restores configuration and removes its probe' -ForEach @(
        @{ scenario='success'; expected='' }
        @{ scenario='positive-exit'; expected='*did not apply single quotes*' }
        @{ scenario='positive-content'; expected='*did not apply single quotes*' }
        @{ scenario='negative-exit'; expected='*did not apply the changed quote setting*' }
        @{ scenario='negative-content'; expected='*did not apply the changed quote setting*' }
        @{ scenario='invalid-json'; expected='*JSON*' }
    ) {
        $directory = Join-Path $TestDrive ('prettier-' + $scenario)
        $null = New-Item -ItemType Directory -Path (Join-Path $directory 'src') -Force
        $configPath = Join-Path $directory '.prettierrc.json'
        [IO.File]::WriteAllText($configPath, ($scenario -eq 'invalid-json' ? '{invalid' : '{"singleQuote":true}'))
        $before = [Convert]::ToBase64String([IO.File]::ReadAllBytes($configPath))
        InModuleScope WebTemplateVerification -Parameters @{
            directory=$directory; scenario=$scenario; configPath=$configPath; before=$before; expected=$expected
        } {
            param($directory,$scenario,$configPath,$before,$expected)
            $script:prettierScenario = $scenario
            $script:prettierConfig = $configPath
            Mock Invoke-WebToolProcess {
                $probe = $Arguments[-1]
                $negative = [IO.File]::ReadAllText($probe).Contains("'hello'")
                if ($negative) {
                    if ($script:prettierScenario -eq 'negative-exit') { return [pscustomobject]@{ exitCode=1 } }
                    if ($script:prettierScenario -ne 'negative-content') {
                        [IO.File]::WriteAllText($probe, 'const value = "hello";')
                    }
                }
                else {
                    if ($script:prettierScenario -eq 'positive-exit') { return [pscustomobject]@{ exitCode=1 } }
                    if ($script:prettierScenario -ne 'positive-content') {
                        [IO.File]::WriteAllText($probe, "const value = 'hello';")
                    }
                }
                return [pscustomobject]@{ exitCode=0 }
            }
            try {
                if ($expected) {
                    { Invoke-WebPrettierQuoteProbe -Node 'node' -Project $directory -Prettier 'prettier' -Environment @{} } | Should -Throw $expected
                }
                else {
                    $result = Invoke-WebPrettierQuoteProbe -Node 'node' -Project $directory -Prettier 'prettier' -Environment @{}
                    $result.singleQuoteApplied | Should -BeTrue
                    $result.changedSettingApplied | Should -BeTrue
                }
                [Convert]::ToBase64String([IO.File]::ReadAllBytes($configPath)) | Should -Be $before
                (Test-Path (Join-Path $directory 'src/prettier-quote-probe.js')) | Should -BeFalse
            }
            finally { Remove-Variable -Name prettierScenario,prettierConfig -Scope Script -ErrorAction SilentlyContinue }
        }
    }
}

Describe 'TypeScript format script probe' {
    It 'TS-FORMAT-01 <scenario> enforces settings and removes the isolated consumer' -ForEach @(
        @{ scenario='success'; expected='' }
        @{ scenario='positive-exit'; expected='*did not apply single quotes*' }
        @{ scenario='positive-quotes'; expected='*did not apply single quotes*' }
        @{ scenario='positive-width'; expected='*did not apply single quotes*' }
        @{ scenario='negative-exit'; expected='*did not apply the changed quote and width*' }
        @{ scenario='negative-content'; expected='*did not apply the changed quote and width*' }
    ) {
        $directory = Join-Path $TestDrive ('ts-format-' + $scenario)
        $null = New-Item -ItemType Directory -Path $directory -Force
        [IO.File]::WriteAllText((Join-Path $directory 'package.json'), '{}')
        InModuleScope WebTemplateVerification -Parameters @{ directory=$directory; scenario=$scenario; expected=$expected } {
            param($directory,$scenario,$expected)
            $script:formatScenario = $scenario
            Mock Invoke-WebToolProcess {
                $source = Join-Path $WorkingDirectory 'probe.ts'
                if ($Arguments -contains '--no-single-quote') {
                    if ($script:formatScenario -eq 'negative-exit') { return [pscustomobject]@{ exitCode=1 } }
                    if ($script:formatScenario -ne 'negative-content') {
                        [IO.File]::WriteAllText($source, "call(`n    `"value`"`n);")
                    }
                }
                else {
                    if ($script:formatScenario -eq 'positive-exit') { return [pscustomobject]@{ exitCode=1 } }
                    if ($script:formatScenario -eq 'positive-quotes') { [IO.File]::WriteAllText($source, ('"' * 90)) }
                    elseif ($script:formatScenario -eq 'positive-width') { [IO.File]::WriteAllText($source, "'short'") }
                    else { [IO.File]::WriteAllText($source, ("call('" + ('x' * 90) + "');")) }
                }
                return [pscustomobject]@{ exitCode=0 }
            }
            try {
                if ($expected) {
                    { Invoke-WebTypeScriptFormatProbe -Node 'node' -NpmCli 'npm' -Project $directory -Environment @{} } | Should -Throw $expected
                }
                else {
                    $result = Invoke-WebTypeScriptFormatProbe -Node 'node' -NpmCli 'npm' -Project $directory -Environment @{}
                    $result.changedSettingsApplied | Should -BeTrue
                }
                (Test-Path (Join-Path $directory 'format-probe')) | Should -BeFalse
            }
            finally { Remove-Variable -Name formatScenario -Scope Script -ErrorAction SilentlyContinue }
        }
    }
}
