@{
    Run = @{
        Path = 'tests'
        Exit = $true
    }
    CodeCoverage = @{
        Enabled = $true
        Path = @('src')
        CoveragePercentTarget = 100
    }
    TestResult = @{
        Enabled = $true
        OutputFormat = 'NUnitXml'
        OutputPath = 'TestResults/pester.xml'
    }
}
