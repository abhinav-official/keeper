# S9 plan: level C, Endpoint Security system extension (writing app name)

| Field | Value |
|---|---|
| Card | S9 |
| Status | Plan only. No app code in this step. |
| Date | 12 Dec 2026 |
| Rests on | D-002 (C target, B fallback), D-003 (record/noise), D-004 (store), D-008 (permission/scope/panel), S2 watcher, S3 store, S4 policy |
| D-002 lock | C is the target. B is the first step and the fallback. Apple must approve the Endpoint Security entitlement. If Apple refuses, Keeper stays at B and states that fact plainly. No level sees SIP closed paths. |
| D-003 lock | User file event = full record (path, time, size change, writing app name when system gives it). Noise path = count only. Text is read on demand at query time, not at watch time. |
| D-008 lock | Ask at first run. "What Keeper cannot see" panel stays live. Paused/excluded paths write no records. Keeper never claims full sight. |

## Goal

Add a macOS Endpoint Security system extension so Keeper can record the writing app name for allowed file changes. Keep FSEvents level B working. Use level C only when Apple has approved the entitlement and the user has approved the system extension in System Settings. If level C is not active, Keeper stays at level B and tells the user that fact in plain words.

## Scope (in)

- Plan the Endpoint Security system extension shape.
- Plan the Apple entitlement request as an external gate.
- Plan the B fallback and the plain words the app must show.
- Plan the event map from Endpoint Security to Keeper records.
- Plan store changes for `app_name`, migration, and old records.
- Plan the "What Keeper cannot see" panel changes for C limits.
- Plan tests that run with no entitlement and manual checks for Abhinav.
- List open questions for the CTO with a pick and a reason.

## Scope (out)

- No app code in this step.
- No claim that Apple approved the entitlement.
- No new watcher source other than Endpoint Security for C.
- No diff text, no file-content read at watch time.
- No cloud, no telemetry, no S10 polish.

## Current state (facts from code)

| Fact | Current value | Why it matters for S9 |
|---|---:|---|
| Record field for app name | `ChangeRecord.appName` exists and is `nil` at level B | S9 fills this field only when C gives a process name. |
| DB column for app name | `events.app_name TEXT NULL` exists in schema v1 | Old rows already allow `NULL`. No new column is needed for the first C build. |
| Watcher at B | `FileWatcherService` uses FSEvents and sets `appName: nil` | B stays as the fallback path. |
| Policy gate | `WatchPolicy.allows(path:)` checks paused/excluded/picked roots | C events must pass the same gate before write. |
| Noise gate | `NoiseRuleMatcher` returns a noise rule for noise paths | C events must pass the same noise rule before write. |
| Sight panel | `SightLimits.systemClosedRows()` shows SIP/system closed paths only | S9 must add C-specific limits to this panel. |
| Schema version | `StoreSchema.currentVersion = 3` | S9 may add v4 only if a real store need appears. The plan below picks "no v4 unless needed". |

## 1) Endpoint Security system extension shape

| Item | Plan value | Plain reason |
|---|---|---|
| Target product | One macOS app (`Keeper.app`) plus one Endpoint Security system extension target (`KeeperES.appex` or `KeeperEndpointSecurity.systemextension`) inside the same Xcode project | The app owns the user interface. The extension owns ES events. This is the normal Apple shape. |
| Extension type | System extension with Endpoint Security capability (`com.apple.developer.endpoint-security.client`) | Endpoint Security file events come to a system extension, not to the normal app process. |
| Runtime job | The extension receives ES messages, maps them to Keeper records, drops noise/blocked paths, then sends records to the app/store path by XPC | The extension must stay small. The app keeps store, index, chat and UI rules. |
| App job | The app installs/starts the extension, shows approval state, receives records, and runs B fallback when C is not active | The user controls the app. The app shows the truth. |
| IPC | XPC service name owned by Keeper (for example `com.keeper.endpoint-security.xpc`) | XPC gives a clear hand-off from extension to app. |
| Watch mode model | `watchMode = .levelB_FSEvents` or `.levelC_EndpointSecurity` (runtime state, not a fake claim) | The app must know which source is active. |
| Active rule | Use C only when (1) extension is installed, (2) user approved it, (3) Full Disk Access is granted, (4) ES client starts with no error | All four checks must pass. One missing check means B or paused. |
| Duplicate control | When C is active, do not also record the same path from B for the same event window | This avoids double rows. The plan picks one active source at a time. |
| B source | Keep `FileWatcherService` (FSEvents) unchanged as fallback | D-002 locks B as fallback. |
| C source | New `EndpointSecurityWatcherService` behind a small protocol (same sink shape as B) | The sink/store/index path stays the same. |

## 2) Entitlements, signing, notarization, and user approval

| Area | Plan value | Number / note |
|---|---|---|
| Apple entitlement request | Request `com.apple.developer.endpoint-security.client` from Apple for Keeper | This is an external gate. Do not claim approval. |
| Main app entitlement (planned) | App sandbox off for this desktop watcher build path as today; keep hardened runtime on for release; add system extension install entitlement as needed (`com.apple.developer.system-extension.install`) | Exact values must match the approved Apple profile. |
| Extension entitlement (planned) | `com.apple.developer.endpoint-security.client = true` in extension entitlements file | This works only with Apple approval and correct provisioning. |
| Signing | Both app and extension must use the same Apple Developer Team ID and valid signing identities | 1 team, 2 targets, 1 matching bundle-id family. |
| Provisioning | Use Developer ID / release profiles that include the approved ES entitlement | Debug can help local work, but release needs Apple-approved profiles. |
| Notarization | Notarize the app bundle that contains the system extension before outside release | Apple notarization is required for trusted distribution outside Xcode local runs. |
| User approval (System Settings) | User must approve the Keeper system extension in System Settings > Privacy & Security (or the system extension approval prompt) | The app cannot force approval. |
| FDA link | C still needs Full Disk Access for the sight Keeper promises | ES gives process-aware events; FDA still matters for protected file areas and for read/index work already in the app. |
| Install flow | First run or Settings shows one plain screen: "Keeper needs system approval to record app names." Button opens System Settings. App polls state and shows status. | No silent install. |
| Release block | Do not ship C as "active" until Apple approval, signing, notarization, and manual approval checks all pass | Missing one item means stay at B. |

## 3) Apple entitlement request (external gate)

| Step | Owner | What to submit / do | Proof Apple or system asks for | Wait / gate |
|---:|---|---|---|---|
| 1 | Abhinav | Request Endpoint Security entitlement for Keeper in Apple Developer account | Apple account access, Team ID, app purpose, bundle IDs, extension type | External gate. Apple review time is unknown. |
| 2 | Abhinav | Describe the product in plain words: Keeper records local file-change metadata to answer "what changed on my Mac" with file and date | Clear use statement; Apple may ask for more detail | External gate. Apple may ask follow-up questions. |
| 3 | Abhinav | Give Apple the bundle ID plan (app + extension) and confirm the extension is Endpoint Security client, not a kernel extension | Bundle IDs, target names, entitlement name | External gate. Must match Xcode project. |
| 4 | Abhinav | Accept any Apple terms for Endpoint Security use and follow Apple rules | Apple agreement / portal acceptance | External gate. No code can bypass this. |
| 5 | Abhinav + build | After approval, create/download provisioning profiles and sign both targets | Profiles that contain `com.apple.developer.endpoint-security.client` | Build gate. Without profile, signed C build is not valid. |
| 6 | Abhinav | Run notarization for the release build | Notarization success from Apple | Release gate. |
| 7 | Abhinav | Approve the system extension on a test Mac in System Settings | macOS shows extension approved/loaded | Manual gate on each Mac. |

**External gate statement (must stay true):** Apple must approve the Endpoint Security entitlement. Apple can refuse or take time. Keeper does not claim approval. Until approval and user approval are both done, Keeper stays at level B.

## 4) Fallback when C is not approved or not active

| Case | App behavior | User-visible words (plain) |
|---|---|---|
| Apple has not approved entitlement | Do not enable C build path for release. Keep B active. | "Keeper is at level B. Keeper records file changes, but it cannot record the writing app name until Apple approves the system extension." |
| Apple refuses | Keep B active. Do not retry as a hidden mode. | "Apple did not approve the system extension for Keeper. Keeper stays at level B. Keeper cannot record the writing app name." |
| Entitlement approved but user did not approve extension | Run B. Show pending approval state. | "System approval is needed to record app names. Keeper is at level B until you approve it in System Settings." |
| User removes approval or extension fails to start | Stop C, start B if B scope is allowed. | "The system extension is not active. Keeper is back at level B. App names are not being recorded now." |
| FDA not granted | Follow D-008/S4 state (ask, picked folders, or paused). | Keep existing D-008 words. Do not claim C. |

Rules:
1. No fake app name. The app name field stays empty (`nil`) at level B.
2. No fake "full sight" claim.
3. The panel and status line must name the active level: B or C.
4. B remains usable for S2-S8 features.

## 5) Event mapping (Endpoint Security -> Keeper record)

| ES event (`es_event_type_t`) | Use in S9 | Path source | Time source | Size source | App name source | Keeper action |
|---|---|---|---|---|---|---|
| `ES_EVENT_TYPE_NOTIFY_CREATE` | Yes | new file path | ES message time | `stat` after event when allowed | ES process executable/signing name | Make `ChangeRecord` with kind `created`, app name if known. |
| `ES_EVENT_TYPE_NOTIFY_WRITE` | Yes | target file path | ES message time | `stat` after event when allowed | ES process executable/signing name | Make `ChangeRecord` with kind `modified`. |
| `ES_EVENT_TYPE_NOTIFY_TRUNCATE` | Yes | target file path | ES message time | `stat` after event when allowed | ES process executable/signing name | Make `ChangeRecord` with kind `modified`, size may go down. |
| `ES_EVENT_TYPE_NOTIFY_RENAME` | Yes | destination path (and note source in debug only, not stored as text content) | ES message time | `stat` destination after event when allowed | ES process executable/signing name | Make `ChangeRecord` for destination with kind `renamed`. |
| `ES_EVENT_TYPE_NOTIFY_UNLINK` | Yes | target file path | ES message time | no file size after delete (`nil`) | ES process executable/signing name | Make `ChangeRecord` with kind `deleted`, size `nil`. |
| `ES_EVENT_TYPE_NOTIFY_CLOSE` | Yes, only when `modified` flag is true | target file path | ES message time | `stat` after event when allowed | ES process executable/signing name | Use as a stable "write finished" signal; drop unmodified close. |
| `ES_EVENT_TYPE_NOTIFY_OPEN` | No (v1 C plan) | file path | ES message time | n/a | process | Do not record. Too noisy and not a change record. |

Mapping rules:
1. **Allowed-scope gate first:** if `WatchPolicy.allows(path:)` is false, drop the event. Paused and excluded paths write no records (D-008).
2. **Noise gate second:** if `NoiseRuleMatcher` matches, record noise count only (D-003). No full record.
3. **Metadata only:** read file metadata (`size`, exists) when needed. Do not read file text at watch time (D-003).
4. **App name rule:** app name comes from ES process data. Preferred display value: app bundle name when available; else executable file name; else `nil`. Never guess.
5. **No fake app name:** if ES does not give a usable process name, keep `appName = nil`.
6. **Dedup rule:** close+write+truncate for one save can arrive as many events. Use a short dedup window (plan pick: 1 second per `path + kind + appName`) before writing.
7. **No `.git` full records:** `.git` stays noise by D-003/S8.
8. **Store path guard:** ignore Keeper store internal paths.

## 6) Store change: app name, migration, old records

| Item | Plan value | Reason |
|---|---|---|
| Existing field | Keep `events.app_name TEXT NULL` | Schema v1 already has it. |
| Existing model | Keep `ChangeRecord.appName: String?` | S2/S3 already carry it. |
| New data at C | Set `appName` when C event has a usable process name | This is the S9 feature. |
| Old records | Keep old rows as they are. `app_name` stays `NULL` when unknown. | D-002/D-003 say B has no app name. Old data must stay honest. |
| Migration | **No v4 schema migration by default.** Add v4 only if implementation finds a real need (for example an index on `app_name` or a `source` column). | Do not add schema churn without a real need. |
| If v4 is needed | v4 may add `source TEXT NULL` (`B_fsevents` or `C_endpoint_security`) and/or index `events(app_name)`. v4 must not rewrite old rows except safe defaults. | Source helps debug. It is optional. |
| Read path | UI/chat/index must treat missing app name as "unknown" and must not fail on `NULL` | Old and B rows remain valid. |
| Backfill | No backfill of app names for old rows | The old app name is unknown. Guessing is wrong. |
| Tests for migration | If v4 is added, test v3->v4 upgrade keeps old rows and `app_name` NULL. If no v4, test v3 DB still accepts C rows with app_name. | Store must stay safe across upgrades. |

## 7) What level C still cannot see (panel must name them)

| Limit | Why it remains | Panel text (plain) |
|---|---|---|
| SIP closed paths (`/System`, `/usr`, `/bin`, `/sbin`) | macOS System Integrity Protection blocks this. D-002 says no level sees SIP closed paths. | "Closed by macOS (System Integrity Protection). Keeper cannot see this path." |
| System-protected areas (for example `/private/var/db`) | macOS protects these paths. | "Protected by macOS. Keeper may not be able to see this path." |
| Folders you paused | User choice from D-008. | "Paused by you. Keeper does not record this folder." |
| Paths you excluded | User choice from D-008. | "Excluded by you. Keeper does not record this path." |
| Changes before Keeper starts or while Keeper is not active | No watcher source runs before start or while stopped. | "Keeper cannot record changes that happened when it was not running." |
| App name when level C is not active | B (FSEvents) does not give the writing app name. | "When Keeper is at level B, the writing app name is not recorded." |
| App name when macOS does not give a usable process name | Some events may not map to a clear app name. | "Some changes may not include an app name." |
| File text not read at watch time | D-003 rule. Watcher reads metadata only. | "Keeper reads file text later, only when needed for an answer. It does not read file text at watch time." |

Panel work in S9 build:
- Add a "Level" status row: `Level B (FSEvents)` or `Level C (Endpoint Security)`.
- Add a "Limits" row that states "Keeper never claims full sight."
- Add the C-not-active app-name limit row.
- Keep SIP/system/paused/excluded rows.

## 8) Test plan

### 8A. Unit tests that run with no entitlement

| # | Test | Pass condition |
|---:|---|---|
| 1 | Event mapping maps ES create/write/truncate/rename/unlink/close(modified) to `ChangeRecord` | Path, kind, time, size rule, and app name are correct. |
| 2 | Close event with `modified=false` is dropped | No record, no noise count. |
| 3 | Noise path from C event becomes noise count only | `receiveNoise` called; no full record; D-003 holds. |
| 4 | Paused path from C event is dropped | No record, no noise count; D-008 holds. |
| 5 | Excluded path from C event is dropped | No record, no noise count; D-008 holds. |
| 6 | Picked-folder mode blocks path outside picked root | No record. |
| 7 | App name is `nil` when process name is missing | Record is stored with `app_name NULL`; no crash. |
| 8 | B fallback mode sets app name to `nil` | Existing B behavior stays true. |
| 9 | Dedup drops duplicate event in 1-second window | One record stored, not many. |
| 10 | Store accepts C record with app name | SQLite row has `app_name` value; old NULL rows still read. |
| 11 | v3 DB opens without v4 migration (if no v4) | Store opens; existing data intact. |
| 12 | v3->v4 migration (only if v4 added) keeps old rows | Old rows keep NULL app_name; new rows accept app_name/source. |
| 13 | SightLimits includes C-not-active/app-name limit row | View model rows contain the new plain limit text. |
| 14 | Mode state: C unavailable => B active | Runtime state reports B; UI text says B. |
| 15 | No fake approval state | "Approved" is shown only from real system/extension state check. |

### 8B. Manual checks that need Abhinav

| # | Check | Who | Pass condition |
|---:|---|---|---|
| M1 | Submit Apple entitlement request for Endpoint Security | Abhinav | Request submitted; screenshot or portal status saved outside git. |
| M2 | After approval, install provisioning profiles and sign app+extension | Abhinav | Xcode signs both targets with approved profile. |
| M3 | Run app and approve system extension in System Settings | Abhinav | macOS shows Keeper extension approved; app shows C active. |
| M4 | Edit a file in an allowed folder and confirm app name appears | Abhinav | New record shows path, time, size change, and app name (for example TextEdit). |
| M5 | Pause a folder and edit a file there | Abhinav | No new record while paused. |
| M6 | Exclude a path and edit a file there | Abhinav | No new record for excluded path. |
| M7 | Turn extension off / remove approval and edit a file | Abhinav | App falls back to B; app name is not recorded; panel says B. |
| M8 | Check "What Keeper cannot see" panel | Abhinav | Panel shows SIP/system limits, paused/excluded, B/C limit, and "never claims full sight". |
| M9 | Notarize release build | Abhinav | Notarization passes for app containing extension. |

## 9) Manager review pass (gstack)

| Check | Result | Note |
|---|---|---|
| Serves heart.lock "why" | Pass | Writing app name helps answer "what changed, when, and by which app" on the user's Mac. |
| Scope fits one card | Pass | Plan covers C shape, gate, fallback, mapping, store, panel, tests. No S10 polish. |
| External gate is named | Pass | Apple approval is an external gate. No approval claim. |
| Fallback protects product | Pass | B remains active when C is not approved/active. |
| Risk called out | Pass | Approval wait/refusal, user approval step, event noise/dedup, and no fake app name are named. |
| User control kept | Pass | D-008 pause/exclude and plain sight panel remain. |
| Ship size | Pass with caution | Build should be split into small commits: schema/state, mapper, extension shell, UI/panel, tests. |

Manager decision: **go to CTO review, then build after approval.**

## 10) Engineer review pass (gstack)

| Check | Result | Note |
|---|---|---|
| Data model fit | Pass | `appName` already exists in record and DB (`NULL` allowed). Old rows stay valid. |
| Migration risk | Pass | Default is no v4. Add v4 only for a real need. No backfill. |
| Policy/noise order | Pass | Gate order is fixed: policy allow -> noise rule -> record/count. |
| D-003 noise rule | Pass | Noise paths still count only, even in C. |
| D-008 pause/exclude | Pass | Same `WatchPolicy` check before C record write. |
| Duplicate events | Risk, planned | ES can emit many events for one save. Use 1-second dedup window per path+kind+appName. |
| Source split | Pass | Extension emits events; app owns store/UI. XPC boundary keeps UI logic out of extension. |
| B fallback | Pass | FSEvents path stays and is selected when C not active. |
| App name truth | Pass | Missing process name => `nil`. Never guess. |
| Performance | Risk, planned | C can be noisy. Reuse noise rules, dedup, and batch writes (D-004). |
| Security/privacy | Pass | No file text read at watch time. No cloud. No fake full sight. |
| Testability without entitlement | Pass | Mapping, policy, dedup, store, and UI state tests run locally with fake ES messages. |

Engineer decision: **plan is buildable in small slices. Do not start build before CTO review.**

## 11) Open questions for the CTO (with my pick)

| # | Question | My pick | Reason |
|---:|---|---|---|
| 1 | When C is active, should B also run? | No. Run one source at a time. | Two sources can make duplicate rows and confuse size-change math. |
| 2 | Should S9 add a `source` column in DB? | Not now. Add only if debug needs it. | `app_name` is the user-visible need. A source column is extra schema work. |
| 3 | What app name string should we store? | Store app display name when easy to get; else executable name. | Users understand "TextEdit" better than a full path. Keep raw path out of UI. |
| 4 | Should we record `ES_EVENT_TYPE_NOTIFY_OPEN`? | No. | Open events are too noisy and do not mean a file changed. |
| 5 | Where should C status be shown? | In "What Keeper cannot see" panel and in a small status line. | D-008 already owns the truth panel. No new S10 UI work. |
| 6 | What is the first manual gate before any C release build? | Apple entitlement approval confirmation from Abhinav. | Without it, signed release work is blocked. |

## Stop condition

Stop after this plan is committed and pushed. Do not start S9 build. Wait for CTO review.
