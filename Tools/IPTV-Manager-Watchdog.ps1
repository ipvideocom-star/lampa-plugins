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
    [ValidateSet('SelfTest','Run','TelegramTest','TelegramSetup')][string]$Mode = 'SelfTest',
    [ValidateRange(1,500)][int]$Samples = 96,
    [ValidateRange(6,60)][int]$TimeoutSeconds = 20,
    [string]$Root = 'C:\IPTV-Manager',
    [switch]$Notify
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


# Use an IPTV-only Telegram bot and channel; no tokens in GitHub
# or in IPTV Manager source code. Machine-DPAPI protects the dedicated token.
# Never read Sun House/inverter bot credentials; use dedicated ProgramData IPTV-Manager configuration only.
function Send-TelegramMessage([string]$text) {
    $cfgPath=Join-Path $env:ProgramData 'IPTV-Manager\telegram.json'
    if (!(Test-Path -LiteralPath $cfgPath -PathType Leaf)) {
        Write-Host 'TELEGRAM: EXISTING_CONFIG_MISSING'
        return $false
    }
    $token=$null
    $plainBytes=$null
    try {
        $cfg=Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if (!$cfg.TokenProtected -or !$cfg.ChatId) {
            Write-Host 'TELEGRAM: CONFIG_INCOMPLETE'
            return $false
        }
        Add-Type -AssemblyName System.Security
        $plainBytes=[Security.Cryptography.ProtectedData]::Unprotect(
            [Convert]::FromBase64String([string]$cfg.TokenProtected),
            $null,
            [Security.Cryptography.DataProtectionScope]::LocalMachine
        )
        $token=[Text.Encoding]::UTF8.GetString($plainBytes)
        $body=@{
            chat_id=[string]$cfg.ChatId
            text=$text
            disable_web_page_preview=$true
        } | ConvertTo-Json -Compress
        $response=Invoke-RestMethod -Uri ('https://api.telegram.org/bot' + $token + '/sendMessage') -Method POST -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 25 -ErrorAction Stop
        if ($response.ok -eq $true) {
            Write-Host 'TELEGRAM: DELIVERED'
            return $true
        }
        Write-Host 'TELEGRAM: NOT_CONFIRMED'
        return $false
    } catch {
        # Never print exception text: it can include a private bot token.
        Write-Host 'TELEGRAM: SEND_FAILED'
        return $false
    } finally {
        if ($null -ne $plainBytes) {[Array]::Clear($plainBytes,0,$plainBytes.Length)}
        Remove-Variable token,plainBytes -ErrorAction SilentlyContinue
    }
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

# One-time setup. Run THIS SAME SCRIPT from a temporary .next.ps1 path.
# Token must be copied into Windows clipboard; no prompts or multiline paste.
# Never log token, Telegram API URLs, or clipboard contents.
if ($Mode -eq 'TelegramSetup') {
    $stagePath = [IO.Path]::GetFullPath([string]$PSCommandPath)
    $livePath = Join-Path $Root 'Tools\IPTV-Manager-Watchdog.ps1'
    $nextPath = Join-Path $Root 'Tools\IPTV-Manager-Watchdog.next.ps1'
    $rollback = 'C:\ReservLampac\IPTV-SuperTV-Current-Rollback\IPTV-Manager-Watchdog-preDedicated.ps1'
    $configDir = Join-Path $env:ProgramData 'IPTV-Manager'
    $configPath = Join-Path $configDir 'telegram.json'
    $taskName = 'IPTV-Manager-Watchdog'
    $token = $null
    $api = $null
    $plain = $null
    $wroteConfig = $false
    $swappedScript = $false
    $updatedTask = $false
    $oldAction = $null
    try {
        if ($stagePath -ine $nextPath) { throw 'SETUP_MUST_RUN_STAGED_SINGLE_FILE' }
        if (!(Test-Path -LiteralPath $livePath -PathType Leaf)) { throw 'ACTIVE_WATCHDOG_MISSING' }
        if (Test-Path -LiteralPath $rollback) { throw 'ROLLBACK_ALREADY_EXISTS' }
        if (Test-Path -LiteralPath $configPath) { throw 'DEDICATED_TELEGRAM_ALREADY_CONFIGURED' }
        $task=Get-ScheduledTask -TaskName $taskName -ErrorAction Stop
        if ($task.State -eq 'Running') { throw 'WATCHDOG_TASK_RUNNING' }
        if (@($task.Actions).Count -ne 1) { throw 'UNEXPECTED_SCHEDULED_ACTIONS' }
        $oldAction=$task.Actions[0]
        if ($oldAction.Arguments -match '(?<!\S)-Notify(?!\S)' -or
            $oldAction.Arguments -notmatch 'IPTV-Manager-Watchdog\.ps1') {
            throw 'WATCHDOG_SCHEDULE_ARGUMENTS_UNEXPECTED'
        }
        try {
            $token = ([string](Get-Clipboard -Raw -ErrorAction Stop)).Trim()
        } catch { throw 'WINDOWS_CLIPBOARD_UNAVAILABLE' }
        if ($token -notmatch '^\d+:[A-Za-z0-9_-]{30,}
    $msg=("IPTV Manager: тест Telegram-уведомлений." + [Environment]::NewLine +
          "Каталог: $($main.Count) каналов / $($groups.Count) групп." + [Environment]::NewLine +
          "Ночные отчёты будут отправляться после проверки. Это одноразовый тест.")
    if (!(Send-TelegramMessage $msg)) { throw 'TELEGRAM_TEST_FAILED_NO_SCHEDULE_CHANGE' }
    Write-Host 'RESULT: TELEGRAM_TEST_MESSAGE_SENT'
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
        $bad=$r.Status -in @('TIMEOUT','FFPROBE_ERROR','NO_VIDEO','VIDEO_NO_AUDIO_TRACK','PROBE_EXCEPTION','PROCESS_START_FAILED')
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

    # One summary per local server date. Manual regular Run is quiet.
    if ($Notify) {
        $today=[datetime]::Now.ToString('yyyy-MM-dd')
        $alreadySent=$state.ContainsKey('LastTelegramDate') -and $state.LastTelegramDate -eq $today
        if ($alreadySent) {
            Write-Host 'TELEGRAM: ALREADY_SENT_TODAY'
        } else {
            $successes=@($checks | Where-Object {$_.Status -eq 'AV_PACKETS_OK'}).Count
            $hlsOk=@($hls | Where-Object {$_.Status -eq 'HLS_MANIFEST_OK'}).Count
            $notConfirmed=$checks.Count-$successes
            $needsAction=($issues.Count -gt 0 -or $repeatFailed.Count -gt 0)
            $action=if ($needsAction) {
                'Действие: требуется разбор повторных отказов или изменения каталога.'
            } else {
                'Действие: не требуется. Единичные ошибки автоматически перепроверяются.'
            }
            $problemNames=@($checks | Where-Object {
                $repeatFailed.Contains([string]$_.Id)
            } | Select-Object -First 4 -ExpandProperty Name)
            $details=if ($problemNames.Count -gt 0) {
                "Повторные проблемы: " + ($problemNames -join ', ')
            } else { '' }
            $message=@(
                ('Супертелевидение - ночной отчёт ' + $today)
                ('Каталог: '+$main.Count+' каналов / '+$groups.Count+' групп')
                ('Проверено: '+$checks.Count)
                ('Видео и аудио подтверждены: '+$successes)
                ('Без полного подтверждения: '+$notConfirmed)
                ('Samsung HLS-манифест: '+$hlsOk+'/'+$hls.Count)
                ('StreamGate: '+$sgStatus)
                ('Системные проблемы: '+$issues.Count)
                ('Повторные отказы: '+$repeatFailed.Count)
                $details
                $action
            ) | Where-Object {$_}
            if (Send-TelegramMessage ($message -join [Environment]::NewLine)) {
                $state.LastTelegramDate=$today
                Save-Json $statePath $state
            }
        }
    }
    Write-Host 'RESULT: LIVE_WATCHDOG_RUN_COMPLETE'
} finally {
    if ($locked) {$mutex.ReleaseMutex()}
    $mutex.Dispose()
}
) {
            throw 'CLIPBOARD_NOT_A_TELEGRAM_BOT_TOKEN'
        }
        try { Set-Clipboard -Value '' -ErrorAction Stop } catch {
            Write-Host 'WARNING: CLEAR_WINDOWS_CLIPBOARD_MANUALLY'
        }
        $api='https://api.telegram.org/bot' + $token
        try {
            $me=Invoke-RestMethod -Uri ($api+'/getMe') -TimeoutSec 20 -ErrorAction Stop
            if (!$me.ok -or $me.result.username -ine 'LampacNG_Monitor_bot') {
                throw 'UNEXPECTED_BOT'
            }
            Write-Host 'BOT_VERIFIED: @LampacNG_Monitor_bot'
            $updates=Invoke-RestMethod -Uri ($api+'/getUpdates?limit=100&timeout=0') -TimeoutSec 20 -ErrorAction Stop
        } catch {
            throw 'BOT_VERIFICATION_OR_UPDATES_FAILED'
        }
        $matching=[Collections.Generic.Dictionary[string,object]]::new()
        foreach ($u in @($updates.result)) {
            foreach ($kind in @('channel_post','edited_channel_post','my_chat_member')) {
                $event=$u.$kind
                if ($null -ne $event -and $null -ne $event.chat -and
                    $event.chat.type -eq 'channel' -and $event.chat.title -eq 'Lampac — Мониторинг') {
                    $matching[[string]$event.chat.id]=$event.chat
                }
            }
        }
        if ($matching.Count -ne 1) { throw 'LAMPAC_CHANNEL_NOT_FOUND: POST_A_NEW_MESSAGE_AND_RETRY' }
        $chatId=@($matching.Keys)[0]
        try {
            $member=Invoke-RestMethod -Uri ($api+'/getChatMember?chat_id='+$chatId+'&user_id='+[string]$me.result.id) -TimeoutSec 20 -ErrorAction Stop
            if (!$member.ok -or $member.result.status -notin @('administrator','creator') -or
                ($member.result.status -eq 'administrator' -and $member.result.can_post_messages -ne $true)) {
                throw 'BOT_NOT_ALLOWED_TO_POST'
            }
        } catch { throw 'LAMPAC_CHANNEL_BOT_ADMIN_REQUIRED' }
        Write-Host 'PRIVATE_LAMPAC_CHANNEL: VERIFIED'
        Add-Type -AssemblyName System.Security
        $plain=[Text.Encoding]::UTF8.GetBytes($token)
        $protected=[Security.Cryptography.ProtectedData]::Protect(
            $plain, $null, [Security.Cryptography.DataProtectionScope]::LocalMachine
        )
        New-Item -ItemType Directory -Path $configDir -Force | Out-Null
        [IO.File]::WriteAllBytes($configPath,[byte[]]::new(0))
        $wroteConfig=$true
        $null=& icacls.exe $configPath /inheritance:r /grant:r '*S-1-5-18:F' '*S-1-5-32-544:F'
        if ($LASTEXITCODE -ne 0) { throw 'TELEGRAM_CONFIG_ACL_FAILED' }
        $json=@{TokenProtected=[Convert]::ToBase64String($protected);ChatId=$chatId} | ConvertTo-Json -Compress
        [IO.File]::WriteAllText($configPath,$json,[Text.UTF8Encoding]::new($false))
        if (!(Send-TelegramMessage "Lampac Monitor: тестовое сообщение. Ночные отчёты IPTV будут приходить сюда.")) {
            throw 'DEDICATED_TELEGRAM_TEST_FAILED'
        }
        Write-Host 'TELEGRAM_TEST: DEDICATED_CHANNEL_DELIVERED'
        Copy-Item -LiteralPath $livePath -Destination $rollback -ErrorAction Stop
        [IO.File]::Move($stagePath,$livePath,$true)
        $swappedScript=$true
        $updatedArgs=$oldAction.Arguments.Trim()+' -Notify'
        $newAction=New-ScheduledTaskAction -Execute $oldAction.Execute -Argument $updatedArgs
        $null=Set-ScheduledTask -TaskName $taskName -Action $newAction -ErrorAction Stop
        $updatedTask=$true
        $verify=Get-ScheduledTask -TaskName $taskName -ErrorAction Stop
        if ($verify.Actions[0].Arguments -notmatch '(?<!\S)-Notify(?!\S)') {
            throw 'SCHEDULE_NOTIFY_VERIFICATION_FAILED'
        }
        Write-Host 'RESULT: DEDICATED_LAMPAC_TELEGRAM_ENABLED'
        $next=(Get-ScheduledTaskInfo -TaskName $taskName).NextRunTime
        Write-Host ('NEXT_NIGHT_RUN: '+$next)
    } catch {
        $reason=$_.Exception.Message
        # Only print controlled error codes, not third-party API messages.
        if ($reason -notmatch '^[A-Z][A-Z0-9_:-]+
    $msg=("IPTV Manager: тест Telegram-уведомлений." + [Environment]::NewLine +
          "Каталог: $($main.Count) каналов / $($groups.Count) групп." + [Environment]::NewLine +
          "Ночные отчёты будут отправляться после проверки. Это одноразовый тест.")
    if (!(Send-TelegramMessage $msg)) { throw 'TELEGRAM_TEST_FAILED_NO_SCHEDULE_CHANGE' }
    Write-Host 'RESULT: TELEGRAM_TEST_MESSAGE_SENT'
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
        $bad=$r.Status -in @('TIMEOUT','FFPROBE_ERROR','NO_VIDEO','VIDEO_NO_AUDIO_TRACK','PROBE_EXCEPTION','PROCESS_START_FAILED')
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

    # One summary per local server date. Manual regular Run is quiet.
    if ($Notify) {
        $today=[datetime]::Now.ToString('yyyy-MM-dd')
        $alreadySent=$state.ContainsKey('LastTelegramDate') -and $state.LastTelegramDate -eq $today
        if ($alreadySent) {
            Write-Host 'TELEGRAM: ALREADY_SENT_TODAY'
        } else {
            $successes=@($checks | Where-Object {$_.Status -eq 'AV_PACKETS_OK'}).Count
            $hlsOk=@($hls | Where-Object {$_.Status -eq 'HLS_MANIFEST_OK'}).Count
            $notConfirmed=$checks.Count-$successes
            $needsAction=($issues.Count -gt 0 -or $repeatFailed.Count -gt 0)
            $action=if ($needsAction) {
                'Действие: требуется разбор повторных отказов или изменения каталога.'
            } else {
                'Действие: не требуется. Единичные ошибки автоматически перепроверяются.'
            }
            $problemNames=@($checks | Where-Object {
                $repeatFailed.Contains([string]$_.Id)
            } | Select-Object -First 4 -ExpandProperty Name)
            $details=if ($problemNames.Count -gt 0) {
                "Повторные проблемы: " + ($problemNames -join ', ')
            } else { '' }
            $message=@(
                ('Супертелевидение - ночной отчёт ' + $today)
                ('Каталог: '+$main.Count+' каналов / '+$groups.Count+' групп')
                ('Проверено: '+$checks.Count)
                ('Видео и аудио подтверждены: '+$successes)
                ('Без полного подтверждения: '+$notConfirmed)
                ('Samsung HLS-манифест: '+$hlsOk+'/'+$hls.Count)
                ('StreamGate: '+$sgStatus)
                ('Системные проблемы: '+$issues.Count)
                ('Повторные отказы: '+$repeatFailed.Count)
                $details
                $action
            ) | Where-Object {$_}
            if (Send-TelegramMessage ($message -join [Environment]::NewLine)) {
                $state.LastTelegramDate=$today
                Save-Json $statePath $state
            }
        }
    }
    Write-Host 'RESULT: LIVE_WATCHDOG_RUN_COMPLETE'
} finally {
    if ($locked) {$mutex.ReleaseMutex()}
    $mutex.Dispose()
}
) { $reason='TELEGRAM_SETUP_FAILED' }
        if ($swappedScript) {
            try { Copy-Item -LiteralPath $rollback -Destination $livePath -Force -ErrorAction Stop } catch {}
        }
        if ($updatedTask -or $swappedScript) {
            try { $null=Set-ScheduledTask -TaskName $taskName -Action $oldAction -ErrorAction Stop } catch {}
        }
        if ($wroteConfig) {
            try { Remove-Item -LiteralPath $configPath -Force -ErrorAction Stop } catch {}
        }
        throw $reason
    } finally {
        if ($null -ne $plain) {[Array]::Clear($plain,0,$plain.Length)}
        $token=$null
        $api=$null
        Remove-Variable token,api,plain,protected,json -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $nextPath -PathType Leaf) {
            Remove-Item -LiteralPath $nextPath -Force -ErrorAction SilentlyContinue
        }
    }
    return
}

if ($Mode -eq 'TelegramTest') {
    $msg=("IPTV Manager: тест Telegram-уведомлений." + [Environment]::NewLine +
          "Каталог: $($main.Count) каналов / $($groups.Count) групп." + [Environment]::NewLine +
          "Ночные отчёты будут отправляться после проверки. Это одноразовый тест.")
    if (!(Send-TelegramMessage $msg)) { throw 'TELEGRAM_TEST_FAILED_NO_SCHEDULE_CHANGE' }
    Write-Host 'RESULT: TELEGRAM_TEST_MESSAGE_SENT'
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
        $bad=$r.Status -in @('TIMEOUT','FFPROBE_ERROR','NO_VIDEO','VIDEO_NO_AUDIO_TRACK','PROBE_EXCEPTION','PROCESS_START_FAILED')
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

    # One summary per local server date. Manual regular Run is quiet.
    if ($Notify) {
        $today=[datetime]::Now.ToString('yyyy-MM-dd')
        $alreadySent=$state.ContainsKey('LastTelegramDate') -and $state.LastTelegramDate -eq $today
        if ($alreadySent) {
            Write-Host 'TELEGRAM: ALREADY_SENT_TODAY'
        } else {
            $successes=@($checks | Where-Object {$_.Status -eq 'AV_PACKETS_OK'}).Count
            $hlsOk=@($hls | Where-Object {$_.Status -eq 'HLS_MANIFEST_OK'}).Count
            $notConfirmed=$checks.Count-$successes
            $needsAction=($issues.Count -gt 0 -or $repeatFailed.Count -gt 0)
            $action=if ($needsAction) {
                'Действие: требуется разбор повторных отказов или изменения каталога.'
            } else {
                'Действие: не требуется. Единичные ошибки автоматически перепроверяются.'
            }
            $problemNames=@($checks | Where-Object {
                $repeatFailed.Contains([string]$_.Id)
            } | Select-Object -First 4 -ExpandProperty Name)
            $details=if ($problemNames.Count -gt 0) {
                "Повторные проблемы: " + ($problemNames -join ', ')
            } else { '' }
            $message=@(
                ('Супертелевидение - ночной отчёт ' + $today)
                ('Каталог: '+$main.Count+' каналов / '+$groups.Count+' групп')
                ('Проверено: '+$checks.Count)
                ('Видео и аудио подтверждены: '+$successes)
                ('Без полного подтверждения: '+$notConfirmed)
                ('Samsung HLS-манифест: '+$hlsOk+'/'+$hls.Count)
                ('StreamGate: '+$sgStatus)
                ('Системные проблемы: '+$issues.Count)
                ('Повторные отказы: '+$repeatFailed.Count)
                $details
                $action
            ) | Where-Object {$_}
            if (Send-TelegramMessage ($message -join [Environment]::NewLine)) {
                $state.LastTelegramDate=$today
                Save-Json $statePath $state
            }
        }
    }
    Write-Host 'RESULT: LIVE_WATCHDOG_RUN_COMPLETE'
} finally {
    if ($locked) {$mutex.ReleaseMutex()}
    $mutex.Dispose()
}
