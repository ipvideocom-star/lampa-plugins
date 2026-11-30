# Lampa / Lampac NG plugins and IPTV Manager

This repository maintains Lampa/Lampac integrations. The SuperTV migration is governed by a **single current plan**: [IPTV Manager v2 — Clean Rebuild](docs/IPTV-Manager-v2-CLEAN-REBUILD.md).

## Exact execution order, verified status — Chrome FIRST

The operator's approved gate order is **Chrome metadata + Chrome playback -> Samsung playback -> cutover -> cleanup -> daily automation**. Never skip Chrome in order to go straight from FFprobe to Samsung.

**Source chain:** user-supplied community_content #8 and #14 dated 27 Nov 2026 -> 3718 source entries scanned previously -> 2036 candidate IDs -> 1895 unique IDs with >=1 historical Alive -> 1349 with an historical Alive backup -> one approved LaunchPilot metadata snapshot (not other legacy SuperTV catalogs). 141 with no Alive excluded.

**Step 1 / Chrome, content inventory (available now):**
- A self-contained browser review HTML is generated from existing `SuperTV-NEW-LaunchPilot-1895-20261128.zip` -> `Catalog-Metadata-NO-URL.csv`. It includes all **1895** catalog rows, no stream URLs or tokens, with search, exact group counts, source origin (#8/#14), backup status, source EPG-ID and manual review flags.
- Confirmed metadata groups: Кинозалы 627; Спорт 240; Познавательные 219; Взрослые 195; Детские 152; Общие 134; Музыка 124; Українські 91; Развлекательные 58; Новостные 29; Беларускія 16; Религиозные 10 = 1895.
- 1349 with a backup; 1595 original EPG IDs and logos; 137 group-review flags; all 1895 language statuses UNVERIFIED in this snapshot. Zero duplicate exact normalized channel names and unique Super IDs (not a verdict on semantic duplicates).
- The self-contained HTML file is a **historical metadata snapshot**; it does not query the actual server automatically. The running StreamGate on 9187 was independently verified to return 1895 EXTINF via HTTP 200.
- Do not mistake Chrome displaying an M3U as a black video player for a failed stream. Chrome does not natively decode arbitrary HLS by opening its M3U URL. Catalog API JSON is `http://127.0.0.1:9187/api/v1/channels` (contains metadata, no stream tokens) when Chrome runs *on the server*.

**Step 2 / Chrome, actual live playback (NOT DONE):**
- Chrome requires an HLS player (e.g. hls.js) and a same-origin HTTP(S) route for both StreamGate's `/stream/{id}` and opaque `/resource/{id}` segments, with non-mixed-content URLs. The current pilot uses `public_base_url=http://127.0.0.1:9187` and the existing Caddy `/stream/*`, `/resource/*` routes are for **old** 9186, so opening the M3U in Chrome cannot count as the HLS test.
- Implement a controlled browser playback check on the current existing host, verifying sample channels' picture and sound and both source selection/failover; do not create a new permanent host/service or delete any production path to make it work. Keep explicit separation between browser catalog review and browser live playback.

**Step 3 / Samsung (NOT DONE):** once Chrome has demonstrated video/audio, test a few category and UA channels on Tizen with existing Lampa / Samsung HLS alias; then promote to permanent single service and clean the old infrastructure only after validation.

**Diagnostics already successful:** `5 Канал HD UA` selected from the 9187 playlist; real `ffprobe.exe` at `C:\IPTV-Manager\Tools\FFmpeg\bin\ffprobe.exe` with `-extension_picky 0` reported exit 0 and H.264 1920×1080 + AAC. That confirms a decodable media stream at that moment, NOT live playback in Chrome or Samsung. Never repeat finding FFprobe or repeat this already successful single-channel probe.

**Do not skip any gate** and do not call a phase complete before verified evidence. On validation failure, fix the existing artifact, not a duplicate pilot.

## SuperTV: one outcome, not more experiments

**Agreed outcome** (30 November 2026): one IPTV Manager under `C:\IPTV-Manager`, one NSSM StreamGate service on `127.0.0.1:9186`, one existing HTTPS host `lampa.v6.army`, one SuperTV catalog. Do **not** create another DNS name, permanent pilot instance, parallel managed playlist, one-off checker, or repeated full scan.

**Baseline** from M3U community_content #8 and #14 (27 November 2026): 1895 unique channels with >=1 `Alive` stream and 1349 backup streams; 141 entries with no `Alive` excluded. The older 3066-channel production list is not a content source. `Alive` is a historical scanner result, not a guarantee of live picture, language or Samsung audio.

**How we work:**
1. **One candidate.** Import approved feeds, apply fixed country/language/topic policy, deduplicate while preserving stable IDs/EPG/logo. Do not re-test thousands of unchanged URLs.
2. **One short gate.** Confirm catalog and backup count, HTTP/HLS on a small representative set including Samsung picture/sound, basic EPG, and persistence after service restart. Fail => fix the concrete defect in this candidate, not a new v3/v4.
3. **One cutover.** Back up the exact production configuration once, redirect the existing NSSM service and its Caddy/client integration to the approved catalog. Keep the old configuration only as a rollback archive.
4. **One cleanup.** Remove obsolete SuperTV pilots, test tasks, draft M3U, duplicate staging and superseded reports by **verified absolute paths**, once new production works. Do not wipe other projects, unrelated Lampac backups or Ukrainian IPTV.
5. **One record.** Record exact final service arguments, configs, catalog counts, client URLs, update scheduler, log retention, backup path and free disk space before/after. Mark the deployment as done.

**Daily changing URLs:** to refresh streams reliably, the manager must fetch fresh authorised versions of source #8/#14 or another explicit live feed. The dated exports alone are insufficient. If no refreshable feed exists, mark the feature **BLOCKED_BY_SOURCE**, keep last known good and don't pretend the streams automatically update.

**Scheduling:** one manager-owned periodic job, limited checks only for changed inputs, safe retries, last-known-good and rollback; production publish remains approval-gated until the owner authorises automatic promotion.

**State now:** test StreamGate at 9187 has returned 1895 channels and two healthy providers; permanent production at 9186 has a legacy catalog (3283 internal channels). The new playlist has not been cut over to clients yet. The draft [clean rebuild PR #7](https://github.com/ipvideocom-star/lampa-plugins/pull/7) is **not deployed**.

## Disk inventory measured 30 November 2026

A bounded read-only inventory completed: C: **106.13 GiB free**, 7179 files sampled in 114 directory rows, no truncation. Largest listed roots: `C:\ReservLampac\LampacUpgrade` 1.50 GiB, `C:\IPTV-Manager\Tools` 0.45 GiB, `C:\ReservLampac\ChromeCDP-VideoDB-Auto` 0.36 GiB, `C:\ReservLampac\IPTVPlus` 0.27 GiB, `C:\ReservLampac\Debian-AI-PXE` 0.21 GiB. Those are **sizes, not evidence they can be deleted**; entries can be nested/overlap. No cleanup has run.

Full inventory is stored **privately on the server**, not in GitHub: `C:\IPTV-Manager\data\audit\latest-inventory.json`. Review it before planning exact deletions. The permanent tool is [IPTVManager.ps1](tools/iptv-manager/IPTVManager.ps1); at present **only Inventory is implemented**, not cleanup, feed refresh or cutover.

## Cleanup register — inventory received, 30 November 2026

Source: the user's **local** `C:\IPTV-Manager\data\audit\latest-inventory.json` (not uploaded to public GitHub). Scan: 114 rows, 7179 files, no partial scans; C: total 222.70 GiB, free 106.13 GiB.

**Do not sum nested category scans twice.** Top-level `C:\IPTV-Manager` scanned children: 526 MiB; `C:\ReservLampac` scanned children: 2.532 GiB. The 39 SuperTV staging child folders total 45.86 MiB **within** the IPTV Manager `data` entry.

| Item / exact path | Approx. size | Classification / action |
|---|---:|---|
| `C:\IPTV-Manager\data\supertelevidenie\staging\SuperTV-NEW-LaunchPilot-20261128` | 1.49 MiB | KEEP UNTIL CUTOVER: currently supplying pilot 9187; do not remove now |
| `C:\IPTV-Manager\data\supertelevidenie\staging\SuperTV-NEW-Approved-20261127` | 4.75 MiB | KEEP UNTIL SNAPSHOT VALIDATED: authoritative approved input/evidence |
| `C:\IPTV-Manager\data\supertelevidenie\staging\CheckerBridge` | 4.20 MiB | MIGRATE/VERIFY: may contain reusable checker code; don't blindly erase |
| The other 36 staging children (all `CatalogCleanup*`, `LanguageCleanup*`, `RUUA-Recheck*`, `StrictRUUA*`, `CatalogRecovery*`, `Release-v3_7*`, `NewSources-20261124`, `SuperTV-NEW-QuickPass-20261128`, `IPTVChecker-Pilot`) | 35.41 MiB | REMOVE AFTER CUTOVER **only if no live service/task references**; report is not proof of disuse |
| `C:\IPTV-Manager\Tools` | 463.84 MiB | PROTECT active `Tools\StreamGate-Pilot\streamgate.exe`; identify component subdirectories before cleanup |
| `C:\IPTV-Manager\Managed` and `public` | 0.53 MiB + 9.0 MiB | PROTECT until exact UA/Super client and Caddy references mapped |
| `C:\IPTV-Manager\Managed-Cycle-v3`, `Managed-Cycle-v4` | 0.045 + 0.084 MiB | CANDIDATES only after task action reference inspection |
| `C:\ReservLampac\LampacUpgrade` | 1533.9 MiB | SEPARATE Lampac rollback review; not an IPTV cleanup target |
| `C:\ReservLampac\ChromeCDP-VideoDB-Auto` | 371.4 MiB | SEPARATE project review |
| `C:\ReservLampac\IPTVPlus` | 273.7 MiB | PROTECT until IPTV+ and Samsung plugin dependencies checked |
| `C:\ReservLampac\Debian-AI-PXE` | 211.3 MiB | SEPARATE PXE project review |
| `C:\ReservLampac\IPTV-Manager`, `IPTV-Recovery-Checkpoints`, `IPTV-Cleanup-Archives` | 53.3 + 28.5 + 15.6 MiB | DEDUP BACKUPS after one verified emergency restore point |
| `C:\Caddy\logs`, `C:\lampacNG-next\logs` | 12.9 + 8.9 MiB | Managed retention; do not remove active logs |

**Services found active:** `IPTVManagerAPI` and `IPTV-StreamGate-Super`. **Tasks found Ready:** `IPTV-Manager-EPG-UA-6h` (KEEP separate UA EPG), `IPTV-Manager-RU-Health-6h` (investigate before decommission), `IPTV-Manager-v2-Nightly` (existing name **is not proof** that it runs the new GitHub v2 code). **Tasks Disabled:** `IPTV-Manager-RU-Discovery-Daily`, `IPTV-Manager-RU-UA`. Inspect task actions and arguments before deletion or replacing one with a new scheduler.

**Listening ports at inventory time:** `9186` production, `9187` new pilot, `9190` existing source server, `9191` pilot source HTTP.sys and `9142` manager API. PID=4 is an HTTP.sys listener, not automatically evidence of a standalone process to kill. Stop/clean only with verified ownership and after migration.

**One next operation:** collect the **actions** of the five listed Scheduled Tasks and the effective StreamGate provider configuration / Caddy 9190 mapping (redact URLs/tokens). This is a read-only reference check, not a new scan of channel URLs. Then perform one approved cutover and delete the old SuperTV material as part of the same change record. Update this README with actual freed bytes and retained final paths. No new pilots or one-off scanner scripts.

## Verified Windows Scheduled Task actions (30 Nov 2026)

The operator provided actual task action commands. All five tasks named `IPTV-Manager*` point to legacy scripts inside **`C:\ReservLampac`**, not to the intended production source root `C:\IPTV-Manager`. Task name alone was **not** sufficient to establish its role.

| Windows task | Status | Action script | Transition decision |
|---|---|---|---|
| `IPTV-Manager-EPG-UA-6h` | Ready | `C:\ReservLampac\IPTV-TaskDiagnostics\Invoke-IPTVTaskDiagnostic.ps1 -Key EPG-UA` | **KEEP** until UA EPG migrated without interruption; this is a separate Ukrainian service |
| `IPTV-Manager-RU-Discovery-Daily` | Disabled | `C:\ReservLampac\IPTVPlus\RU-Monitor\Run-IPTV-RU-Monitor-v1.ps1 -Mode Discovery` | **REMOVE after final cutover** and dependency check, not needed for new SuperTV |
| `IPTV-Manager-RU-Health-6h` | Ready | `C:\ReservLampac\IPTV-TaskDiagnostics\Invoke-IPTVTaskDiagnostic.ps1 -Key RU-Health` | **REVIEW BEFORE RETIRING**; this is a diagnostic wrapper and could monitor old RU channels |
| `IPTV-Manager-RU-UA` | Disabled | `C:\ReservLampac\IPTVPlus\Managed\IPTV-Manager-RU-UA.ps1` | **REMOVE after final cutover** and dependency check |
| `IPTV-Manager-v2-Nightly` | Ready | `C:\ReservLampac\IPTVPlus\CatalogV2\Invoke-IPTV-Manager-v2-Nightly-v1.ps1` | **FIRST PRIORITY: inspect this one script** for output/catalog writes, source dependencies and scheduled side effects; do NOT assume the label v2 means the new project; must be retired/replaced in final architecture |

All current task actions were observed via read-only `Get-ScheduledTask`; **no tasks were disabled or deleted** by this GitHub documentation change. Next: inspect the real contents of `Invoke-IPTV-Manager-v2-Nightly-v1.ps1` (and its invoked scripts if necessary), then make one explicit controlled cutover/cleanup change. Never delete `C:\ReservLampac\IPTVPlus` while scheduled tasks still use it.

## Hard operating policy — ONE ACTIVE / ONE ROLLBACK / ZERO EXPIRED (approved 30 Nov 2026)

**No more accumulating trial versions.** Any IPTV change must finish its existing candidate or be rejected; no new `Pilot-vN`, `Final-fixed`, separate cron/Task Scheduler entry, new domain, extra Windows service, duplicate manager, or history folder as an attempt to work around an issue. One authoritative README and one state record.

**Lifecycle (mandatory order):** `SOURCE -> VALIDATE -> CANDIDATE -> VERIFY -> CUTOVER -> CLEAN -> RECORD`. If validation or a short Samsung picture/sound test fails, fix the same candidate. Failed candidates are deleted after saving the minimum error log. Successful candidates replace the current state; prior production goes into exactly one emergency rollback set, not active duplicated directories. After confirmation, remove previous staging, obsolete program versions, duplicate task entries and unused reports, then update free-space figures and README. Never delete data by directory name alone; verify current references and backup integrity.

**Final directory responsibility:**
- `C:\IPTV-Manager`: **sole executable application root** for manager code, curated IPTV source state, provider files, bounded logs and scheduler entrypoint.
- `C:\IPTV-Manager\data\supertv`: one catalog DB, approved source rules/IDs, current approved M3U and last-known-good; no unlimited run folders.
- `C:\IPTV-Manager\data\audit`: one replaceable inventory report; no archives of inventories.
- `C:\ReservLampac`: only inspected emergency backups of actively used modules, ideally one rollback per managed system. **No scheduled task may execute code from `C:\ReservLampac` in the final design**. Note: other projects' backups need separate consent and review.
- `C:\IPTV-Manager\public\playlists` and `Managed`: preserve the separate Ukrainian IPTV and compatibility URLs until clients have switched. Do not indiscriminately erase shared files.
- Single persistent StreamGate NSSM service `IPTV-StreamGate-Super` at 9186; no permanent 9187 pilot or 9191 PowerShell HTTP listener; keep existing host and HLS resource routes.

**Retention:** one current approved source snapshot; one working rollback snapshot; 7 days compact health events / bounded log sizes (adjust after observing actual update cadence); one successful nightly summary overwritten, failures summarized without printing URLs or tokens. No unbounded dated directories or thousands of batch logs. Historical screenshots/reports can be removed after the migration acceptance report is signed off.

**Approval gate:** before permanent publish or deletion, present a concise `KEEP / MIGRATE / REMOVE` list with exact paths and current references. Stage one verified rollback and calculate pre/post hashes. Any changed scheduling, service flags, Caddy paths or dynamic source refresh must be tested and recorded. Disabling a legacy job must not silently discontinue a separate functioning UA EPG/TVA refresh.

## Actual old nightly script — 320-line file reviewed

Source uploaded by operator: `C:\ReservLampac\IPTVPlus\CatalogV2\Invoke-IPTV-Manager-v2-Nightly-v1.ps1`.

This is **NOT** the new SuperTV 1895 refresh path. It validates a fixed **133-channel RU** baseline and hashes existing published `IPTV-RU-Pilot-v1.m3u`, `IPTV-UA.m3u` and `IPTV-UA-RU-Pilot-v1.m3u`. It runs `Build-IPTV-Catalog-v2.ps1`, `Audit-IPTV-Catalog-v2-Candidates-v2.ps1`, and `Rank-IPTV-RU-Alternatives-v1.ps1`, produces fresh catalog/audit/shortlist directories, `Nightly\run-*.log`, summaries and rolling history. Network scans run nightly. `AutoPublish` is disabled and published playlists are guarded by hashes.

Despite its `READ-ONLY` banner, the script writes its own reports/locks/history and **removes some prior generated run directories, logs and summaries** with `Remove-Item`; this is bounded to matching directories under its working root, not a universal safe cleaner.

**Critical dependency:** BEFORE the old `IPTV-Manager-v2-Nightly` Task Scheduler job is disabled, detached or deleted, preserve/inspect its optional child process `C:\IPTV-Manager\Tools\UA-AutoCatalog\v3\Invoke-TVA-Refresh-Nightly-v1.ps1`. It runs under PowerShell 7 with a five-minute cap. Its actual effect is not inspected yet. A separate UA refresh may need its own existing managed job or the new common scheduler. Never terminate UA updates as an accidental effect of SuperTV cleanup.

**Decision:** retire the old 133-channel catalog/audit/shortlist workflow, *not* port it into the new manager, once its UA TVA hook has been safely separated. Keep the distinct UA playlist and EPG. Do not disable existing job yet on incomplete dependency evidence.

## 30 November final simplification: **ONE SuperTV, UA included**

Operator has now explicitly chosen to retire the separate IPTV Org/UI, standalone Ukrainian and older RU IPTV catalog projects **after** the new SuperTV is actually confirmed playable. The final project will use **one SuperTV catalog for all desired UA/RU/other approved-language channels**, one IPTV Manager, and one StreamGate. This replaces older sections suggesting long-term separate UA EPG/catalog retention; those sections describe the **transition safety**, not the target architecture.

Priority order is now **1) actual TV picture/audio on Samsung; 2) switch the existing service; 3) remove obsolete services/tasks/paths/archives; 4) incremental scheduled updates and detailed EPG**. Do not spend time on a new monitoring subsystem or speculative DNS changes before actual playback.

Uploaded source inspected: `Invoke-TVA-Refresh-Nightly-v1.ps1` is a 15-line **source-snapshot-only** PowerShell script. It imports `TVA-FeedProvider.psm1` from the same directory, calls `Sync-TVASources`, expects four source snapshots, warns if unavailable/stale over 48h, and prints explicitly `no publishing`. It does not publish the UA playlist itself. Its imported module is **not yet inspected**, so do not assert that the refresh has zero other filesystem side effects. Under the new single-SuperTV scope, retiring the old nightly wrapper also retires this optional source feed refresh unless separately repurposed; that is acceptable to the operator.

Treat existing tasks `EPG-UA-6h`, `RU-Health-6h`, `v2-Nightly`, two disabled `RU-*` tasks as legacy retirement candidates, but **do not delete them before final successful Samsung cutover**. After cutover, disable first, verify, then delete task definitions and archive only the one confirmed rollback snapshot. Old scripts and test folders may be deleted only after confirming no remaining task/service refers to them.

**No code from `C:\ReservLampac` as a permanent task path after cleanup.** No separate UA/OrgUI manager in the final system. If future playlist uploads arrive manually, handle as a new single candidate in the manager and replace once verified, not as another project.

## Non-negotiable verified facts / no rediscovery checklist — 30 Nov 2026

**Stop asking the operator to re-discover these paths or reinstall the programs.** Treat every observed server result below as established, until there is an actual conflicting observation.

| Component | Confirmed fact | Verification |
|---|---|---|
| FFprobe | **INSTALLED** at `C:\IPTV-Manager\Tools\FFmpeg\bin\ffprobe.exe` | Operator's actual PowerShell output |
| Secondary FFprobe | `C:\IPTV-Manager\Tools\IPTVChecker\ffprobe.exe` | Operator's actual PowerShell output |
| Permanent StreamGate binary | `C:\IPTV-Manager\Tools\StreamGate-Pilot\streamgate.exe` | NSSM service registry `Application` |
| Permanent StreamGate config | `C:\IPTV-Manager\Tools\StreamGate-Pilot\config.yaml` | NSSM service registry `AppParameters` |
| Permanent NSSM service | `IPTV-StreamGate-Super` at 127.0.0.1:9186, legacy 3283 internal channels, status degraded | Health response |
| New pilot StreamGate | 127.0.0.1:9187, status OK, 1895 channels, 2/2 providers | Health response |
| Pilot M3U | `http://127.0.0.1:9187/playlist.m3u` returns HTTP 200, valid `#EXTM3U`, exactly **1895** `#EXTINF:` records, response **Byte[]** and 346851 decoded UTF-8 characters | Operator's PowerShell output |
| New approved pilot baseline | 1895 unique channels / 1349 approved backup streams; scanned earlier (historical alive results, not a Samsung playback proof) | Prior checker results |
| Named channel | `5 Канал HD UA` appears in the new M3U; **no confirmed successful video/audio test yet** | Operator's test |
| HTTP source providers | 9191 temporary pilot; 9190 existing source server | Inventory listeners |
| HTTPS | existing `lampa.v6.army` / Caddy routes target 9186 | Caddy lines supplied by operator |
| Disk inventory | `C:\IPTV-Manager\data\audit\latest-inventory.json`; 106.13 GiB free | Actual report |
| GitHub | Existing repo `ipvideocom-star/lampa-plugins`, this branch is staging only | Repo context |

**PowerShell diagnostic failure provenance:** previous `TEST_CHANNEL_NOT_FOUND` and `CHANNELS_FOUND: 0` were from parsing a Byte[] HTTP response incorrectly. A later `InvalidOperation: Expression after & ...` was from the assistant not passing a valid executable path into its background job. **These results do not establish that channel playback failed.** Never use these failed attempts as evidence the catalog is broken. Avoid ephemeral `$p` and `$c` variables across different PowerShell commands; use the absolute FFprobe path in every self-contained probe call. Never re-run installed-tool discovery.

**Unfinished work actually requested:** inventory the **content** of the 1895-channel M3U: precise group counts, no-group entries, duplicate names/tvg-ids, real UA and other allowed channels, EPG ID coverage and stream source mapping. The prior inventory was of DISK FOLDERS, not this channel audit. Reuse the already-served single M3U on 9187 for a **local metadata-only audit**—no redownloading #8/#14, no re-scanning 3718 upstream streams, no dumping token-bearing URLs into public logs/repo. Then get real Samsung picture/audio, finally cut over and clean.

**Governance:** deliver one complete self-contained command at a time if a server action is unavoidable; no more serial "find ffprobe" troubleshooting loops, no more new pilot names/branches/files without need. Preserve security: URLs and tokenized endpoints never pasted in public GitHub artifacts.

## Binding rule: real Lampac NG / Caddy / StreamGate / HLS / relay, never offline substitutions

The user's explicit mandatory acceptance test is a **real browser session through the currently installed Lampac NG / Lampa player, existing Caddy host `lampa.v6.army`, and existing StreamGate/HLS/relay chain**. The browser must receive the current running catalog and real playable video/audio, not a separately generated offline HTML, mock catalog, exported CSV, synthetic M3U or one-off review page.

Any previous suggestion of a self-contained `SuperTV-1895-Chrome-Review.html` is **REJECTED** as unsuitable for this test. Its metadata (counts) is a diagnostic snapshot only, never evidence that the live plugin/backend correctly lists groups or plays anything.

**Mandatory gate order:**
1. **Real Chrome + Lampac/Lampa:** with live published M3U via existing Caddy route, verify actual menu "Супертелевидение", channel categories / groups / names / duplicate handling / EPG, and playable image and sound for a small representative set, including `5 Канал HD UA`. Record real menu screenshots and selected channel outcomes.
2. **Real Samsung** through the same production HTTPS routes (including HLS resources): check image/audio and category switching.
3. **Finalize** single permanent StreamGate NSSM and source supply (no ephemeral pilot providers), then clean old catalogs/tasks and record disk savings.
4. **Daily ingestion** only after functioning TV, with approved manual M3U uploads allowed if repeatable upstream links unavailable.

**Known routing blocker:** existing `/stream/*`, `/resource/*` and `/iptv/samsung-hls/*` Caddy routes go to **old 9186**; new 1895-channel StreamGate is **pilot 9187**, whose `public_base_url=http://127.0.0.1:9187`. A `/resource/` URL from 9187 may not work when it is accidentally routed to 9186, because resource IDs are process-local. Browser must not be told that the new catalog is live via `lampa.v6.army` until the routing and public base URL have been deliberately aligned. Avoid setting `public_base_url` with a path prefix: upstream StreamGate's HLS rewriting overwrites the URL path with `/resource/{id}`, potentially routing to the wrong process.

**Next minimum action before cutover:** examine only the existing Caddy playlist/9190 handler and active/pilot YAML provider settings **without printing private URLs**, then perform ONE backed-up controlled migration of the existing 9186 to the 1895-channel data. Do not create a new host, production service, relay, application or pilot. Keep one rollback for a failed browser test. The operator explicitly accepts that old TV can be temporarily interrupted while correcting it.

## Actual operational state / one unified IPTV catalog (1 Dec 2026)

- **Confirmed production cutover success:** existing NSSM service `IPTV-StreamGate-Super` at `127.0.0.1:9186` now serves 1895 channels, 3244 sources, 2/2 healthy providers, status OK. Prior README mentions of 3283 at port 9186 are historical only.
- Existing Caddy localhost `9190` successfully serves `/super-primary.m3u` (1895 lines) and `/super-reserve.m3u` (1349 lines), both HTTP 200. Caddy config validated/reloaded successfully. HTTPS domain `lampa.v6.army` existing `/stream/*` and `/resource/*` routes reach production 9186.
- **One content catalog for every client and IPTV plugin**, including Chrome, Samsung Tizen and Android: identical IDs, names, groups, EPG and sources. Chrome is the *first real-world test device*, not a separate playlist/project. Transport URL differences for Samsung HLS aliases are permitted, but must use the same catalog and reach 9186, including `/resource` segments.
- The former `9187` pilot and `9191` provider are temporary and will be removed after verified acceptance; DO NOT add a new permanent service, web host, playlist branch or offline HTML.
- **Publication NOT DONE:** earlier command attempted to replace public `Supertelevidenie-219934d79859eb0723966291.m3u` via `[IO.File]::Replace($tmp,$dest,$null)`; PowerShell/.NET threw a path-empty exception. Handler should have restored prior destination from backup, but restoration has not yet been verified. **Do not claim published 1895 yet.** Avoid null backup argument on File.Replace.
- Next operation must publish canonical 1895-content view and Samsung HLS transport view from the **same actual** 9186 M3U, verify each HTTPS file, then check existing plugin configuration (which URL each uses) before real Chrome Lampa menu, groups and video/audio test. Do not silently assume all plugins point at one filename.
- Gate: Chrome through actual Lampac NG/Lampa/Caddy/StreamGate/HLS/relay -> Samsung and Android -> remove all previous SuperTV and UA/RU projects and tasks as operator approved -> final README and one rollback. No new mass URL scans.
## Confirmed live publication and immediate Chrome gate — 1 Dec 2026

**LIVE confirmed by operator:** StreamGate existing NSSM service `IPTV-StreamGate-Super` at 9186 now reports `status=ok`, `channels=1895`, `providers=2/2`, `sources=3244`. Existing Caddy localhost 9190 serves `super-primary.m3u` (1895) and `super-reserve.m3u` (1349).

**Both real published HTTPS lists now confirmed successful (HTTP 200, 1895 EXTINF each):**
- `https://lampa.v6.army/iptv/playlists/Supertelevidenie-219934d79859eb0723966291.m3u` — standard StreamGate HTTPS stream addresses.
- `https://lampa.v6.army/iptv/playlists/Supertelevidenie-Samsung-HLS-v1.m3u` — the SAME catalog and metadata, using Samsung `.m3u8` aliases mapped through the existing Caddy to the SAME 9186.

**Result shown:** `RESULT: COMMON_1895_CATALOG_PUBLISHED`. Previous failed `File.Replace` publication was superseded by successful publication of both real files; do not treat it as an ongoing blocker. Other older M3U files remain present until plugin references and playback have been confirmed.

**Immediate one real-user step:** open the user's EXISTING Lampa IPTV+ in Chrome (no invented HTML, no new external playlist, no test webserver), refresh, enter `Супертелевидение`, verify categories, actual count, select `5 Канал HD UA`, check image and sound. The publication success does **NOT** yet prove the installed IPTV+ plugin points to these M3U files; if Chrome still shows 3263/3066, inspect/edit the existing plugin config, not the already validated StreamGate or M3U. After confirmed Chrome, check Samsung/Android same content; only then remove obsolete pilots, tasks, M3U and duplicate scripts. User accepts interruptions to former non-working IPTV but rejects endless alternative versions.

**Hard rule:** one implementation in production, one rollback, no synthetic/offline catalog previews, no new trial catalogs/services, no re-search for installed ffprobe or re-scan of unchanged 3718 sources. Changes to common playlists must remain identical by channel metadata, except necessary HLS URL form.
## Actual Chrome Network diagnosis — 1 December 2026: repair live plugin then remove obsolete artifacts

Operator-provided Chrome screenshot showed IPTV+ still had **3066** channels, while production StreamGate and both public HTTPS playlists already have 1895. Chrome Network captured actual `GET https://lampa.v6.army/iptv/playlists/Supertelevidenie-Default-v3_4-2998.m3u?...` HTTP 200. This is an OLD playlist and proves the installed IPTV plugin is not yet referencing the current canonical published M3U.

One exact read-only search on user's server found that literal reference in:
- `C:\IPTV-Manager\public\playlists\Supertelevidenie-AllDevices-v3_4-2998.js` at line 2166 (candidate LIVE plugin asset; inspect/edit SAME file, do not create a new competing plugin).
- `C:\IPTV-Manager\Tools\CheckerBridge\SuperTV-CheckerBridge-v0.1.ps1`, `SuperTV-FullScan-v0.1.ps1`, `Tools\SuperTV\SuperTV-Workflow-v0.1.ps1`, and two older `Tools\SuperTV-Release-v3_7` restore scripts — **legacy code references** not evidence of active runtime. Evaluate for cleanup after cutover.
- `C:\ReservLampac\IPTVPlus\SuperTV-Plugin-Alpha-20261125-164432-365\HTTP-Verification.js` and `Supertelevidenie-AllDevices-v3_4-2998.js` — backup artifacts, not plugin production root.
- `C:\Caddy\logs\lampac-access.json` — log only, never alter source code based on its content.

**Do not misclassify the search results as multiple running plugins.** The working candidate in `public\playlists` must be updated to reference the **already published** canonical `Supertelevidenie-219934d79859eb0723966291.m3u` and existing Samsung HLS variant `Supertelevidenie-Samsung-HLS-v1.m3u`; keep SAME plugin URL/file while confirming Chrome. Verify browser source is current and count changes from 3066 to 1895. If it does not, investigate client cache or plugin wiring, not StreamGate or FFprobe.

**Cleanup follows the first real Chrome acceptance, not prior:** one exact rollback of JS + two M3U + StreamGate/Caddy configs; stop only confirmed pilot 9187/9191; retire legacy checker/release scripts, deprecated public M3U files and old tasks only after checking references. The desired result is ONE plugin, ONE 1895 content catalog (with a Samsung transport alias variant), ONE StreamGate service 9186, ONE refresh manager job and ONE rollback, all through existing Lampac NG/Caddy infrastructure. No deletion by broad wildcard; report exact candidates and disk delta.
## Security and boundaries

No private M3U, upstream URLs, credentials, bearer tokens, private logs or inventory containing secrets are committed to the public repo. Working Lampac, UA IPTV, Caddy routes and other shared services remain unchanged until a controlled and approved cutover.
