# تقرير الموجة P1 — مخطط Drift 201 (النسخة 2)

التاريخ: 2026-11-25. المرجع الملزم: `.agents/qa/schema_201_spec_v2.md`. لم أشغّل build_runner ولا أي أداة توليد، ولم ألمس أي `*.g.dart` ولا أي تعريف جدول. لا commit ولا push.

## 1) ما نُفِّذ في P1 (قبل هذه الجولة، من العامل السابق)
- **3 جداول جديدة**: `delivery_notes` (23 عموداً)، `delivery_note_items` (14)، `user_branch_permissions` (13) = 50 عموداً.
- **39 عموداً مضافاً** إلى جداول قائمة: `sales_invoices` 3، `sales_orders` 17، `sales_order_items` 4، `quotations` 11، `quotation_items` 3، `user_branch_access` 1. **الإجمالي 3 جداول و89 عموداً** (50+39) ويحرسه `test/structural/schema_v201_columns_guard_test.dart`.
- إزالة أصناف الحجوزات الخمسة من Drift مع بقاء جداولها فعلياً (§7)، `schemaVersion=201`، `kMaxSupportedSchemaVersion=201`، فقرة v201 في `database_schema_history.dart`، الصلاحيات (13 كوداً محذوفاً و17 جديداً)، ملفات `schema_v201.dart` و`database_sync_hardened_tables.dart` وغيرها.
- **التوليد**: نُفِّذ بدورة build_runner واحدة (`Built with build_runner/aot in 7416s; wrote 121 outputs`، السجل `D:\qa\logs\build_runner_p1_final_20261124_212730.log`). للتاريخ: عامل سابق مات بمهلة قبل تقريره، وأعاد القائد التشغيل بعد أن أنهى بالخطأ دورتين كانتا تعملان طبيعياً.
- **فرق `database.g.dart`**: 85,979 إضافة و85,671 حذفاً. عيّنات الفحص (قراءة فقط، `git diff -U0`): معظم الفرق **إعادة ترتيب** كلاسات موجودة (StockMovement، InventoryBalance، JournalEntry*، Safe، Employee، HeldOrder*، Setting، WorkOrder* ... تظهر في `+` و`-` بالأسماء نفسها لأن الجداول الجديدة والمنقولة غيّرت ترتيب الإعلان)؛ والكلاسات التي تظهر في `-` فقط: `TableReservation(sCompanion)` و`Booking*`؛ وفي `+` فقط الجداول الثلاثة وأعمدة الـ39. لم أقارن الملف سطراً بسطر.

## 2) ما أُصلح في هذه الجولة
1. `database_startup.dart`: إزالة استدعاء `retryResPartiesBackfill()` (§7-أ: الـbackfill حُذف مع الحجوزات)؛ `database.dart`: حذف استيراد `phone_normalizer` غير المستعمل؛ `ambient_permission_gate.dart`: حذف استيراد `permission_codes` غير المستعمل؛ `schema_v201.dart:346`: `const` (lint). أضفت سطراً أخيراً مفقوداً في `epoch_3_v196_v205.dart`.
2. **اختبارات تشير إلى أصناف محذوفة** (كانت 300+ خطأ تحليل). **حُذفت 19 ملفاً** خاصة بميزة الحجوزات المتقاعدة (مسار git قابل للاسترجاع): `bookings_*_test` (dao، status، reschedule، board_query، range_scope، check_constraints، v161_constraints، v161_upgrade)، `booking_*_test` (catalog_writes، deposit_client_push، deposit_money، reminder_scheduling، resource_employee_link، status_view)، `audit_b_acc004_booking_deposit_test`، `audit_b_data001_table_reservation_sync_test`، `permissions/bookings_view_grant_heal_test`، `integration/v196_reservation_parties_migration_test`، `integration_pg/reservation_parties_backfill_pg_test`. **قرار يحتاج مراجعة القائد**: الوثيقة لم تنص صراحة على حذف هذه الاختبارات (نصّت فقط على `table_reservation_push_wiring_test`، وهو غير موجود أصلاً).
3. **عُدّلت**: `picpos_bookings_retired_surfaces_test` (حذف الفروع التي تستعمل رموز/دوال محذوفة)، `defect_026_service_enforcement_test`، `table_tax_end_to_end_test`، `table_session_service_test`، `table_action_permissions_test`، `tables_action_rail_test`، `client_schema_handshake_test` (اختباران `skip` موثّقان «يُنجز في P2»).
4. **حرّاس بنيوية**: `attachment_blobs_stay_off_the_wire_test` و`modifiers_reach_every_device_test` (القائمة المصلَّبة انتقلت إلى `database_sync_hardened_tables.dart`)، `alter_table_sync_columns_guard_test` (خطوات v161/v162 متقاعدة)، `sync_column_membership_guard_test`، `pg_sync_hardened_tables_guard_test`، `sync_coverage_guard_test` (استثناءات P2 موثقة داخل الاختبار)، `migration_v167_operational_sync_test` (استبعاد الجداول الخمسة)، `permission_enforcement_coverage_test` (ملفا التعريف v201 ضمن `_definitionFiles`)، `schema_v201_migration_test` (عيب في المساعد `_NoUser`: كان `schemaVersion=0` فيمحو drift ختم user_version قبل قراءته).
5. `permission_master_entries_v201.dart`: شطب `sales_orders_approve` من `kV201UnenforcedPermissionCodes` لأنه صار منفَّذاً عبر `kSalesOrderApprovePermission`.
6. **`assets/i18n/en.json`**: 17 مفتاحاً جديداً لأسماء الصلاحيات (آخر سطر قُرئ قبل الإلحاق؛ لا تغيير غيره).
7. الثابتان (البند 4) كانا محدَّثين فعلاً: `kSalesOrderApprovePermission = PermissionCodes.salesOrdersApprove` و`kExpectedSalesOrderApprovePermission = 'sales_orders_approve'`، والحارس أخضر.

## 3) مقارنة §9-أ (قراءة الكود)
مطابق: وسوم `_safeMigrate` بالترتيب السبعة (delivery notes tables، user branch permissions table، sales document columns، schema ensure، permissions، finance manager branch link، retired tables marker)؛ البند 8 «لا DROP ولا نسخ عرابين» ملتزم؛ الأعمدة الـ39 بأنواعها؛ الفهارس العادية الخمسة والفريدة الأربعة بعد فحص التكرار؛ ملء `invoiced_qty` و`converted_qty` و`sales_order_id` و`original_invoice_id` و`branch_id`؛ منح الأكواد الجديدة وحدها (م-17) وربط المدير المالي (م-3)؛ العلامة وجرد `v201_legacy_deposits_baseline`؛ `ensureSchemaV201` في `onCreate` و`runBeforeOpen`؛ `schemaVersion=201`؛ `kMax…=201`؛ فقرة v201. **ملاحظة**: التكليف ذكر «ثمانية» وسوم والوثيقة والكود فيهما سبعة وسوم + خطوة 8 بلا وسم. لم أجد نقصاً في الترحيل والبذور.

## 4) نتائج البوابات (`run_full_gate.ps1` كل هدف على حدة)
- `dart analyze lib`: **0 أخطاء** (بعد الإصلاح). `flutter analyze lib`: ملاحظتان معروفتان فقط (purchase_returns_picpos_logic وsales_returns_picpos_logic). `dart analyze test`: 0 أخطاء (تبقى تحذيرات unused_import قديمة في ملفات لا أملكها). `tool/phone_e2e/*`: أخطاء استيراد حزم `picpos_*` غير موجودة — **سابقة وغير مرتبطة** (لم أعدّلها).
- العلامتان picpos وdefault، ملفات: `test/structural` كاملاً (picpos وdefault: exit 0)، `schema_v201_migration_test` (140–143ث، أخضر)، `schema_v201_real_encrypted_test`، `startup_oneshot_flags`، `accounting_*` و`ledger_*` و`consistency_invariants` و`synthetic_db_test` (small) و`migration_*` كلها و`api_routes_golden_test` و`role_grant_matrix_test` و`sales_order_approve_permission_guard_test` و`permission_enforcement_coverage_test` و`startup_repair_je_scaling_test`: **كلها exit 0**. ملاحظة تشغيلية: فشل `accounting_double_entry_test` مرة تحت default بخطأ تحميل sqlite3.dll (126) لأنني شغّلت سائقين متوازيين يحذفان DLL؛ أعدته منفرداً فنجح.
- لم أشغّل بعد آخر تعديل: بند structural تحت picpos أُعيد قبل تعديل `permission_master_entries_v201.dart` (سطر تعليق وشطب كود من مجموعة)، ثم أُعيد `permission_enforcement_coverage_test` وحده فنجح. **لم يُعد structural كاملاً بعدها.**
- **`tool/pg/run_http_e2e.ps1`: 63 ناجحاً، 1 فاشل (exit 1)**: `j11_delta_pull_http_test.dart` «J11.2 a sale rung on the cashier appears on the manager device…» برسالة «الصنف "صنف أ" غير متوفر في أي مستودع». **لم أحلّل السبب ولم أتحقق هل هو سابق لـ201** (السجل `D:\qa\logs\http_e2e_20261125_003555.log`). مسجَّل كبند مفتوح.

## 5) استثناءات «يُنجز في P2» (موثّقة داخل الاختبارات)
- `pg_sync_hardened_tables_guard_test`: الجداول الخمسة المتقاعدة ما زالت في `pullTables` بلا مشغّل (`_retiredStillInPullTablesUntilP2`)، والجداول الثلاثة الجديدة مصلَّبة لكن غير مسحوبة (`_hardenedButNotPulled`).
- `sync_column_membership_guard_test`: `_retiredUntilP2`.
- `sync_coverage_guard_test`: `DeliveryNotes` و`DeliveryNoteItems` و`UserBranchPermissions` في `_unsyncedBaseline` بحكم 🔴.
- `client_schema_handshake_test`: اختباران skip (`columnsAddedAt` و`table_reservations` في `client_schema_gate`).
- **ما يتبقى لـP2 بدقة**: تسجيل الجداول الثلاثة في `pullTables`/`_syncPullTables`/`namespacedTables`/`web_table_policy`؛ `kRetiredSyncTables` (رد فارغ ناجح) وإخراج الخمسة من `pullTables`؛ `columnsAddedAt[201]` (38 عموداً) في `client_schema_gate`؛ `permission_sync_bridge` و`lan_pairing_*` (`last_client_schema`)؛ `database_pg_parity` (`rawSqlManagedTables`)؛ مسارا 410؛ حرّاس `table_reservation_push_wiring_test` (غير موجود أصلاً).

## 6) ترقية القاعدة الكبيرة (نسخة معزولة من l3؛ الأصل لم يُمس، SHA مطابق لنسخة المختبر)
`D:\qa\owner_db_copy\synth-l3\runs\work4` (Prepare ← Upgrade ← Measure ← Compare ← check_invariants):
- **user_version 200 → 201**، `integrity_check=ok`، `foreign_key_check=0`، `phase6=complete`.
- الزمن: `openAndMigrateMs=42,607` (مقابل 2,234 لفتح بلا ترقية على 200)، `totalMs=57,850`، `phase6CompleteMs=44,401`؛ دورة flutter كاملة 194.5ث. (الترقية السابقة المذكورة: 57ث.)
- **Compare: `VIOLATION=0 REVIEW=11 ALLOWED=19` → PASS.** المسموح: الجداول الثلاثة والأعمدة الجديدة على الجداول الستة و`lan_paired_devices.last_client_schema`، 15 فهرساً و6 مشغّلات، مفاتيح settings الجديدة (`v201_*` الخمسة و`so_reservation_zeroed_done`). **REVIEW** (غير مخالفات، بلا حاجة لتعديل الأداة): `permissions` 275→279 (−13 محذوفة +17 جديدة)، `role_permissions` 774→789 (صفوف المنح)، بصمة المصفوفة، و`employee_history` 75→82 و`hr_job_titles` 0→8 (بذور إقلاع أحدث من القاعدة، ليست من 201 — **استنتاج لم أتحقق منه**). `compare_baselines` قبل التعريف دون تعديل ولم أخفِ فرقاً. القاعدة الاصطناعية لا تحوي حجوزات فلم يُختبر جرد العرابين/حذف الجداول عليها (اختبار الترحيل الحقيقي `schema_v201_migration_test` يغطيه).
- `check_invariants.ps1 -Dir …\runs\work4`: **`INVARIANTS failed=0 of 19`** (INV-05b gap=3.028 داخل السماحية).

## 7) تناقضات وملاحظات
- لا خطأ في تعريف جدول وجدتُه (لم أطّلع على كل التعريفات سطراً بسطر؛ الحارس البنيوي 3/89 أخضر).
- لا تناقض مع الوثيقة في الترحيل. «ثمانية وسوم» في التكليف مقابل سبعة في الوثيقة.
- لم أسجّل عيباً جديداً في `defects_register.md` (آخر رقم DEFECT-112)؛ فشل J11.2 يحتاج تحليلاً قبل تسجيله.

## 8) ما لم يتحقق / ما بقي
- سبب فشل J11.2 وهل هو سابق لـ201.
- إعادة `test/structural` كاملاً تحت العلامتين بعد آخر تعديل في `lib/core/permissions/permission_master_entries_v201.dart`.
- لم أشغّل حرّاس `table_reservation_push_wiring_test` (غير موجود) ولا اختبارات PG-only خارج `run_http_e2e`.
- لم أُنفّذ الجولة الكاملة `test/` (القائد).
- قد توجد اختبارات أخرى غير مشمولة بالقائمة تعتمد على الجداول المحذوفة وتفشل وقت التشغيل (التحليل خالٍ من الأخطاء، لكن SQL الخام على `bookings` لم أمسحه كله).
- ملفات المالك غير المتعقَّبة لم تُمسّ.
