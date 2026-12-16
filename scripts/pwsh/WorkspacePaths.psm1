Set-StrictMode -Version Latest

function Get-WorkspacePath {
  [CmdletBinding()]
  [OutputType([string])]
  param()

  if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_WORKSPACE)) {
    return [System.IO.Path]::GetFullPath($env:GITHUB_WORKSPACE.Trim())
  }

  return [System.IO.Path]::GetFullPath((Get-Location).Path)
}

function Get-NormalizedWorkingDirectory {
  [CmdletBinding()]
  [OutputType([string])]
  param(
    [AllowNull()]
    [AllowEmptyString()]
    [string]$Value = ".",

    [AllowNull()]
    [AllowEmptyString()]
    [string]$WorkspaceRoot = ""
  )

  if ([string]::IsNullOrWhiteSpace($Value)) {
    return ""
  }

  $normalized = $Value.Trim().Replace('\', '/')
  while ($normalized.StartsWith('./', [System.StringComparison]::Ordinal)) {
    $normalized = $normalized.Substring(2)
  }

  $normalized = $normalized.TrimEnd('/')
  if ([string]::IsNullOrWhiteSpace($normalized) -or $normalized -eq ".") {
    return ""
  }

  if ([System.IO.Path]::IsPathRooted($normalized) -or
      $normalized.StartsWith('/', [System.StringComparison]::Ordinal) -or
      $normalized -match '^[A-Za-z]:') {
    throw "Input 'working_directory' must be a path relative to the repository root, not '$Value'."
  }

  $rootPath = if ([string]::IsNullOrWhiteSpace($WorkspaceRoot)) {
    Get-WorkspacePath
  } else {
    [System.IO.Path]::GetFullPath($WorkspaceRoot.Trim())
  }

  $resolvedPath = [System.IO.Path]::GetFullPath((Join-Path $rootPath $normalized))
  $rootPrefix = $rootPath.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
  $comparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }

  if (-not $resolvedPath.Equals($rootPath, $comparison) -and -not $resolvedPath.StartsWith($rootPrefix, $comparison)) {
    throw "Input 'working_directory' ('$Value') resolves outside the repository workspace."
  }

  $canonicalRelative = [System.IO.Path]::GetRelativePath($rootPath, $resolvedPath).Replace('\', '/')
  if ($canonicalRelative -eq ".") {
    return ""
  }

  return $canonicalRelative
}

function Resolve-WorkingDirectoryPath {
  [CmdletBinding()]
  [OutputType([string])]
  param(
    [AllowNull()]
    [AllowEmptyString()]
    [string]$Value = ".",

    [AllowNull()]
    [AllowEmptyString()]
    [string]$WorkspaceRoot = "",

    [switch]$MustExist
  )

  $rootPath = if ([string]::IsNullOrWhiteSpace($WorkspaceRoot)) {
    Get-WorkspacePath
  } else {
    [System.IO.Path]::GetFullPath($WorkspaceRoot.Trim())
  }

  $normalized = Get-NormalizedWorkingDirectory -Value $Value -WorkspaceRoot $rootPath
  $resolvedPath = if ([string]::IsNullOrEmpty($normalized)) {
    $rootPath
  } else {
    [System.IO.Path]::GetFullPath((Join-Path $rootPath $normalized))
  }

  if ($MustExist -and -not (Test-Path -LiteralPath $resolvedPath -PathType Container)) {
    throw "Working directory '$Value' was not found at '$resolvedPath'."
  }

  return $resolvedPath
}

function Resolve-BaseRelativePath {
  [CmdletBinding()]
  [OutputType([string])]
  param(
    [Parameter(Mandatory = $true)]
    [string]$BaseDirectory,

    [Parameter(Mandatory = $true)]
    [string]$Path
  )

  if ([string]::IsNullOrWhiteSpace($Path)) {
    throw "Input 'path' is required."
  }

  if ([System.IO.Path]::IsPathRooted($Path)) {
    return $Path
  }

  return (Join-Path $BaseDirectory $Path)
}

Export-ModuleMember -Function @(
  'Get-WorkspacePath',
  'Get-NormalizedWorkingDirectory',
  'Resolve-WorkingDirectoryPath',
  'Resolve-BaseRelativePath'
)
