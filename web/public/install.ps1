$ErrorActionPreference = "Stop"

# Ear installer for Windows (Desktop + CLI, per-user, no administrator rights)
# Usage:
#   irm https://ear.yuler.dev/install.ps1 | iex
#
# Environment variables:
#   EAR_VERSION    Version to install, with or without leading "v" (default: latest)
#   EAR_UNINSTALL  Set to 1 to uninstall
#   EAR_PURGE      Set to 1 (with EAR_UNINSTALL=1) to also delete library and settings

function Install-Ear {
  $Repo = "yuler/ear"
  $ReleasesUrl = "https://github.com/$Repo/releases"
  $InstallDir = Join-Path $env:LOCALAPPDATA "Ear"
  $DataDir = Join-Path $env:APPDATA "dev.yuler.ear"
  $AssetBinDir = Join-Path $InstallDir "nsh\assets\@ear"
  $BinDir = Join-Path $InstallDir "bin"
  $Shortcut = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Ear.lnk"
  $ProgressPreference = "SilentlyContinue"
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

  function Get-UserPathEntries {
    $p = [Environment]::GetEnvironmentVariable("Path", "User")
    if (-not $p) { return @() }
    return @($p -split ";" | Where-Object { $_ })
  }

  function Assert-NotRunning {
    $running = Get-Process -ErrorAction SilentlyContinue | Where-Object {
      $_.Path -and $_.Path.StartsWith("$InstallDir\", [StringComparison]::OrdinalIgnoreCase)
    }
    if ($running) {
      throw "Ear is running. Quit Ear (including the tray icon), then run this command again."
    }
  }

  if ($env:EAR_UNINSTALL -eq "1") {
    Assert-NotRunning
    if (Test-Path $InstallDir) { Remove-Item -Recurse -Force $InstallDir }
    if (Test-Path $Shortcut) { Remove-Item -Force $Shortcut }
    $kept = Get-UserPathEntries | Where-Object {
      $entry = $_.TrimEnd("\")
      $entry -ne $AssetBinDir -and $entry -ne $BinDir -and $entry -ne $InstallDir
    }
    [Environment]::SetEnvironmentVariable("Path", ($kept -join ";"), "User")
    if ($env:EAR_PURGE -eq "1") {
      if (Test-Path $DataDir) { Remove-Item -Recurse -Force $DataDir }
      Write-Host "==> Removed Ear and its data."
    } else {
      Write-Host "==> Removed Ear. Library and settings kept in $DataDir (set EAR_PURGE=1 to delete)."
    }
    return
  }

  if (-not [Environment]::Is64BitOperatingSystem -or $env:PROCESSOR_ARCHITECTURE -eq "ARM64" -or $env:PROCESSOR_ARCHITEW6432 -eq "ARM64") {
    throw "Unsupported platform: Ear supports Windows x86_64 only. See $ReleasesUrl"
  }

  # Resolve tag and version from the releases/latest redirect (no GitHub API)
  if ($env:EAR_VERSION) {
    $raw = $env:EAR_VERSION.Trim()
    if ($raw -match "^(desktop-v|v)(.+)$") {
      $Tag = $raw
      $Version = $Matches[2]
    } else {
      $Tag = "desktop-v$raw"
      $Version = $raw
    }
  } else {
    $req = [Net.HttpWebRequest]::Create("$ReleasesUrl/latest")
    $req.AllowAutoRedirect = $false
    $res = $req.GetResponse()
    $location = $res.Headers["Location"]
    $res.Close()
    if (-not $location -or $location -notmatch "/tag/((?:desktop-v|v)(.+))$") {
      throw "Could not resolve the latest version. Set EAR_VERSION, or see $ReleasesUrl"
    }
    $Tag = $Matches[1]
    $Version = $Matches[2]
  }

  $Asset = "Ear-$Version-windows-x86_64.zip"
  $BaseUrl = "$ReleasesUrl/download/$Tag"
  $TempDir = Join-Path $env:TEMP ("ear-install-" + [guid]::NewGuid().ToString("N"))
  New-Item -ItemType Directory -Force -Path $TempDir | Out-Null

  try {
    $ZipPath = Join-Path $TempDir $Asset
    Write-Host "==> Downloading $BaseUrl/$Asset..."
    Invoke-WebRequest -Uri "$BaseUrl/$Asset" -OutFile $ZipPath

    $SumsPath = Join-Path $TempDir "checksums.txt"
    try {
      Invoke-WebRequest -Uri "$BaseUrl/checksums.txt" -OutFile $SumsPath
    } catch {
      throw "Failed to download checksums.txt from $BaseUrl. Aborting install."
    }
    $Expected = $null
    foreach ($line in Get-Content $SumsPath) {
      $parts = $line.Trim() -split "\s+", 2
      if ($parts.Count -eq 2 -and $parts[1].TrimStart("*") -eq $Asset) {
        $Expected = $parts[0].ToLower()
      }
    }
    if (-not $Expected) { throw "No checksum entry for $Asset. Aborting install." }
    $Actual = (Get-FileHash -Algorithm SHA256 $ZipPath).Hash.ToLower()
    if ($Expected -ne $Actual) {
      throw "SHA256 checksum mismatch (expected $Expected, got $Actual). Aborting install."
    }
    Write-Host "==> Verified SHA256 checksum."

    Assert-NotRunning
    $Stage = Join-Path $TempDir "stage"
    Expand-Archive -Path $ZipPath -DestinationPath $Stage -Force
    # Releases up to v0.0.77 ship only Ear.exe (the CLI itself); newer bundles separate the CLI into a subdirectory.
    if (-not (Test-Path -LiteralPath (Join-Path $Stage "Ear.exe"))) {
      throw "Unexpected package layout: Ear.exe not found. Aborting install."
    }
    if (Test-Path $InstallDir) { Remove-Item -Recurse -Force $InstallDir }
    New-Item -ItemType Directory -Force -Path (Split-Path $InstallDir) | Out-Null
    Move-Item -Path $Stage -Destination $InstallDir
  } finally {
    Remove-Item -Recurse -Force $TempDir -ErrorAction SilentlyContinue
  }

  $Exe = Join-Path $InstallDir "Ear.exe"
  # Bundled CLI in nsh\assets\@ear\ (current) or bin\ (v0.0.80–v0.0.83); fallback to root Ear.exe on older releases.
  $CliExe = @(
    (Join-Path $AssetBinDir "ear.exe"),
    (Join-Path $BinDir "ear.exe"),
    $Exe
  ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
  $link = (New-Object -ComObject WScript.Shell).CreateShortcut($Shortcut)
  $link.TargetPath = $Exe
  $link.WorkingDirectory = $InstallDir
  $link.Save()

  & $CliExe install-cli
  if ($LASTEXITCODE -ne 0) { throw "ear install-cli failed (exit code $LASTEXITCODE)." }

  Write-Host "==> Installed Ear $Version to $InstallDir."
  Write-Host "==> Open a new terminal to use the 'ear' command."
}

Install-Ear
