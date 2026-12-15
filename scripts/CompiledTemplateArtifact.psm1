Set-StrictMode -Version Latest

function Get-CompiledConsumerCoverage {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Tool, [string]$SourceFile)
    $xml = [xml](Get-Content -LiteralPath $Path -Raw -Encoding utf8)
    $root = $xml.DocumentElement
    $counts = @{}
    if ($Tool -eq 'dotnet') {
        if ($root.LocalName -ne 'coverage') { throw 'Invalid Coverlet coverage root.' }
        foreach ($pair in @(@('Lines','lines'), @('Branches','branches'))) {
            $covered = $root.GetAttribute("$($pair[1])-covered")
            $total = $root.GetAttribute("$($pair[1])-valid")
            if ($covered -notmatch '^\d+$' -or $total -notmatch '^\d+$') { throw 'Invalid Coverlet coverage counters.' }
            $counts["coverage$($pair[0])Covered"] = [long]$covered
            $counts["coverage$($pair[0])Total"] = [long]$total
        }
        $methods = @($root.SelectNodes('.//class/methods/method'))
        $coveredMethods = @($methods | Where-Object { @($_.SelectNodes('./lines/line') | Where-Object { $_.GetAttribute('hits') -match '^[1-9]\d*$' }).Count -gt 0 }).Count
        $counts.coverageMethodsCovered = $coveredMethods
        $counts.coverageMethodsTotal = $methods.Count
    }
    else {
        if ($root.LocalName -ne 'report') { throw 'Invalid JaCoCo coverage root.' }
        if ($SourceFile) {
            $sources = @($root.SelectNodes('./package[@name="org/mycodexagent/verification"]/sourcefile') |
                Where-Object { $_.GetAttribute('name') -ceq $SourceFile })
            if ($sources.Count -ne 1) { throw 'Missing or duplicate JaCoCo source coverage.' }
            $root = $sources[0]
        }
        foreach ($kind in @('Instructions','Lines','Branches','Methods')) {
            $type = switch ($kind) { 'Instructions' { 'INSTRUCTION' } 'Lines' { 'LINE' } 'Branches' { 'BRANCH' } 'Methods' { 'METHOD' } }
            $nodes = @($root.SelectNodes("./counter[@type='$type']"))
            if ($nodes.Count -gt 1) { throw "Duplicate JaCoCo $type counter." }
            $covered = 0L; $missed = 0L
            if ($nodes.Count -eq 1) {
                if ($nodes[0].GetAttribute('covered') -notmatch '^\d+$' -or $nodes[0].GetAttribute('missed') -notmatch '^\d+$') { throw "Invalid JaCoCo $type counter." }
                $covered = [long]$nodes[0].GetAttribute('covered')
                $missed = [long]$nodes[0].GetAttribute('missed')
            }
            $counts["coverage${kind}Covered"] = $covered
            $counts["coverage${kind}Total"] = $covered + $missed
        }
    }
    foreach ($kind in @('Lines','Branches','Methods')) {
        if ($counts["coverage${kind}Covered"] -gt $counts["coverage${kind}Total"]) { throw "Invalid $kind coverage ratio." }
    }
    return $counts
}

function Merge-CompiledTemplateEvidence {
    <#
    .SYNOPSIS
    Validate compiled template artifacts and merge measured evidence into the report.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]$Report,
        [Parameter(Mandatory)][string]$ArtifactRoot,
        [Parameter(Mandatory)][string]$EvidenceDirectory,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$RunId,
        [Parameter(Mandatory)][int]$RunAttempt,
        [Parameter(Mandatory)][string]$ContractPath
    )

    $runKey = "$RunId-$RunAttempt"
    if ($ExpectedCommit -cnotmatch '^[0-9a-f]{40}$' -or $RunId -cnotmatch '^\d+$' -or $RunAttempt -lt 1 -or $Report.commit -cne $ExpectedCommit -or $Report.runId -cne $runKey) { throw 'Compiled evidence identity mismatch.' }
    $matrix = @('c-cmake-template','cpp-cmake-template','cSharp-dotnet-template','java-gradle-template','java-maven-template','kotlin-gradle-template','kotlin-maven-template',
        'cSharp-dotnet-sample','c-cmake-sample','cpp-cmake-sample','java-gradle-sample','java-maven-sample','kotlin-gradle-sample','kotlin-maven-sample')
    $rootItem = Get-Item -LiteralPath $ArtifactRoot -Force -ErrorAction Stop
    if (-not $rootItem.PSIsContainer -or ($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Compiled artifact root must be a plain directory.' }
    $contracts = @(Import-Csv -LiteralPath $ContractPath)
    $contractMap = @{}
    foreach ($contract in $contracts) {
        if ($contractMap.ContainsKey($contract.path)) { throw 'Duplicate template contract.' }
        $contractMap[$contract.path] = $contract
    }
    $newRows = @()
    $unverified = @()
    foreach ($key in $matrix) {
        $parts = $key.Split('-')
        $language = $parts[0]; $tool = $parts[1]; $source = $parts[2]
        $artifactName = "compiled-template-$RunId-$RunAttempt-$key"
        $directory = Join-Path $rootItem.FullName $artifactName
        $dirItem = Get-Item -LiteralPath $directory -Force -ErrorAction Stop
        if (-not $dirItem.PSIsContainer -or ($dirItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Compiled artifact directory must be plain.' }
        $reportFile = Join-Path $directory 'report.json'
        $fileItem = Get-Item -LiteralPath $reportFile -Force -ErrorAction Stop
        if ($fileItem.PSIsContainer -or ($fileItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Compiled report must be a plain file.' }
        $consumer = Get-Content -LiteralPath $reportFile -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($consumer.commit -cne $ExpectedCommit -or $consumer.runId -cne $RunId -or [string]$consumer.runAttempt -cne [string]$RunAttempt -or $consumer.language -cne $language -or $consumer.tool -cne $tool -or $consumer.source -cne $source -or $consumer.status -cne 'passed' -or [string]::IsNullOrWhiteSpace([string]$consumer.toolVersion) -or @($consumer.commands).Count -lt 1 -or @($consumer.commands | Where-Object { $_.exitCode -ne 0 }).Count -gt 0) { throw "Compiled report identity or execution failed: $key" }
        $applied = @($consumer.appliedTemplates)
        if ($applied.Count -eq 0 -or @($applied | Sort-Object -Unique).Count -ne $applied.Count) { throw "Invalid applied template list: $key" }
        $expectedNames = switch ($language) {
            { $_ -in @('c','cpp') } { @('CMakeLists.txt','CMakePresets.json') }
            'cSharp' { @('Directory.Build.props','Directory.Build.targets','global.json','editorconfig.fragment') }
            { $_ -in @('java','kotlin') } {
                if ($tool -eq 'gradle') { @('build.gradle.kts','gradle.properties') }
                else { @('pom.xml') }
                if ($language -eq 'kotlin') { 'detekt.yml' }
                elseif ($tool -eq 'gradle') { 'config/checkstyle/checkstyle.xml' }
            }
        }
        if ($language -eq 'kotlin') { $expectedNames += 'editorconfig.fragment' }
        if ($source -eq 'sample' -and $language -eq 'cSharp') { $expectedNames += 'VerificationSample.csproj' }
        $expectedApplied = @($expectedNames | ForEach-Object {
            $sampleName = if ($_ -eq 'editorconfig.fragment') { '.editorconfig' } else { $_ }
            $samplePath = "docs/verification/samples/languages/$language/$sampleName"
            if ($source -eq 'sample' -and (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) $samplePath) -PathType Leaf)) { $samplePath }
            else { "templates/languages/$language/$_" }
        })
        if ($applied.Count -ne $expectedApplied.Count -or @(Compare-Object $expectedApplied $applied -CaseSensitive).Count -ne 0) { throw "Applied templates differ from expected set: $key" }
        $coveredSourcePaths = @()
        if ($language -in @('java','kotlin')) {
            $extension = if ($language -eq 'java') { 'java' } else { 'kt' }
            $expectedSource = "docs/verification/samples/languages/$language/src/main/$language/org/mycodexagent/verification/VerificationSample.$extension"
            $sources = @($consumer.coveredSources)
            if ($sources.Count -ne 1 -or $sources[0].path -cne $expectedSource -or
                $sources[0].sha256 -cne (Get-FileHash -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) $expectedSource) -Algorithm SHA256).Hash.ToLowerInvariant()) {
                throw "Compiled source identity mismatch: $key"
            }
            if ($tool -eq 'gradle' -and $source -eq 'template') { $coveredSourcePaths = @($expectedSource) }
        }
        foreach ($path in $applied) {
            if ((-not $path.StartsWith("templates/languages/$language/", [StringComparison]::Ordinal) -and -not $path.StartsWith("docs/verification/samples/languages/$language/", [StringComparison]::Ordinal))) { throw "Unexpected applied template: $path" }
        }
        $rawReports = @($consumer.rawReports)
        if ($rawReports.Count -eq 0 -or @($rawReports | ForEach-Object path | Sort-Object -Unique).Count -ne $rawReports.Count) { throw "Missing or duplicate raw compiled reports: $key" }
        foreach ($raw in $rawReports) {
            if (([string]$raw.path -notmatch '^[A-Za-z0-9._/-]+\.(xml|trx|dump|dumpstream)$' -and $raw.path -cne 'cmake-cache-selection.json') -or [string]$raw.path -match '(^/|(^|/)\.\.?(/|$))' -or [string]$raw.sha256 -notmatch '^[0-9a-f]{64}$') { throw "Invalid raw compiled report reference: $key" }
            $rawPath = [IO.Path]::GetFullPath((Join-Path $directory $raw.path))
            $prefix = [IO.Path]::GetFullPath($directory).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
            if (-not $rawPath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { throw 'Raw compiled report escapes artifact.' }
            $ancestor = $rawPath
            while ($ancestor.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
                $item = Get-Item -LiteralPath $ancestor -Force -ErrorAction Stop
                if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Raw compiled report contains a reparse point.' }
                $ancestor = [IO.Path]::GetDirectoryName($ancestor)
            }
            if ((Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $raw.sha256) { throw "Raw compiled report hash mismatch: $key" }
        }

        if ($tool -eq 'dotnet') {
            $trx = @($rawReports | Where-Object { $_.path -match '\.trx$' })
            $coverage = @($rawReports | Where-Object { $_.path -match '(^|/)coverage\.cobertura\.xml$' })
            if ($trx.Count -ne 1 -or $coverage.Count -ne 1) { throw 'Missing .NET test or coverage report.' }
            $xml = [xml](Get-Content -LiteralPath (Join-Path $directory $trx[0].path) -Raw -Encoding utf8)
            $counters = $xml.SelectSingleNode('//*[local-name()="Counters"]')
            if (-not $counters -or [int]$counters.GetAttribute('passed') -lt 1 -or [int]$counters.GetAttribute('failed') -ne 0 -or [int]$counters.GetAttribute('total') -ne [int]$counters.GetAttribute('passed')) { throw 'Failed or empty .NET test results.' }
            $testCount = [int]$counters.GetAttribute('passed')
            if ($consumer.metrics.testsExecuted -ne $testCount) { throw 'Reported .NET test count differs from TRX.' }
            $coverageXml = [xml](Get-Content -LiteralPath (Join-Path $directory $coverage[0].path) -Raw -Encoding utf8)
            $coverageRoot = $coverageXml.DocumentElement
            if ([int]$coverageRoot.GetAttribute('lines-valid') -lt 1 -or [int]$coverageRoot.GetAttribute('lines-covered') -ne [int]$coverageRoot.GetAttribute('lines-valid')) { throw 'Incomplete .NET coverage report.' }
            $commands = @($consumer.commands | ForEach-Object { ,@($_.arguments) })
            if (@($commands | Where-Object { ($_ -join ' ') -ceq 'dotnet test Tests/Sample.Tests.csproj --configuration Debug --logger trx;LogFileName=results.trx' }).Count -ne 1) { throw 'Required .NET test/build command missing.' }
            $formatProject = if ($source -eq 'sample') { 'SampleApp/VerificationSample.csproj' } else { 'Library/Library.csproj' }
            if (@($commands | Where-Object { ($_ -join ' ') -ceq "dotnet format whitespace $formatProject --verify-no-changes" }).Count -ne 1) { throw 'Required .NET formatting verification missing.' }
        }
        else {
            $testPaths = @($rawReports | Where-Object { $_.path -match '(^|/)(Test|TEST-[^/]+)\.xml$' })
            if ($testPaths.Count -eq 0) { throw "No executable test XML for $key" }
            $testCount = 0
            foreach ($raw in $testPaths) {
                $xml = [xml](Get-Content -LiteralPath (Join-Path $directory $raw.path) -Raw -Encoding utf8)
                $cases = @($xml.SelectNodes('//testcase'))
                if ($cases.Count -eq 0) { throw "Empty test report: $key" }
                foreach ($case in $cases) {
                    if ($case.SelectNodes('./failure|./error|./skipped').Count -gt 0 -or ($case.HasAttribute('status') -and $case.GetAttribute('status') -cnotin @('run','passed'))) { throw "Failed or skipped compiled test: $key" }
                    $testCount++
                }
            }
            if ($null -eq $consumer.metrics.testsExecuted -or $consumer.metrics.testsExecuted -ne $testCount -or $testCount -lt 1) { throw "Compiled test count does not match XML: $key" }
            $commands = @($consumer.commands | ForEach-Object { ,@($_.arguments) })
            if ($tool -eq 'cmake') {
                $configure = @($commands | Where-Object { ($_ -join ' ') -ceq 'cmake --preset windows-msvc-x64' }).Count
                $build = @($commands | Where-Object { ($_ -join ' ') -ceq 'cmake --build --preset windows-msvc-x64-debug' }).Count
                $test = @($commands | Where-Object { ($_ -join ' ') -like 'ctest --preset windows-msvc-x64-debug *' }).Count
                if ($configure -ne 1 -or $build -ne 1 -or $test -ne 1) { throw "Required MSVC configure/build/test commands missing: $key" }
            }
            elseif ($tool -eq 'maven') {
                $check = @($commands | Where-Object { ($_ -join ' ') -ceq 'mvn -B verify' }).Count
                if ($check -ne 1) { throw "Required Maven verify command missing: $key" }
            }
            else {
                $check = @($commands | Where-Object { ($_ -join ' ') -ceq 'gradle --no-daemon check' }).Count
                if ($check -ne 1) { throw "Required Gradle check command missing: $key" }
            }
        }
        $coverageMetrics = $null
        if ($tool -in @('dotnet','gradle','maven')) {
            $coveragePaths = @(if ($tool -eq 'dotnet') {
                @($rawReports | Where-Object { $_.path -match '(^|/)coverage\.cobertura\.xml$' })
            } else {
                @($rawReports | Where-Object { $_.path -match '(^|/)(jacoco|jacocoTestReport)\.xml$' })
            })
            if ($coveragePaths.Count -ne 1) { throw "Missing or duplicate compiled coverage report: $key" }
            $coverageMetrics = Get-CompiledConsumerCoverage -Path (Join-Path $directory $coveragePaths[0].path) -Tool $tool
            $reportedNames = if ($tool -eq 'dotnet') {
                @{ coveredLines='coverageLinesCovered'; totalLines='coverageLinesTotal'; coveredBranches='coverageBranchesCovered';
                   totalBranches='coverageBranchesTotal'; coveredMethods='coverageMethodsCovered'; totalMethods='coverageMethodsTotal' }
            } else {
                @{ instructionCovered='coverageInstructionsCovered'; instructionTotal='coverageInstructionsTotal';
                   lineCovered='coverageLinesCovered'; lineTotal='coverageLinesTotal'; branchCovered='coverageBranchesCovered';
                   branchTotal='coverageBranchesTotal'; methodCovered='coverageMethodsCovered'; methodTotal='coverageMethodsTotal' }
            }
            foreach ($name in $reportedNames.Keys) {
                $metricName = $reportedNames[$name]
                if ($consumer.metrics.Contains($name) -and [long]$consumer.metrics[$name] -ne $coverageMetrics[$metricName]) {
                    throw "Reported compiled coverage differs from raw XML: $key $name"
                }
            }
        }
        $verifiedPreset = $null
        if ($tool -eq 'cmake') {
            $presetReports = @($rawReports | Where-Object path -CEQ 'cmake-cache-selection.json')
            if ($presetReports.Count -gt 1) { throw 'Duplicate CMake preset evidence.' }
            if ($presetReports.Count -eq 1) {
                $presetReport = Get-Content -LiteralPath (Join-Path $directory $presetReports[0].path) -Raw | ConvertFrom-Json -AsHashtable
                $presetPath = @($applied | Where-Object { $_.EndsWith('/CMakePresets.json', [StringComparison]::Ordinal) })
                if ($presetPath.Count -ne 1 -or $presetReport.path -cne $presetPath[0] -or $presetReport.preset -cne 'windows-msvc-x64') { throw 'CMake preset identity mismatch.' }
                $sourceFile = Join-Path (Split-Path -Parent $PSScriptRoot) $presetPath[0]
                if ($presetReport.sha256 -cne (Get-FileHash -LiteralPath $sourceFile -Algorithm SHA256).Hash.ToLowerInvariant()) { throw 'CMake preset source hash mismatch.' }
                $preset = Get-Content -LiteralPath $sourceFile -Raw | ConvertFrom-Json -AsHashtable
                $selected = @($preset.configurePresets | Where-Object name -CEQ 'windows-msvc-x64')
                $standard = if ($language -eq 'c') { 'CMAKE_C_STANDARD' } else { 'CMAKE_CXX_STANDARD' }
                $expectedStandard = if ($language -eq 'c') { '17' } else { '23' }
                if ($selected.Count -ne 1 -or $presetReport.cache.CMAKE_GENERATOR -cne $selected[0].generator -or
                    $presetReport.cache.CMAKE_GENERATOR_PLATFORM -cne $selected[0].architecture -or
                    $presetReport.cache.BUILD_TESTING -cne 'ON' -or $presetReport.cache[$standard] -cne $expectedStandard) { throw 'CMake cache does not match the selected preset.' }
                $verifiedPreset = $presetPath[0]
            }
        }
        foreach ($path in @($applied) + $coveredSourcePaths) {
            if (-not $contractMap.ContainsKey($path)) { continue }
            $contract = $contractMap[$path]
            $required = @($contract.required_metrics -split ';')
            $qualityMetrics = @('testsDiscovered','testsRun','testsPassed','testsFailed','coverageInstructionsCovered','coverageInstructionsTotal','coverageLinesCovered','coverageLinesTotal',
                'coverageBranchesCovered','coverageBranchesTotal','coverageMethodsCovered','coverageMethodsTotal')
            if ($contract.method_id -ceq 'consumer-configuration') {
                $configMetrics = @('syntaxParsePassed','consumerLoadPassed','consumerAssertionsPassed','consumerAssertionsFailed')
                if ($path -cne $verifiedPreset -or $required.Count -ne $configMetrics.Count -or
                    @(Compare-Object ($required | Sort-Object) ($configMetrics | Sort-Object)).Count -ne 0) { $unverified += $path; continue }
                $methodId = 'consumer-configuration'
                $metrics = [ordered]@{ syntaxParsePassed=1; consumerLoadPassed=1; consumerAssertionsPassed=4; consumerAssertionsFailed=0 }
            }
            elseif ($contract.method_id -ceq 'application-quality') {
                if ($path -cnotin $coveredSourcePaths -or -not $coverageMetrics -or $required.Count -ne $qualityMetrics.Count -or
                    @(Compare-Object ($required | Sort-Object) ($qualityMetrics | Sort-Object)).Count -ne 0) { $unverified += $path; continue }
                $targetCoverage = $coverageMetrics
                if ($path -cin $coveredSourcePaths) {
                    $targetCoverage = Get-CompiledConsumerCoverage -Path (Join-Path $directory $coveragePaths[0].path) -Tool $tool -SourceFile ([IO.Path]::GetFileName($path))
                }
                foreach ($kind in @('Instructions','Lines','Branches','Methods')) {
                    if ($targetCoverage["coverage${kind}Total"] -lt 1 -or $targetCoverage["coverage${kind}Covered"] -ne $targetCoverage["coverage${kind}Total"]) {
                        throw "Incomplete compiled $kind coverage: $key"
                    }
                }
                $methodId = 'application-quality'
                $metrics = [ordered]@{ testsDiscovered=$testCount; testsRun=$testCount; testsPassed=$testCount; testsFailed=0 }
                foreach ($metric in $targetCoverage.Keys) { $metrics[$metric] = $targetCoverage[$metric] }
            }
            else { continue }
            $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($path))).ToLowerInvariant()
            $relative = "raw/compiled-$digest.json"
            $rawRoot = Join-Path $EvidenceDirectory 'raw'
            $null = New-Item -ItemType Directory -Path $rawRoot -Force
            $rawPath = Join-Path $EvidenceDirectory $relative
            $rawRecord = [ordered]@{ path=$path; commit=$ExpectedCommit; runId=$runKey; methodId=$methodId; tool=$tool; toolVersion=$consumer.toolVersion; result='pass'; metrics=$metrics; sourceReportSha256=(Get-FileHash -LiteralPath $reportFile -Algorithm SHA256).Hash.ToLowerInvariant(); sourceRawReports=$rawReports }
            [IO.File]::WriteAllText($rawPath, ($rawRecord | ConvertTo-Json -Depth 15), [Text.UTF8Encoding]::new($false))
            $newRows += [pscustomobject]@{ path=$path; commit=$ExpectedCommit; runId=$runKey; methodId=$methodId; tool=$tool; toolVersion=$consumer.toolVersion; result='pass'; metrics=$metrics; rawReport=@{ path=$relative; sha256=(Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() } }
        }
    }
    $verifiedPaths = @($newRows | ForEach-Object path)
    if (@($verifiedPaths | Sort-Object -Unique).Count -ne $verifiedPaths.Count) { throw 'Duplicate compiled evidence targets.' }
    $merged = [ordered]@{}
    if ($Report -is [System.Collections.IDictionary]) { foreach ($key in $Report.Keys) { $merged[$key] = $Report[$key] } }
    else { foreach ($property in $Report.PSObject.Properties) { $merged[$property.Name] = $property.Value } }
    $replacedPaths = @($verifiedPaths) + @($unverified)
    $merged.results = @($Report.results | Where-Object { $_.path -cnotin $replacedPaths }) + $newRows
    $merged.failures = @($Report.failures | Where-Object { $_.Path -cnotin $replacedPaths })
    foreach ($path in $unverified) {
        $merged.failures += [pscustomobject]@{ Path=$path; Reason='Compiled consumer did not measure every required coverage indicator.' }
    }
    if ($unverified.Count -gt 0) { $merged.status = 'partial' }
    $expectedPaths = @($contracts | ForEach-Object path | Sort-Object -Unique)
    $actualPaths = @($merged.results | ForEach-Object path)
    if ($expectedPaths.Count -gt 0 -and $expectedPaths.Count -eq $contracts.Count -and $actualPaths.Count -eq $expectedPaths.Count -and @($actualPaths | Sort-Object -Unique).Count -eq $expectedPaths.Count -and @(Compare-Object $expectedPaths @($actualPaths | Sort-Object -Unique) -CaseSensitive).Count -eq 0 -and $merged.failures.Count -eq 0) {
        $merged.status = 'complete'
    }
    else { $merged.status = 'partial' }
    return $merged
}

Export-ModuleMember -Function Merge-CompiledTemplateEvidence
