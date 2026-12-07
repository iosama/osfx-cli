<#
Installs the `osfx` command on Windows.

  irm https://raw.githubusercontent.com/iosama/osfx-cli/main/install.ps1 | iex
  & ([scriptblock]::Create((irm https://raw.githubusercontent.com/iosama/osfx-cli/main/install.ps1))) -Version 0.5.1-preview
  ... -Uninstall

Downloads the release binary from GitHub, checks its SHA-256 and puts osfx.exe in %USERPROFILE%\.osfx\bin
(override with $env:OSFX_HOME), and adds that folder to your user PATH. It never installs the .NET SDK.
#>
param([string]$Version = "", [switch]$Uninstall)
$ErrorActionPreference = "Stop"

$repo = "iosama/osfx-cli"
$home_ = if ($env:OSFX_HOME) { $env:OSFX_HOME } else { Join-Path $env:USERPROFILE ".osfx" }
$bin = Join-Path $home_ "bin"

if ($Uninstall) {
  if (Test-Path $home_) { Remove-Item $home_ -Recurse -Force }
  $path = [Environment]::GetEnvironmentVariable("Path", "User")
  $kept = ($path -split ";" | Where-Object { $_ -and $_ -ne $bin }) -join ";"
  [Environment]::SetEnvironmentVariable("Path", $kept, "User")
  Write-Host "Removed $home_."
  return
}

$arch = if ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq "Arm64") { "arm64" } else { "x64" }
$rid = "win-$arch"
$archive = "osfx-$rid.zip"
$tag = if ($Version) { "v$Version" } else { "" }
# "latest" on GitHub skips pre-releases, and every Osfx version is one, so find the newest tag ourselves.
if (-not $tag) {
  $tag = (Invoke-RestMethod "https://api.github.com/repos/$repo/releases?per_page=1")[0].tag_name
  if (-not $tag) { throw "No release found in $repo." }
}
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("osfx-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp | Out-Null

try {
  function Get-Asset($name) {
    Invoke-WebRequest "https://github.com/$repo/releases/download/$tag/$name" -OutFile (Join-Path $tmp $name)
  }
  Write-Host "Downloading osfx $tag ($rid)..."
  Get-Asset $archive
  Get-Asset "SHA256SUMS"

  $line = Get-Content (Join-Path $tmp "SHA256SUMS") | Where-Object { $_ -match [regex]::Escape($archive) + "$" } | Select-Object -First 1
  $expected = if ($line) { ($line -split "\s+")[0] } else { "" }
  $actual = (Get-FileHash (Join-Path $tmp $archive) -Algorithm SHA256).Hash.ToLowerInvariant()
  if (-not $expected -or $expected.ToLowerInvariant() -ne $actual) { throw "Checksum mismatch for $archive; nothing was installed." }

  New-Item -ItemType Directory -Path $bin -Force | Out-Null
  Expand-Archive (Join-Path $tmp $archive) -DestinationPath $bin -Force
  Write-Host ("Installed " + (& (Join-Path $bin "osfx.exe") --version) + " to $bin")

  $path = [Environment]::GetEnvironmentVariable("Path", "User")
  if (($path -split ";") -notcontains $bin) {
    [Environment]::SetEnvironmentVariable("Path", ($path.TrimEnd(";") + ";" + $bin), "User")
    Write-Host "Added $bin to your user PATH. Open a new terminal."
  }
  if (-not ((dotnet --list-sdks 2>$null) -match "^11\.")) {
    Write-Host "Note: osfx builds apps with the .NET 11 SDK, which isn't installed. Get it from https://dotnet.microsoft.com/download"
  }
} finally {
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
