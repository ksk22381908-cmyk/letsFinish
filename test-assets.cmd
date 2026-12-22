@echo off
setlocal EnableExtensions DisableDelayedExpansion
title GuMaGoChi - Asset test
set "GUMA_INPUT=%~1"
set "GUMA_HOME=%~dp0"
set "GUMA_LOG=%~dp0asset-test.log"
echo GuMaGoChi asset test > "%GUMA_LOG%"
if errorlevel 1 goto logfallback
goto run
:logfallback
set "GUMA_LOG=%TEMP%\GuMaGoChi-asset-test.log"
echo GuMaGoChi asset test > "%GUMA_LOG%"
:run
echo Select the GuMaGoChi folder if prompted. Please wait...
echo Log: "%GUMA_LOG%"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -STA -Command "$ErrorActionPreference='Stop'; try { $dir=$env:GUMA_INPUT; if (!$dir) { $dir=Join-Path $env:GUMA_HOME '..\GuMaGoChi'; if (!(Test-Path -LiteralPath (Join-Path $dir 'GuMaGoChi.exe'))) { Add-Type -AssemblyName System.Windows.Forms; $pick=New-Object Windows.Forms.FolderBrowserDialog; $pick.Description='Select the folder containing GuMaGoChi.exe and assets'; if ($pick.ShowDialog() -ne 'OK') { throw 'Folder selection cancelled.' }; $dir=$pick.SelectedPath } }; $item=Get-Item -LiteralPath $dir; if (!$item.PSIsContainer) { $dir=$item.DirectoryName }; if (!(Test-Path -LiteralPath (Join-Path $dir 'GuMaGoChi.exe'))) { $dir=Join-Path $dir 'bin' }; Write-Output ('Source: '+$dir); Write-Output ('Policy: '+(Get-ExecutionPolicy)); if ((Get-ExecutionPolicy) -eq 'Restricted') { Get-ExecutionPolicy -List | Out-String | Write-Output; throw 'PowerShell scripts are restricted by policy.' }; foreach ($name in 'GuMaGoChi.exe','assets\higgsfield\defense\enemies') { if (!(Test-Path -LiteralPath (Join-Path $dir $name))) { throw ('Missing '+$name+' - select the extracted game folder, not a ZIP.') } }; $test=Join-Path $env:GUMA_HOME 'scripts\test-gumagochi-assets.ps1'; & $test -SourceRoot $dir; exit 0 } catch { Write-Output $_.Exception.Message; Write-Output $_.InvocationInfo.PositionMessage; Write-Output $_.ScriptStackTrace; exit 1 }" >> "%GUMA_LOG%" 2>&1
set "GUMA_RC=%ERRORLEVEL%"
echo Exit code: %GUMA_RC% >> "%GUMA_LOG%"
type "%GUMA_LOG%"
if not "%GUMA_RC%"=="0" start "" notepad.exe "%GUMA_LOG%"
echo.
echo Press any key to close.
pause >nul
exit /b %GUMA_RC%
