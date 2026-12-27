BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../scripts/CompiledTemplateArtifact.psm1') -Force
    $script:contract = Join-Path $PSScriptRoot '../docs/verification/templateVerificationContracts.csv'
    function Get-FixtureTextHash([string]$Path) {
        $bytes = [IO.File]::ReadAllBytes($Path)
        $text = [Text.Encoding]::UTF8.GetString($bytes).Replace("`r`n", "`n")
        [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant()
    }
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
            @('java','maven',@('pom.xml','config/checkstyle/checkstyle.xml')),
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
                $caseXml = if ($language -in @('java','kotlin')) {
                    $method = if ($language -eq 'java') { 'addsTwoIntegers' } else { 'additionAssertion' }
                    "<testsuite tests=`"1`"><testcase classname=`"org.mycodexagent.verification.VerificationSampleTest`" name=`"$method`" status=`"run`"/></testsuite>"
                } else { '<testsuite tests="1"><testcase name="test" status="run"/></testsuite>' }
                [IO.File]::WriteAllText((Join-Path $dir 'Test.xml'), $caseXml)
                $hash = (Get-FileHash (Join-Path $dir 'Test.xml') -Algorithm SHA256).Hash.ToLowerInvariant()
                $data = @{ commit=$commit; runId='12345'; runAttempt='2'; language=$language; tool=$tool; source=$source; status='passed'; toolVersion='test 1.0'; commands=@(@{ exitCode=0 }); appliedTemplates=@($names | ForEach-Object { if ($source -eq 'sample' -and $_ -ne 'config/checkstyle/checkstyle.xml') { "docs/verification/samples/languages/$language/$(if ($_ -eq 'editorconfig.fragment') { '.editorconfig' } else { $_ })" } else { "templates/languages/$language/$_" } }); rawReports=@(@{ path='Test.xml'; sha256=$hash }); metrics=@{ testsExecuted=1 } }
                $data.metrics.testsExecuted = 1
                if ($tool -eq 'cmake') {
                    $data.commands = @(
                        @{ exitCode=0; arguments=@('cmake','--preset','windows-msvc-x64','-DCMAKE_EXE_LINKER_FLAGS=/PROFILE') },
                        @{ exitCode=0; arguments=@('cmake','--build','--preset','windows-msvc-x64-debug') },
                        @{ exitCode=0; arguments=@('ctest','--preset','windows-msvc-x64-debug','--output-junit','Test.xml','--no-tests=error') }
                    )
                    $target = if ($source -eq 'template') { 'sample_test.exe' } else { "${language}_template_test.exe" }
                    $exe = "C:/fixture/Debug/$target"
                    $collector = 'C:/tools/Microsoft.CodeCoverage.Console.exe'
                    $data.commands += @{ exitCode=0; arguments=@($collector,'instrument',$exe) }
                    $data.commands += @{ exitCode=0; arguments=@($collector,'collect','--output','C:/fixture/native-coverage.cobertura.xml','--output-format','cobertura',$exe) }
                    $sourcePath = "docs/verification/samples/languages/$language/tests/test.$language"
                    $data.coveredSources = @(@{ path=$sourcePath; sha256=Get-FixtureTextHash (Join-Path $PSScriptRoot "../$sourcePath") })
                    $coverage = "<coverage><packages><package><classes><class filename='C:/fixture/tests/test.$language'><methods><method name='main'><lines><line number='1' hits='1'/></lines></method></methods><lines><line number='1' hits='1'/></lines></class></classes></package></packages></coverage>"
                    $coveragePath = Join-Path $dir 'native-coverage.cobertura.xml'
                    [IO.File]::WriteAllText($coveragePath, $coverage)
                    $data.rawReports += @{ path='native-coverage.cobertura.xml'; sha256=(Get-FileHash $coveragePath -Algorithm SHA256).Hash.ToLowerInvariant() }
                    if ($source -eq 'template') {
                        $cmakePath = "templates/languages/$language/CMakeLists.txt"
                        $cmakeFile = Join-Path $PSScriptRoot "../$cmakePath"
                        $trace = @('{"version":{"major":1,"minor":2}}')
                        $lineNumber = 0
                        foreach ($line in (Get-Content $cmakeFile)) {
                            $lineNumber++
                            if ($line -match '^\s*(cmake_minimum_required|project|set|add_library|target_compile_options)\(') {
                                $trace += ConvertTo-Json -Compress -InputObject @{ file='C:/fixture/CMakeLists.txt'; line=$lineNumber; cmd=$Matches[1] }
                            }
                        }
                        $tracePath = Join-Path $dir 'cmake-config-trace.jsonl'
                        [IO.File]::WriteAllLines($tracePath, $trace)
                        $data.cmakeSourceCoverage = @{ path=$cmakePath; sha256=Get-FixtureTextHash $cmakeFile
                            statementsCovered=$trace.Count-1; statementsTotal=$trace.Count-1; stagedSource='C:/fixture/CMakeLists.txt' }
                        $data.rawReports += @{ path='cmake-config-trace.jsonl'; sha256=(Get-FileHash $tracePath -Algorithm SHA256).Hash.ToLowerInvariant() }
                    }
                    $warningPath = Join-Path $dir 'cmake-warning-options.json'
                    $warningTarget = if ($source -eq 'template') { 'sample_test' } else { "$($language)_template_test" }
                    $warningLanguage = if ($language -eq 'c') { 'C' } else { 'CXX' }
                    [IO.File]::WriteAllText($warningPath, (@{target=$warningTarget; language=$warningLanguage; compilerId='MSVC'; compilerPath='cl.exe'; fragments=@('/W4')} | ConvertTo-Json))
                    $data.rawReports += @{ path='cmake-warning-options.json'; sha256=(Get-FileHash $warningPath -Algorithm SHA256).Hash.ToLowerInvariant() }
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
                    if ($source -eq 'sample') {
                        $data.commands += @{ exitCode=0; arguments=@('dotnet','run','--project','SampleApp/VerificationSample.csproj') }
                        $programPath = 'docs/verification/samples/languages/cSharp/Program.cs'
                        $program = (Get-Content (Join-Path $PSScriptRoot "../$programPath") -Raw).Replace("`r`n","`n")
                        $alteredHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($program.Replace('!= 42','!= 43')))).ToLowerInvariant()
                        $control = @{ path=$programPath; sha256=Get-FixtureTextHash (Join-Path $PSScriptRoot "../$programPath"); alteredSha256=$alteredHash; positiveExitCode=0; positiveOutput='CSharp consumer assertion passed.'; negativeBuildExitCode=0; negativeExitCode=1; negativeArguments=@('dotnet','run','--no-build','--project','SampleApp/VerificationSample.csproj') }
                        $controlPath = Join-Path $dir 'csharp-fixture-control.json'
                        [IO.File]::WriteAllText($controlPath, ($control | ConvertTo-Json -Depth 5))
                        $data.rawReports += @{ path='csharp-fixture-control.json'; sha256=(Get-FileHash $controlPath -Algorithm SHA256).Hash.ToLowerInvariant() }
                    }
                }
                elseif ($tool -eq 'maven') { $data.commands = @(@{ exitCode=0; arguments=@('mvn','-B','verify') }) }
                elseif ($tool -eq 'gradle') { $data.commands = @(@{ exitCode=0; arguments=@('gradle','--no-daemon','check') }) }
                if ($language -in @('java','kotlin')) {
                    $extension = if ($language -eq 'java') { 'java' } else { 'kt' }
                    if ($tool -eq 'gradle' -and $source -eq 'template') {
                        $fixturePath = "docs/verification/samples/languages/$language/src/test/$language/org/mycodexagent/verification/VerificationSampleTest.$extension"
                        $data.fixtureSources = @(@{ path=$fixturePath; sha256=Get-FixtureTextHash (Join-Path $PSScriptRoot "../$fixturePath") })
                    }
                    $sourcePath = "docs/verification/samples/languages/$language/src/main/$language/org/mycodexagent/verification/VerificationSample.$extension"
                    $data.coveredSources = @(@{ path=$sourcePath; sha256=Get-FixtureTextHash (Join-Path $PSScriptRoot "../$sourcePath") })
                    $counters = '<counter type="INSTRUCTION" covered="4" missed="0"/><counter type="LINE" covered="1" missed="0"/><counter type="BRANCH" covered="2" missed="0"/><counter type="METHOD" covered="1" missed="0"/>'
                    [IO.File]::WriteAllText((Join-Path $dir 'jacoco.xml'), "<report><package name=""org/mycodexagent/verification""><sourcefile name=""VerificationSample.$extension"">$counters</sourcefile></package>$counters</report>")
                    $data.rawReports += @{ path='jacoco.xml'; sha256=(Get-FileHash (Join-Path $dir 'jacoco.xml') -Algorithm SHA256).Hash.ToLowerInvariant() }
                }
                $probes = @()
                foreach ($path in $data.appliedTemplates) {
                    $name = [IO.Path]::GetFileName($path)
                    $command = switch ("$tool/$name") {
                        'cmake/CMakeLists.txt' { 'cmake --preset windows-msvc-x64 -DCMAKE_EXE_LINKER_FLAGS=/PROFILE' }
                        'dotnet/Directory.Build.props' { 'dotnet msbuild Tests/Sample.Tests.csproj -getProperty:Nullable,ImplicitUsings,Deterministic,EnableNETAnalyzers,AnalysisLevel,AllowUnsafeBlocks,TreatWarningsAsErrors' }
                        'dotnet/Directory.Build.targets' { 'dotnet msbuild Tests/Sample.Tests.csproj -getProperty:CollectCoverage,CoverletOutputFormat,Threshold,ThresholdType,ThresholdStat' }
                        'dotnet/global.json' { 'dotnet --version' }
                        'dotnet/VerificationSample.csproj' { 'dotnet msbuild SampleApp/VerificationSample.csproj -getProperty:TargetFramework' }
                        'gradle/build.gradle.kts' { 'gradle --no-daemon help' }
                        'gradle/gradle.properties' { 'gradle --no-daemon help' }
                        'gradle/checkstyle.xml' { 'gradle --no-daemon checkstyleMain' }
                        'gradle/detekt.yml' { 'gradle --no-daemon detekt' }
                        'maven/pom.xml' { 'mvn -B validate' }
                        'maven/checkstyle.xml' { 'mvn -B checkstyle:check' }
                    }
                    if (-not $command) { continue }
                    $staged = switch ($name) {
                        'checkstyle.xml' { 'config/checkstyle/checkstyle.xml' }
                        'VerificationSample.csproj' { 'SampleApp/VerificationSample.csproj' }
                        default { $name }
                    }
                    $probes += @{ path=$path; sha256=Get-FixtureTextHash (Join-Path $PSScriptRoot "../$path")
                        stagedPath=$staged; arguments=@($command -split ' '); positiveExitCode=0; negativeExitCode=1; diagnostic=$name }
                }
                $probeFile = Join-Path $dir 'compiled-configuration-probes.json'
                [IO.File]::WriteAllText($probeFile, (ConvertTo-Json -InputObject @($probes) -Depth 8))
                $data.rawReports += @{ path='compiled-configuration-probes.json'; sha256=(Get-FileHash $probeFile -Algorithm SHA256).Hash.ToLowerInvariant() }
                if ($language -in @('java','kotlin') -and $source -eq 'template') {
                    $base = if ($tool -eq 'maven') { @('mvn','-B') } else { @('gradle','--no-daemon') }
                    $skip = if ($tool -eq 'maven') { @('-DskipTests','verify') } else { @('-x','test','jacocoTestCoverageVerification') }
                    $agent = if ($tool -eq 'maven') { @('-Djacoco.skip=true','verify') } else { @('jacocoTestCoverageVerification') }
                    $controls = @(
                        @{ name='skipped-tests-with-stale-data'; arguments=@($base + $skip); exitCode=1; staleDataSeeded=$true; diagnostic='JaCoCo execution data is missing or empty.' }
                        @{ name='agent-disabled'; arguments=@($base + $agent); exitCode=1; staleDataSeeded=$false; diagnostic='JaCoCo execution data is missing or empty.' }
                    )
                    if ($language -eq 'kotlin') {
                        $detekt = if ($tool -eq 'maven') { @('verify') } else { @('detekt') }
                        $ktlint = if ($tool -eq 'maven') { @('generate-sources','generate-test-sources','com.github.gantsign.maven:ktlint-maven-plugin:check') } else { @('ktlintMainSourceSetCheck') }
                        $controls += @{ name='detekt-violation'; arguments=@($base + $detekt); exitCode=1; staleDataSeeded=$false; diagnostic='FunctionNaming' }
                        $controls += @{ name='ktlint-violation'; arguments=@($base + $ktlint); exitCode=1; staleDataSeeded=$false; diagnostic='Missing spacing around' }
                    }
                    $negativeFile = Join-Path $dir 'compiled-jvm-negative-controls.json'
                    [IO.File]::WriteAllText($negativeFile, (ConvertTo-Json -InputObject $controls -Depth 8))
                    $data.rawReports += @{ path='compiled-jvm-negative-controls.json'; sha256=(Get-FileHash $negativeFile -Algorithm SHA256).Hash.ToLowerInvariant() }
                    if ($tool -eq 'maven') {
                        $realms = @{ 'org.apache.maven.plugins:maven-antrun-plugin'=@{ 'org.codehaus.plexus:plexus-utils'='3.6.1' } }
                                    $realms['org.apache.maven.plugins:maven-clean-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='4.0.3' }
                                    $realms['org.jacoco:jacoco-maven-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='3.6.1'; 'commons-io:commons-io'='2.14.0' }
                                    $compilerPlexus = if ($language -eq 'java') { '4.0.3' } else { '3.6.1' }
                                    $realms['org.apache.maven.plugins:maven-compiler-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'=$compilerPlexus; 'commons-io:commons-io'='2.14.0' }
                                    $realms['org.apache.maven.plugins:maven-resources-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='3.6.1' }
                                    if ($language -eq 'java') {
                                        $realms['org.apache.maven.plugins:maven-checkstyle-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='4.0.3'; 'org.apache.commons:commons-lang3'='3.18.0' }
                                    }
                                    if ($language -eq 'kotlin') {
                                        $realms['org.apache.maven.plugins:maven-jar-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='3.6.1'; 'commons-io:commons-io'='2.14.0' }
                                        $realms['org.jetbrains.kotlin:kotlin-maven-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='3.6.1'; 'commons-io:commons-io'='2.14.0' }
                                        $realms['org.apache.maven.plugins:maven-resources-plugin']['commons-io:commons-io'] = '2.14.0'
                                        $realms['org.apache.maven.plugins:maven-resources-plugin']['org.apache.commons:commons-lang3'] = '3.18.0'
                                        $realms['org.codehaus.mojo:build-helper-maven-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='4.0.3' }
                            $realms['com.github.ozsie:detekt-maven-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='3.6.1' }
                            $realms['com.github.gantsign.maven:ktlint-maven-plugin'] = @{
                                'org.codehaus.plexus:plexus-utils'='3.6.1'; 'commons-io:commons-io'='2.14.0';
                                'org.apache.commons:commons-lang3'='3.18.0' }
                        }
                        $security = @{ arguments=@('mvn','-X','-B','clean','verify'); exitCode=0; realms=$realms }
                        $securityFile = Join-Path $dir 'maven-plugin-security.json'
                        [IO.File]::WriteAllText($securityFile, (ConvertTo-Json -InputObject $security -Depth 8))
                        $data.rawReports += @{ path='maven-plugin-security.json'; sha256=(Get-FileHash $securityFile -Algorithm SHA256).Hash.ToLowerInvariant() }
                    }
                    if ($language -eq 'kotlin' -and $tool -eq 'maven') {
                        $mixed = @{ arguments=@('mvn','-B','test-compile'); exitCode=0; classes=@(
                            'target/classes/org/mycodexagent/verification/MixedKotlin.class',
                            'target/classes/org/mycodexagent/verification/MixedJava.class',
                            'target/test-classes/org/mycodexagent/verification/MixedKotlinTest.class',
                            'target/test-classes/org/mycodexagent/verification/MixedJavaTest.class') }
                        $mixedFile = Join-Path $dir 'compiled-jvm-mixed-sources.json'
                        [IO.File]::WriteAllText($mixedFile, (ConvertTo-Json -InputObject $mixed -Depth 8))
                        $data.rawReports += @{ path='compiled-jvm-mixed-sources.json'; sha256=(Get-FileHash $mixedFile -Algorithm SHA256).Hash.ToLowerInvariant() }
                    }
                }
                $data | ConvertTo-Json -Depth 12 | Set-Content (Join-Path $dir 'report.json') -Encoding utf8
            }
        }
        $contracts = @(Import-Csv $script:contract)
        foreach ($entry in $contracts) {
            if ($entry.path -match '^docs/verification/samples/languages/(c|cpp)/tests/test\.(c|cpp)$') {
                $entry.method_id = 'application-quality'
                $entry.required_metrics = 'testsDiscovered;testsRun;testsPassed;testsFailed;coverageLinesCovered;coverageLinesTotal;coverageMethodsCovered;coverageMethodsTotal'
            }
            if ($entry.path -match '^templates/languages/(java|kotlin)/build.gradle.kts$|^docs/verification/samples/languages/(java|kotlin)/src/main/.*/VerificationSample\.(java|kt)$') {
                $entry.method_id = 'application-quality'
                $entry.required_metrics = 'testsDiscovered;testsRun;testsPassed;testsFailed;coverageInstructionsCovered;coverageInstructionsTotal;coverageLinesCovered;coverageLinesTotal;coverageBranchesCovered;coverageBranchesTotal;coverageMethodsCovered;coverageMethodsTotal'
            }
        }
        $fixtureContract = Join-Path $root 'fixture-contract.csv'
        $contracts | Export-Csv $fixtureContract -Encoding utf8
        $report = @{ schemaVersion=1; commit=$commit; runId='12345-2'; status='complete'; results=@(); failures=@() }
        $script:parameters = @{ Report=$report; ArtifactRoot=$root; EvidenceDirectory=(Join-Path $root 'evidence'); ExpectedCommit=$commit; RunId='12345'; RunAttempt=2; ContractPath=$fixtureContract }
    }
    It 'rejects a mismatched staged JVM test source hash' {
        $file = Join-Path $root 'compiled-template-12345-2-java-gradle-template/report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $data.fixtureSources[0].sha256 = '0' * 64
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*JVM fixture source identity mismatch*'
    }

    It 'rejects unsupported JVM fixture quality metrics' {
        $contracts = @(Import-Csv $script:contract)
        $entry = $contracts | Where-Object path -CEQ 'docs/verification/samples/languages/java/src/test/java/org/mycodexagent/verification/VerificationSampleTest.java'
        $entry.required_metrics = 'testsDiscovered;testsRun;testsPassed;unexpectedMetric'
        $program = $contracts | Where-Object path -CEQ 'docs/verification/samples/languages/cSharp/Program.cs'
        $program.required_metrics = 'consumerLoaded;consumerAssertionsPassed;unexpectedMetric'
        $contractFile = Join-Path $root 'invalid-fixture-contract.csv'
        $contracts | Export-Csv $contractFile -Encoding utf8
        $script:parameters.ContractPath = $contractFile
        $result = Merge-CompiledTemplateEvidence @parameters
        @($result.results | Where-Object path -CEQ $entry.path).Count | Should -Be 0
        @($result.results | Where-Object path -CEQ $program.path).Count | Should -Be 0
    }

    It 'rejects incomplete JVM source coverage even with a valid report hash' {
        $dir = Join-Path $root 'compiled-template-12345-2-java-gradle-template'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $coverage = Join-Path $dir 'jacoco.xml'
        $xml = (Get-Content $coverage -Raw).Replace('type="BRANCH" covered="2" missed="0"', 'type="BRANCH" covered="2" missed="1"')
        [IO.File]::WriteAllText($coverage, $xml)
        ($data.rawReports | Where-Object path -EQ 'jacoco.xml').sha256 = (Get-FileHash $coverage -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Incomplete compiled Branches coverage*'
    }

    It 'counts only the matching JVM fixture test when other tests pass' {
        $dir = Join-Path $root 'compiled-template-12345-2-java-gradle-template'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $xml = Join-Path $dir 'Test.xml'
        [IO.File]::WriteAllText($xml, '<testsuite tests="2"><testcase classname="org.mycodexagent.verification.VerificationSampleTest" name="addsTwoIntegers"/><testcase classname="Other" name="other"/></testsuite>')
        ($data.rawReports | Where-Object path -EQ 'Test.xml').sha256 = (Get-FileHash $xml -Algorithm SHA256).Hash.ToLowerInvariant()
        $data.metrics.testsExecuted = 2
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        $result = Merge-CompiledTemplateEvidence @parameters
        $fixture = @($result.results | Where-Object path -CEQ 'docs/verification/samples/languages/java/src/test/java/org/mycodexagent/verification/VerificationSampleTest.java')
        $fixture.Count | Should -Be 1
        $fixture[0].metrics.testsRun | Should -Be 1
    }

    It 'keeps unmeasured application coverage unverified' {
        $merged = Merge-CompiledTemplateEvidence @parameters
        $merged.status | Should -Be 'partial'
        @($merged.results | Where-Object { $_.methodId -eq 'application-quality' -and $_.path -like '*/src/main/*' }).Count | Should -Be 2
        $merged.failures.Count | Should -BeGreaterThan 0
    }

    It 'requires the <missing> artifact before promoting compiled results' -ForEach @(
        @{ missing='compiled-configuration-probes.json'; expected='*Missing compiled configuration probes*' }
        @{ missing='cmake-config-trace.jsonl'; expected='*Missing CMake source trace*' }
        @{ missing='cmake-warning-options.json'; expected='*Missing CMake warning options*' }
    ) {
        $file = Join-Path $root 'compiled-template-12345-2-c-cmake-template/report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $data.rawReports = @($data.rawReports | Where-Object path -CNE $missing)
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw $expected
    }

    It 'preserves separately verified EditorConfig evidence' {
        $path = 'templates/languages/cSharp/editorconfig.fragment'
        $parameters.Report.results = @(@{ path=$path; marker='editorconfig-consumer' })
        $result = Merge-CompiledTemplateEvidence @parameters
        @($result.results | Where-Object path -eq $path).Count | Should -Be 1
        ($result.results | Where-Object path -eq $path).marker | Should -Be 'editorconfig-consumer'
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
        foreach ($field in @('preset','cache','CMAKE_GENERATOR','CMAKE_GENERATOR_PLATFORM','BUILD_TESTING','CMAKE_C_STANDARD')) {
            $bad = $cache | ConvertTo-Json -Depth 8 | ConvertFrom-Json -AsHashtable
            if ($field -in @('preset','cache')) { $bad[$field] = @($bad[$field]) } else { $bad.cache[$field] = @($bad.cache[$field]) }
            $bad | ConvertTo-Json -Depth 8 | Set-Content $cacheFile -Encoding utf8
            $data.rawReports[-1].sha256 = (Get-FileHash $cacheFile -Algorithm SHA256).Hash.ToLowerInvariant()
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
            { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*CMake*'
        }
        $cache.cache.BUILD_TESTING = 'OFF'
        $cache | ConvertTo-Json -Depth 5 | Set-Content $cacheFile -Encoding utf8
        $data.rawReports[-1].sha256 = (Get-FileHash $cacheFile -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*cache does not match*'
    }
    It 'rejects invalid generated warning options even when the report hash matches' {
        $dir = Join-Path $root 'compiled-template-12345-2-c-cmake-template'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $warningFile = Join-Path $dir 'cmake-warning-options.json'
        $warning = Get-Content $warningFile -Raw | ConvertFrom-Json -AsHashtable
        foreach ($field in @('target','language','compilerId','compilerPath','fragments')) {
            $invalid = @{} + $warning
            if ($field -eq 'compilerPath') { $invalid[$field] = @($invalid[$field]) } else { $invalid[$field] = 'invalid' }
            $invalid | ConvertTo-Json | Set-Content $warningFile -Encoding utf8
            ($data.rawReports | Where-Object path -CEQ 'cmake-warning-options.json').sha256 = (Get-FileHash $warningFile -Algorithm SHA256).Hash.ToLowerInvariant()
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
            { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Incomplete CMake warning options*'
        }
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

    It 'does not promote a configuration with an unsupported contract' {
        $contracts = @(Import-Csv $parameters.ContractPath)
        $entry = $contracts | Where-Object path -CEQ 'templates/languages/java/gradle.properties'
        $entry.required_metrics = 'syntaxParsePassed'
        $contractFile = Join-Path $root 'invalid-config-contract.csv'
        $contracts | Export-Csv $contractFile -Encoding utf8
        $script:parameters.ContractPath = $contractFile
        $result = Merge-CompiledTemplateEvidence @parameters
        @($result.results | Where-Object path -CEQ $entry.path).Count | Should -Be 0
        @($result.failures | Where-Object Path -CEQ $entry.path).Count | Should -BeGreaterThan 0
    }

    It 'requires a native coverage report even when tests pass' {
        $file = Join-Path $root 'compiled-template-12345-2-c-cmake-template/report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $data.rawReports = @($data.rawReports | Where-Object path -ne 'native-coverage.cobertura.xml')
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Missing native coverage report*'
    }

    It 'rejects native coverage for the wrong source or incomplete lines' {
        $dir = Join-Path $root 'compiled-template-12345-2-c-cmake-sample'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $coverage = Join-Path $dir 'native-coverage.cobertura.xml'
        $original = Get-Content $coverage -Raw
        foreach ($xml in @($original.Replace('test.c', 'other.c'), $original.Replace("hits='1'", "hits='0'"))) {
            [IO.File]::WriteAllText($coverage, $xml)
            ($data.rawReports | Where-Object path -eq 'native-coverage.cobertura.xml').sha256 = (Get-FileHash $coverage -Algorithm SHA256).Hash.ToLowerInvariant()
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
            { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*native test source coverage*'
        }
    }

    It 'rejects a native source hash mismatch and missing collection command' {
        $file = Join-Path $root 'compiled-template-12345-2-c-cmake-template/report.json'
        $original = Get-Content $file -Raw
        $data = $original | ConvertFrom-Json -AsHashtable
        foreach ($field in @('path','sha256')) {
            foreach ($case in @('missing','null','bool','emptyArray','oneArray','number')) {
                $item = $original | ConvertFrom-Json -AsHashtable
                $entry = $item.coveredSources[0]
                switch ($case) {
                    missing { $entry.Remove($field) }
                    null { $entry[$field] = $null }
                    bool { $entry[$field] = $true }
                    emptyArray { $entry[$field] = @() }
                    oneArray { $entry[$field] = @($entry[$field]) }
                    number { $entry[$field] = 1 }
                }
                $item | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
                { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*source identity mismatch*'
            }
        }
        $data.coveredSources[0].sha256 = '0' * 64
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*source identity mismatch*'
        $data = $original | ConvertFrom-Json -AsHashtable
        $data.commands = @($data.commands | Where-Object { $_.arguments -notcontains 'collect' })
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*native coverage commands missing*'
    }

    It 'rejects modified raw evidence' {
        Add-Content (Join-Path $root 'compiled-template-12345-2-c-cmake-template/Test.xml') 'tamper'
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw
    }

    It 'requires and validates JVM rejection evidence even after its hash is updated' {
        $dir = Join-Path $root 'compiled-template-12345-2-kotlin-maven-template'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $negativeFile = Join-Path $dir 'compiled-jvm-negative-controls.json'
        $original = Get-Content $negativeFile -Raw
        foreach ($mutation in @('missing','duplicate','success','wrongCommand','argvScalar','argvMerged','wrongDiagnostic','wrongSeed')) {
            $controls = @($original | ConvertFrom-Json -AsHashtable)
            switch ($mutation) {
                missing { $controls = @($controls | Select-Object -Skip 1) }
                duplicate { $controls[1].name = $controls[0].name }
                success { $controls[0].exitCode = 0 }
                wrongCommand { $controls[0].arguments = @('mvn','-B','verify') }
                argvScalar { $controls[0].arguments = ($controls[0].arguments -join ' ') }
                argvMerged { $controls[0].arguments = @(($controls[0].arguments -join ' ')) }
                wrongDiagnostic { $controls[0].diagnostic = 'Unrelated failure' }
                wrongSeed { $controls[0].staleDataSeeded = $false }
            }
            [IO.File]::WriteAllText($negativeFile, (ConvertTo-Json -InputObject $controls -Depth 8))
            ($data.rawReports | Where-Object path -CEQ 'compiled-jvm-negative-controls.json').sha256 = (Get-FileHash $negativeFile -Algorithm SHA256).Hash.ToLowerInvariant()
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
            { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*JVM negative control*'
        }
        $data.rawReports = @($data.rawReports | Where-Object path -CNE 'compiled-jvm-negative-controls.json')
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Missing JVM negative controls*'
    }

    It 'rejects JVM negative evidence attached to a sample rather than a template' {
        $dir = Join-Path $root 'compiled-template-12345-2-java-maven-sample'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $negativeFile = Join-Path $dir 'compiled-jvm-negative-controls.json'
        [IO.File]::WriteAllText($negativeFile, '[]')
        $data.rawReports += @{ path='compiled-jvm-negative-controls.json'; sha256=(Get-FileHash $negativeFile -Algorithm SHA256).Hash.ToLowerInvariant() }
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Unexpected JVM negative controls*'
        $data.rawReports = @($data.rawReports | Where-Object path -CNE 'compiled-jvm-negative-controls.json')
        $mixedFile = Join-Path $dir 'compiled-jvm-mixed-sources.json'
        [IO.File]::WriteAllText($mixedFile, '{}')
        $data.rawReports += @{ path='compiled-jvm-mixed-sources.json'; sha256=(Get-FileHash $mixedFile -Algorithm SHA256).Hash.ToLowerInvariant() }
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Unexpected mixed JVM source control*'
        $data.rawReports = @($data.rawReports | Where-Object path -CNE 'compiled-jvm-mixed-sources.json')
        $securityFile = Join-Path $dir 'maven-plugin-security.json'
        [IO.File]::WriteAllText($securityFile, '{}')
        $data.rawReports += @{ path='maven-plugin-security.json'; sha256=(Get-FileHash $securityFile -Algorithm SHA256).Hash.ToLowerInvariant() }
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Unexpected Maven plugin security evidence*'
    }

    It 'requires mixed source compilation evidence and rejects invalid details' {
        $dir = Join-Path $root 'compiled-template-12345-2-kotlin-maven-template'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $mixedFile = Join-Path $dir 'compiled-jvm-mixed-sources.json'
        $original = Get-Content $mixedFile -Raw
        foreach ($mutation in @('exit','command','argvScalar','argvMerged','class')) {
            $mixed = $original | ConvertFrom-Json -AsHashtable
            switch ($mutation) {
                exit { $mixed.exitCode = 1 }
                command { $mixed.arguments = @('mvn','-B','compile') }
                argvScalar { $mixed.arguments = ($mixed.arguments -join ' ') }
                argvMerged { $mixed.arguments = @(($mixed.arguments -join ' ')) }
                class { $mixed.classes = @($mixed.classes | Select-Object -Skip 1) }
            }
            [IO.File]::WriteAllText($mixedFile, (ConvertTo-Json -InputObject $mixed -Depth 8))
            ($data.rawReports | Where-Object path -CEQ 'compiled-jvm-mixed-sources.json').sha256 = (Get-FileHash $mixedFile -Algorithm SHA256).Hash.ToLowerInvariant()
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
            { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Invalid mixed JVM source control*'
        }
        $data.rawReports = @($data.rawReports | Where-Object path -CNE 'compiled-jvm-mixed-sources.json')
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Missing mixed JVM source control*'
    }

    It 'accepts Maven realm records from CI 52083979820 and rejects altered records' {
        # Exact sanitized maven-plugin-security.json records from CI run 52083979820.
        $fixtureRecords = @{
            java = @'
{
  "arguments": [
    "mvn",
    "-X",
    "-B",
    "clean",
    "verify"
  ],
  "exitCode": 0,
  "realms": {
    "org.apache.maven.plugins:maven-clean-plugin": {
      "org.codehaus.plexus:plexus-utils": "4.0.3"
    },
    "org.apache.maven.plugins:maven-antrun-plugin": {
      "org.codehaus.plexus:plexus-utils": "3.6.1"
    },
    "org.jacoco:jacoco-maven-plugin": {
      "org.codehaus.plexus:plexus-utils": "3.6.1",
      "commons-io:commons-io": "2.14.0"
    },
    "org.apache.maven.plugins:maven-resources-plugin": {
      "org.codehaus.plexus:plexus-utils": "3.6.1"
    },
    "org.apache.maven.plugins:maven-compiler-plugin": {
      "org.codehaus.plexus:plexus-utils": "4.0.3",
      "commons-io:commons-io": "2.14.0"
    },
    "org.apache.maven.plugins:maven-checkstyle-plugin": {
      "org.codehaus.plexus:plexus-utils": "4.0.3",
      "org.apache.commons:commons-lang3": "3.18.0"
    }
  }
}
'@
            kotlin = @'
{
  "arguments": [
    "mvn",
    "-X",
    "-B",
    "clean",
    "verify"
  ],
  "exitCode": 0,
  "realms": {
    "org.jetbrains.kotlin:kotlin-maven-plugin": {
      "org.codehaus.plexus:plexus-utils": "3.6.1",
      "commons-io:commons-io": "2.14.0"
    },
    "org.apache.maven.plugins:maven-clean-plugin": {
      "org.codehaus.plexus:plexus-utils": "4.0.3"
    },
    "org.apache.maven.plugins:maven-antrun-plugin": {
      "org.codehaus.plexus:plexus-utils": "3.6.1"
    },
    "org.jacoco:jacoco-maven-plugin": {
      "org.codehaus.plexus:plexus-utils": "3.6.1",
      "commons-io:commons-io": "2.14.0"
    },
    "org.codehaus.mojo:build-helper-maven-plugin": {
      "org.codehaus.plexus:plexus-utils": "4.0.3"
    },
    "org.apache.maven.plugins:maven-resources-plugin": {
      "org.codehaus.plexus:plexus-utils": "3.6.1",
      "commons-io:commons-io": "2.14.0",
      "org.apache.commons:commons-lang3": "3.18.0"
    },
    "org.apache.maven.plugins:maven-compiler-plugin": {
      "org.codehaus.plexus:plexus-utils": "3.6.1",
      "commons-io:commons-io": "2.14.0"
    },
    "org.apache.maven.plugins:maven-jar-plugin": {
      "org.codehaus.plexus:plexus-utils": "3.6.1",
      "commons-io:commons-io": "2.14.0"
    },
    "com.github.ozsie:detekt-maven-plugin": {
      "org.codehaus.plexus:plexus-utils": "3.6.1"
    },
    "com.github.gantsign.maven:ktlint-maven-plugin": {
      "org.codehaus.plexus:plexus-utils": "3.6.1",
      "commons-io:commons-io": "2.14.0",
      "org.apache.commons:commons-lang3": "3.18.0"
    }
  }
}
'@
        }
        foreach ($language in @('java','kotlin')) {
            $dir = Join-Path $root "compiled-template-12345-2-$language-maven-template"
            $file = Join-Path $dir 'report.json'
            $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
            $securityFile = Join-Path $dir 'maven-plugin-security.json'
            [IO.File]::WriteAllText($securityFile, $fixtureRecords[$language])
            ($data.rawReports | Where-Object path -CEQ 'maven-plugin-security.json').sha256 = (Get-FileHash $securityFile -Algorithm SHA256).Hash.ToLowerInvariant()
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        }
        { Merge-CompiledTemplateEvidence @parameters } | Should -Not -Throw
        $security = Get-Content $securityFile -Raw | ConvertFrom-Json -AsHashtable
        $security.realms['org.apache.maven.plugins:maven-clean-plugin']['org.codehaus.plexus:plexus-utils'] = '4.0.2'
        [IO.File]::WriteAllText($securityFile, (ConvertTo-Json -InputObject $security -Depth 8))
        ($data.rawReports | Where-Object path -CEQ 'maven-plugin-security.json').sha256 = (Get-FileHash $securityFile -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Invalid Maven plugin security version*'
    }

    It 'requires Maven plugin realm evidence and rejects changed security versions' {
        $dir = Join-Path $root 'compiled-template-12345-2-kotlin-maven-template'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $securityFile = Join-Path $dir 'maven-plugin-security.json'
        $original = Get-Content $securityFile -Raw
        foreach ($mutation in @('exit','exitNull','exitBool','exitString','exitFloat','exitMissing','command','realms','missingRealm','version','versionArray','argvScalar','argvEmpty','argvMerged','argvNested','argvBool')) {
            $security = $original | ConvertFrom-Json -AsHashtable
            switch ($mutation) {
                exit { $security.exitCode = 1 }
                exitNull { $security.exitCode = $null }
                exitBool { $security.exitCode = $false }
                exitString { $security.exitCode = '0' }
                exitFloat { $security.exitCode = 0.5 }
                exitMissing { $security.Remove('exitCode') }
                command { $security.arguments = @('mvn','-B','verify') }
                argvScalar { $security.arguments = 'mvn -X -B clean verify' }
                argvEmpty { $security.arguments = @() }
                argvMerged { $security.arguments = @('mvn -X','-B','clean','verify') }
                argvNested { $security.arguments = @(,@('mvn','-X','-B','clean','verify')) }
                argvBool { $security.arguments = @($true) }
                realms { $security.realms = 'invalid' }
                missingRealm { $security.realms['com.github.ozsie:detekt-maven-plugin'] = @{} }
                version { $security.realms['com.github.ozsie:detekt-maven-plugin']['org.codehaus.plexus:plexus-utils'] = '3.5.1' }
                versionArray { $security.realms['com.github.ozsie:detekt-maven-plugin']['org.codehaus.plexus:plexus-utils'] = @('3.6.1') }
            }
            [IO.File]::WriteAllText($securityFile, (ConvertTo-Json -InputObject $security -Depth 8))
            ($data.rawReports | Where-Object path -CEQ 'maven-plugin-security.json').sha256 = (Get-FileHash $securityFile -Algorithm SHA256).Hash.ToLowerInvariant()
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
            { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Maven plugin security*'
        }
        $data.rawReports = @($data.rawReports | Where-Object path -CNE 'maven-plugin-security.json')
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Missing Maven plugin security evidence*'
    }

    It 'accepts mixed source evidence using the same Maven retry mirror' {
        $dir = Join-Path $root 'compiled-template-12345-2-kotlin-maven-template'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $data.commands = @(
            @{ exitCode=1; arguments=@('mvn','-B','verify'); failureReason='maven-central-http-429'; failureDiagnostic='Central status code: 429' },
            @{ exitCode=0; arguments=@('mvn','-B','-s','isolated-maven-settings.xml','verify') }
        )
        foreach ($name in @('compiled-configuration-probes.json','compiled-jvm-negative-controls.json')) {
            $path = Join-Path $dir $name
            $rows = @(Get-Content $path -Raw | ConvertFrom-Json -AsHashtable)
            foreach ($row in $rows) { $row.arguments = @('mvn','-B','-s','isolated-maven-settings.xml') + @($row.arguments | Select-Object -Skip 2) }
            [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $rows -Depth 8))
            ($data.rawReports | Where-Object path -CEQ $name).sha256 = (Get-FileHash $path -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        $path = Join-Path $dir 'compiled-jvm-mixed-sources.json'
        $mixed = Get-Content $path -Raw | ConvertFrom-Json -AsHashtable
        $mixed.arguments = @('mvn','-B','-s','isolated-maven-settings.xml','test-compile')
        [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $mixed -Depth 8))
        ($data.rawReports | Where-Object path -CEQ 'compiled-jvm-mixed-sources.json').sha256 = (Get-FileHash $path -Algorithm SHA256).Hash.ToLowerInvariant()
        $path = Join-Path $dir 'maven-plugin-security.json'
        $security = Get-Content $path -Raw | ConvertFrom-Json -AsHashtable
        $security.arguments = @('mvn','-X','-B','-s','isolated-maven-settings.xml','clean','verify')
        [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $security -Depth 8))
        ($data.rawReports | Where-Object path -CEQ 'maven-plugin-security.json').sha256 = (Get-FileHash $path -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Not -Throw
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
        @($merged.results | Where-Object { $_.methodId -eq 'application-quality' -and $_.path -like '*/src/main/*' }).Count | Should -Be 2
        foreach ($row in @($merged.results | Where-Object { $_.methodId -eq 'application-quality' -and $_.path -like '*/src/main/*' })) {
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
        foreach ($case in @('missing','null','bool','emptyArray','oneArray','numberString','float')) {
            $item = $original | ConvertFrom-Json -AsHashtable
            switch ($case) {
                missing { $item.metrics.Remove('testsExecuted') }
                null { $item.metrics.testsExecuted = $null }
                bool { $item.metrics.testsExecuted = $true }
                emptyArray { $item.metrics.testsExecuted = @() }
                oneArray { $item.metrics.testsExecuted = @(1) }
                numberString { $item.metrics.testsExecuted = '1' }
                float { $item.metrics.testsExecuted = 1.5 }
            }
            $item | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
            { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Invalid compiled test count*'
        }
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
        foreach ($mutation in @('identity','empty','duplicate','unsafe','failedCommand','nullExit','boolExit','stringExit','floatExit','missingExit','emptyApplied','numericAttempt','booleanAttempt','nullAttempt','missingAttempt','invalidVersion','invalidAppliedType','argvScalar','argvEmpty','argvNested','argvBool','argvMerged','invalidCount','invalidRawType')) {
            $data = $original | ConvertFrom-Json -AsHashtable
            switch ($mutation) {
                identity { $data.runAttempt = '3' }
                numericAttempt { $data.runAttempt = 2 }
                booleanAttempt { $data.runAttempt = $true }
                nullAttempt { $data.runAttempt = $null }
                missingAttempt { $data.Remove('runAttempt') }
                invalidVersion { $data.toolVersion = 1 }
                invalidAppliedType { $data.appliedTemplates[0] = @($data.appliedTemplates[0]) }
                argvScalar { $data.commands[0].arguments = ($data.commands[0].arguments -join ' ') }
                argvEmpty { $data.commands[0].arguments = @() }
                argvNested { $data.commands[0].arguments = @(,@('invalid')) }
                argvBool { $data.commands[0].arguments = @($true) }
                argvMerged { $data.commands[0].arguments = @(($data.commands[0].arguments -join ' ')) }
                invalidCount { $data.metrics.testsExecuted = '1' }
                invalidRawType { $data.rawReports[0].sha256 = @($data.rawReports[0].sha256) }
                empty { $data.rawReports = @() }
                duplicate { $data.rawReports += $data.rawReports[0] }
                unsafe { $data.rawReports[0].path = '../outside.xml' }
                failedCommand { $data.commands[0].exitCode = 1 }
                nullExit { $data.commands[0].exitCode = $null }
                boolExit { $data.commands[0].exitCode = $false }
                stringExit { $data.commands[0].exitCode = '0' }
                floatExit { $data.commands[0].exitCode = 0.5 }
                missingExit { $data.commands[0].Remove('exitCode') }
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
    It 'accepts only a bound Gradle mirror retry after Central throttling' {
        $dir = Join-Path $root 'compiled-template-12345-2-java-gradle-template'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $data.commands = @(
            @{exitCode=1; arguments=@('gradle','--no-daemon','check'); failureReason='gradle-central-http-429'; failureDiagnostic='Could not GET https://repo.maven.apache.org/maven2/example. Received status code 429'}
            @{exitCode=0; arguments=@('gradle','--no-daemon','--init-script','isolated-gradle-mirror.init.gradle','check')}
        )
        $init = @'
settingsEvaluated { settings ->
    settings.pluginManagement.repositories {
        maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2/") }
        gradlePluginPortal()
    }
}
allprojects {
    repositories.whenObjectAdded { repository ->
        if (repository instanceof org.gradle.api.artifacts.repositories.MavenArtifactRepository &&
            repository.url.toString().startsWith("https://repo.maven.apache.org/maven2")) {
            repository.url = uri("https://maven-central.storage-download.googleapis.com/maven2/")
        }
    }
}
'@
        $initFile = Join-Path $dir 'isolated-gradle-mirror.init.gradle'
        [IO.File]::WriteAllText($initFile, $init.Replace("`r`n", "`n") + "`n")
        $data.rawReports += @{path='isolated-gradle-mirror.init.gradle'; sha256=(Get-FileHash $initFile -Algorithm SHA256).Hash.ToLowerInvariant()}
        $probeFile = Join-Path $dir 'compiled-configuration-probes.json'
        $probes = @(Get-Content $probeFile -Raw | ConvertFrom-Json -AsHashtable)
        foreach ($probe in $probes) { $probe.arguments = @('gradle','--no-daemon','--init-script','isolated-gradle-mirror.init.gradle') + @($probe.arguments | Select-Object -Skip 2) }
        [IO.File]::WriteAllText($probeFile, (ConvertTo-Json -InputObject $probes -Depth 8))
        ($data.rawReports | Where-Object path -EQ 'compiled-configuration-probes.json').sha256 = (Get-FileHash $probeFile -Algorithm SHA256).Hash.ToLowerInvariant()
        $negativeFile = Join-Path $dir 'compiled-jvm-negative-controls.json'
        $controls = @(Get-Content $negativeFile -Raw | ConvertFrom-Json -AsHashtable)
        foreach ($control in $controls) { $control.arguments = @('gradle','--no-daemon','--init-script','isolated-gradle-mirror.init.gradle') + @($control.arguments | Select-Object -Skip 2) }
        [IO.File]::WriteAllText($negativeFile, (ConvertTo-Json -InputObject $controls -Depth 8))
        ($data.rawReports | Where-Object path -EQ 'compiled-jvm-negative-controls.json').sha256 = (Get-FileHash $negativeFile -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Not -Throw
        $initReport = @($data.rawReports | Where-Object path -CEQ 'isolated-gradle-mirror.init.gradle')[0]
        $data.rawReports = @($data.rawReports | Where-Object path -CNE 'isolated-gradle-mirror.init.gradle')
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Missing Gradle mirror initialization*'
        $data.rawReports += $initReport
        [IO.File]::WriteAllText($initFile, 'altered')
        ($data.rawReports | Where-Object path -EQ 'isolated-gradle-mirror.init.gradle').sha256 = (Get-FileHash $initFile -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*Invalid Gradle mirror initialization*'
    }

    It 'accepts only a documented Central throttling retry followed by successful Maven verify' {
        $file = Join-Path $root 'compiled-template-12345-2-java-maven-template/report.json'
        $original = Get-Content $file -Raw
        $data = $original | ConvertFrom-Json -AsHashtable
        $probeFile = Join-Path (Split-Path $file) 'compiled-configuration-probes.json'
        $probes = @(Get-Content $probeFile -Raw | ConvertFrom-Json -AsHashtable)
        foreach ($probe in $probes) { $probe.arguments = @('mvn','-B','-s','isolated-maven-settings.xml') + @($probe.arguments | Select-Object -Skip 2) }
        [IO.File]::WriteAllText($probeFile, (ConvertTo-Json -InputObject $probes -Depth 8))
        ($data.rawReports | Where-Object path -EQ 'compiled-configuration-probes.json').sha256 = (Get-FileHash $probeFile -Algorithm SHA256).Hash.ToLowerInvariant()
        $negativeFile = Join-Path (Split-Path $file) 'compiled-jvm-negative-controls.json'
        $controls = @(Get-Content $negativeFile -Raw | ConvertFrom-Json -AsHashtable)
        foreach ($control in $controls) { $control.arguments = @('mvn','-B','-s','isolated-maven-settings.xml') + @($control.arguments | Select-Object -Skip 2) }
        [IO.File]::WriteAllText($negativeFile, (ConvertTo-Json -InputObject $controls -Depth 8))
        ($data.rawReports | Where-Object path -EQ 'compiled-jvm-negative-controls.json').sha256 = (Get-FileHash $negativeFile -Algorithm SHA256).Hash.ToLowerInvariant()
        $data.commands = @(
            @{ exitCode=1; arguments=@('mvn','-B','verify'); failureReason='maven-central-http-429'; failureDiagnostic='Central status code: 429' },
            @{ exitCode=0; arguments=@('mvn','-B','-s','isolated-maven-settings.xml','verify') }
        )
        $securityFile = Join-Path (Split-Path $file) 'maven-plugin-security.json'
        $security = Get-Content $securityFile -Raw | ConvertFrom-Json -AsHashtable
        $security.arguments = @('mvn','-X','-B','-s','isolated-maven-settings.xml','clean','verify')
        [IO.File]::WriteAllText($securityFile, (ConvertTo-Json -InputObject $security -Depth 8))
        ($data.rawReports | Where-Object path -EQ 'maven-plugin-security.json').sha256 = (Get-FileHash $securityFile -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Not -Throw
        $third = ($data | ConvertTo-Json -Depth 12) | ConvertFrom-Json -AsHashtable
        $third.commands[1].exitCode = 1
        $third.commands[1].failureReason = 'maven-alternate-http-429'
        $third.commands[1].failureDiagnostic = '[WARNING] GET request to https://repo1.maven.org/maven2/org/example failed due to status 429.'
        $third.commands += @{ exitCode=0; arguments=@('mvn','-B','-s','isolated-maven-settings.xml','verify') }
        $third | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Not -Throw
        $third.commands[1].failureDiagnostic = 'GET https://example.org/maven2/ failed due to status 429.'
        $third | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*identity or execution failed*'
        foreach ($case in @('diagnostic','reason','retry','exit','tool')) {
            $bad = ($data | ConvertTo-Json -Depth 12) | ConvertFrom-Json -AsHashtable
            switch ($case) {
                'diagnostic' { $bad.commands[0].failureDiagnostic = 'Central status code: 503' }
                'reason' { $bad.commands[0].failureReason = 'other' }
                'retry' { $bad.commands[1].arguments = @('mvn','-B','verify') }
                'exit' { $bad.commands[1].exitCode = 1 }
                'tool' { $bad.commands[0].arguments = @('gradle','check') }
            }
            $bad | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
            { Merge-CompiledTemplateEvidence @parameters } | Should -Throw '*identity or execution failed*'
        }
        [IO.File]::WriteAllText($file, $original)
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
        $entry.method_id = 'unsupported-method'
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

Describe 'Compiled configuration consumer selection' {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot '../scripts/CompiledTemplateArtifact.psm1') -Force
    }

    It 'requires a successful and rejected consumer probe for <caseName>' -ForEach @(
        @{ caseName='CMake'; path='docs/verification/samples/languages/c/CMakeLists.txt'; language='c'; tool='cmake'; command='cmake --preset windows-msvc-x64 -DCMAKE_EXE_LINKER_FLAGS=/PROFILE' }
        @{ caseName='MSBuild props'; path='templates/languages/cSharp/Directory.Build.props'; language='cSharp'; tool='dotnet'; command='dotnet msbuild Tests/Sample.Tests.csproj -getProperty:Nullable,ImplicitUsings,Deterministic,EnableNETAnalyzers,AnalysisLevel,AllowUnsafeBlocks,TreatWarningsAsErrors' }
        @{ caseName='MSBuild targets'; path='templates/languages/cSharp/Directory.Build.targets'; language='cSharp'; tool='dotnet'; command='dotnet msbuild Tests/Sample.Tests.csproj -getProperty:CollectCoverage,CoverletOutputFormat,Threshold,ThresholdType,ThresholdStat' }
        @{ caseName='SDK'; path='templates/languages/cSharp/global.json'; language='cSharp'; tool='dotnet'; command='dotnet --version' }
        @{ caseName='project'; path='docs/verification/samples/languages/cSharp/VerificationSample.csproj'; language='cSharp'; tool='dotnet'; command='dotnet msbuild SampleApp/VerificationSample.csproj -getProperty:TargetFramework' }
        @{ caseName='Gradle properties'; path='templates/languages/java/gradle.properties'; language='java'; tool='gradle'; command='gradle --no-daemon help' }
        @{ caseName='Gradle Checkstyle'; path='templates/languages/java/config/checkstyle/checkstyle.xml'; language='java'; tool='gradle'; command='gradle --no-daemon checkstyleMain' }
        @{ caseName='Detekt'; path='templates/languages/kotlin/detekt.yml'; language='kotlin'; tool='gradle'; command='gradle --no-daemon detekt' }
        @{ caseName='Gradle build'; path='docs/verification/samples/languages/java/build.gradle.kts'; language='java'; tool='gradle'; command='gradle --no-daemon help' }
        @{ caseName='Maven POM'; path='templates/languages/java/pom.xml'; language='java'; tool='maven'; command='mvn -B validate' }
        @{ caseName='Maven Checkstyle'; path='templates/languages/java/config/checkstyle/checkstyle.xml'; language='java'; tool='maven'; command='mvn -B checkstyle:check' }
    ) {
        $repository = Split-Path -Parent $PSScriptRoot
        $relativePath = if ([IO.Path]::IsPathRooted($path)) { [IO.Path]::GetRelativePath($repository, $path).Replace('\','/') } else { $path }
        $sourcePath = [IO.Path]::GetFullPath($relativePath, $repository)
        $probe = @{ path=$relativePath; sha256=Get-FixtureTextHash $sourcePath
            stagedPath=switch ([IO.Path]::GetFileName($path)) {
                'checkstyle.xml' { 'config/checkstyle/checkstyle.xml' }
                'VerificationSample.csproj' { 'SampleApp/VerificationSample.csproj' }
                default { [IO.Path]::GetFileName($path) }
            }
            arguments=@($command -split ' '); positiveExitCode=0; negativeExitCode=1; diagnostic=[IO.Path]::GetFileName($path) }
        & (Get-Module CompiledTemplateArtifact) {
            param($Path, $Language, $Tool, $Probe)
            (Get-CompiledConfigurationMetric -Path $Path -Language $Language -Tool $Tool -Probes @($Probe)).consumerLoadPassed | Should -Be 1
            $originalArguments = $Probe.arguments
            foreach ($case in @('scalar','empty','nested','bool','merged')) {
                switch ($case) {
                    scalar { $Probe.arguments = $originalArguments -join ' ' }
                    empty { $Probe.arguments = @() }
                    nested { $Probe.arguments = @(,@('invalid')) }
                    bool { $Probe.arguments = @($true) }
                    merged { $Probe.arguments = @(($originalArguments -join ' ')) }
                }
                { Get-CompiledConfigurationMetric -Path $Path -Language $Language -Tool $Tool -Probes @($Probe) } | Should -Throw '*Invalid compiled configuration probe*'
            }
            $Probe.arguments = $originalArguments
            $originalStaged = $Probe.stagedPath
            $Probe.stagedPath = @($originalStaged)
            { Get-CompiledConfigurationMetric -Path $Path -Language $Language -Tool $Tool -Probes @($Probe) } | Should -Throw '*Invalid compiled configuration probe*'
            $Probe.stagedPath = $originalStaged
            foreach ($value in @($null, $false, '1', 1.5, 0)) {
                $Probe.negativeExitCode = $value
                { Get-CompiledConfigurationMetric -Path $Path -Language $Language -Tool $Tool -Probes @($Probe) } | Should -Throw '*Invalid compiled configuration probe*'
            }
            $Probe.Remove('negativeExitCode')
            { Get-CompiledConfigurationMetric -Path $Path -Language $Language -Tool $Tool -Probes @($Probe) } | Should -Throw '*Invalid compiled configuration probe*'
            { Get-CompiledConfigurationMetric -Path $Path -Language $Language -Tool $Tool -Probes @() } | Should -Throw '*Missing or duplicate*'
        } $relativePath $language $tool $probe
    }

    It 'does not promote configurations without a supported consumer' {
        & (Get-Module CompiledTemplateArtifact) {
            Get-CompiledConfigurationMetric -Path 'templates/languages/cpp/.clang-tidy' -Language 'cpp' -Tool 'cmake' -Commands @(,@('cmake --preset windows-msvc-x64')) | Should -BeNullOrEmpty
        }
    }

    It 'rejects unsupported CMake commands, foreign trace sources, and incomplete traces' {
        $sourcePath = 'templates/languages/c/CMakeLists.txt'
        $tracePath = Join-Path $TestDrive 'cmake-trace.jsonl'
        $badSource = Join-Path $TestDrive 'unsupported.cmake'
        [IO.File]::WriteAllText($badSource, 'if(BUILD_TESTING)')
        $unsupportedSource = [IO.Path]::GetFullPath($badSource)
        [IO.File]::WriteAllText($tracePath, '{"version":{"major":1}}')
        $sourceFile = Join-Path (Split-Path -Parent $PSScriptRoot) $sourcePath
        $report = @{ path=$sourcePath; sha256=Get-FixtureTextHash $sourceFile; statementsCovered=5; statementsTotal=5; stagedSource='C:/fixture/CMakeLists.txt' }
        & (Get-Module CompiledTemplateArtifact) {
            param($Source, $Trace, $Unsupported, $CoverageReport)
            $context = @{ Source=$Source; Trace=$Trace; Unsupported=$Unsupported; Report=$CoverageReport }
            { Get-CMakeSourceCoverage -SourcePath $context.Unsupported -TracePath $context.Trace -Report @{} } | Should -Throw '*Unsupported CMake*'
            { Get-CMakeSourceCoverage -SourcePath $context.Source -TracePath $context.Trace -Report $context.Report } | Should -Throw '*Incomplete CMake*'
            [IO.File]::WriteAllText($Trace, '{"file":"C:/other.txt","line":1,"cmd":"set"}')
            { Get-CMakeSourceCoverage -SourcePath $context.Source -TracePath $context.Trace -Report $context.Report } | Should -Throw '*Unexpected CMake trace source*'
        } $sourcePath $tracePath $unsupportedSource $report
        $trace = @()
        $number = 0
        foreach ($line in (Get-Content $sourceFile)) {
            $number++
            if ($line -match '^\s*(cmake_minimum_required|project|set|add_library|target_compile_options)\(') {
                $trace += ConvertTo-Json -Compress -InputObject @{ file='C:/fixture/CMakeLists.txt'; line=$number; cmd=$Matches[1] }
            }
        }
        [IO.File]::WriteAllLines($tracePath, $trace)
        [IO.File]::WriteAllText($tracePath, '{"file":true,"line":1,"cmd":"project"}')
        & (Get-Module CompiledTemplateArtifact) {
            param($Source, $Trace, $CoverageReport)
            $context = @{ Source=$Source; Trace=$Trace; Report=$CoverageReport }
            { Get-CMakeSourceCoverage -SourcePath $context.Source -TracePath $context.Trace -Report $context.Report } | Should -Throw '*Unexpected CMake trace source*'
        } $sourcePath $tracePath $report
        $posix = $report.Clone(); $posix.stagedSource = '/fixture/CMakeLists.txt'; $posix.statementsCovered = $trace.Count; $posix.statementsTotal = $trace.Count
        [IO.File]::WriteAllLines($tracePath, @($trace | ForEach-Object { $_.Replace('C:/fixture/CMakeLists.txt','/fixture/CMakeLists.txt') }))
        & (Get-Module CompiledTemplateArtifact) {
            param($Source, $Trace, $CoverageReport)
            $context = @{ Source=$Source; Trace=$Trace; Report=$CoverageReport }
            { Get-CMakeSourceCoverage -SourcePath $context.Source -TracePath $context.Trace -Report $context.Report } | Should -Not -Throw
        } $sourcePath $tracePath $posix
        $foreign = $trace + '{"file":"C:/other/CMakeLists.txt","line":1,"cmd":"project"}'
        [IO.File]::WriteAllLines($tracePath, $foreign)
        & (Get-Module CompiledTemplateArtifact) {
            param($Source, $Trace, $CoverageReport)
            $context = @{ Source=$Source; Trace=$Trace; Report=$CoverageReport }
            { Get-CMakeSourceCoverage -SourcePath $context.Source -TracePath $context.Trace -Report $context.Report } | Should -Throw '*Unexpected CMake trace source*'
        } $sourcePath $tracePath $report
        [IO.File]::WriteAllLines($tracePath, $trace)
        $oldReport = $report.Clone(); $oldReport.Remove('stagedSource')
        & (Get-Module CompiledTemplateArtifact) {
            param($Source, $Trace, $CoverageReport)
            $context = @{ Source=$Source; Trace=$Trace; Report=$CoverageReport }
            { Get-CMakeSourceCoverage -SourcePath $context.Source -TracePath $context.Trace -Report $context.Report } | Should -Throw '*Invalid CMake staged source identity*'
        } $sourcePath $tracePath $oldReport
        foreach ($field in @('path','sha256')) {
            foreach ($case in @('missing','null','bool','emptyArray','oneArray','number')) {
                $bad = $report.Clone()
                switch ($case) {
                    missing { $bad.Remove($field) }
                    null { $bad[$field] = $null }
                    bool { $bad[$field] = $true }
                    emptyArray { $bad[$field] = @() }
                    oneArray { $bad[$field] = @($bad[$field]) }
                    number { $bad[$field] = 1 }
                }
                & (Get-Module CompiledTemplateArtifact) {
                    param($Source, $Trace, $CoverageReport)
                    $context = @{ Source=$Source; Trace=$Trace; Report=$CoverageReport }
                    { Get-CMakeSourceCoverage -SourcePath $context.Source -TracePath $context.Trace -Report $context.Report } | Should -Throw '*Invalid CMake source identity*'
                } $sourcePath $tracePath $bad
            }
        }
        $report.statementsTotal = '5'
        & (Get-Module CompiledTemplateArtifact) {
            param($Source, $Trace, $CoverageReport)
            $context = @{ Source=$Source; Trace=$Trace; Report=$CoverageReport }
            { Get-CMakeSourceCoverage -SourcePath $context.Source -TracePath $context.Trace -Report $context.Report } | Should -Throw '*Invalid CMake source coverage counter*'
        } $sourcePath $tracePath $report
        $report.statementsTotal = 999
        & (Get-Module CompiledTemplateArtifact) {
            param($Source, $Trace, $CoverageReport)
            $context = @{ Source=$Source; Trace=$Trace; Report=$CoverageReport }
            { Get-CMakeSourceCoverage -SourcePath $context.Source -TracePath $context.Trace -Report $context.Report } | Should -Throw '*Incomplete CMake*'
        } $sourcePath $tracePath $report
    }
}

Describe 'Compiled fixture evidence' {
    BeforeAll { Import-Module (Join-Path $PSScriptRoot '../scripts/CompiledTemplateArtifact.psm1') -Force }
    It 'rejects invalid .NET fixture control and missing execution' {
        $path = 'docs/verification/samples/languages/cSharp/Program.cs'
        $text = (Get-Content (Join-Path $PSScriptRoot "../$path") -Raw).Replace("`r`n", "`n")
        $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant()
        $altered = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($text.Replace('!= 42','!= 43')))).ToLowerInvariant()
        $control = @{ path=$path; sha256=$hash; alteredSha256=$altered; positiveExitCode=0; positiveOutput='CSharp consumer assertion passed.'; negativeBuildExitCode=0; negativeExitCode=1; negativeArguments=@('invalid') }
        $file = Join-Path $TestDrive 'csharp-fixture-control.json'
        [IO.File]::WriteAllText($file, ($control | ConvertTo-Json))
        & (Get-Module CompiledTemplateArtifact) {
            param($Path, $Directory, $Control)
            $targetPath = $Path
            $reports = @(@{path='csharp-fixture-control.json'})
            { Get-CompiledFixtureMetric -Path $targetPath -Language cSharp -RawReports $reports -Directory $Directory } | Should -Throw '*Invalid .NET fixture control*'
            $Control.negativeArguments = @('dotnet','run','--no-build','--project','SampleApp/VerificationSample.csproj')
            $Control.positiveOutput = @('CSharp consumer assertion passed.')
            [IO.File]::WriteAllText((Join-Path $Directory 'csharp-fixture-control.json'), ($Control | ConvertTo-Json))
            { Get-CompiledFixtureMetric -Path $targetPath -Language cSharp -RawReports $reports -Directory $Directory } | Should -Throw '*Invalid .NET fixture control*'
            $Control.positiveOutput = 'CSharp consumer assertion passed.'
            [IO.File]::WriteAllText((Join-Path $Directory 'csharp-fixture-control.json'), ($Control | ConvertTo-Json))
            { Get-CompiledFixtureMetric -Path $targetPath -Language cSharp -RawReports $reports -Directory $Directory } | Should -Throw '*Missing .NET fixture execution*'
        } $path $TestDrive $control
    }
    It 'rejects unsupported fixture sources and missing JVM assertions' {
        Mock -ModuleName CompiledTemplateArtifact Get-Content { '@Test addsTwoIntegers( assertEquals(42, VerificationSample.add(20, 22))' }
        & (Get-Module CompiledTemplateArtifact) {
            { Get-CompiledFixtureMetric -Path 'docs/verification/samples/languages/java/src/test/java/org/mycodexagent/verification/VerificationSampleTest.java' -Language java } | Should -Throw '*Missing JVM fixture assertions*'
            { Get-CompiledFixtureMetric -Path 'docs/verification/samples/languages/cSharp/Program.cs' -Language java } | Should -Throw '*Unsupported compiled fixture source*'
        }
    }
    It 'requires the matching executed JVM fixture method' {
        $report = Join-Path $TestDrive 'junit.xml'
        [IO.File]::WriteAllText($report, '<testsuite><testcase classname="org.mycodexagent.verification.VerificationSampleTest" name="addsTwoIntegers"/></testsuite>')
        & (Get-Module CompiledTemplateArtifact) {
            param($Directory)
            $path = 'docs/verification/samples/languages/java/src/test/java/org/mycodexagent/verification/VerificationSampleTest.java'
            $metrics = Get-CompiledFixtureMetric -Path $path -Language java -Commands @() -TestReports @(@{path='junit.xml'}) -Directory $Directory
            $metrics.consumerAssertionsPassed | Should -Be 2
            { Get-CompiledFixtureMetric -Path $path -Language java -Commands @() -TestReports @() -Directory $Directory } | Should -Throw '*executed JVM fixture*'
        } $TestDrive
    }
    It 'rejects missing .NET fixture controls' {
        & (Get-Module CompiledTemplateArtifact) {
            param($Directory)
            $missingDirectory = Join-Path $Directory 'missing'
            { Get-CompiledFixtureMetric -Path 'docs/verification/samples/languages/cSharp/Program.cs' -Language cSharp -RawReports @() -Directory $missingDirectory } | Should -Throw '*Missing .NET fixture control*'
        } $TestDrive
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
