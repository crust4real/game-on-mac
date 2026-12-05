# Installs Game on Mac on Windows. Run this in PowerShell:
#
#   irm https://crust4real.github.io/game-on-mac/install.ps1 | iex
#
# It picks the build for your chip (x64 or ARM64), downloads it from the official GitHub release,
# checks it against the published SHA-256 checksum, installs it for your user only (no admin needed)
# into %LOCALAPPDATA%\Programs\Game on Mac, adds Start menu and desktop shortcuts and an entry in
# Settings > Apps, then opens it. Run it again to update.
#
# Testing switches (environment variables):
#   GAMEONMAC_SITE         portal URL that has downloads.json
#   GAMEONMAC_RELEASE      base URL of the release downloads (the version folder is added to it)
#   GAMEONMAC_INSTALL_DIR  install somewhere else
#   GAMEONMAC_TEST=1       no Start menu, desktop or Settings entries; shortcuts go into the install folder
#   GAMEONMAC_NO_LAUNCH=1  don't open the app at the end

& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'   # Windows PowerShell downloads are much slower with the progress bar
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch { }

    $site = if ($env:GAMEONMAC_SITE) { $env:GAMEONMAC_SITE.TrimEnd('/') } else { 'https://crust4real.github.io/game-on-mac' }
    $release = if ($env:GAMEONMAC_RELEASE) { $env:GAMEONMAC_RELEASE.TrimEnd('/') } else { 'https://github.com/crust4real/game-on-mac/releases/download' }
    $test = $env:GAMEONMAC_TEST -eq '1'
    $appName = 'Game on Mac'
    $exeName = 'Game on Mac.exe'

    function Fail($message) { throw "Game on Mac wasn't installed: $message" }

    # 1. Which chip? Read the real one: PowerShell itself may be running under x64 emulation on an ARM PC.
    $arch = $null
    try {
        $arch = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment').PROCESSOR_ARCHITECTURE
    } catch { }
    if (-not $arch) { $arch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE } }
    switch ($arch) {
        'ARM64' { $file = 'GameOnMac-windows-arm64.zip'; $chip = 'an ARM processor' }
        'AMD64' { $file = 'GameOnMac-windows-x64.zip';   $chip = 'an Intel or AMD (x64) processor' }
        default { Fail "this PC has a $arch processor. Game on Mac needs 64-bit Windows 10 or 11." }
    }
    Write-Host "Game on Mac installer: this PC has $chip."

    # 2. Version and checksum.
    try {
        $info = Invoke-RestMethod -UseBasicParsing -Uri "$site/downloads.json" -Headers @{ 'Cache-Control' = 'no-cache' }
    } catch {
        Fail "couldn't reach $site ($($_.Exception.Message))"
    }
    $version = [string]$info.version
    $expected = if ($info.sha256) { [string]$info.sha256.$file } else { '' }
    if ($version -notmatch '^[0-9][0-9A-Za-z.\-]*$') { Fail 'the download list has no valid version.' }
    if ($expected -notmatch '^[0-9a-fA-F]{64}$') { Fail "the download list has no checksum for $file." }

    # 3. Download and check it.
    $work = Join-Path ([IO.Path]::GetTempPath()) ("GameOnMac-" + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
        $zip = Join-Path $work $file
        $url = "$release/v$version/$file"
        Write-Host "Downloading $appName $version ($file)..."
        try {
            Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip
        } catch {
            Fail "the download failed ($($_.Exception.Message))"
        }
        $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash
        if ($actual -ne $expected.ToUpperInvariant()) {
            Fail "the download doesn't match the official checksum, so it was thrown away. Try again later."
        }
        Write-Host 'Checksum OK.'

        $unpacked = Join-Path $work 'unpacked'
        Expand-Archive -LiteralPath $zip -DestinationPath $unpacked
        $newExe = Join-Path $unpacked $exeName
        if (-not (Test-Path -LiteralPath $newExe)) { Fail "the download has no $exeName in it." }

        # 4. Install for this user.
        $dir = if ($env:GAMEONMAC_INSTALL_DIR) { $env:GAMEONMAC_INSTALL_DIR } else { Join-Path $env:LOCALAPPDATA "Programs\$appName" }
        $exe = Join-Path $dir $exeName
        New-Item -ItemType Directory -Force -Path $dir | Out-Null

        # Close the installed copy if it's open, so it can be replaced.
        $running = @(Get-Process -Name $appName -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })
        if ($running.Count -gt 0) {
            Write-Host "Closing the open $appName to update it..."
            $running | ForEach-Object { $_.CloseMainWindow() | Out-Null }
            $running | ForEach-Object { if (-not $_.WaitForExit(5000)) { $_.Kill() } }
        }
        Copy-Item -LiteralPath $newExe -Destination $exe -Force
        Unblock-File -LiteralPath $exe   # the file was checked against the official checksum above

        # Uninstaller (also used by Settings > Apps).
        $uninstall = Join-Path $dir 'uninstall.ps1'
        $startLink = if ($test) { Join-Path $dir "$appName (Start menu).lnk" } else { Join-Path ([Environment]::GetFolderPath('Programs')) "$appName.lnk" }
        $deskLink = if ($test) { Join-Path $dir "$appName (Desktop).lnk" } else { Join-Path ([Environment]::GetFolderPath('Desktop')) "$appName.lnk" }
        $regKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\GameOnMac'
        $q = { param($s) "'" + ($s -replace "'", "''") + "'" }
        @(
            '# Removes Game on Mac. Your games and library stay in %LOCALAPPDATA%\Game on Mac; delete that folder to remove them too.'
            '$ErrorActionPreference = ''Continue'''
            "`$dir = $(& $q $dir)"
            "`$exe = $(& $q $exe)"
            'Get-Process -Name ''Game on Mac'' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe } | ForEach-Object { $_.Kill(); $_.WaitForExit(5000) | Out-Null }'
            "Remove-Item -LiteralPath $(& $q $startLink), $(& $q $deskLink) -Force -ErrorAction SilentlyContinue"
            $(if (-not $test) { "Remove-Item -LiteralPath $(& $q $regKey) -Recurse -Force -ErrorAction SilentlyContinue" })
            'Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue'
            'Remove-Item -LiteralPath (Join-Path $dir ''uninstall.ps1'') -Force -ErrorAction SilentlyContinue'
            'if (-not (Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) { Remove-Item -LiteralPath $dir -Force -ErrorAction SilentlyContinue }'
            'Write-Host ''Game on Mac was removed. Your games are still in %LOCALAPPDATA%\Game on Mac.'''
        ) | Where-Object { $_ } | Set-Content -LiteralPath $uninstall -Encoding UTF8

        # Shortcuts.
        $shell = New-Object -ComObject WScript.Shell
        foreach ($link in @($startLink, $deskLink)) {
            $s = $shell.CreateShortcut($link)
            $s.TargetPath = $exe
            $s.WorkingDirectory = $dir
            $s.IconLocation = "$exe,0"
            $s.Description = 'Get games built for your chip, optimized, then press Play.'
            $s.Save()
        }

        # Settings > Apps entry, so it can be uninstalled like any other app.
        if (-not $test) {
            New-Item -Path $regKey -Force | Out-Null
            $props = @{
                DisplayName     = $appName
                DisplayVersion  = $version
                Publisher       = $appName
                DisplayIcon     = "$exe,0"
                InstallLocation = $dir
                URLInfoAbout    = "$site/"
                InstallDate     = (Get-Date -Format 'yyyyMMdd')
                UninstallString = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$uninstall`""
            }
            foreach ($k in $props.Keys) { New-ItemProperty -Path $regKey -Name $k -Value $props[$k] -PropertyType String -Force | Out-Null }
            New-ItemProperty -Path $regKey -Name EstimatedSize -Value ([int]((Get-Item -LiteralPath $exe).Length / 1KB)) -PropertyType DWord -Force | Out-Null
            New-ItemProperty -Path $regKey -Name NoModify -Value 1 -PropertyType DWord -Force | Out-Null
            New-ItemProperty -Path $regKey -Name NoRepair -Value 1 -PropertyType DWord -Force | Out-Null
        }

        Write-Host "Installed $appName $version to $dir"
        if ($test) { Write-Host 'Test mode: no Start menu, desktop or Settings entries were made.' }
        else { Write-Host "Open it any time from the Start menu or the desktop. To remove it: Settings > Apps > Installed apps > $appName > Uninstall." }

        if ($env:GAMEONMAC_NO_LAUNCH -ne '1') {
            Write-Host "Opening $appName..."
            Start-Process -FilePath $exe -WorkingDirectory $dir
        }
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}
