BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../scripts/CompiledTemplateArtifact.psm1') -Force
    $script:contract = Join-Path $PSScriptRoot '../docs/verification/templateVerificationContracts.csv'
}
Describe 'Compiled template artifact import' {
    BeforeEach {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $root -ItemType Directory -Force
        $commit = 'a' * 40
        $matrix = @(
            @('c','cmake',@('CMakeLists.txt','CMakePresets.json')),
            @('cpp','cmake',@('CMakeLists.txt','CMakePresets.json')),
            @('cSharp','dotnet',@('Directory.Build.props','Directory.Build.targets','global.json')),
            @('java','gradle',@('build.gradle.kts','gradle.properties','config/checkstyle/checkstyle.xml')),
            @('java','maven',@('pom.xml')),
            @('kotlin','gradle',@('build.gradle.kts','gradle.properties','detekt.yml')),
            @('kotlin','maven',@('pom.xml','detekt.yml'))
        )
        foreach ($entry in $matrix) {
            foreach ($source in @('template','sample')) {

                $language, $tool, $names = $entry
                if ($language -in @('cSharp','kotlin')) { $names += 'editorconfig.fragment' }
                if ($language -eq 'cSharp' -and $source -eq 'sample') { $names += 'VerificationSample.csproj' }
                $dir = Join-Path $root "compiled-template-12345-2-$language-$tool-$source"
                $null = New-Item -Path $dir -ItemType Directory -Force
                [IO.File]::WriteAllText((Join-Path $dir 'Test.xml'), '<testsuite tests="1"><testcase name="test" status="run"/></testsuite>')
                $hash = (Get-FileHash (Join-Path $dir 'Test.xml') -Algorithm SHA256).Hash.ToLowerInvariant()
                $data = @{ commit=$commit; runId='12345'; runAttempt='2'; language=$language; tool=$tool; source=$source; status='passed'; toolVersion='test 1.0'; commands=@(@{ exitCode=0 }); appliedTemplates=@($names | ForEach-Object { if ($source -eq 'sample' -and $_ -ne 'config/checkstyle/checkstyle.xml') { "docs/verification/samples/languages/$language/$(if ($_ -eq 'editorconfig.fragment') { '.editorconfig' } else { $_ })" } else { "templates/languages/$language/$_" } }); rawReports=@(@{ path='Test.xml'; sha256=$hash }); metrics=@{ testsExecuted=1 } }
                $data.metrics.testsExecuted = 1
                if ($tool -eq 'cmake') {
                    $data.commands = @(
                        @{ exitCode=0; arguments=@('cmake','--preset','windows-msvc-x64') },
                        @{ exitCode=0; arguments=@('cmake','--build','--preset','windows-msvc-x64-debug') },
                        @{ exitCode=0; arguments=@('ctest','--preset','windows-msvc-x64-debug','--output-junit','Test.xml','--no-tests=error') }
                    )
                }
                elseif ($tool -eq 'dotnet') {
                    [IO.File]::WriteAllText((Join-Path $dir 'results.trx'), '<TestRun><Counters total="1" passed="1" failed="0"/></TestRun>')
                    [IO.File]::WriteAllText((Join-Path $dir 'coverage.cobertura.xml'), '<coverage lines-valid="1" lines-covered="1" branches-valid="2" branches-covered="2"><packages><package><classes><class><methods><method><lines><line hits="1"/></lines></method></methods></class></classes></package></packages></coverage>')
                    $data.rawReports = @('results.trx','coverage.cobertura.xml' | ForEach-Object { @{ path=$_; sha256=(Get-FileHash (Join-Path $dir $_) -Algorithm SHA256).Hash.ToLowerInvariant() } })
                    $formatProject = if ($source -eq 'sample') { 'SampleApp/VerificationSample.csproj' } else { 'Library/Library.csproj' }
                    $data.commands = @(
                        @{ exitCode=0; arguments=@('dotnet','test','Tests/Sample.Tests.csproj','--configuration','Debug','--logger','trx;LogFileName=results.trx') },
                        @{ exitCode=0; arguments=@('dotnet','format','whitespace',$formatProject,'--verify-no-changes') }
                    )
                }
                elseif ($tool -eq 'maven') { $data.commands = @(@{ exitCode=0; arguments=@('mvn','-B','verify') }) }
                elseif ($tool -eq 'gradle') { $data.commands = @(@{ exitCode=0; arguments=@('gradle','--no-daemon','check') }) }
                if ($language -in @('java','kotlin')) {
                    $extension = if ($language -eq 'java') { 'java' } else { 'kt' }
                    $sourcePath = "docs/verification/samples/languages/$language/src/main/$language/org/mycodexagent/verification/VerificationSample.$extension"
                    $data.coveredSources = @(@{ path=$sourcePath; sha256=(Get-FileHash (Join-Path $PSScriptRoot "../$sourcePath") -Algorithm SHA256).Hash.ToLowerInvariant() })
                    $counters = '<counter type="INSTRUCTION" covered="4" missed="0"/><counter type="LINE" covered="1" missed="0"/><counter type="BRANCH" covered="2" missed="0"/><counter type="METHOD" covered="1" missed="0"/>'
                    [IO.File]::WriteAllText((Join-Path $dir 'jacoco.xml'), "<report><package name=""org/mycodexagent/verification""><sourcefile name=""VerificationSample.$extension"">$counters</sourcefile></package>$counters</report>")
                    $data.rawReports += @{ path='jacoco.xml'; sha256=(Get-FileHash (Join-Path $dir 'jacoco.xml') -Algorithm SHA256).Hash.ToLowerInvariant() }
                }
                $data | ConvertTo-Json -Depth 12 | Set-Content (Join-Path $dir 'report.json') -Encoding utf8
            }
        }
        $contracts = @(Import-Csv $script:contract)
        foreach ($entry in $contracts) {
            if ($entry.path -match '^templates/languages/(java|kotlin)/build.gradle.kts$|^docs/verification/samples/languages/(java|kotlin)/src/main/.*/VerificationSample\.(java|kt)$') {
                $entry.method_id = 'application-quality'
                $entry.required_metrics = 'testsDiscovered;testsRun;testsPassed;testsFailed;coverageInstructionsCovered;coverageInstructionsTotal;coverageLinesCovered;coverageLinesTotal;coverageBranchesCovered;coverageBranchesTotal;coverageMethodsCovered;coverageMethodsTotal'
            }
        }
        $fixtureContract = Join-Path $root 'fixture-contract.csv'
        $contracts | Export-Csv $fixtureContract -NoTypeInformation -Encoding utf8
        $report = @{ schemaVersion=1; commit=$commit; runId='12345-2'; status='complete'; results=@(); failures=@() }
        $script:parameters = @{ Report=$report; ArtifactRoot=$root; EvidenceDirectory=(Join-Path $root 'evidence'); ExpectedCommit=$commit; RunId='12345'; RunAttempt=2; ContractPath=$fixtureContract }
    }
    It 'keeps unmeasured application coverage unverified' {
        $merged = Merge-CompiledTemplateEvidence @parameters
        $merged.status | Should -Be 'partial'
        $merged.results.Count | Should -Be 2
        $merged.failures.Count | Should -BeGreaterThan 0
    }

    It 'accepts only a CMake preset matched to its actual cache selection' {
        $dir = Join-Path $root 'compiled-template-12345-2-c-cmake-template'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $sourcePath = 'templates/languages/c/CMakePresets.json'
        $source = Join-Path (Split-Path -Parent $PSScriptRoot) $sourcePath
        $cache = @{ path=$sourcePath; sha256=(Get-FileHash $source -Algorithm SHA256).Hash.ToLowerInvariant()
            preset='windows-msvc-x64'; cache=@{ CMAKE_GENERATOR='Visual Studio 17 2022'; CMAKE_GENERATOR_PLATFORM='x64'; BUILD_TESTING='ON'; CMAKE_C_STANDARD='17' } }
        $cacheFile = Join-Path $dir 'cmake-cache-selection.json'
        $cache | ConvertTo-Json -Depth 5 | Set-Content $cacheFile -Encoding utf8
        $data.rawReports += @{ path='cmake-cache-selection.json'; sha256=(Get-FileHash $cacheFile -Algorithm SHA256).Hash.ToLowerInvariant() }
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        $merged = Merge-CompiledTemplateEvidence @parameters
        @($merged.results | Where-Object path -CEQ $sourcePath).Count | Should -Be 1
        $cache.cache.BUILD_TESTING = 'OFF'
        $cache | ConvertTo-Json -Depth 5 | Set-Content $cacheFile -Encoding utf8
        $data.rawReports[-1].sha256 = (Get-FileHash $cacheFile -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*cache does not match*'
    }
    It 'rejects duplicate promoted targets when a sample preset falls back to the template' {
        foreach ($source in @('template','sample')) {
            $dir = Join-Path $root "compiled-template-12345-2-c-cmake-$source"
            $file = Join-Path $dir 'report.json'
            $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
            $presetPath = 'templates/languages/c/CMakePresets.json'
            if ($source -eq 'sample') {
                $data.appliedTemplates = @($data.appliedTemplates | ForEach-Object {
                        if ($_ -like '*/CMakePresets.json') { $presetPath } else { $_ }
                    })
            }
            $preset = @{ path=$presetPath; sha256=(Get-FileHash (Join-Path (Split-Path -Parent $PSScriptRoot) $presetPath) -Algorithm SHA256).Hash.ToLowerInvariant()
                preset='windows-msvc-x64'; cache=@{ CMAKE_GENERATOR='Visual Studio 17 2022'; CMAKE_GENERATOR_PLATFORM='x64'; BUILD_TESTING='ON'; CMAKE_C_STANDARD='17' } }
            $presetFile = Join-Path $dir 'cmake-cache-selection.json'
            [IO.File]::WriteAllText($presetFile, ($preset | ConvertTo-Json -Depth 5))
            $data.rawReports += @{ path='cmake-cache-selection.json'; sha256=(Get-FileHash $presetFile -Algorithm SHA256).Hash.ToLowerInvariant() }
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        }
        InModuleScope CompiledTemplateArtifact -Parameters @{ arguments=$parameters } {
            param($arguments)
            $forward = $arguments
            Mock Test-Path { Microsoft.PowerShell.Management\Test-Path -LiteralPath $LiteralPath -PathType $PathType }
            Mock Test-Path { $false } -ParameterFilter { $LiteralPath.Replace('\','/').EndsWith('/samples/languages/c/CMakePresets.json') }
            { Merge-CompiledTemplateEvidence @forward } | Should -Throw '*Duplicate compiled evidence targets*'
        }
    }

    It 'rejects modified raw evidence' {
        Add-Content (Join-Path $root 'compiled-template-12345-2-c-cmake-template/Test.xml') 'tamper'
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw
    }
    It 'rejects a mismatched attempt' {
        $script:parameters.RunAttempt = 3
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw
    }
    It 'rejects an incomplete applied template list' {
        $file = Join-Path $root 'compiled-template-12345-2-c-cmake-template/report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $data.appliedTemplates = @('templates/languages/c/CMakeLists.txt')
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw
    }

    It 'promotes only explicitly measured source contracts' {
        $merged = Merge-CompiledTemplateEvidence @parameters
        $merged.results.Count | Should -Be 2
        foreach ($row in @($merged.results | Where-Object methodId -eq 'application-quality')) {
            $row.path | Should -Match '/src/main/'
            $row.metrics.coverageInstructionsCovered | Should -Be 4
            $row.metrics.testsRun | Should -Be 1
            $row.metrics.testsPassed | Should -Be 1
            $row.metrics.coverageBranchesCovered | Should -Be 2
            $row.metrics.coverageBranchesTotal | Should -Be 2
        }
    }

    It 'rejects changed source identity, inaccurate claims and incomplete source coverage' {
        $dir = Join-Path $root 'compiled-template-12345-2-java-gradle-template'
        $file = Join-Path $dir 'report.json'
        $original = Get-Content $file -Raw
        $data = $original | ConvertFrom-Json -AsHashtable
        $data.coveredSources[0].sha256 = '0' * 64
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*source identity mismatch*'
        $data = $original | ConvertFrom-Json -AsHashtable
        $data.metrics.lineCovered = 99
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*differs from raw XML*'
        $data = $original | ConvertFrom-Json -AsHashtable
        $coverage = Join-Path $dir 'jacoco.xml'
        $xml = [xml](Get-Content $coverage -Raw)
        $counter = $xml.SelectSingleNode('//sourcefile/counter[@type="INSTRUCTION"]')
        $counter.SetAttribute('missed', '1')
        $counter.SetAttribute('covered', '3')
        $xml.Save($coverage)
        $data.rawReports | Where-Object path -eq 'jacoco.xml' | ForEach-Object {
            $_.sha256 = (Get-FileHash $coverage -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Incomplete compiled Instructions*'
    }

    It 'rejects a claimed test count that differs from XML' {
        $file = Join-Path $root 'compiled-template-12345-2-c-cmake-template/report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $data.metrics.testsExecuted = 99
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw
    }
    It 'rejects invalid workflow identity and duplicate contracts' {
        $script:parameters.ExpectedCommit = 'invalid'
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw
        $script:parameters.ExpectedCommit = $commit
        $contracts = @(Import-Csv $script:contract)
        $duplicate = Join-Path $root 'duplicate.csv'
        @($contracts) + @($contracts[0]) | Export-Csv $duplicate -Encoding utf8
        $script:parameters.ContractPath = $duplicate
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Duplicate template contract*'
    }

    It 'rejects invalid report identity, empty raw data and unsafe references' {
        $file = Join-Path $root 'compiled-template-12345-2-c-cmake-template/report.json'
        $original = Get-Content $file -Raw
        foreach ($mutation in @('identity','empty','duplicate','unsafe','failedCommand','emptyApplied')) {
            $data = $original | ConvertFrom-Json -AsHashtable
            switch ($mutation) {
                identity { $data.runAttempt = '3' }
                empty { $data.rawReports = @() }
                duplicate { $data.rawReports += $data.rawReports[0] }
                unsafe { $data.rawReports[0].path = '../outside.xml' }
                failedCommand { $data.commands[0].exitCode = 1 }
                emptyApplied { $data.appliedTemplates = @() }
            }
            $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
            { Merge-CompiledTemplateEvidence @parameters } | Should -Throw
        }
        [IO.File]::WriteAllText($file, $original)
    }

    It 'rejects skipped tests and missing MSVC commands even with matching raw hashes' {
        $dir = Join-Path $root 'compiled-template-12345-2-c-cmake-template'
        $file = Join-Path $dir 'report.json'
        $original = Get-Content $file -Raw
        $xml = Join-Path $dir 'Test.xml'
        [IO.File]::WriteAllText($xml, '<testsuite><testcase><skipped/></testcase></testsuite>')
        $data = $original | ConvertFrom-Json -AsHashtable
        $data.rawReports[0].sha256 = (Get-FileHash $xml -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*skipped*'
        [IO.File]::WriteAllText($xml, '<testsuite><testcase name="test" status="run"/></testsuite>')
        $data.rawReports[0].sha256 = (Get-FileHash $xml -Algorithm SHA256).Hash.ToLowerInvariant()
        $data.commands = @(@{ exitCode=0; arguments=@('cmake','--version') })
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*configure/build/test*'
    }

    It 'rejects invalid .NET coverage and missing formatting commands' {
        $dir = Join-Path $root 'compiled-template-12345-2-cSharp-dotnet-template'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $coverage = Join-Path $dir 'coverage.cobertura.xml'
        [IO.File]::WriteAllText($coverage, '<coverage lines-valid="2" lines-covered="1"/>')
        $data.rawReports | Where-Object path -eq 'coverage.cobertura.xml' | ForEach-Object { $_.sha256 = (Get-FileHash $coverage -Algorithm SHA256).Hash.ToLowerInvariant() }
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*coverage*'
        [IO.File]::WriteAllText($coverage, '<coverage lines-valid="1" lines-covered="1"/>')
        $data.rawReports | Where-Object path -eq 'coverage.cobertura.xml' | ForEach-Object { $_.sha256 = (Get-FileHash $coverage -Algorithm SHA256).Hash.ToLowerInvariant() }
        $data.commands = @($data.commands | Where-Object { $_.arguments -notcontains 'format' })
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*formatting*'
    }

    It 'handles report objects and removes replaced results and failures' {
        $script:parameters.Report = [pscustomobject]@{
            schemaVersion=1; commit=$commit; runId='12345-2'; status='partial'
            results=@(@{ path='docs/verification/samples/languages/java/src/main/java/org/mycodexagent/verification/VerificationSample.java' })
            failures=@(@{ Path='docs/verification/samples/languages/java/src/main/java/org/mycodexagent/verification/VerificationSample.java' })
        }
        $merged = Merge-CompiledTemplateEvidence @parameters
        @($merged.failures | Where-Object Path -eq 'docs/verification/samples/languages/java/src/main/java/org/mycodexagent/verification/VerificationSample.java').Count | Should -Be 0
        @($merged.results | Where-Object path -eq 'docs/verification/samples/languages/java/src/main/java/org/mycodexagent/verification/VerificationSample.java').Count | Should -Be 1
    }
    It 'marks a complete report only when every selected contract is satisfied' {
        $first = Merge-CompiledTemplateEvidence @parameters
        $contracts = @(Import-Csv $parameters.ContractPath | Where-Object { $_.path -in @($first.results.path) })
        $selected = Join-Path $root 'selected.csv'
        $contracts | Export-Csv $selected -Encoding utf8
        $script:parameters.ContractPath = $selected
        $merged = Merge-CompiledTemplateEvidence @parameters
        $merged.status | Should -Be 'complete'
        $merged.failures.Count | Should -Be 0
    }

    It 'rejects non-directory roots and non-file reports' {
        $script:parameters.ArtifactRoot = Join-Path $root 'not-a-directory'
        [IO.File]::WriteAllText($script:parameters.ArtifactRoot, 'file')
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*plain directory*'
        $script:parameters.ArtifactRoot = $root
        $file = Join-Path $root 'compiled-template-12345-2-c-cmake-template/report.json'
        Move-Item $file "$file.backup"
        $null = New-Item -ItemType Directory -Path $file
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*plain file*'
    }

    It 'rejects absent or empty test XML and missing build commands' {
        $dir = Join-Path $root 'compiled-template-12345-2-c-cmake-template'
        $file = Join-Path $dir 'report.json'
        $original = Get-Content $file -Raw
        $data = $original | ConvertFrom-Json -AsHashtable
        $xml = Join-Path $dir 'Test.xml'
        [IO.File]::WriteAllText($xml, '<testsuite tests="0"/>')
        $data.rawReports[0].sha256 = (Get-FileHash $xml -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Empty test report*'
        $data.rawReports[0].path = 'missing.xml'
        [IO.File]::WriteAllText((Join-Path $dir 'missing.xml'), '<testsuite><testcase name="test"/></testsuite>')
        $data.rawReports[0].sha256 = (Get-FileHash (Join-Path $dir 'missing.xml') -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*No executable test XML*'
    }

    It 'rejects missing Maven and Gradle verification commands' {
        foreach ($tool in @('maven','gradle')) {
            $file = Join-Path $root "compiled-template-12345-2-java-$tool-template/report.json"
            $original = Get-Content $file -Raw
            $data = $original | ConvertFrom-Json -AsHashtable
            $data.commands = @(@{ exitCode=0; arguments=@('tool','--version') })
            $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
            { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Required*'
            [IO.File]::WriteAllText($file, $original)
        }
    }
    It 'rejects incomplete .NET test counters and missing test commands' {
        $dir = Join-Path $root 'compiled-template-12345-2-cSharp-dotnet-template'
        $file = Join-Path $dir 'report.json'
        $original = Get-Content $file -Raw
        $data = $original | ConvertFrom-Json -AsHashtable
        $trx = Join-Path $dir 'results.trx'
        [IO.File]::WriteAllText($trx, '<TestRun><Counters total="2" passed="1" failed="1"/></TestRun>')
        foreach ($item in $data.rawReports) {
            if ($item.path -eq 'results.trx') { $item.sha256 = (Get-FileHash $trx -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*test results*'
        [IO.File]::WriteAllText($trx, '<TestRun><Counters total="1" passed="1" failed="0"/></TestRun>')
        foreach ($item in $data.rawReports) {
            if ($item.path -eq 'results.trx') { $item.sha256 = (Get-FileHash $trx -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
        $data.metrics.testsExecuted = 2
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*differs from TRX*'
        $data.metrics.testsExecuted = 1
        $data.commands = @($data.commands | Where-Object { $_.arguments -notcontains 'test' })
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*test/build command*'
    }

    It 'rejects a linked artifact root and linked raw report directories' -Skip:(-not $IsWindows) {
        $link = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Junction -Path $link -Target $root
        try {
            $script:parameters.ArtifactRoot = $link
            { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*plain directory*'
        }
        finally { Remove-Item -LiteralPath $link -Force }
        $script:parameters.ArtifactRoot = $root
        $dir = Join-Path $root 'compiled-template-12345-2-c-cmake-template'
        $real = Join-Path $dir 'real'
        $null = New-Item -ItemType Directory -Path $real
        Move-Item (Join-Path $dir 'Test.xml') (Join-Path $real 'Test.xml')
        $link = Join-Path $dir 'link'
        $null = New-Item -ItemType Junction -Path $link -Target $real
        try {
            $file = Join-Path $dir 'report.json'
            $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
            $data.rawReports[0].path = 'link/Test.xml'
            $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
            { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*reparse point*'
        }
        finally { Remove-Item -LiteralPath $link -Force }
    }
    It 'rejects tampered preset identity and source hash' {
        $dir = Join-Path $root 'compiled-template-12345-2-c-cmake-template'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $path = 'templates/languages/c/CMakePresets.json'
        $preset = @{ path=$path; sha256=(Get-FileHash (Join-Path (Split-Path -Parent $PSScriptRoot) $path) -Algorithm SHA256).Hash.ToLowerInvariant(); preset='wrong'; cache=@{} }
        $presetFile = Join-Path $dir 'cmake-cache-selection.json'
        [IO.File]::WriteAllText($presetFile, ($preset | ConvertTo-Json -Depth 5))
        $data.rawReports += @{ path='cmake-cache-selection.json'; sha256=(Get-FileHash $presetFile -Algorithm SHA256).Hash.ToLowerInvariant() }
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*preset identity mismatch*'
        $preset.preset = 'windows-msvc-x64'
        $preset.sha256 = '0' * 64
        [IO.File]::WriteAllText($presetFile, ($preset | ConvertTo-Json -Depth 5))
        $data.rawReports[-1].sha256 = (Get-FileHash $presetFile -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*source hash mismatch*'
    }

    It 'does not promote a contract with an unsupported verification method' {
        $contracts = @(Import-Csv $script:contract)
        $entry = $contracts | Where-Object path -CEQ 'templates/languages/c/CMakeLists.txt'
        $entry.method_id = 'fixture-consumer'
        $contractFile = Join-Path $root 'unsupported-contract.csv'
        $contracts | Export-Csv $contractFile -Encoding utf8
        $script:parameters.ContractPath = $contractFile
        $result = Merge-CompiledTemplateEvidence @parameters
        @($result.results | Where-Object path -CEQ $entry.path).Count | Should -Be 0
        $result.status | Should -Be 'partial'
    }

    It 'rejects a file in place of an artifact directory' {
        $dir = Join-Path $root 'compiled-template-12345-2-c-cmake-template'
        Move-Item -LiteralPath $dir -Destination "$dir-backup"
        [IO.File]::WriteAllText($dir, 'not a directory')
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*artifact directory must be plain*'
    }

    It 'rejects missing .NET and JVM coverage reports' {
        foreach ($language in @('cSharp-dotnet','java-gradle')) {
            $file = Join-Path $root "compiled-template-12345-2-$language-template/report.json"
            $original = Get-Content $file -Raw
            $data = $original | ConvertFrom-Json -AsHashtable
            $data.rawReports = @($data.rawReports | Where-Object { $_.path -notmatch 'coverage\.cobertura\.xml|jacoco\.xml' })
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
            try {
                $expected = if ($language -eq 'cSharp-dotnet') { '*Missing .NET test or coverage report*' } else { '*Missing or duplicate compiled coverage report*' }
                { Merge-CompiledTemplateEvidence @parameters } | Should -Throw $expected
            }
            finally { [IO.File]::WriteAllText($file, $original) }
        }
    }

    It 'validates the C++ standard from the selected CMake preset' {
        $dir = Join-Path $root 'compiled-template-12345-2-cpp-cmake-template'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $sourcePath = 'templates/languages/cpp/CMakePresets.json'
        $source = Join-Path (Split-Path -Parent $PSScriptRoot) $sourcePath
        $preset = @{ path=$sourcePath; sha256=(Get-FileHash $source -Algorithm SHA256).Hash.ToLowerInvariant(); preset='windows-msvc-x64'
            cache=@{ CMAKE_GENERATOR='Visual Studio 17 2022'; CMAKE_GENERATOR_PLATFORM='x64'; BUILD_TESTING='ON'; CMAKE_CXX_STANDARD='23' } }
        $presetFile = Join-Path $dir 'cmake-cache-selection.json'
        [IO.File]::WriteAllText($presetFile, ($preset | ConvertTo-Json -Depth 5))
        $data.rawReports += @{ path='cmake-cache-selection.json'; sha256=(Get-FileHash $presetFile -Algorithm SHA256).Hash.ToLowerInvariant() }
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        $result = Merge-CompiledTemplateEvidence @parameters
        @($result.results | Where-Object path -CEQ $sourcePath).Count | Should -Be 1
        $preset.cache.CMAKE_CXX_STANDARD = '20'
        [IO.File]::WriteAllText($presetFile, ($preset | ConvertTo-Json -Depth 5))
        $data.rawReports[-1].sha256 = (Get-FileHash $presetFile -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*cache does not match*'
    }
}

Describe 'Compiled consumer coverage validation boundaries' {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot '../scripts/CompiledTemplateArtifact.psm1') -Force
    }

    It 'rejects malformed <tool> coverage for <reason>' -ForEach @(
        @{ tool='dotnet'; reason='wrong root'; xml='<report/>'; source='' },
        @{ tool='dotnet'; reason='missing counters'; xml='<coverage/>'; source='' },
        @{ tool='gradle'; reason='wrong root'; xml='<coverage/>'; source='' },
        @{ tool='gradle'; reason='missing source'; xml='<report/>'; source='Example.java' },
        @{ tool='gradle'; reason='duplicate source'; xml='<report><package name="org/mycodexagent/verification"><sourcefile name="Example.java"/><sourcefile name="Example.java"/></package></report>'; source='Example.java' },
        @{ tool='gradle'; reason='duplicate counter'; xml='<report><counter type="LINE" covered="1" missed="0"/><counter type="LINE" covered="1" missed="0"/></report>'; source='' },
        @{ tool='gradle'; reason='negative counter'; xml='<report><counter type="INSTRUCTION" covered="-1" missed="1"/></report>'; source='' },
        @{ tool='dotnet'; reason='covered exceeds total'; xml='<coverage lines-covered="2" lines-valid="1" branches-covered="1" branches-valid="1"/>'; source='' }
    ) {
        $file = Join-Path $TestDrive 'coverage-boundary.xml'
        [IO.File]::WriteAllText($file, $xml)
        {
            & (Get-Module CompiledTemplateArtifact) {
                param($File, $Tool, $Source)
                Get-CompiledConsumerCoverage -Path $File -Tool $Tool -SourceFile $Source
            } $file $tool $source
        } | Should -Throw
    }
}
