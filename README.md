# IPTV Manager — единая рабочая схема

**Единственный актуальный регламент.** Всё ниже — фактическое состояние Windows Server 2022 на 1 декабря 2026 года и согласованный порядок дальнейшей работы. Старые README, черновые пилоты и устаревшие документы не являются инструкцией к действию. Дополнительные сведения: [проектная спецификация](docs/IPTV-Manager-v2-CLEAN-REBUILD.md), но при расхождении действует **этот README**.

## 1. Правило «черновик → проверка → чистовик → удаление»

- **GitHub:** один рабочий черновик (текущая ветка/PR), проверяем исправления **в нём**, а не создаём очередные v3/v4/Final/Fixed. Принятое решение сливаем в `main` — **единственный чистовик**, после чего рабочую ветку закрываем и удаляем. GitHub хранит код, документацию, историю и тесты; приватные URL, токены и сами потоки сюда не публикуем.
- **Windows Server:** один рабочий корень `C:\IPTV-Manager`, одна постоянная служба StreamGate, один реальный плагин IPTV+ для всех устройств, один каталог каналов. Никаких автономных HTML-демонстраций, новых тестовых сервисов, дополнительных DNS и бессрочных пилотов.
- **Проверка:** меняем **имеющуюся систему**, а не создаём её параллельный дубль. Если проверка не прошла, исправляем тот же файл/входную конфигурацию; неудачный временный результат удаляем. Подтверждённый результат фиксируем.
- **Резерв:** перед потенциально разрушительным изменением сохраняем **одну проверенную точку отката**, а не папку на каждый запуск. Всё старое, не используемое после приёмки, удаляем по точному перечню путей.
- **Строгие ошибки:** отсутствующая ссылка или файл должны давать понятную ошибку; не поддерживаем молчаливый запасной выбор устаревшего каталога. Только резерв *видеопотока того же канала* допустим.
- **Приёмка:** реальный Chrome/Lampa → Samsung → Android (весь каталог, группы, видео и звук), затем чистка старого и запись в README. Chrome — **тестовый клиент того же самого** IPTV, НЕ отдельная версия каталога.

## 2. Единственная целевая архитектура

```text
Утверждённые вручную загруженные M3U №8 и №14 (срез 27.11.2026)
    -> IPTV Manager: фильтр, группы, устойчивые ID, главный и резерв
    -> Caddy 127.0.0.1:9190 (локальные /super-primary.m3u, /super-reserve.m3u)
    -> NSSM IPTV-StreamGate-Super: 127.0.0.1:9186
    -> Caddy HTTPS https://lampa.v6.army (/stream/*, /resource/*, Samsung HLS)
    -> действующий IPTV+ / Lampac NG / Lampa
    -> одни и те же каналы во всех клиентах
```

Весь нужный украинский IPTV включён в «Супертелевидение» — отдельные UA/RU/Org/UI-проекты **не нужны в конечной системе**. Устройство может использовать другую форму HLS-URL, но не другие группы или набор каналов.

**Важно:** сканы от 27.11 — исторический результат Alive, не вечная гарантия. Для ежедневного обновления меняющихся токенов/URL нужны актуальные подаваемые пользователем плейлисты или подтверждённые обновляемые ссылки на них. Пока их нет, не обещать автоматическое обновление адресов.

## 3. Подтверждённые работающие компоненты — НЕ ИСКАТЬ ЗАНОВО

| Компонент | Состояние |
|---|---|
| FFprobe | установлен: `C:\IPTV-Manager\Tools\FFmpeg\bin\ffprobe.exe`; второй экземпляр `Tools\IPTVChecker\ffprobe.exe` |
| NSSM | `IPTV-StreamGate-Super`; программа `C:\IPTV-Manager\Tools\StreamGate-Pilot\streamgate.exe`; конфигурация `C:\IPTV-Manager\Tools\StreamGate-Pilot\config.yaml` |
| Постоянный StreamGate | **127.0.0.1:9186 — status OK, 1895 каналов, 3244 источника, 2/2 провайдера**; старый 3283-каталог заменён |
| Локальный Caddy | `127.0.0.1:9190/super-primary.m3u` — HTTP 200, 1895; `/super-reserve.m3u` — HTTP 200, 1349 |
| Основной HTTPS M3U | `https://lampa.v6.army/iptv/playlists/Supertelevidenie-219934d79859eb0723966291.m3u` — HTTP 200, 1895 |
| Samsung HLS M3U | `https://lampa.v6.army/iptv/playlists/Supertelevidenie-Samsung-HLS-v1.m3u` — HTTP 200, 1895, тот же каталог |
| Caddy video / segments | `https://lampa.v6.army/stream/*`, `/resource/*`, `/iptv/samsung-hls/*.m3u8` ведут к существующей службе 9186 |
| Контрольный поток | `5 Канал HD UA`: FFprobe через 9187 завершился 0; H.264 1920×1080 + AAC. Это НЕ ещё подтверждённое воспроизведение в Chrome |
| Временный пилот | 9187 и 9191 ещё могут работать; удалить после приёмки. НЕ считать их постоянной системой |
| C: | свободно 106.13 GiB при инвентаризации; отчёт `C:\IPTV-Manager\data\audit\latest-inventory.json` |

**Каталог в Chrome теперь подтверждён: 1895 каналов в настоящем IPTV+**, после изменения ссылки в рабочем JS и обновления клиента. Ранее Chrome показывал **3066** каналов, запрос к старому `Supertelevidenie-Default-v3_4-2998.m3u`. По точному поиску ссылка найдена в `C:\IPTV-Manager\public\playlists\Supertelevidenie-AllDevices-v3_4-2998.js`. Оператор УЖЕ выполнил замену в этом файле:

```text
RESULT: LIVE_PLUGIN_REFERENCES_UPDATED
NEW_PLAYLIST: Supertelevidenie-219934d79859eb0723966291.m3u
SAMSUNG_REFERENCE: True
```

Это подтверждает **запись файла**, но ещё не доказывает, что Chrome действительно загрузил изменённый JS или что плагин не использует старый URL из настроек/кэша. **Следующий шаг — приёмка в Chrome на той же реальной системе:** подтвердить 12 групп, проверить `5 Канал HD UA`, затем по одному каналу из `Кинозалы` и `Спорт` с изображением и звуком. Пока результаты воспроизведения НЕ получены. Только после этого Samsung, затем удаление устаревших IPTV-файлов и запись результата. Никаких новых проверочных каталогов.

## 4. Очистка — обязательная часть завершения задачи

После успешной приёмки Chrome/Samsung и фиксации одного отката:

1. Убрать временный StreamGate `9187` и сервер-провайдер `9191` после проверки принадлежности PID; Caddy, `9186`, `9190` и Lampac NG оставить.
2. Удалить **старые опубликованные Supertelevidenie/Community/TEST M3U**, но только после проверки, что установленный плагин и другие клиенты не используют их. Оставить только канонический M3U и Samsung HLS-представление *того же* каталога. Старый файл нельзя молча оставлять «на всякий случай».
3. Удалить старые SuperTV staging, QuickPass, CheckerBridge/FullScan, Release, временные ZIP и неактуальные скрипты. **Не удалять активный StreamGate.exe и действующие исходные M3U**.
4. Перенести рабочие скрипты из `C:\ReservLampac\IPTVPlus` в `C:\IPTV-Manager` **только если они действительно нужны новой системе**. Не переносить старый 133-канальный RU nightly. Удалить/отключить зависимые старые задачи после проверки, что новая функция работает.
5. Удалить лишние **IPTV**-резервы, оставив один проверенный откат; старые резервные копии других проектов (`LampacUpgrade`, Codex, Debian, Plex и т.д.) не трогать в рамках этой операции. Результат: записать точные сохранённые пути, задачи и разницу свободного пространства C:.

**Запрещено:** `Remove-Item C:\ReservLampac\IPTV* -Recurse` или другой массовый шаблон удаления без проверки реальных зависимостей; удаление действующих служб или Caddy; создание новых тестовых каталогов ради уборки.

## 5. Обновления после успешного запуска

Один IPTV Manager и одно расписание. Новые пользовательские M3U поступают в ту же текущую конфигурацию; проверка изменений адресов и ограниченной выборки, отбор по утверждённой политике (включая UA и BY), стабилизация ID, групп и резервов; атомарная публикация только пригодной версии, сохранение last-known-good. Не повторять полное сканирование 3718 исходных URL без причины. Секреты и живые токенизированные M3U хранятся только локально, не на GitHub.

## 6. Текущее действие

**Chrome и Samsung:** пользователь подтвердил **1895 каналов** на обоих клиентах и совпадение **всех 12 групп и количества каналов в каждой группе** (1 декабря 2026). **Белорусские каналы проверены вручную — воспроизводятся**, все 1895 потоков ещё не проходили реальной проверки. Основная сборка 1895 принята как рабочая; НЕ создавать новые каталоги. Следующий этап — адаптация существующего Watchdog, регулярные проверки и предупреждения, затем завершение очистки старого. Службы и пути существующего Watchdog нужно подтвердить до изменения.

После этого Samsung, очистка, закрытие рабочей ветки/PR и сохранение окончательного состояния в `main`.

## 8. Dynamic baseline and legacy scheduler cleanup — 1 December 2026

Operator explicitly rejects any hardcoded channel-count guards or legacy fallback. The **currently published IPTV+ canonical M3U** is the sole active catalog baseline, with its matching Samsung HLS representation. Parse live IDs, names, group metadata and URLs from it on every run; compare with a stored last-known-good *fingerprint/approved generation*, detect unexplained massive losses or changes, but **never require exactly 1895/3066/3283**. The current 1895 is an accepted inventory observation only, not a permanent guard. Prioritize HD/4K, failed streams and rotating coverage, probe actual video/audio using the already installed `C:\IPTV-Manager\Tools\FFmpeg\bin\ffprobe.exe`, HLS manifest/media on Samsung. Distinguish HTTP transport from actual decodable media. Recheck transient failures before alert. Do not replace live sources without explicit approval; historical streams are suggestion candidates, not blind automatic fallback or authority. Do not log token-bearing URLs or reveal private M3Us.

**Operator's exact task output:**
- Ready: `IPTV-Manager-EPG-UA-6h` -> `C:\ReservLampac\IPTV-TaskDiagnostics\Invoke-IPTVTaskDiagnostic.ps1 -Key EPG-UA`.
- Ready: `IPTV-Manager-RU-Health-6h` -> same old diagnostics `-Key RU-Health`. Candidate to **disable** immediately.
- Ready: `IPTV-Manager-v2-Nightly` -> `C:\ReservLampac\IPTVPlus\CatalogV2\Invoke-IPTV-Manager-v2-Nightly-v1.ps1`. Candidate to **disable** immediately.
- Disabled: `IPTV-Manager-RU-Discovery-Daily` -> `RU-Monitor`; `IPTV-Manager-RU-UA` -> `Managed`. Remove after checking dependent references.
- Ready: `Lampac-Chromium-Watchdog` -> `C:\ReservLampac\LampacWatchdog\Watchdog.ps1` — **NOT an IPTV task; retain**.

The read-only server search `*Watchdog*.ps1` under `C:\IPTV-Manager\Tools`, `C:\IPTV-Manager\data\watchdog`, `C:\ReservLampac\IPTVPlus` returned **no IPTV Watchdog file**. A Library artifact `IPTV-Manager-Watchdog-v0.2.0-CANDIDATE.ps1` exists but is **not deployed or scheduled** and embeds 3066, 3283, 158 baseline values. Reuse its tested concepts, but do not install it unchanged or create multiple parallel Watchdogs.

**Cleanup order:** disable RU-Health + v2-Nightly (without deleting scripts yet); keep UA EPG until proving no live IPTV references; establish **one** dynamic monitor under current `C:\IPTV-Manager` and one scheduled task after actual test; delete defunct IPTV tasks and obsolete files by exact path only after checking dependencies and keeping one rollback. No generic recursive deletion; no new permanent pilot.

## 7. Приёмка и постоянный контроль — 1 декабря 2026

**Принято пользователем:** одна основная сборка 1895 каналов, те же 12 групп и точные количества на Chrome и Samsung; белорусские каналы реально воспроизводятся. Это НЕ доказывает работоспособность всех 1895 источников.

**Не создаём новые проверки/плагины.** Продолжаем существующий IPTV Manager Watchdog v0.2.0. Из прежнего исходника известно, что он проверял HLS-манифест/сегмент и делал ротационные пробы FFprobe, но **содержал старые фиксированные guard: UA=158, SUPER_ANDROID/SAMSUNG=3066, SUPER_SOURCE=3283, health.channels=3283**. Он не был подтверждён как действующее запланированное задание. Использовать его по старым значениям или включать расписание нельзя.

**Целевая политика:** health каждые 30 минут; выборка FFprobe/HLS с ротацией каждые 6 часов; ежедневная сводка по качеству источников, резервам, EPG и изменениям входных M3U; Telegram только при повторной существенной проблеме; обновление опубликованного каталога и конфигураций — только после проверки и подтверждения. AutoPublish OFF, service restart OFF. Не путать доступность сегмента с доказательством декодируемости изображения и звука. Приватные upstream ссылки не публиковать в GitHub или логи.

**Следующее фактическое действие:** на Windows Server 2022 выяснить точные установленные пути Watchdog и существующих IPTV Scheduled Tasks одной безопасной выборкой по названиям; затем обновить именно существующий файл и **только после успешного Preview** включить одно расписание. Не создавать новый Watchdog под новым именем.

## 9. Legacy task removal confirmed and one live-catalog Watchdog prepared

Operator has confirmed the final result LEGACY_IPTV_TASKS_REMOVED after deleting all five legacy IPTV scheduled tasks, with XML backup in C:\ReservLampac\IPTV-SuperTV-Current-Rollback\Legacy-IPTV-Tasks. Do not restore old UA/RU/EPG tasks. Lampac-Chromium-Watchdog is unrelated and retained.

Policy: dynamic current catalog, not an exact fixed channel count. The twelve user-approved groups are the established organization but can be expanded. EPG is optional. Nightly unattended monitoring must test rotating real video and audio via installed FFprobe and HLS transport and identify persistent failures. Historical dead URL sets should not be used as automatic fallbacks. Updated input M3Us must be provided or fetched from proven update sources; the relay alone does not refresh upstream tokens.

Single permanent code candidate: Tools/IPTV-Manager-Watchdog.ps1 at commit 1ba816af5fcea70325b9e50b253a81ffcd0b24f5. It reads the two canonical published M3U, verifies metadata parity and dynamic count, StreamGate health, FFprobe video/audio and sample Samsung HLS manifests; rotates samples across groups; writes only data/watchdog/state.json and latest.json; NO publication, service restarts or task changes. It has not been installed or run on the Windows server yet. Install only with SelfTest then a small real Run and then one nightly scheduled task. Existing tools are reused, not duplicated.

The script currently logs repeated failures to local reports; it DOES NOT YET send Telegram notifications. Add notifications only after successful unattended checks and secure configuration without exposing tokens in GitHub.

After successful first monitor run: clean old public M3Us and JS and verify obsolete URLs return 404, shut down pilots 9187/9191 by exact PID, remove obsolete CheckerBridge/FullScan/Release/RU-UA/EPG scripts and staging based on active dependency inventory. Keep working 9186, 9190, main and Samsung canonical playlists, active IPTV+ and one rollback. Do not remove unrelated Lampac/Plex folders.

## 10. Nightly Telegram summary: code ready, server cutover pending

Operator's **installed nightly Windows task** IPTV-Manager-Watchdog is Ready, scheduled **03:30 local Windows Server time** and already completed production SelfTest + Run: 1895 channels, 12 groups, public Samsung parity, StreamGate health ok, 12 video probes: 11 AV_PACKETS_OK, 1 PROBE_EXCEPTION, 6 Samsung HLS manifest checks performed, no systemic issue. This proves partial selected video packet health only, not all channels.

On **1 Dec 2026** the GitHub draft single-file script Tools/IPTV-Manager-Watchdog.ps1 was extended (commit `6b950498288385b4b98269aebc737fd4b6d32231`) with optional `-Notify` nightly single Telegram summary and `-Mode TelegramTest` for exactly one explicit test message. It uses the user's **existing secure Sun House Telegram configuration**, if present: `C:\ProgramData\SunHouseGridMonitor\telegram.json` with machine DPAPI `TokenProtected` + `ChatId`. Does **not** copy token or modify Sun House config; doesn't print token-bearing URLs. **The updated script is only in GitHub until staged deployment on server**, and existing scheduled task still lacks `-Notify`. Do not claim Telegram works until TelegramTest has succeeded and task action was updated.

Nightly notification content: current dynamic catalog/groups; probes passed/inconclusive; count of Samsung HLS manifests accessible; StreamGate; repeat-failure count; notable repeatedly failing names and a direct "Action needed / No action needed". One message once per local date after run, no per-channel spam. Telegram delivery failure is recorded as a safe generic local status and won't disable video monitoring. `-Mode TelegramTest` is a user-initiated one-off test without modifying nightly dedup status; it never creates a scheduled task.

**Next operational step:** on server stage download the exact GitHub commit to temporary .ps1, SelfTest it, TelegramTest using existing local secure config, then atomically replace *same* installed Watchdog path, changing only existing task's arguments to append -Notify. One rollback for old script, no second task or service. If existing Sun House Telegram config is missing, stop and coordinate secure setup — do not invent token/chat, send to private group unasked, or write secrets in repo.

## 11. Telegram confirmed; 2 Dec nightly run; cleanup next

Operator executed deployed single-file Watchdog Telegram upgrade with outputs:
- SELFTEST_PASS_NO_WRITES; main + Samsung metadata match, dynamic catalog 1895 channels, 12 groups, fingerprint FF2C2686E0CBD949.
- TELEGRAM: DELIVERED; TELEGRAM_TEST_MESSAGE_SENT; NIGHTLY_TELEGRAM_ENABLED.
- Existing IPTV-Manager-Watchdog task Ready; **NextRunTime: 02.12.2026 03:30:30 server-local time**. The reported LastRunTime=30.11.1999 00:00 is the Scheduler's unrun sentinel; this task has not yet completed a scheduled run. Manual Run passed previously: 11 AV_PACKETS_OK, 1 PROBE_EXCEPTION of 12, six Samsung HLS manifest requests; detailed individual HLS status not yet seen.
- One Telegram summary only after the nightly Run, with date dedup; no per-channel alerts; message distinguishes failures requiring action from single intermittent failures.
- No automatic upstream substitution, catalog publication or restart.

Immediate practical next step: inspect just the single failed video entry from C:\IPTV-Manager\data\watchdog\latest.json (Name, Group, Id, Status; not private URL), and enumerate C:\IPTV-Manager\public\playlists M3U/JS assets with current canonical and active JS identified. Clean stale files by exact names after confirming live JS references; NEVER delete live plugin, public main M3U or Samsung M3U. After public cleanup, inspect old pilots 9187/9191 and only stop confirmed pilot processes; then remove old tool/staging/backup files; verify obsolete M3U URLs now 404. Avoid another broad server-wide scan.

## 12. Verified first-probe retry and Telegram separation — 1 December 2026

Operator rechecked the lone PROBE_EXCEPTION channel, "Охота и рыбалка orig" (Познавательные), with installed ffprobe directly through the main public /stream channel URL: EXIT_CODE=0, video h264 192 packets, audio mp2 161 packets, plus subtitle dvb_teletext. **Transient probe exception, not a confirmed dead source.** All six sampled Samsung HLS manifests reported HLS_MANIFEST_OK.

Operator specifically requires a **dedicated Lampac Telegram channel/bot**, separate from the Sun House inverter bot, for exactly one morning/nightly summary and eventually software release notifications. One-time TelegramTest delivered into the *wrong inverter chat* with previous script; DO NOT CONTINUE SENDING THERE.

The repository Watchdog script was revised at commit 08cc4848960e4043ce8625a7576143bb85e5fe0f to use only ProgramData IPTV-Manager/telegram.json (DPAPI LocalMachine, ChatId) and **never read** ProgramData SunHouseGridMonitor/telegram.json. **Server still has prior installed script with old Sun House config** until replaced; immediate action is remove the -Notify argument from the existing Windows Task Scheduler task, leaving 03:30 video checks active. Create a dedicated Lampac channel and bot with user-controlled channel administration, secure a new token locally, then deploy/test the dedicated-config variant and reinstate -Notify once actual delivery is confirmed.

**Cleanup evidence:** Operator supplied exact public-playlists listing of >30 M3U/JS files marked REVIEW_FOR_REMOVAL. Retain the two canonical public 1895 M3Us and confirmed active Supertelevidenie-AllDevices-v3_4-2998.js. Other old JS including a newer-looking Supertelevidenie-IPTVPlus-219934d79859eb0723966291.js should be cross-checked for live references before deletion. First cleanup batch: remove obsolete *public M3Us* by exact extension and preserve only two canonical M3Us after checking references in the active JS and existing file-server Caddy config. Never remove raw input providers super-primary.m3u and super-reserve.m3u in Managed/StreamGateSuperInput. After removal, old publicly requested catalog paths should return HTTP 404, and the active client should remain 1895. No new backup copy of obsolete M3Us, because the existing single active rollback already exists.
