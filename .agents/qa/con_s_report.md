# CON-S report: real «العمليات» tab + 30-day sales chart in «التقارير» (mobile_admin only)

Lane `D:\PICPOS-lanes\conS`, branch `lane/conS`, base `3771e590`. Nothing committed.

## 1. What was delivered
- **«العمليات»** is a real tab (`kHiddenTabs` is now empty). It reads `CloudManageClient.commandHistory` and shows:
  - the log grouped by day with Arabic/English month names (no `intl`), Arabic/English status badges, a status filter, a detail dialog (type, reference, branch, times, reason), and «إلغاء» for a `queued` command only (`cancelCommand`);
  - the next page on scroll with `before` = the last row's `created_at`;
  - the local pending commands (`admin.pendingCommands`, via `loadPendingCommands`) on top as «لم يُرسل بعد», without repeating those the log already has;
  - a 404 from an old server: the message «سجل العمليات غير متاح بعد من الخادم» plus the local pending commands;
  - an «آخر تحديث» badge. The server limits the log to this manager's own commands.
- **Notifications:** `NotificationCenter.observeCommands` raises «نُفِّذ أمرك» / «رُفض: السبب» (and «انتهت صلاحية أمرك») once per command, using a persisted seen-set keyed by `id|final status`. It also survives the 100-item cap and restarts; the approvals page's own event uses the same set. A user cancel and commands older than 8 days raise nothing. The open app reads the first page of the log on each 60 s re-read (`watchCommandLog`).
- **Chart in «التقارير»:** `SalesTrendSection` reads `snapshotHistory(kpi.today)` with `allBranches: true` for scope `all` and `branch: N` otherwise.
  - Every row passes `verifySnapshot`; a row that fails is not drawn and is counted in a note.
  - 30 UTC days; a day without a verified snapshot stays empty (never 0).
  - Values appear as text under the bars; the basis line is «صافي المبيعات قبل الضريبة · يومياً · <النطاق>».
  - An empty answer reads «لا بيانات لهذا النطاق». An old server (a single row), an error, or no client keeps the section hidden.
  - `kShowSalesTrend` was removed together with the old placeholder widget.
- **Bottom bar decision:** on a phone «الإشعارات» and «العمليات» share one tab, **«النشاط»**, with two inner tabs; the bar stays at 5 and «المزيد» (Settings) is unchanged. The tablet rail shows the 6 tabs separately. Deep links keep their indexes (3 → operations tab, 4 → notifications tab). Settings keys are untouched (`settings.openPairing` etc.). Reason: the «المزيد» route would have meant a second level inside Settings, and 6 tabs break the Material 3 limit.

## 2. Files
New: `lib/operations/{operations_controller,operations_format,operations_widgets,operations_page,command_log_watch}.dart`, `lib/screens/activity_page.dart`, `lib/reports/{sales_trend,trend_data}.dart`, `lib/l10n/operations_strings.dart`; tests `operations_page_test.dart`, `sales_trend_test.dart`, `operations_fixture.dart`. All new files ≤ 250 lines.
Changed: `admin_shell.dart`, `notification_center.dart`, `notifications_page.dart` (`embedded`), `reports_page.dart`, `report_data.dart`, `figure_widgets.dart`, `strings.dart` (`operationsSub` text corrected, new table merged), tests `shell_test`, `placeholder_status_test`, `reports_page_test`, `notification_center_test`, and the 8 golden PNGs.
Goldens: the nav bar changed (phone «النشاط», tablet rail adds «العمليات»), so `flutter test --update-goldens test/golden_test.dart` was run for that file only; it fails before the update and passes after.

## 3. Evidence (commands actually run in the lane)
- Baseline before any edit: `flutter test --no-pub` over `mobile_admin/test/*_test.dart` (no `e2e/`): **443 passed**. After: **489 passed**, 0 failed.
- `dart analyze .` in `mobile_admin`: no issues.
- Root `test/structural`: 1224 passed, 7 skipped. Root `test/security`: 194 passed. `dart run tool/gen_assistant_kb.dart --check`: exit 0 (its only printed line was the build-hooks line).
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conS -Base 3771e590 -FrozenFile ...` (no `-Fix`): FAIL=0, WARN=1 (other dart/flutter processes on the machine, not mine). Real diff: 19 files, +226/−150 (text, `--ignore-cr-at-eol --numstat` matches my work). New and changed text files are LF with no control characters.

## 4. Mutations (SHA-256 of the source verified identical after restoring; log `con_s_mutations.txt`, script `con_s_mutate.ps1`)
- M1 chart shows a row without a valid signature → `sales_trend_test` fails.
- M2 cancel button on a `done` command → `operations_page_test` fails.
- M3 «نُفِّذ» notification repeated on every refresh → `notification_center_test` fails.
- M4 a missing day fabricated as zero → `sales_trend_test` fails.
(The M4 failure was a test assertion, not a compile error; M1–M3 failed with exit 1, not inspected beyond the exit code.)

## 5. Not verified / limits
- No real phone, no visual inspection; no real server (fake transport only). No e2e (`test/e2e/`) run, as ordered. «النشاط» merge and the chart were checked by widget tests and the 8 regenerated goldens (dashboard only), not by eye.
- `CommandHistoryEntry.tryParse` (package, not mine) drops rows with an unknown status. So an unknown **status** cannot be shown "as is": the list shows a note «N عملية بحالة غير معروفة لم تُعرض» and does not crash. An unknown **type** is shown as written.
- The old-server rule for the chart is a heuristic: a single returned row ⇒ hidden. A new server that has only one stored day also stays hidden.
- Chart day = UTC date of the signed `asOf` and the window ends at the cloud's `serverTime` (or the phone clock); a desktop in a far time zone can shift a day.
- Notification «نُفِّذ/رُفض» from the log needs the open app (nothing arrives while it is closed, as in the existing note).
- `lib/screens/placeholder_page.dart` is now unused (left in place; not deleted).
- Incident: my first `apply_patch` (relative path) edited `D:\PICPOS-ERP\mobile_admin\lib\notifications\notification_center.dart` in the main tree by mistake. I reversed exactly that diff with `git apply -R` in the main tree (it was my only change there; `git status` of `mobile_admin` there is clean again) and redid the edit in the lane. Other dirty files in the main tree were not touched.
- Not run: `run_full_gate.ps1` (forbidden), e2e, `dart format` (not used on old files).
