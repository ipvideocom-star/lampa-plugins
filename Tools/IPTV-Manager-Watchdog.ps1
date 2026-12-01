#requires -Version 7.0
<#
IPTV Manager Watchdog - one production monitor for the existing IPTV Manager.
SelfTest: local files and metadata only; absolutely no writes.
Run: read-only checks of current public catalog, existing StreamGate and HLS.
Writes only data\watchdog\state.json and latest.json. No fixed channel count.
No publishing, no channel replacement, no service/task changes and no URL logging.
#>
[CmdletBinding()]
param(
    [ValidateSet('SelfTest','Run')][string]$Mode = 'SelfTest',
    [ValidateRange(1,500)][int]$Samples = 96,
    [ValidateRange(6,60)][int]$TimeoutSeconds = 20,
    [string]$Root = 'C:\IPTV-Manager'
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$mainPath = Join-Path $Root 'public\playlists\Supertelevidenie-219934d79859eb0723966291.m3u'
$tvPath = Join-Path $Root 'public\playlists\Supertelevidenie-Samsung-HLS-v1.m3u'
$ffprobe = Join-Path $Root 'Tools\FFmpeg\bin\ffprobe.exe'
$stateDir = Join-Path $Root 'data\watchdog'
$statePath = Join-Path $stateDir 'state.json'
$reportPath = Join-Path $stateDir 'latest.json'

function Read-Catalog([string]$path, [string]$kind) {
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw ('MISSING_CATALOG: ' + $kind) }
    $result = [Collections.Generic.List[object]]::new()
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $pending = $null
    foreach ($raw in [IO.File]::ReadLines($path)) {
        $line = $raw.Trim()
        if ($line.StartsWith('#EXTINF:')) {
            if ($null -ne $pending) { throw ('MISSING_URL: ' + $kind) }
            $group = [regex]::Match($line, '(?:^|\s)group-title="([^"]*)"').Groups[1].Value
            $epg = [regex]::Match($line, '(?:^|\s)tvg-id="([^"]*)"').Groups[1].Value
            $comma = $line.IndexOf(',', $line.LastIndexOf('"') + 1)
            if ($comma -lt 0) { $comma = $line.IndexOf(',') }
            if ($comma -lt 0) { throw ('MISSING_NAME: ' + $kind) }
            $pending = @{Id='';Name=$line.Substring($comma+1).Trim();Group=$group.Trim();EpgId=$epg.Trim();Url=''}
            continue
        }
        if ($null -eq $pending) { continue }
        if ($line.StartsWith('#EXTGRP:')) { $pending.Group = $line.Substring(8).Trim(); continue }
        if (!$line -or $line.StartsWith('#')) { continue }
        $uri = $null
        if (-not [uri]::TryCreate($line,[UriKind]::Absolute,[ref]$uri) -or
            $uri.Scheme -ne 'https' -or $uri.Host -ine 'lampa.v6.army' -or
            -not $uri.IsDefaultPort -or $uri.UserInfo) { throw ('UNEXPECTED_ORIGIN: ' + $kind) }
        $pat = if ($kind -eq 'MAIN') {
            '(?i)^/stream/(super-[a-f0-9]{24})$'
        } else {
            '(?i)^/iptv/samsung-hls/(super-[a-f0-9]{24})\.m3u8$'
        }
        $match = [regex]::Match($uri.AbsolutePath,$pat)
        if (!$match.Success) { throw ('UNEXPECTED_STREAM_PATH: ' + $kind) }
        $pending.Id = $match.Groups[1].Value.ToLowerInvariant()
        $pending.Url = $line
        if (!$seen.Add($pending.Id)) { throw ('DUPLICATE_CHANNEL_ID: ' + $kind) }
        $result.Add([pscustomobject]$pending)
        $pending = $null
    }
    if ($null -ne $pending) { throw ('UNFINISHED_CATALOG: ' + $kind) }
    if ($result.Count -lt 1) { throw ('EMPTY_CATALOG: ' + $kind) }
    return $result.ToArray()
}

function Save-Json([string]$path,[object]$data) {
    $temp = $path + '.next'
    if (Test-Path -LiteralPath $temp) { throw 'LEFTOVER_TEMP_FILE' }
    try {
        [IO.File]::WriteAllText($temp,(ConvertTo-Json -InputObject $data -Depth 18),[Text.UTF8Encoding]::new($false))
        [IO.File]::Move($temp,$path,$true)
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
    }
}

function Probe-Video([object]$e,[int]$timeout) {
    $r=@{Id=$e.Id;Name=$e.Name;Group=$e.Group;Status='PROBE_FAILED';Video='';Audio='';VideoPackets=0}
    $psi=[Diagnostics.ProcessStartInfo]::new()
    $psi.FileName=$ffprobe
    $psi.UseShellExecute=$false
    $psi.CreateNoWindow=$true
    $psi.RedirectStandardOutput=$true
    $psi.RedirectStandardError=$true
    foreach ($a in @(
        '-hide_banner','-v','error','-rw_timeout',([string]($timeout*1000000)),
        '-analyzeduration','3000000','-probesize','1500000','-extension_picky','0',
        '-read_intervals','%+4','-count_packets',
        '-show_entries','stream=codec_type,codec_name,nb_read_packets','-of','json',[string]$e.Url
    )) { [void]$psi.ArgumentList.Add($a) }
    $p=[Diagnostics.Process]::new()
    try {
        $p.StartInfo=$psi
        if (!$p.Start()) { $r.Status='PROCESS_START_FAILED'; return [pscustomobject]$r }
        $stdoutTask=$p.StandardOutput.ReadToEndAsync()
        $stderrTask=$p.StandardError.ReadToEndAsync()
        if (!$p.WaitForExit($timeout*1000)) {
            try { $p.Kill($true); $p.WaitForExit() } catch {}
            $r.Status='TIMEOUT'
            return [pscustomobject]$r
        }
        $output=$stdoutTask.GetAwaiter().GetResult()
        $null=$stderrTask.GetAwaiter().GetResult()
        if ($p.ExitCode -ne 0) { $r.Status='FFPROBE_ERROR'; return [pscustomobject]$r }
        $parsed=ConvertFrom-Json -InputObject $output -Depth 8
        foreach ($stream in @($parsed.streams)) {
            if ($null -eq $stream) { continue }
            $packets=0
            [void][int]::TryParse([string]$stream.nb_read_packets,[ref]$packets)
            if ($stream.codec_type -eq 'video') {
                $r.Video=[string]$stream.codec_name
                $r.VideoPackets+=$packets
            }
            if ($stream.codec_type -eq 'audio') { $r.Audio=[string]$stream.codec_name }
        }
        if (!$r.Video) { $r.Status='NO_VIDEO' }
        elseif (!$r.Audio) { $r.Status='VIDEO_NO_AUDIO_TRACK' }
        elseif ($r.VideoPackets -lt 1) { $r.Status='AV_METADATA_ONLY' }
        else { $r.Status='AV_PACKETS_OK' }
    } catch {
        # Do not print exception messages or stderr: URLs may carry private tokens.
        $r.Status='PROBE_EXCEPTION'
    } finally {
        $p.Dispose()
    }
    return [pscustomobject]$r
}

function Probe-Samsung([object]$e,[int]$timeout) {
    $status='HLS_UNREACHABLE'
    try {
        $r=Invoke-WebRequest -Uri $e.Url -Method Get -MaximumRedirection 0 -TimeoutSec $timeout
        $body=if ($r.Content -is [byte[]]) {[Text.Encoding]::UTF8.GetString($r.Content)} else {[string]$r.Content}
        if ($r.StatusCode -eq 200 -and $body -match '(?m)^#EXTM3U' -and
            $body -match '#EXT-X-(?:TARGETDURATION|STREAM-INF|MEDIA-SEQUENCE)') {
            $status='HLS_MANIFEST_OK'
        } else { $status='HLS_MANIFEST_INVALID' }
    } catch {
        # Never print the URL-bearing exception.
        $status='HLS_UNREACHABLE'
    }
    return [pscustomobject]@{Id=$e.Id;Name=$e.Name;Status=$status}
}

Write-Host '=== IPTV MANAGER WATCHDOG: CURRENT LIVE CATALOG ==='
$main=@(Read-Catalog $mainPath 'MAIN')
$tv=@(Read-Catalog $tvPath 'SAMSUNG')
$tvMap=@{}
foreach ($c in $tv) { $tvMap[$c.Id]=$c }
if ($main.Count -ne $tv.Count) { throw 'CATALOG_COUNT_MISMATCH' }
foreach ($c in $main) {
    if (!$tvMap.ContainsKey($c.Id)) { throw 'SAMSUNG_CHANNEL_ID_MISSING' }
    $t=$tvMap[$c.Id]
    if ($c.Name -cne $t.Name -or $c.Group -cne $t.Group -or $c.EpgId -cne $t.EpgId) {
        throw 'CATALOG_METADATA_MISMATCH'
    }
    if (!$c.Name -or !$c.Group) { throw 'CHANNEL_WITHOUT_NAME_OR_GROUP' }
}
if (!(Test-Path -LiteralPath $ffprobe -PathType Leaf)) { throw 'FFPROBE_NOT_INSTALLED' }
$groups=@($main | Group-Object Group | Sort-Object Name)
$meta=@($main | Sort-Object Id | ForEach-Object { $_.Id + '|' + $_.Name + '|' + $_.Group + '|' + $_.EpgId })
$fingerprint=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData(
    [Text.Encoding]::UTF8.GetBytes(($meta -join [Environment]::NewLine))))
Write-Host ('CATALOG_CHANNELS: '+$main.Count)
Write-Host ('CATALOG_GROUPS: '+$groups.Count)
Write-Host 'SAMSUNG_METADATA: IDENTICAL'
Write-Host ('FINGERPRINT: '+$fingerprint.Substring(0,16))
if ($Mode -eq 'SelfTest') {
    Write-Host 'RESULT: SELFTEST_PASS_NO_WRITES'
    return
}

New-Item -ItemType Directory -Path $stateDir -Force | Out-Null
$mutex=[Threading.Mutex]::new($false,'Local\IPTVManagerWatchdog')
$locked=$false
try {
    $locked=$mutex.WaitOne(0)
    if (!$locked) { throw 'WATCHDOG_ALREADY_RUNNING' }
    $state=if (Test-Path -LiteralPath $statePath) {
        Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json -AsHashtable -Depth 20
    } else {
        @{Version=2;Cursor=0;RunCount=0;LastFingerprint='';History=@{}}
    }
    if ($state.Version -ne 2 -or $state.History -isnot [Collections.IDictionary]) {
        throw 'INCOMPATIBLE_EXISTING_STATE'
    }
    $issues=[Collections.Generic.List[string]]::new()
    if ($state.LastFingerprint -and $state.LastFingerprint -ne $fingerprint) {
        $issues.Add('CATALOG_METADATA_CHANGED')
    }
    $sgStatus='UNREACHABLE'
    $sgCount=$null
    try {
        $h=Invoke-RestMethod -Uri 'http://127.0.0.1:9186/healthz' -TimeoutSec 8
        $sgStatus=[string]$h.status
        $sgCount=[int]$h.channels
        if ($sgStatus -ne 'ok') { $issues.Add('STREAMGATE_NOT_OK') }
        if ($sgCount -ne $main.Count) { $issues.Add('STREAMGATE_CATALOG_DIFFERS') }
    } catch { $issues.Add('STREAMGATE_UNREACHABLE') }
    $sorted=@($main | Sort-Object Id)
    $selection=[Collections.Generic.List[object]]::new()
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($g in $groups) {
        if ($selection.Count -ge $Samples) { break }
        $members=@($g.Group | Sort-Object Id)
        $c=$members[([int]$state.RunCount % $members.Count)]
        if ($seen.Add($c.Id)) { $selection.Add($c) }
    }
    foreach ($c in $sorted) {
        if ($selection.Count -ge [Math]::Min($Samples,24)) { break }
        if ($state.History.ContainsKey($c.Id) -and
            [int]$state.History[$c.Id].Failures -gt 0 -and $seen.Add($c.Id)) {
            $selection.Add($c)
        }
    }
    $cursor=[int]$state.Cursor
    $visited=0
    while ($selection.Count -lt [Math]::Min($Samples,$sorted.Count) -and $visited -lt $sorted.Count) {
        $c=$sorted[($cursor+$visited)%$sorted.Count]
        $visited++
        if ($seen.Add($c.Id)) { $selection.Add($c) }
    }
    $state.Cursor=($cursor+$visited)%$sorted.Count
    $checks=[Collections.Generic.List[object]]::new()
    $repeatFailed=[Collections.Generic.List[string]]::new()
    foreach ($c in $selection) {
        $r=Probe-Video $c $TimeoutSeconds
        $checks.Add($r)
        $bad=$r.Status -in @('TIMEOUT','FFPROBE_ERROR','NO_VIDEO','PROBE_EXCEPTION','PROCESS_START_FAILED')
        $history=if ($state.History.ContainsKey($c.Id)) {$state.History[$c.Id]} else {@{Failures=0}}
        if ($bad) {$history.Failures=[int]$history.Failures+1} else {$history.Failures=0}
        $history.LastStatus=$r.Status
        $history.LastCheckedUtc=[datetime]::UtcNow.ToString('o')
        $state.History[$c.Id]=$history
        if ($history.Failures -ge 2) {$repeatFailed.Add($c.Id)}
    }
    $hls=[Collections.Generic.List[object]]::new()
    foreach ($c in @($selection | Select-Object -First 6)) {
        $hls.Add((Probe-Samsung $tvMap[$c.Id] $TimeoutSeconds))
    }
    $counts=@{}
    foreach ($r in $checks) {
        if (!$counts.ContainsKey($r.Status)) {$counts[$r.Status]=0}
        $counts[$r.Status]++
    }
    $state.RunCount=[int]$state.RunCount+1
    $state.LastFingerprint=$fingerprint
    $state.LastUpdatedUtc=[datetime]::UtcNow.ToString('o')
    $report=[ordered]@{
        TimeUtc=[datetime]::UtcNow.ToString('o')
        Channels=$main.Count; Groups=$groups.Count; Fingerprint=$fingerprint
        StreamGate=$sgStatus; StreamGateChannels=$sgCount
        Probed=$checks.Count; VideoResults=@($checks.ToArray())
        HlsResults=@($hls.ToArray())
        StatusCounts=$counts
        Issues=@($issues.ToArray()); RepeatedFailures=@($repeatFailed.ToArray())
        AutoPublish='OFF'; ServiceRestart='OFF'
    }
    Save-Json $reportPath $report
    Save-Json $statePath $state
    Write-Host ('STREAMGATE: '+$sgStatus+' CHANNELS='+$sgCount)
    Write-Host ('VIDEO_PROBES: '+$checks.Count+'; SAMSUNG_HLS: '+$hls.Count)
    foreach ($k in @($counts.Keys | Sort-Object)) {Write-Host ($k+': '+$counts[$k])}
    Write-Host ('ISSUES: '+$issues.Count+'; REPEATED_FAILURES: '+$repeatFailed.Count)
    Write-Host ('REPORT: '+$reportPath)
    Write-Host 'RESULT: LIVE_WATCHDOG_RUN_COMPLETE'
} finally {
    if ($locked) {$mutex.ReleaseMutex()}
    $mutex.Dispose()
}
