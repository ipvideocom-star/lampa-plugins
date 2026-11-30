# Lampa / Lampac NG plugins and IPTV Manager

This repository maintains Lampa/Lampac integrations. The SuperTV migration is governed by a **single current plan**: [IPTV Manager v2 — Clean Rebuild](docs/IPTV-Manager-v2-CLEAN-REBUILD.md).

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

## Security and boundaries

No private M3U, upstream URLs, credentials, bearer tokens, private logs or inventory containing secrets are committed to the public repo. Working Lampac, UA IPTV, Caddy routes and other shared services remain unchanged until a controlled and approved cutover.
