@{
    Run = @{
        Path = 'tests'
        Exit = $true
    }
    CodeCoverage = @{
        Enabled = $true
        Path = @('src/**/*.ps1', 'src/**/*.psm1')
        CoveragePercentTarget = 100
    }
    TestResult = @{
        Enabled = $true
        OutputFormat = 'NUnitXml'
        OutputPath = 'TestResults/pester.xml'
    }
}
