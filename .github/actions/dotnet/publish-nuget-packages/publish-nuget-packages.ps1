[CmdletBinding()]
param(
  [string]$PackageOutputDirectory = "artifacts/nuget",

  [Parameter(Mandatory = $true)]
  [string]$NugetSourceUrl
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Import-Module -Force ([System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../../../../scripts/pwsh/WorkspacePaths.psm1")))

function Assert-NotWhiteSpace {
  param(
    [AllowNull()]
    [string]$Value,
    [string]$Name
  )

  if ([string]::IsNullOrWhiteSpace($Value)) {
    throw "Input '$Name' is required."
  }
}

Assert-NotWhiteSpace -Value $PackageOutputDirectory -Name "package_output_directory"
Assert-NotWhiteSpace -Value $NugetSourceUrl -Name "nuget_source_url"
Assert-NotWhiteSpace -Value $env:NUGET_API_KEY -Name "nuget_api_key"

$resolvedOutputDirectory = Resolve-BaseRelativePath -BaseDirectory (Get-WorkspacePath) -Path $PackageOutputDirectory
$packages = @(Get-ChildItem -Path $resolvedOutputDirectory -Filter "*.nupkg" -File | Where-Object {
  $_.Name -notlike "*.snupkg" -and $_.Name -notlike "*.symbols.nupkg"
})

if ($packages.Count -eq 0) {
  throw "No NuGet packages found in '$resolvedOutputDirectory'."
}

foreach ($package in $packages) {
  Write-Host "Publishing $($package.Name) to $NugetSourceUrl"
  $global:LASTEXITCODE = 0
  & dotnet nuget push $package.FullName `
    --source $NugetSourceUrl `
    --api-key $env:NUGET_API_KEY `
    --skip-duplicate
  if ($LASTEXITCODE -ne 0) {
    throw "dotnet nuget push failed for '$($package.Name)' with exit code $LASTEXITCODE."
  }
}

Write-Host "Publishing completed. Published $($packages.Count) package(s)."
