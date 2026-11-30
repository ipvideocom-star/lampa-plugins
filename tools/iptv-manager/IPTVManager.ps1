#Requires -Version 7.0
<#
IPTV Manager v2 - one permanent maintenance entrypoint.
Current implemented operation: Inventory (read-only except its own report).
NEVER cleans, changes services, modifies M3U or publishes in Inventory mode.
#>
[CmdletBinding()]
param(
    [ValidateSet('Inventory')]
    [string]$Action = 'Inventory',
    [string]$BasePath = 'C:\IPTV-Manager',
    [string]$ReservePath = 'C:\ReservLampac',
    [string]$CaddyLogsPath = 'C:\Caddy\logs',
    [string]$LampacLogsPath = 'C:\lampacNG-next\logs',
    [string]$OutputPath = 'C:\IPTV-Manager\data\audit\latest-inventory.json',
    [int]$MaxFiles = 150000,
    [int]$MaxSeconds = 75
)
$ErrorActionPreference = 'Stop'
if ($Action -ne 'Inventory') { throw 'NOT_IMPLEMENTED' }
$scanStart = [Diagnostics.Stopwatch]::StartNew()
$filesSeen = 0L
$limitHit = $false
$rows = [Collections.Generic.List[object]]::new()
$opts = [IO.EnumerationOptions]::new()
$opts.RecurseSubdirectories = $true
$opts.IgnoreInaccessible = $true
$opts.AttributesToSkip = [IO.FileAttributes]::ReparsePoint
$opts.ReturnSpecialDirectories = $false
function Add-DirSize([string]$Path, [string]$Type) {
    if (!(Test-Path -LiteralPath $Path -PathType Container)) { return }
    $n = 0L
    $bytes = 0L
    $partial = $false
    $err = ''
    try {
        foreach ($file in [IO.Directory]::EnumerateFiles($Path, '*', $opts)) {
            if ($scanStart.Elapsed.TotalSeconds -ge $MaxSeconds -or $filesSeen -ge $MaxFiles) {
                $partial = $true
                $script:limitHit = $true
                break
            }
            $script:filesSeen++
            try {
                $bytes += [IO.FileInfo]::new($file).Length
                $n++
            } catch { }
        }
    } catch {
        $partial = $true
        $err = 'ACCESS_OR_ENUMERATION_ERROR'
    }
    $class = switch -Regex ($Path) {
        '(?i)\\ReservLampac(\\|$)' { 'PROTECT_BACKUP' ; break }
        '(?i)\\staging(\\|$)' { 'REVIEW_AFTER_CUTOVER' ; break }
        '(?i)\\Managed(\\|$)' { 'PRODUCTION_SHARED_REVIEW' ; break }
        '(?i)\\logs?(\\|$)' { 'RETENTION_REVIEW' ; break }
        default { 'UNKNOWN_REVIEW' }
    }
    $rows.Add([pscustomobject]@{
        Path = $Path
        Type = $Type
        Bytes = [long]$bytes
        FileCount = [long]$n
        Partial = [bool]$partial
        Class = $class
        Error = $err
    })
}
function Scan-Children([string]$Root, [string]$Category) {
    if (!(Test-Path -LiteralPath $Root -PathType Container)) { return }
    $items = @(Get-ChildItem -LiteralPath $Root -Force -Directory -ErrorAction SilentlyContinue |
        Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
        Sort-Object Name)
    foreach ($directory in $items) {
        if ($script:limitHit) { break }
        Add-DirSize -Path $directory.FullName -Type $Category
    }
}
Write-Host '=== IPTV MANAGER V2: DISK INVENTORY (READ-ONLY) ==='
$logical = try { Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction Stop } catch { $null }
$drives = if ($logical) {
    @([pscustomobject]@{Drive='C:';TotalBytes=[long]$logical.Size;FreeBytes=[long]$logical.FreeSpace})
} else { @() }
# No recursive scan of C:\Windows or other unrelated applications.
Scan-Children -Root $BasePath -Category 'IPTV_MANAGER_TOP'
Scan-Children -Root $ReservePath -Category 'RESERVE_LAMPAC_TOP'
Scan-Children -Root (Join-Path $BasePath 'data\supertelevidenie\staging') -Category 'SUPERTV_STAGE_DETAIL'
Scan-Children -Root (Join-Path $BasePath 'Managed') -Category 'MANAGED_DETAIL'
Add-DirSize -Path $CaddyLogsPath -Type 'CADDY_LOGS'
Add-DirSize -Path $LampacLogsPath -Type 'LAMPAC_LOGS'
$svc = @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '(?i)IPTV|StreamGate' } |
    Select-Object Name,State,StartMode)
$tasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue |
    Where-Object { $_.TaskName -match '(?i)IPTV|StreamGate|SuperTV|EPG|Checker' } |
    ForEach-Object { [pscustomobject]@{ TaskPath=$_.TaskPath;TaskName=$_.TaskName;State=[string]$_.State } })
$ports = @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
    Where-Object { $_.LocalPort -in @(9186,9187,9190,9191,9142,9143,9144) } |
    Select-Object LocalAddress,LocalPort,OwningProcess)
$report = [ordered]@{
    Version='2.0-inventory-v1'
    Created=(Get-Date -Format o)
    Actions='READ_ONLY; NO_DELETIONS; NO_SERVICE_CHANGES; REPORT_FILE_ONLY'
    Disk=$drives
    DirectoryScans=@($rows.ToArray())
    ScanFileCap=$MaxFiles
    ScanSecondsCap=$MaxSeconds
    ScanWasPartial=$limitHit
    Services=$svc
    ScheduledTasks=$tasks
    Listeners=$ports
    CleanupApproved=$false
}
$dest=[IO.Path]::GetFullPath($OutputPath)
New-Item -ItemType Directory -Path ([IO.Path]::GetDirectoryName($dest)) -Force | Out-Null
($report | ConvertTo-Json -Depth 8) | Set-Content -LiteralPath $dest -Encoding utf8
Write-Host "DRIVE_C_FREE_GB: $([math]::Round(($drives | Select-Object -First 1).FreeBytes / 1GB, 2))"
Write-Host "DIRECTORY_ROWS: $($rows.Count) FILES_SAMPLED: $filesSeen PARTIAL: $limitHit"
$rows | Sort-Object Bytes -Descending | Select-Object -First 12 |
    ForEach-Object { Write-Host ('SIZE_GB={0:N2} FILES={1} PARTIAL={2} {3}' -f ($_.Bytes / 1GB),$_.FileCount,$_.Partial,$_.Path) }
Write-Host "REPORT: $dest"
Write-Host 'RESULT: INVENTORY_SAVED; NOTHING_DELETED'
