# IPTV Manager v2 — Clean Rebuild (30 Nov 2026)

**Status:** Proposed design; NO deployment to Windows Server and NO deletions. This branch is not a production release.

## Goal

Replace the collection of SuperTV experiments with ONE supported pipeline for Windows Server 2022 and Lampa (Samsung Tizen / Android). The user explicitly wants all obsolete SuperTV test/staging files removed **after** the final solution works, and a clean end-state documented. No recurring full-catalog scans and no parallel permanent StreamGate processes.

## Existing facts (confirmed on the server)

- Production NSSM service: `IPTV-StreamGate-Super`.
- `Application=C:\IPTV-Manager\Tools\StreamGate-Pilot\streamgate.exe`
- `AppDirectory=C:\IPTV-Manager\Tools\StreamGate-Pilot`
- `AppParameters=-config C:\IPTV-Manager\Tools\StreamGate-Pilot\config.yaml`.
- Production listens on `127.0.0.1:9186`; `/healthz` reported 3283 channels, degraded.
- Isolated test listens on `127.0.0.1:9187`; `/healthz` reported 1895 channels, 2/2 providers healthy. Its transient PowerShell HTTP source server listens through HTTP.sys on `127.0.0.1:9191`; do NOT preserve this transient server in the final architecture.
- Caddy domain remains `lampa.v6.army`, routing existing `/stream/*`, `/resource/*` and `/iptv/samsung-hls/super-<ID>.m3u8` to 9186.
- Existing local Caddy input mapping: `C:\IPTV-Manager\Managed\StreamGateSuperInput` and local port 9190; inspect exact active Caddy route before reusing.
- Final new catalog derives ONLY from the 27.11.2026 community_content M3U #8 and #14, NOT the legacy catalog.
- 2036 unique candidate IDs, 1895 with at least one Alive, 1349 with two Alive, 141 without any Alive (excluded), based on ONE prior full scan. Source M3Us have 3718 filtered individual URLs. These results are a historical snapshot, NOT current playback assurance.
- Current client playback language (RU/UA) is not confirmed across the catalog. Do not claim otherwise.
- #14 original top-level EPG link: `http://epg.one/epg.xml.gz`; verify provider response and mapping before publishing. `tvg-id` may be absent from input #8.
- **Critical unmet prerequisite for daily upstream refresh:** durable/authorized feed download URLs for updated community_content #8 and #14 are **not recorded**. A dated exported file is not a refreshable subscription. Obtain feeds or explicitly mark the refresh unavailable; do not infer tokenized stream URLs as stable.

## One final architecture

```text
Authorized refreshable playlist feed #8 + #14
  -> IPTV Manager v2 (one catalog DB, deterministic matching and policy)
     -> stage candidate privately, filter language by evidence not guesses
     -> dedupe by stable normalized key (do not mix timeshift/versions)
     -> curated primary/reserve, stable stream IDs, topic groups
     -> keep last known good, diff report + human approval for publish
     -> atomically write 2 private provider M3U files
              |
     local static serving through the existing Caddy/9190 mechanism
              |
     ONE NSSM StreamGate service at 9186, exactly 2 M3U providers
              |
     existing HTTPS lampa.v6.army: /stream, /resource, Samsung HLS aliases
              |
     single production SuperTV catalog for Lampa/Samsung/Android
```

One distinct UA IPTV catalog remains separate and is NOT removed. Other Lampac, Plex, Caddy and unrelated services are out of scope.

### Data, location, and retention

- Product root remains `C:\IPTV-Manager`. Do not build another manager alongside it.
- Single private state directory, e.g. `C:\IPTV-Manager\data\supertv` for config, SQLite, source metadata and last-known-good.
- Stable production provider files under existing managed source root, TWO files only; keep EPG metadata in client-facing M3U, use artificial stable `tvg-id` strictly for StreamGate's multi-provider merge, keep broadcast EPG ID separately in DB.
- One staging workspace per candidate, not dozens; remove a successful staging workspace after promotion and verification.
- Reasonable bounded logs, archive limits, and no secrets printed to GitHub/logs.
- One external or offline emergency rollback artifact after clean migration, containing service/Caddy/config/provider state, with documented checksum. Do NOT delete it as 'junk'.
- No transient 9187/9191 processes or duplicate NSSM services when migration is complete.

### Lifecycle policy

1. **Inventory, no writes:** confirm occupied disk space, all IPTV-related directories, services, running processes, scheduled tasks, Caddy routes and exact dependencies. Treat unidentified files as **UNKNOWN**, not disposable.
2. **Quarantine plan:** classify each candidate as KEEP / MIGRATE / REMOVE AFTER CUTOVER / UNKNOWN. Show absolute path, size, last modification and reason; sensitive URLs/tokens excluded. Never clean all C:\ by wildcard.
3. **Promote once:** stage providers; verify 1895 catalog and 3244 source count without re-scanning 3718 URLs; validate StreamGate/Caddy config; record one rollback point; switch the EXISTING service and managed files via temporary atomic replacements with explicit permission.
4. **Playback check:** handful of Samsung and Android channels including UA, movie, sports, HLS playlist/segment; image, sound and EPG; check service start recovery (no full OS restart needed).
5. **Cleanup:** stop only obsolete pilot PIDs after verifying executable+command line, remove obsolete staging files / duplicate reports / draft ZIPs with confirmed path, retain minimal forensic logs and one rollback. Never delete original UA IPTV or shared dependencies.
6. **Record end state:** service args, provider IDs & source hashes, client URLs, inventory of files retained, scheduled tasks, owner, update procedure, rollback instructions, disk free before/after.

### Refresh rules

- Schedule once daily for source fetch, with timeouts, hash/format validation, defensive handling of changing expiring stream URLs and dynamic upstream paths. A URL that was Alive last week is not guaranteed today. Keep a rolling upstream snapshot, do not delete all content on source failure.
- No more full 3718 live URL scans. Check only changed sources and a limited sample, bounded concurrency and timeout; keep verified last-known-good when feeds cannot be fetched.
- A safe update can refresh an already-approved source's URL transparently only when identity and constraints match; **changes to production catalogs/Caddy/service still require user approval until explicitly enabled by the owner**.
- Rebuild client metadata and groups from a deterministic rulebook; foreign-language exclusions use actual supported data rather than nationality guess from name alone. Mark unresolved language for subsequent observation.
- Keep source feed addresses and credentials in private local configuration, never GitHub.

## Immediate work

The first required server action is READ-ONLY disk/dependency inventory; it must NOT alter installed services or delete anything. Next, review the resulting cleanup proposal. There is no safe basis to claim how much C: can be freed before inventory. 

Next owner-dependent requirement: provide or locate the refreshable URLs for M3U #8/#14. Without these we can run a static catalog, but cannot honestly promise daily upstream token refresh.

## Acceptance criteria

- Exactly one running permanent `IPTV-StreamGate-Super` service at 9186 and one stable local provider delivery mechanism (no pilot port 9191).
- Catalog contains **only 1895 approved baseline channels** or a later approved changed-source revision, with proper deterministic IDs, 1349 candidate reserves at the baseline.
- Existing HTTPS routes work on Samsung and Android, with verified sample picture/sound and EPG.
- One manager-owned scheduled job (no duplicate one-off tasks), bounded retention, explicit production publish controls.
- All obsolete SuperTV artifacts classified and removed **only after** verified cutover; one rollback retained, disk free delta recorded.
