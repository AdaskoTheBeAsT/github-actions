Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "..\..\..\.."))
$workflowPath = Join-Path $repoRoot ".github/workflows/dotnet-build-sonarqube-nuget.yml"
$workflowContent = Get-Content -LiteralPath $workflowPath -Raw

Import-Module -Force (Join-Path $repoRoot "tests/_shared/TestFramework.psm1")
Reset-TestFramework

$step = [regex]::Match($workflowContent, '(?m)^      - name: Run ReSharper InspectCode\r?\n(?<body>(?:^ {8}.*\r?\n|^\r?\n)+)')
$run = [regex]::Match($step.Groups["body"].Value, '(?ms)^        run: \|\r?\n(?<script>.+)$')
Assert-True -Condition $run.Success -Message "The workflow should define a PowerShell InspectCode step."
$inspectCodeScript = [scriptblock]::Create(($run.Groups["script"].Value -replace '(?m)^ {10}', ''))

function Get-InspectCodeArguments {
  param(
    [string]$ProjectFilter,
    [string]$Severity = "",
    [string]$WorkingDirectoryFullPath = ""
  )

  $envNames = @("GITHUB_WORKSPACE", "SOLUTION_NAME", "RESHARPER_REPORT_PATH", "RESHARPER_PROJECT_FILTER", "RESHARPER_SEVERITY", "WORKING_DIRECTORY_FULL_PATH")
  $savedEnv = @{}
  foreach ($name in $envNames) {
    $savedEnv[$name] = [Environment]::GetEnvironmentVariable($name)
  }

  function jb { $args }

  try {
    $env:GITHUB_WORKSPACE = Join-Path $repoRoot "workspace with spaces"
    $env:SOLUTION_NAME = "solutions/Test Library.slnx"
    $env:RESHARPER_REPORT_PATH = "CodeQualityResults.sarif"
    $env:RESHARPER_PROJECT_FILTER = $ProjectFilter
    $env:RESHARPER_SEVERITY = $Severity
    $env:WORKING_DIRECTORY_FULL_PATH = $WorkingDirectoryFullPath
    & $inspectCodeScript
  } finally {
    foreach ($name in $envNames) {
      [Environment]::SetEnvironmentVariable($name, $savedEnv[$name])
    }
  }
}

Invoke-TestCase -Name "inspects source across the solution and writes the Sonar SARIF report with fast defaults" -ScriptBlock {
  Assert-True -Condition $workflowContent.Contains("RESHARPER_REPORT_PATH: CodeQualityResults.sarif") -Message "The workflow should configure CodeQualityResults.sarif as the ReSharper report path."
  $workspace = Join-Path $repoRoot "workspace with spaces"
  $reportPath = Join-Path $workspace "CodeQualityResults.sarif"
  $arguments = @(Get-InspectCodeArguments -ProjectFilter " ")
  Assert-SequenceEqual -Actual $arguments -Expected @(
    "inspectcode"
    (Join-Path $workspace "solutions/Test Library.slnx")
    "-o=$reportPath"
    "--format=Sarif"
    "--no-build"
    "--no-swea"
    "--severity=WARNING"
    "--properties=RunAnalyzers=false"
    "--include=**/*.cs;**/*.fs;**/*.fsi;**/*.vb;**/*.razor;**/*.cshtml;**/*.vbhtml;**/*.xaml;**/*.axaml"
    "--exclude=**/bin/**;**/obj/**;**/.nuget/packages/**"
  ) -Message "InspectCode should receive the solution, SARIF report, fast flags, and source scope as separate arguments."
}

Invoke-TestCase -Name "passes the caller's library project filter as one argument" -ScriptBlock {
  $body = $step.Groups["body"].Value
  Assert-True -Condition $body.Contains('RESHARPER_PROJECT_FILTER: ${{ inputs.resharper_project_filter }}') -Message "The workflow input should be passed to the step."
  $defaultArguments = @(Get-InspectCodeArguments -ProjectFilter "")
  $filteredArguments = @(Get-InspectCodeArguments -ProjectFilter "  My Library*  ")
  Assert-SequenceEqual -Actual $filteredArguments -Expected ($defaultArguments + "--project=My Library*") -Message "The project filter should extend, not replace, the source scope."
}

Invoke-TestCase -Name "normalizes resharper_severity and rejects unsupported values" -ScriptBlock {
  $body = $step.Groups["body"].Value
  Assert-True -Condition $body.Contains('RESHARPER_SEVERITY: ${{ inputs.resharper_severity }}') -Message "The resharper_severity workflow input should be passed to the step."
  $arguments = @(Get-InspectCodeArguments -ProjectFilter "" -Severity "  error  ")
  Assert-True -Condition ($arguments -contains "--severity=ERROR") -Message "InspectCode should normalize custom resharper_severity values."
  Assert-Throws -ScriptBlock {
    Get-InspectCodeArguments -ProjectFilter "" -Severity "CRITICAL"
  } -Message "InspectCode step should reject invalid resharper_severity values."
}

Invoke-TestCase -Name "skips resolving JetBrains.ReSharper.GlobalTools when run_resharper_inspectcode is false" -ScriptBlock {
  $toolStep = [regex]::Match($workflowContent, '(?m)^      - name: Resolve \.NET global tool versions\r?\n(?<body>(?:^ {8}.*\r?\n|^\r?\n)+)')
  Assert-True -Condition $toolStep.Success -Message "The workflow should define the global tool version resolution step."
  $toolBody = $toolStep.Groups["body"].Value
  Assert-True -Condition $toolBody.Contains('RUN_RESHARPER_INSPECTCODE: ${{ inputs.run_resharper_inspectcode }}') -Message "Tool resolution step should receive RUN_RESHARPER_INSPECTCODE."
  Assert-True -Condition $toolBody.Contains("if (`$env:RUN_RESHARPER_INSPECTCODE -eq 'true')") -Message "Tool resolution step should only resolve JetBrains.ReSharper.GlobalTools when InspectCode is enabled."
}

Invoke-TestCase -Name "resolves solution and report paths inside working_directory" -ScriptBlock {
  $workspace = Join-Path $repoRoot "workspace with spaces"
  $subDir = Join-Path $workspace "csharp"
  $arguments = @(Get-InspectCodeArguments -ProjectFilter "" -WorkingDirectoryFullPath $subDir)
  Assert-Equal -Actual $arguments[1] -Expected (Join-Path $subDir "solutions/Test Library.slnx") -Message "InspectCode should resolve solution_name relative to working_directory."
  Assert-Equal -Actual $arguments[2] -Expected "-o=$(Join-Path $subDir 'CodeQualityResults.sarif')" -Message "InspectCode should write the SARIF report inside working_directory."
}

Assert-TestFrameworkSuccess
