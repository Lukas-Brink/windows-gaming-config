# Portable PBO2 Curve Optimizer startup task installer (no hardcoded user paths).
param(
    [int]$Offset = -25,
    [int]$PPT = 0,
    [int]$TDC = 0,
    [int]$EDC = 0,
    [string]$InstallDir = "$env:ProgramData\PBO2-Tuner"
)

$sourceDir = $PSScriptRoot
$sourceExe = Join-Path $sourceDir "PBO2 tuner.exe"
if (-not (Test-Path $sourceExe)) {
    Write-Host "  [WARN] 'PBO2 tuner.exe' not found in '$sourceDir'." -ForegroundColor DarkYellow
    Write-Host "         Download PBO2 Tuner and extract its files into '$sourceDir' (or '$InstallDir'), then re-run." -ForegroundColor DarkYellow
    return
}

if (-not (Test-Path $InstallDir)) {
    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
}

Get-ChildItem -Path $sourceDir -File | Where-Object { $_.Name -ne 'Install_Startup_Task.ps1' } | ForEach-Object {
    Copy-Item -Path $_.FullName -Destination (Join-Path $InstallDir $_.Name) -Force
}

$exePath = Join-Path $InstallDir "PBO2 tuner.exe"
$cores = (Get-CimInstance Win32_Processor | Select-Object -First 1).NumberOfCores
if (-not $cores -or $cores -lt 1) { $cores = 8 }

$argArray = @($Offset) * $cores
if ($PPT -gt 0 -and $TDC -gt 0 -and $EDC -gt 0) {
    $argArray += @($PPT, $TDC, $EDC, 0)
}
$argList = $argArray -join " "
$taskName = "PBO2_Tuner_CO"

$action = New-ScheduledTaskAction -Execute $exePath -Argument $argList -WorkingDirectory $InstallDir
$triggerStartup = New-ScheduledTaskTrigger -AtStartup
$triggerLogon   = New-ScheduledTaskTrigger -AtLogOn

$cimTriggerClass = Get-CimClass -ClassName MSFT_TaskEventTrigger -Namespace Root/Microsoft/Windows/TaskScheduler
$triggerWake = New-CimInstance -CimClass $cimTriggerClass -ClientOnly
$triggerWake.Enabled = $true
$triggerWake.Subscription = "<QueryList><Query Id='0' Path='System'><Select Path='System'>*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]</Select></Query></QueryList>"

$principal = New-ScheduledTaskPrincipal -UserId "NT AUTHORITY\SYSTEM" -LogonType ServiceAccount -RunLevel Highest
$settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 2) -MultipleInstances IgnoreNew

Register-ScheduledTask -TaskName $taskName -Action $action -Trigger @($triggerStartup, $triggerLogon, $triggerWake) -Principal $principal -Settings $settings -Force | Out-Null
Start-ScheduledTask -TaskName $taskName
Write-Host "  [OK] Installed '$taskName' in '$InstallDir' with args: $argList" -ForegroundColor Green
