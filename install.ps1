<#
.SYNOPSIS
    Builds and installs the "Sign-in Screen: Tab Through Users" mod into Windhawk
    without going through the Windhawk editor.

.DESCRIPTION
    Run from an elevated PowerShell. The script:
      1. adds LogonUI.exe to Windhawk's process inclusion list
         (LogonUI.exe is a critical system process, excluded by default);
      2. compiles logonui-user-list-tab.wh.cpp with Windhawk's bundled clang,
         the same way the Windhawk editor does;
      3. registers it as the local mod "local@logonui-user-list-tab";
      4. restarts the Windhawk service.
    Running it again rebuilds and updates the mod.

.PARAMETER Uninstall
    Removes the mod. LogonUI.exe is left in the process inclusion list.
#>
param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'

$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script from an elevated PowerShell (Run as administrator).'
}

$modId   = 'local@logonui-user-list-tab'
$src     = Join-Path $PSScriptRoot 'logonui-user-list-tab.wh.cpp'
$regRoot = 'HKLM:\SOFTWARE\Windhawk'
$modKey  = "$regRoot\Engine\Mods\$modId"

# Windhawk install location and paths from its windhawk.ini
$whRoot = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Windhawk' -ErrorAction SilentlyContinue).InstallLocation
if (-not $whRoot) { $whRoot = Join-Path $env:ProgramFiles 'Windhawk' }
$ini = Join-Path $whRoot 'windhawk.ini'
if (-not (Test-Path $ini)) { throw "Windhawk not found at $whRoot. Install it from https://windhawk.net first." }
$cfg = @{}
foreach ($line in Get-Content $ini) {
    if ($line -match '^\s*([^=;\[]+?)\s*=\s*(.*)$') { $cfg[$Matches[1]] = $Matches[2] }
}
$compiler = Join-Path $whRoot $cfg['CompilerPath']
$engine   = Join-Path $whRoot $cfg['EnginePath']
$data     = [Environment]::ExpandEnvironmentVariables($cfg['AppDataPath'])
$modsDir  = Join-Path $data 'Engine\Mods\64'

function Restart-Windhawk {
    Stop-Service Windhawk -ErrorAction SilentlyContinue
    (Get-Service Windhawk).WaitForStatus('Stopped', [TimeSpan]::FromSeconds(30))
    Start-Sleep -Seconds 2
    # The service occasionally fails to start right after stopping; retry.
    for ($i = 0; $i -lt 5; $i++) {
        try { Start-Service Windhawk -ErrorAction Stop; break }
        catch { Start-Sleep -Seconds 2 }
    }
    Write-Host "Windhawk service: $((Get-Service Windhawk).Status)"
}

if ($Uninstall) {
    $old = (Get-ItemProperty $modKey -ErrorAction SilentlyContinue).LibraryFileName
    Remove-Item $modKey -Recurse -ErrorAction SilentlyContinue
    if ($old) { Remove-Item (Join-Path $modsDir $old) -ErrorAction SilentlyContinue }
    Remove-Item (Join-Path $data "ModsSource\$modId.wh.cpp") -ErrorAction SilentlyContinue
    Restart-Windhawk
    Write-Host 'Mod removed.'
    return
}

$version = (Select-String -Path $src -Pattern '^//\s+@version\s+(\S+)').Matches[0].Groups[1].Value

# 1. Add LogonUI.exe to the process inclusion list (a "|"-separated list)
$settingsKey = "$regRoot\Engine\Settings"
$include = @(((Get-ItemProperty $settingsKey -ErrorAction SilentlyContinue).Include -split '\|') | Where-Object { $_ })
if ($include -notcontains 'LogonUI.exe') {
    $include += 'LogonUI.exe'
    Set-ItemProperty $settingsKey -Name Include -Value ($include -join '|') -Type String
}
Write-Host "Process inclusion list: $($include -join ', ')"

# 2. Compiler runtime next to the mods, as the Windhawk editor places it
New-Item -ItemType Directory -Force $modsDir | Out-Null
$libs = @(@('libc++.dll', 'libc++.whl'), @('libunwind.dll', 'libunwind.whl'), @('windhawk-mod-shim.dll', 'windhawk-mod-shim.dll'))
foreach ($l in $libs) {
    $to = Join-Path $modsDir $l[1]
    if (-not (Test-Path $to)) { Copy-Item (Join-Path $compiler "x86_64-w64-mingw32\bin\$($l[0])") $to }
}

# 3. Build with the same flags the Windhawk editor uses
$dllName = "${modId}_${version}_$(Get-Random -Minimum 100000 -Maximum 999999).dll"
$clangArgs = @('-std=c++23', '-O2', '-shared', '-DUNICODE', '-D_UNICODE',
    '-DWINVER=0x0A00', '-D_WIN32_WINNT=0x0A00', '-D_WIN32_IE=0x0A00', '-DNTDDI_VERSION=0x0A000008',
    '-D__USE_MINGW_ANSI_STDIO=0', '-DWH_MOD',
    "-DWH_MOD_ID=L\`"$modId\`"", "-DWH_MOD_VERSION=L\`"$version\`"",
    (Join-Path $engine '64\windhawk.lib'),
    '-x', 'c++', $src, '-include', 'windhawk_api.h', '-target', 'x86_64-w64-mingw32',
    '-Wl,--export-all-symbols', '-o', (Join-Path $modsDir $dllName),
    '-lole32', '-loleaut32', '-lruntimeobject')
Push-Location $compiler
try { & (Join-Path $compiler 'bin\clang++.exe') @clangArgs } finally { Pop-Location }
if ($LASTEXITCODE -ne 0) { throw "Compilation failed (clang exit code $LASTEXITCODE)" }
Write-Host "Built $dllName"

# 4. Register the mod (same registry layout the Windhawk editor writes)
$old = (Get-ItemProperty $modKey -ErrorAction SilentlyContinue).LibraryFileName
New-Item -Force $modKey | Out-Null
Set-ItemProperty $modKey -Name LibraryFileName -Value $dllName -Type String
Set-ItemProperty $modKey -Name Disabled        -Value 0 -Type DWord
Set-ItemProperty $modKey -Name LoggingEnabled  -Value 0 -Type DWord
Set-ItemProperty $modKey -Name Include         -Value 'LogonUI.exe' -Type String
Set-ItemProperty $modKey -Name Exclude         -Value '' -Type String
Set-ItemProperty $modKey -Name Architecture    -Value 'x86-64' -Type String
Set-ItemProperty $modKey -Name Version         -Value $version -Type String
if ($old -and $old -ne $dllName) { Remove-Item (Join-Path $modsDir $old) -ErrorAction SilentlyContinue }

# 5. Source copy, so the mod shows up and can be edited in the Windhawk UI
$srcDir = Join-Path $data 'ModsSource'
New-Item -ItemType Directory -Force $srcDir | Out-Null
Copy-Item $src (Join-Path $srcDir "$modId.wh.cpp") -Force

# 6. Restart the service so the inclusion list takes effect
Restart-Windhawk
Write-Host "Installed $modId $version. Lock the screen (Win+L) and press Tab to try it."
