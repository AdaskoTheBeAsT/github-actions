Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../../../.."))
$modulePath = Join-Path $repoRoot "scripts/pwsh/WorkspacePaths.psm1"
$scriptPath = Join-Path $repoRoot ".github/actions/shared/resolve-working-directory/resolve-working-directory.ps1"
$workflowPath = Join-Path $repoRoot ".github/workflows/dotnet-build-sonarqube-nuget.yml"

Import-Module -Force (Join-Path $repoRoot "tests/_shared/TestFramework.psm1")
Import-Module -Force $modulePath
Reset-TestFramework

function Invoke-ResolveAction {
  param(
    [string]$Workspace,
    [string]$WorkingDirectory = ".",
    [string]$TestResultsDirectory = "TestResults"
  )

  $outputFile = Join-Path $Workspace "github_output.txt"
  Set-Content -LiteralPath $outputFile -Value "" -NoNewline

  $savedWorkspace = $env:GITHUB_WORKSPACE
  $savedOutput = $env:GITHUB_OUTPUT

  try {
    $env:GITHUB_WORKSPACE = $Workspace
    $env:GITHUB_OUTPUT = $outputFile

    & $scriptPath -WorkingDirectory $WorkingDirectory -TestResultsDirectory $TestResultsDirectory

    $result = @{}
    foreach ($line in (Get-Content -LiteralPath $outputFile)) {
      if ($line -match '^([^=]+)=(.*)$') {
        $result[$Matches[1]] = $Matches[2]
      }
    }
    return $result
  } finally {
    [Environment]::SetEnvironmentVariable("GITHUB_WORKSPACE", $savedWorkspace)
    [Environment]::SetEnvironmentVariable("GITHUB_OUTPUT", $savedOutput)
  }
}

Invoke-TestCase -Name "defaults empty or dot working_directory to repository root" -ScriptBlock {
  $workspace = New-TestDirectory
  try {
    foreach ($candidate in @("", ".", "./", "  ", "a/..")) {
      $out = Invoke-ResolveAction -Workspace $workspace -WorkingDirectory $candidate
      Assert-Equal -Actual $out["relative_path"] -Expected "." -Message "Candidate '$candidate' should resolve to '.'."
      Assert-Equal -Actual $out["full_path"] -Expected ([System.IO.Path]::GetFullPath($workspace)) -Message "full_path should equal workspace root."
      Assert-Equal -Actual $out["test_results_glob"] -Expected "TestResults/**/*.trx" -Message "Root test results glob should not have a subfolder prefix."
    }
  } finally {
    Remove-Item -LiteralPath $workspace -Recurse -Force
  }
}

Invoke-TestCase -Name "normalizes a valid subfolder working_directory" -ScriptBlock {
  $workspace = New-TestDirectory
  $subDir = Join-Path $workspace "csharp"
  New-Item -ItemType Directory -Force -Path $subDir | Out-Null
  try {
    foreach ($candidate in @("csharp", "./csharp/", "csharp\", "other/../csharp")) {
      $out = Invoke-ResolveAction -Workspace $workspace -WorkingDirectory $candidate
      Assert-Equal -Actual $out["relative_path"] -Expected "csharp" -Message "Candidate '$candidate' should normalize to 'csharp'."
      Assert-Equal -Actual $out["full_path"] -Expected ([System.IO.Path]::GetFullPath($subDir)) -Message "full_path should equal resolved subfolder."
      Assert-Equal -Actual $out["test_results_glob"] -Expected "csharp/TestResults/**/*.trx" -Message "Subfolder test results glob should be prefixed."
    }
  } finally {
    Remove-Item -LiteralPath $workspace -Recurse -Force
  }
}

Invoke-TestCase -Name "rejects traversal, rooted, and missing working_directory values" -ScriptBlock {
  $workspace = New-TestDirectory
  try {
    Assert-Throws -ScriptBlock { Invoke-ResolveAction -Workspace $workspace -WorkingDirectory "../escape" } -Message "Parent traversal should fail."
    Assert-Throws -ScriptBlock { Invoke-ResolveAction -Workspace $workspace -WorkingDirectory "/abs/path" } -Message "Rooted path should fail."
    Assert-Throws -ScriptBlock { Invoke-ResolveAction -Workspace $workspace -WorkingDirectory "C:/abs/path" } -Message "Drive-letter rooted path should fail."
    Assert-Throws -ScriptBlock { Invoke-ResolveAction -Workspace $workspace -WorkingDirectory "missing-dir" } -Message "Nonexistent directory should fail."
  } finally {
    Remove-Item -LiteralPath $workspace -Recurse -Force
  }
}

Invoke-TestCase -Name "Resolve-BaseRelativePath resolves relative paths and preserves rooted paths" -ScriptBlock {
  $workspace = New-TestDirectory
  try {
    $relative = Resolve-BaseRelativePath -BaseDirectory $workspace -Path "config/SonarQube.Analysis.xml"
    Assert-Equal -Actual $relative -Expected (Join-Path $workspace "config/SonarQube.Analysis.xml") -Message "Relative paths should join against BaseDirectory."

    $rooted = Resolve-BaseRelativePath -BaseDirectory $workspace -Path $workspace
    Assert-Equal -Actual $rooted -Expected $workspace -Message "Rooted paths should be returned unchanged."
  } finally {
    Remove-Item -LiteralPath $workspace -Recurse -Force
  }
}

Invoke-TestCase -Name "reusable workflow delegates working_directory resolution to the shared action" -ScriptBlock {
  $workflowContent = Get-Content -LiteralPath $workflowPath -Raw
  Assert-True -Condition ($workflowContent -match 'uses:\s*AdaskoTheBeAsT/github-actions/\.github/actions/shared/resolve-working-directory@v2') -Message "Reusable workflow should invoke the shared resolve-working-directory composite action."
}

Assert-TestFrameworkSuccess
