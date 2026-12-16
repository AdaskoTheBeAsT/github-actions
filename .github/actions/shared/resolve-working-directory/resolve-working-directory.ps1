[CmdletBinding()]
param(
  [AllowEmptyString()]
  [string]$WorkingDirectory = ".",

  [string]$TestResultsDirectory = "TestResults"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Import-Module -Force ([System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../../../../scripts/pwsh/WorkspacePaths.psm1")))

if ([string]::IsNullOrWhiteSpace($env:GITHUB_OUTPUT)) {
  throw "GITHUB_OUTPUT is not set."
}

if ([string]::IsNullOrWhiteSpace($TestResultsDirectory)) {
  throw "Input 'test_results_directory' is required."
}

$workspaceRoot = Get-WorkspacePath
$normalized = Get-NormalizedWorkingDirectory -Value $WorkingDirectory -WorkspaceRoot $workspaceRoot
$fullPath = Resolve-WorkingDirectoryPath -Value $WorkingDirectory -WorkspaceRoot $workspaceRoot -MustExist

$relativePath = if ([string]::IsNullOrEmpty($normalized)) { "." } else { $normalized }
$normalizedTestDir = $TestResultsDirectory.Trim().Replace('\', '/').Trim('/')
$testResultsGlob = if ($relativePath -eq ".") {
  "$normalizedTestDir/**/*.trx"
} else {
  "$relativePath/$normalizedTestDir/**/*.trx"
}

Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "relative_path=$relativePath"
Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "full_path=$fullPath"
Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "test_results_glob=$testResultsGlob"

Write-Host "Resolved working directory: '$relativePath' ($fullPath)"
