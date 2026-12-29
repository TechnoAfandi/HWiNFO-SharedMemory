<#
.SYNOPSIS
  Keeps HWiNFO64's "Shared Memory Support" option on, and HWiNFO64 up to date.
.EXAMPLE
  .\HWiNFO-SharedMemory.ps1                   Renew shared memory once, now
  .\HWiNFO-SharedMemory.ps1 -Install          Turn on auto-renew (-Hours 1..11, default 6)
  .\HWiNFO-SharedMemory.ps1 -StopRenew        Turn off auto-renew
  .\HWiNFO-SharedMemory.ps1 -Update           Update HWiNFO now, if there is a new version
  .\HWiNFO-SharedMemory.ps1 -Update -Reinstall   Install the latest version even if it is current
  .\HWiNFO-SharedMemory.ps1 -AutoUpdate On    Check for HWiNFO updates daily (or Off)
  .\HWiNFO-SharedMemory.ps1 -Uninstall        Remove both tasks, the start-up entry and installed files
  .\HWiNFO-SharedMemory.ps1 -Status           Show shared memory, task and log state
#>
[CmdletBinding(DefaultParameterSetName = 'Renew')]
param(
    [Parameter(ParameterSetName = 'Install')][switch]$Install,
    [Parameter(ParameterSetName = 'Install')][ValidateRange(1, 11)][int]$Hours = 6,
    [Parameter(ParameterSetName = 'StopRenew')][switch]$StopRenew,
    [Parameter(ParameterSetName = 'Update')][switch]$Update,
    [Parameter(ParameterSetName = 'Update')][switch]$Reinstall,
    [Parameter(ParameterSetName = 'AutoUpdate')][ValidateSet('On', 'Off')][string]$AutoUpdate,
    [Parameter(ParameterSetName = 'Uninstall')][switch]$Uninstall,
    [Parameter(ParameterSetName = 'Status')][switch]$Status
)
$ErrorActionPreference = 'Stop'

# This script runs as administrator from Task Scheduler. Do not trust anything a normal (non-admin) program
# of the same user can change: the module search path, TEMP and the ProgramFiles variable.
$env:PSModulePath = "$PSHOME\Modules"
# .NET loader variables would load a DLL into programs started from here (winget, HWiNFO)
Get-ChildItem env: | Where-Object Name -match '^(COR|COMPLUS_|DOTNET_|APPDOMAIN_MANAGER|DEVPATH$)' |
    ForEach-Object { Remove-Item "env:$($_.Name)" }

# Arguments for cmd.exe that start Windows PowerShell with a clean .NET environment. A normal program of this
# user can set variables that make the .NET runtime load its own DLL into the elevated PowerShell, before the
# first line of a script runs, so cmd clears the known ones, and refuses to start PowerShell at all if any
# variable with a loader prefix is still set (fail closed: the list doesn't have to be complete). Only the
# built-in SET is used: no nested cmd (which would run AutoRun commands and follow ComSpec) and no percent
# signs. /d skips AutoRun, /e:on /v:off fix the parser state the registry could change.
$LoaderVars = 'COR_ENABLE_PROFILING', 'COR_PROFILER', 'COR_PROFILER_PATH', 'COR_PROFILER_PATH_32', 'COR_PROFILER_PATH_64',
    'COR_PROFILER_PATH_ARM64', 'CORECLR_PROFILER_PATH_ARM64', 'CORECLR_ENABLE_PROFILING', 'CORECLR_PROFILER', 'CORECLR_PROFILER_PATH', 'CORECLR_PROFILER_PATH_32',
    'CORECLR_PROFILER_PATH_64', 'COMPLUS_ProfAPI_ProfilerCompatibilitySetting', 'COMPLUS_Version',
    'COMPLUS_DefaultVersion', 'COMPLUS_InstallRoot', 'COMPLUS_AltJit', 'COMPLUS_AltJitName', 'COMPLUS_AltJitNgen',
    'COMPLUS_JitName', 'COMPLUS_NGenAssemblyUsageLog', 'COMPLUS_OnlyUseLatestCLR',
    'COMPLUS_ApplicationMigrationRuntimeActivationConfigPath', 'COMPLUS_ETWEnabled', 'DOTNET_JitName', 'DOTNET_AltJitName', 'DOTNET_STARTUP_HOOKS', 'DOTNET_ADDITIONAL_DEPS',
    'DOTNET_SHARED_STORE', 'APPDOMAIN_MANAGER_ASM', 'APPDOMAIN_MANAGER_TYPE', 'DEVPATH'
function Get-CleanLaunch([string]$PsArgs) {
    if ($PsArgs.Contains('%')) { throw 'This tool cannot run from a folder whose path contains a % sign.' }
    $sys = [Environment]::SystemDirectory
    $wipe = (@("set `"ComSpec=$sys\cmd.exe`"") + ($LoaderVars | ForEach-Object { "set `"$_=`"" })) -join '&'
    # SET with a prefix succeeds only if such a variable exists, then cmd exits with 1 before PowerShell runs
    $check = ('COR_', 'CORECLR_', 'COMPLUS_', 'DOTNET_', 'APPDOMAIN_MANAGER', 'DEVPATH' |
        ForEach-Object { "(set $_ >nul 2>nul&&exit 1)" }) -join '&'
    "/d /e:on /v:off /s /c `"$wipe&$check&`"$sys\WindowsPowerShell\v1.0\powershell.exe`" $PsArgs`""
}
$ProgramFilesDir  = [Environment]::GetFolderPath('ProgramFiles')

$TaskName   = 'HWiNFO Shared Memory Renew'
$UpdateTaskName = 'HWiNFO Auto Update'
$PackageId  = 'REALiX.HWiNFO'
$HwExe      = Join-Path $ProgramFilesDir 'HWiNFO64\HWiNFO64.EXE'
$InstallDir = Join-Path $ProgramFilesDir 'HWiNFO-SharedMemory'
$LogFile    = Join-Path $InstallDir 'renew.log'

# HWiNFO control IDs (checked against v8.70)
$ID_OK = 1; $ID_CANCEL = 2
$ID_CONFIG        = 1436   # Sensors window  -> settings button
$ID_MAIN_SETTINGS = 2182   # Sensor Settings -> "Main Settings"
$ID_SHARED_MEMORY = 1162   # Main Settings   -> "Shared Memory Support"

function Write-Log([string]$Text) {
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Text
    Write-Host $line
    if (Test-Path $InstallDir) {
        try {
            $old = @(Get-Content $LogFile -Tail 499 -ErrorAction SilentlyContinue)
            Set-Content $LogFile ($old + $line) -Encoding UTF8
        } catch { }   # not elevated: console output only
    }
}

function Test-SharedMemory {
    # HWiNFO writes the signature "HWiS" while the interface is active.
    try {
        $map = [IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting('Global\HWiNFO_SENS_SM2', 'Read')
        try {
            $view = $map.CreateViewAccessor(0, 4, 'Read')
            try { return $view.ReadUInt32(0) -eq 0x53695748 } finally { $view.Dispose() }
        } finally { $map.Dispose() }
    } catch { return $false }
}

function Wait-For([scriptblock]$Condition, [int]$Seconds, [string]$What) {
    $end = (Get-Date).AddSeconds($Seconds)
    do {
        $result = & $Condition
        if ($result) { return $result }
        Start-Sleep -Milliseconds 250
    } while ((Get-Date) -lt $end)
    throw "Timed out waiting for $What."
}

function Initialize-Native {
    if ('HwUi' -as [type]) { return }
    # Add-Type compiles in TEMP. Use a folder only administrators can write to, not the user's TEMP.
    $tmp = Join-Path $InstallDir 'tmp'
    New-Item -ItemType Directory -Force $tmp | Out-Null
    $env:TEMP = $tmp; $env:TMP = $tmp
    Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class HwUi {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr h, EnumProc p, IntPtr l);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
    [DllImport("user32.dll")] static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll", SetLastError = true)]
    static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint ms, out IntPtr r);

    // Finds a control by ID, but only in a window that also contains markerId.
    public static IntPtr Find(uint pid, int markerId, int id) {
        IntPtr found = IntPtr.Zero;
        EnumWindows((top, l) => {
            uint p; GetWindowThreadProcessId(top, out p);
            if (p != pid) return true;
            IntPtr marker = IntPtr.Zero, target = IntPtr.Zero;
            EnumChildWindows(top, (c, l2) => {
                int cid = GetDlgCtrlID(c);
                if (cid == markerId) marker = c;
                if (cid == id && target == IntPtr.Zero) target = c;
                return true;
            }, IntPtr.Zero);
            if (marker != IntPtr.Zero && target != IntPtr.Zero) { found = target; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }
    // Sends the notification a real button click would send to the dialog.
    public static void Click(IntPtr h) {
        if (!PostMessage(GetParent(h), 0x111, (IntPtr)GetDlgCtrlID(h), h))
            throw new Exception("HWiNFO rejected the click (administrator rights needed?).");
    }
    // Sends the standard MFC exit command to HWiNFO's main window ("Afx:..." class).
    public static void Exit(uint pid) {
        EnumWindows((top, l) => {
            uint p; GetWindowThreadProcessId(top, out p);
            var name = new System.Text.StringBuilder(256);
            GetClassName(top, name, 256);
            if (p == pid && name.ToString().StartsWith("Afx:")) PostMessage(top, 0x111, (IntPtr)0xE141, IntPtr.Zero);
            return true;
        }, IntPtr.Zero);
    }
    static IntPtr Send(IntPtr h, uint m, IntPtr w) {
        IntPtr r;
        if (SendMessageTimeout(h, m, w, IntPtr.Zero, 2, 5000, out r) == IntPtr.Zero)
            throw new Exception("HWiNFO is not responding.");
        return r;
    }
    public static bool IsChecked(IntPtr h) { return Send(h, 0xF0, IntPtr.Zero) == (IntPtr)1; }
    public static void SetChecked(IntPtr h, bool on) {
        Send(h, 0xF1, on ? (IntPtr)1 : IntPtr.Zero);
        Click(h);
    }
}
'@
}

function Find-Control([int]$Marker, [int]$Id = $Marker) {
    $h = [HwUi]::Find($script:HwPid, $Marker, $Id)
    if ($h -ne [IntPtr]::Zero) { $h }
}

function Set-SharedMemoryOption([bool]$On) {
    [HwUi]::Click((Wait-For { Find-Control $ID_MAIN_SETTINGS } 10 'the Sensor Settings window'))
    $box = Wait-For { Find-Control $ID_SHARED_MEMORY } 10 'the Main Settings window'
    try {
        [HwUi]::SetChecked($box, $On)
        Start-Sleep -Milliseconds 300
        if ([HwUi]::IsChecked($box) -ne $On) { throw 'The Shared Memory checkbox did not change.' }
        [HwUi]::Click((Find-Control $ID_SHARED_MEMORY $ID_OK))
        [void](Wait-For { -not (Find-Control $ID_SHARED_MEMORY) } 15 'Main Settings to close')
    } catch {
        $cancel = Find-Control $ID_SHARED_MEMORY $ID_CANCEL
        if ($cancel) { [HwUi]::Click($cancel) }
        throw
    }
}

function Close-SensorSettings {
    # HWiNFO can ignore Cancel just after Main Settings closes, so repeat until it is gone.
    foreach ($try in 1..10) {
        $cancel = Find-Control $ID_MAIN_SETTINGS $ID_CANCEL
        if (-not $cancel) { return }
        [HwUi]::Click($cancel)
        Start-Sleep -Milliseconds 500
    }
}

function Stop-HWiNFO($Process) {
    [HwUi]::Exit([uint32]$Process.Id)
    if (-not $Process.WaitForExit(15000)) { throw 'HWiNFO did not close. Close it yourself and try again.' }
}

function Test-HWiNFOSigned {
    $sign = Get-AuthenticodeSignature $HwExe
    $sign.Status -eq 'Valid' -and $sign.SignerCertificate.Subject -like '*REALiX*'
}

# Always the installed copy in Program Files, never a path reported by a running process.
function Start-HWiNFO {
    if (-not (Test-HWiNFOSigned)) { throw 'HWiNFO64.EXE is not signed by REALiX, so it was not started.' }
    # Prefer HWiNFO's own Auto Start task, so it runs exactly as it does at sign-in.
    if (Get-ScheduledTask -TaskName 'HWiNFO' -ErrorAction SilentlyContinue) { Start-ScheduledTask -TaskName 'HWiNFO' }
    else { Start-Process $HwExe -WorkingDirectory (Split-Path $HwExe) }
}

# Only the HWiNFO64 installed in Program Files counts. Another program with the same name is ignored.
function Get-HWiNFO {
    Get-Process HWiNFO64 -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -and [IO.Path]::GetFullPath($_.Path) -ieq $HwExe } |
        Select-Object -First 1
}

function Invoke-Renew {
    Initialize-Native
    if (-not (Get-HWiNFO)) { Write-Log 'SKIPPED: HWiNFO64 is not running.'; return }
    # Look the process up on every try: HWiNFO can replace its process while starting.
    $config = Wait-For {
        $p = Get-HWiNFO
        if ($p) { $script:HwPid = [uint32]$p.Id; Find-Control $ID_CONFIG }
    } 120 'the HWiNFO Sensors window'
    $proc = Get-Process -Id $script:HwPid
    if (Find-Control $ID_SHARED_MEMORY) { throw 'The HWiNFO Main Settings window is already open. Close it first.' }

    $openedSettings = $false
    if (-not (Find-Control $ID_MAIN_SETTINGS)) {
        [HwUi]::Click($config)
        $openedSettings = $true
    }
    try {
        # Switch off first so a running 12-hour period is replaced by a new one.
        if (Test-SharedMemory) {
            Set-SharedMemoryOption $false
            # Not fatal: another program may keep the old memory open. Always switch back on.
            try { [void](Wait-For { -not (Test-SharedMemory) } 10 'shared memory to stop') } catch { }
        }
        Set-SharedMemoryOption $true
        try { $active = Wait-For { Test-SharedMemory } 10 'shared memory to start' } catch { $active = $false }
    } finally {
        if ($openedSettings) {
            Close-SensorSettings
        }
    }
    if ($active) { Write-Log 'OK: shared memory renewed.'; return }

    # HWiNFO only starts sharing live if the option was on when it launched.
    Stop-HWiNFO $proc
    Start-HWiNFO
    [void](Wait-For { Test-SharedMemory } 60 'shared memory to start after restarting HWiNFO')
    Write-Log 'OK: shared memory enabled (HWiNFO was restarted).'
}

function Get-HWiNFOVersion { (Get-Item $HwExe).VersionInfo.FileVersion }

function Invoke-Update {
    if (-not (Test-Path $HwExe)) { throw "HWiNFO64 is not installed in $(Split-Path $HwExe)." }
    # The real path, because the "winget" alias is in a folder any program can write to.
    $package = Get-AppxPackage Microsoft.DesktopAppInstaller | Select-Object -First 1
    if (-not $package) { throw 'winget (App Installer) is not available.' }
    $winget = Join-Path $package.InstallLocation 'winget.exe'
    $common = '--id', $PackageId, '--exact', '--source', 'winget', '--accept-source-agreements', '--disable-interactivity'

    $before = Get-HWiNFOVersion
    if (-not $Reinstall) {
        $found = & $winget list @common --upgrade-available | Out-String
        $code = $LASTEXITCODE
        if ($found -notmatch [regex]::Escape($PackageId)) {
            # 0x8A150014 = nothing matched, so no update
            if ($code -ne 0 -and $code -ne -1978335212) { throw ('The update check failed (winget 0x{0:X8}).' -f $code) }
            Write-Log "OK: HWiNFO is up to date ($before)."
            return
        }
    }

    Initialize-Native
    $wasActive = Test-SharedMemory
    $proc = Get-HWiNFO
    $ini = Join-Path (Split-Path $HwExe) 'HWiNFO64.INI'
    $iniBackup = Join-Path $InstallDir 'HWiNFO64.INI.bak'
    if ($proc) { Stop-HWiNFO $proc }
    try {
        if (Test-Path $ini) { Copy-Item $ini $iniBackup -Force }
        Write-Log "Installing HWiNFO (current version $before)..."
        & $winget install @common --silent --force --accept-package-agreements | Out-Null
        if ($LASTEXITCODE -ne 0) { throw ('The HWiNFO installation failed (winget 0x{0:X8}).' -f $LASTEXITCODE) }
    } finally {
        if (-not (Test-Path $ini) -and (Test-Path $iniBackup)) { Copy-Item $iniBackup $ini }
        $trusted = Test-HWiNFOSigned
        if ($proc -and $trusted -and -not (Get-HWiNFO)) { Start-HWiNFO }
    }
    if (-not $trusted) { throw 'HWiNFO64.EXE is not signed by REALiX, so it was not started.' }
    Write-Log "OK: HWiNFO installed ($before -> $(Get-HWiNFOVersion))."
    if ($proc -and $wasActive) { Invoke-Renew }
}

function Invoke-Exclusive([scriptblock]$Action) {
    # A renewal and an update must not drive HWiNFO at the same time.
    $mutex = New-Object Threading.Mutex($false, 'Global\HWiNFO-SharedMemory-Script')
    try {
        try { $owned = $mutex.WaitOne(300000) } catch [Threading.AbandonedMutexException] { $owned = $true }
        if (-not $owned) { throw 'Another renewal or update is still running.' }
        try { & $Action } finally { $mutex.ReleaseMutex() }
    } finally { $mutex.Dispose() }
}

function Register-ToolTask([string]$Name, [string]$Arguments, $Triggers, [int]$Minutes, [string]$Description) {
    # The tasks run a copy in Program Files, which other programs can't edit without admin rights.
    $target = Join-Path $InstallDir 'HWiNFO-SharedMemory.ps1'
    if ($PSCommandPath -ne $target) { Copy-Item $PSCommandPath $target -Force }
    # conhost --headless keeps a console window from flashing up; cmd clears the .NET loader variables.
    $sys = [Environment]::SystemDirectory
    $launch = Get-CleanLaunch "-NoProfile -ExecutionPolicy Bypass -File `"$target`" $Arguments".TrimEnd()
    $action = New-ScheduledTaskAction -Execute "$sys\conhost.exe" -Argument "--headless `"$sys\cmd.exe`" $launch"
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes $Minutes)
    $principal = New-ScheduledTaskPrincipal -UserId $UserName -LogonType Interactive -RunLevel Highest
    Register-ScheduledTask -TaskName $Name -Action $action -Trigger $Triggers -Settings $settings `
        -Principal $principal -Description $Description -Force | Out-Null
}

function Remove-ToolTask([string]$Name) {
    if (Get-ScheduledTask -TaskName $Name -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $Name -Confirm:$false
    }
}

function Install-Renew {
    $logon = New-ScheduledTaskTrigger -AtLogOn -User $UserName
    $logon.Delay = 'PT1M'
    $repeat = New-ScheduledTaskTrigger -Once -At (Get-Date).AddHours($Hours) -RepetitionInterval (New-TimeSpan -Hours $Hours)
    Register-ToolTask $TaskName '' @($logon, $repeat) 10 "Renews HWiNFO64 Shared Memory Support every $Hours hours."
    Write-Log "Auto-renew on: every $Hours hours and 1 minute after sign-in."
    Start-ScheduledTask -TaskName $TaskName
}

function Set-AutoUpdate([bool]$On) {
    if ($On) {
        Register-ToolTask $UpdateTaskName '-Update' (New-ScheduledTaskTrigger -Daily -At '12:00') 30 'Checks for HWiNFO updates daily and installs them.'
        Write-Log 'Auto-update on: checks daily at 12:00.'
        Start-ScheduledTask -TaskName $UpdateTaskName
    } else {
        Remove-ToolTask $UpdateTaskName
        Write-Log 'Auto-update off.'
    }
}

function Uninstall-Tool {
    Remove-ToolTask $TaskName
    Remove-ToolTask $UpdateTaskName
    Remove-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'HWiNFO Shared Memory' -ErrorAction SilentlyContinue
    Remove-Item 'HKCU:\Software\HWiNFO-SharedMemory' -ErrorAction SilentlyContinue
    if (Test-Path $InstallDir) { Remove-Item $InstallDir -Recurse -Force }
    Write-Host 'Uninstalled.'
}

function Show-Status {
    'Shared memory : ' + $(if (Test-SharedMemory) { 'ACTIVE' } else { 'OFF' })
    if (Test-Path $HwExe) { "HWiNFO        : $(Get-HWiNFOVersion)" }
    foreach ($item in @('Auto-renew    : ', $TaskName), @('Auto-update   : ', $UpdateTaskName)) {
        $task = Get-ScheduledTask -TaskName $item[1] -ErrorAction SilentlyContinue
        $item[0] + $(if ($task) { "$($task.State), next run $(($task | Get-ScheduledTaskInfo).NextRunTime)" } else { 'off' })
    }
    if (Test-Path $LogFile) { 'Recent log    :'; Get-Content $LogFile -Tail 8 }
}

if ($Status) { Show-Status; exit 0 }
# Everything else needs elevation: HWiNFO itself runs as administrator.
$me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $argList = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    if ($Install)   { $argList += " -Install -Hours $Hours" }
    if ($StopRenew) { $argList += ' -StopRenew' }
    if ($Update)    { $argList += ' -Update' }
    if ($Reinstall) { $argList += ' -Reinstall' }
    if ($AutoUpdate) { $argList += " -AutoUpdate $AutoUpdate" }
    if ($Uninstall) { $argList += ' -Uninstall' }
    $p = Start-Process "$([Environment]::SystemDirectory)\cmd.exe" -Verb RunAs -WindowStyle Hidden -Wait -PassThru -ArgumentList (Get-CleanLaunch $argList)
    if ($p.ExitCode -eq 0) { Write-Host 'Done. Use -Status to check.' } else { Write-Host 'Failed. Use -Status to see the log.' }
    exit $p.ExitCode
}

try {
    $UserName = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    if (-not $Uninstall) { New-Item -ItemType Directory -Force $InstallDir | Out-Null }
    switch ($PSCmdlet.ParameterSetName) {
        'Install'    { Install-Renew }
        'StopRenew'  { Remove-ToolTask $TaskName; Write-Log 'Auto-renew off.' }
        'Update'     { Invoke-Exclusive { Invoke-Update } }
        'AutoUpdate' { Set-AutoUpdate ($AutoUpdate -eq 'On') }
        'Uninstall'  { Uninstall-Tool }
        default      { Invoke-Exclusive { Invoke-Renew } }
    }
    exit 0
} catch {
    Write-Log "FAILED: $($_.Exception.Message)"
    exit 1
}
