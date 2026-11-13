# سجل «الإخفاقات المعروفة» — فرز كامل (Triage)

> المصدر: `D:\qa\full_suite_20261113b.log` (16,649 ناجح · 47 فاشل · ~244 متخطّى) على `HEAD f220aa76`، فرع `feat/invoice-designer-phase1-20261108`.
> المنهج: كل ملف فاشل شُغّل **منفرداً** (`D:\qa\logs\alone_*.log`، ملخّص `alone_summary.txt`) ثم صُنّف. لا يوجد «إخفاق مقبول دائم»: كل سطر إمّا **أُصلح** أو **وُسم opt-in ببيئته**.
> ⚠️ **حدود الإثبات (للأمانة):** لم تُشغَّل أشجار baseline نظيفة (`git worktree`) لأي ملف بسبب حدّ الوقت؛ «منذ متى» أدناه مستخرج من **تاريخ git وقراءة المصدر** لا من تشغيل baseline. الأعمدة المعلَّمة «(مصدر)» تعني ذلك.
> ⚠️ **تنبيه منهجي:** ملفان (`i18n_runtime_safety_test`, `permission_audit_invariants_test`) نجحا منفردَين وفي الشجرة الحالية — سبب فشلهما في السجلّ أن الشجرة **تغيّرت أثناء التشغيل** (التزام `f220aa76` الساعة 07:01 بعد بدء التشغيل 05:47 — عدّل `server_price_discount_guard.dart` و`permission` baseline). صُنّفا «STALE».

## ملخّص بالأرقام (28 ملفاً فاشلاً أصلياً / 47 حالة)

| الفئة | عدد الملفات | الحالات |
|---|---|---|
| PRODUCT-DEFECT (أُصلح في الكود) | 2 | label preview precision · contrast (display settings) |
| STRUCTURAL-CODE (مخالفة حقيقية في الكود أُصلحت) | 2 | dark_mode_guard · web_entry_scope |
| TEST-DEFECT (اختبار/حارس متقادم صُحّح مع تعليق) | 21 | انظر الجدول |
| ENVIRONMENT (opt-in موسوم) | 1 | desktop_cloud_e2e (Postgres) |
| FLAKY / STALE (ينجح منفرداً) | 3 | i18n_runtime_safety · permission_audit_invariants (STALE: أُصلحا بالتزام f220aa76 أثناء التشغيل) · e2e_fleet/f11 (FLAKY تحت الحمل، لم يكن في قائمة الفاشلة الأصلية) |
| مفتوح | 0 | — |

> أصناف التصنيف الفعلية: أرقام «الأصل الجذري» الثلاثة التي تفسّر معظم الحالات: **(أ)** دقّة العملة الافتراضية JOD=3 خانات (`AppConstants.decimalPlaces`، يوثّقها تعليق `app_constants.dart:39`: «الافتراضُ JOD/٣ ولا يُبدَّل») بينما اختبارات قديمة تثبّت خانتين؛ **(ب)** بوّابة `totals_mismatch` في `api_sales_post_support.dart:_verifySaleTotals` (الخادم يعيد حساب الإجماليات من البنود فترفض فاتورة بلا بنود تدّعي مبلغاً)؛ **(ج)** بوّابات الصلاحية الـAPI بلا استثناء للمدير (`api_user_context.dart:48-100`) فتحتاج الاختبارات منح `sales_create/sales_delete`.

## الجدول

| # | الملف | الحالات الفاشلة | الفئة | السبب الجذري (ملف:سطر) | دليل baseline | الإجراء | الحالة | المخاطر المتبقية |
|---|---|---|---|---|---|---|---|---|
| 1 | `test/integration/sales_void_blocked_by_return_api_test.dart` | 7 (كل حالات الإنشاء) | TEST-DEFECT | `createSale` يرسل `items: []` وإجمالي 100 ← `api_sales_post_support.dart:200-209` يردّ 422 `totals_mismatch` فيُقرأ `serverId` null؛ ثم 403 لغياب `sales_delete` (`api_user_context.dart:87`)؛ ثم `INSUFFICIENT_STOCK` | (مصدر) البوّابتان أُضيفتا بعد كتابة الاختبار | أُضيف: منح `sales_create/sales_delete` للدور، منتج بسعر 100 + رصيد 1000، بند حقيقي، و`expect(statusCode,200)` يكشف سبب أي فشل مستقبلي | ✅ أُصلح (14/14 ناجح مع #2) | **لا عيب API**: الاستجابة 422 المُشخَّصة صحيحة ومقصودة |
| 2 | `test/integration/idempotency_delete_test.dart` | 3 (DELETE → 403) | TEST-DEFECT | نفس (ج)+(ب): الفاتورة paid=0,total=0 تُعدّ «مدفوعة كلياً» فتدخل بوّابة `void_paid_invoice` الحرجة | (مصدر) | نفس المعالجة (فاتورة 100 مدفوعة 0 فلا تُفعَّل بوّابة الدفع الكلي) | ✅ أُصلح | — |
| 3 | `test/e2e_fleet/f02_data_flow_test.dart` (F2.1–F2.3) | 3 | TEST-DEFECT | (ب): `fleet_harness.dart sell()` و f02:124 يرسلان بنوداً فارغة بإجمالي | (مصدر) | `fleet_harness.dart`: منتج خدمة `FLEET-LINE` بسعر 1.0 على الرئيسي، و`sell` يبني بنداً بكمية=الإجمالي؛ f02 بند 25 | ✅ أُصلح (كل `test/e2e_fleet` ناجح في `batch4`/`batch5`) | الـharness مشترك: أي اختبار fleet جديد يستفيد |
| 4 | `test/e2e_fleet/f03_offline_test.dart` (F3.4) | 1 | TEST-DEFECT | (ب) عبر `fleet.sell` | (مصدر) | نفس تعديل الـharness | ✅ أُصلح | — |
| 5 | `test/e2e_fleet/f06_mirror_test.dart` (F6.4) | 1 | TEST-DEFECT | (ب) 422 `totals_mismatch` ظاهر في رسالة الاختبار | (مصدر) | نفس تعديل الـharness | ✅ أُصلح | — |
| 6 | `test/e2e_fleet/f11_known_defects_test.dart` (F11.3 في تشغيل لاحق) | 1 مرة في `batch4` (`syncFailed` أثناء `Fleet.build`) | FLAKY | فشل مزامنة جدول واحد أثناء إقران العميل تحت حمل (تشغيل متسلسل لـ ~120 ملفاً) — ينجح منفرداً وفي `batch5` | نجح في السجل الأصلي ومنفرداً | لا تغيير. **آلية الاشتباه**: منفذ/توقيت إقران LAN على الجهاز نفسه تحت حمل | ⚠️ يُراقَب (لم يُعرَّف السبب الدقيق) | متوسط: إن تكرر في الـfull-run فيُفتح بند |
| 7 | `test/e2e/desktop_cloud_e2e_test.dart` | setUpAll+tearDownAll | **ENVIRONMENT** | يحتاج Docker Postgres على `localhost:55432` (`test/e2e/support/e2e_cloud.dart`)؛ `SocketException errno=1225` | يفشل بلا Postgres دائماً | وسم `@Tags(['needs_postgres'])` + إعلان الوسم في `dart_test.yaml` بـ`skip` معلَّل. **تشغيله:** `flutter test test/e2e --tags needs_postgres --run-skipped` بعد تشغيل حاوية Postgres | ✅ opt-in موثَّق (يظهر كـ«skipped» لا مخفياً) | لا يغطّيه الـrun الافتراضي — يجب جدولته في CI ببيئة Postgres |
| 8 | `test/structural/dark_mode_guard_test.dart` | 1 (3 مواضع) | STRUCTURAL-CODE | `exchange_screen.dart:302,698` `Colors.black54` ثابت؛ `linked_devices_section.dart:453` خلفية QR بيضاء | التزام f220aa76 (شاشة الاستبدال) | `black54` → `colorScheme.onSurfaceVariant`؛ QR: علامة `// dark-ok:` بسبب (QR يحتاج منطقة بيضاء) | ✅ أُصلح | — |
| 9 | `test/structural/no_bare_client_write_submit_test.dart` | 1 (9 مواضع) | TEST-DEFECT (حارس متقادم) | regex بداية-السطر يلتقط `=> \n ClientWriteInterceptor.x(...)` (إرجاع) و`dispatchWrite(() => \n ClientWriteInterceptor…)` (ينتظرها) بعد تنسيق `dart format` — `client_warehouse_locations_repository.dart:26-54`, `purchases_repository_impl.dart:377,487,635,1191` | التزام 0314a506 | الحارس يتخطّى السطر المسبوق بـ`=>`/`=`/`return` مع تعليق | ✅ | لا يخفّف الفحص: النداء العاري الحقيقي ما زال يُلتقط |
| 10 | `test/structural/i18n_runtime_safety_test.dart` | 1 | STALE (نجح منفرداً) | كان `tr()` في سياق non-UI بـ`sale_permission_gate.dart` و`server_price_discount_guard.dart` (التعليق بسطر 32 يشير للحارس)؛ أُصلح أثناء التشغيل في f220aa76 | نجح منفرداً + `batch4` | لا تغيير | ✅ | — |
| 11 | `test/structural/receipt_no_dangling_labels_test.dart` | 1 | TEST-DEFECT (حارس متقادم) | `templated_invoice_service.dart:73` `kReceiptDecimalPlaces => AppConstants.decimalPlaces` هو **المصدر الواحد** الحالي، والحارس يمنع أي ذكر للثابت | commit 51f19ef0 (الدقّة تتبع العملة) | الحارس يستثني سطر التعريف الوحيد فقط | ✅ | تعليق الدوك في السطر 60-72 ما زال يقول «خانتان» (قديم، لم أعدّله) |
| 12 | `test/structural/report_screens_resolve_branch_scope_test.dart` | 1 | TEST-DEFECT (حارس متقادم) | `sales_report_detail_widgets.dart` ملف `part of` يحوي ودجتات عرض فقط؛ الحصر محلول في `sales_report_screen.dart:161,403,1176` | commit c0e6cf92 (FS-16 نقل) | أُضيف لـ`_notAScreen` مع السبب | ✅ | — |
| 13 | `test/structural/sync_coverage_guard_test.dart` | 1 (3 جداول) | TEST-DEFECT (قرار مكتوب ناقص) | `m1_pos_holds`,`m1_pos_hold_events` (SQL خامّ، `m1_pos_holds_schema.dart`)، `remote_commands` (`remote_commands_schema.dart`) بلا قرار مزامنة | جداول جديدة | سُجّلت في `_unsyncedBaseline`: الحجوزات 🟡 (قرار مالك: لا أثر مالي/مخزني — تحقّقت بالقراءة)، `remote_commands` ⚪ محلي | ✅ | **قرار مالك مفتوح**: هل يحتاج عميل مكتب رؤية حجوزات الهواتف؟ |
| 14 | `test/structural/web_entry_scope_test.dart` | 1 | STRUCTURAL-CODE | مسار الويب يصل `presentation/pos/services/scale_barcode_{config,encoder}.dart` عبر `barcode_print_dialog ← inventory_picpos_screen ← web_screen_registry` | commit a19b9014+ | نقل الملفين (Dart نقي) إلى `lib/domain/printing/` وتحديث 5 استيرادات lib و7 اختبارات؛ `scale_barcode_handler.dart` بقي | ✅ | الملفان مُنقولان بـ`git mv` (مجهّزان في الفهرس) |
| 15 | `test/unit/api_handler_perm_gate_grep_test.dart` | 2 (7 معالجات M1) | TEST-DEFECT (حارس متقادم) | معالجات `_m1Pos*` تُبوَّب عبر `_m1PosScope`/`_m1ShiftScope` (`api_routes_m1_pos.dart:16-47`, `api_data_m1_pos_shifts.dart:4-37`) اللذين ينادِيان `requirePermission(posAccess [+ salesCreate/صلاحية الوردية])` ويردّان 403 `pos_scope_denied` | commit M1 | الحارس يقبل `await _m1PosScope(`/`await _m1ShiftScope(` كبوّابة (تحقّقت أن كل معالج منها ينادي المُساعد أولاً) | ✅ | ملاحظة: `_m1PosShiftCurrent` ينفّذ `ensureM1PosShiftOperationsSchema()` قبل البوّابة (DDL بلا صلاحية — منخفض) |
| 16 | `test/unit/audit_safe_fixes_test.dart` | خطأ ترجمة | TEST-DEFECT | `rejectJournalEntry(..., {required reason})` (`accounting_dao_writes.dart:1850`) | تغيير توقيع | مرّرتُ `reason` وثبّتُ رسالة «مُرحَّل» حتى لا يمرّ الاختبار برفض صلاحية/سبب | ✅ (ناجح في `batch4`) | — |
| 17 | `test/unit/cli/admin_flags_test.dart` | 1 | TEST-DEFECT | بادئة `supportEnvFlag` تتبع البراند وقت الترجمة (`support_env.dart:8`)؛ الاختبار يثبّت `PICPOS_` والبناء الافتراضي ليس PicPos | بالتصميم | env بالبادئتين | ✅ | — |
| 18 | `test/unit/go_blockers_printed_totals_sum_test.dart` | 3 | TEST-DEFECT | (أ) يطبع 105.000 | commit 51f19ef0 | الأرقام المتوقعة عبر `AppConstants.decimalPlaces` | ✅ | — |
| 19 | `test/unit/print_pdf_test.dart` (إجماليّ الحراري) | 1 | TEST-DEFECT | (أ) | نفسه | نفسه | ✅ | — |
| 20 | `test/unit/shift_report_print_matches_screen_test.dart` | 2 | TEST-DEFECT | (أ) `resolveShiftValue` يستعمل `_docDecimals`؛ ليست عيب تنسيق منتج | نفسه | نفسه | ✅ | **سُئل: «25.000 عيب حقيقي؟» الجواب: لا** — سلوك JOD الموثّق |
| 21 | `test/unit/label_template_page_and_preview_test.dart` | 1 (+1 بعد الإصلاح) | **PRODUCT-DEFECT** | `label_item_sample.dart` يبني `LabelSample` بـ`decimals=2` (افتراضي `label_paint_plan.dart:40`) بينما الراسم المطبوع يستعمل `_docDecimals` (`template_barcode_labels.dart:209,226,233`) ⇒ **المعاينة 12.50 والورقة 12.500** | (مصدر) | `decimals: AppConstants.decimalPlaces` في `labelSampleForItem`؛ الاختبار يقارن بدقّة العملة | ✅ DEFECT-008 | `LabelSample.demo` (معاينة المصمّم) ما زال بخانتين — لم يُغيَّر |
| 22 | `test/unit/go_blockers_tax_rate_unit_mismatch_test.dart` | 1 | TEST-DEFECT | نصّ `listenManual(posDefaultTaxPercentProvider` صار على سطرين بعد التنسيق (`sales_invoice_dialogs.dart:433`) | تنسيق | regex يتسامح مع المسافات | ✅ | السلوك سليم (keep-alive موجود فعلاً) |
| 23 | `test/unit/numbering_seed_max_and_terminal_collision_test.dart` | 2 | TEST-DEFECT | (ب) 422 بدل 200 | (مصدر) | الإجماليات 0 لفاتورة بلا بنود | ✅ | — |
| 24 | `test/unit/permission_audit_invariants_test.dart` | 1 | STALE | الكود `purchases_return_delete` كان بلا فحص خادم؛ أُصلح في f220aa76 | نجح منفرداً | لا تغيير | ✅ | — |
| 25 | `test/unit/picpos_search_controller_fork_test.dart` | 2 | TEST-DEFECT | `searchBarcode` (مواضع الإضافة + بوّابة `isClientModeProvider`) نُقل إلى `part` `picpos_search_controller_barcode.dart:7` (ratchet) والاختبار يقرأ الملف الرئيسي فقط. **تحقّقت أن الخطّاف موصول فعلاً**: 3 استشارات `_resolveScanQuantity(product)` (سطور 181،213،378) وبوّابة العميل سطر 295 | commit 538ff0ec | الاختبار يقرأ الملفين | ✅ | — |
| 26 | `test/unit/picpos_pos_money_path_defects_test.dart` (SC-1) | 1 | TEST-DEFECT (+ كشف اختبار فارغ) | أوضاع الميزان opt-in (`scale_barcode_config.dart` `fromSettings`)؛ `_ScaleDs` يرجع null لكل الإعدادات ⇒ المعالج يرجع null قبل التحليل. **كان اختبار «الرفض عند سعر صفر» يمرّ فارغاً** | commit 538ff0ec | `scale_price_enabled='true'` في المصدر الوهمي | ✅ (الحالتان تمرّان فعلاً الآن) | — |
| 27 | `test/unit/print_font_test.dart` | 2 (a4/invoice ar/en) | TEST-DEFECT | `pw.BarcodeWidget` ينشئ كائن خط Courier تلقائياً (`pdf-3.12.0/lib/src/widgets/barcode.dart:255`) حتى لو استُبدل الخط ولا يُرسَم به حرف | سلوك المكتبة | يفحص خط **كل نص مرسوم** عبر `probePdf().allTexts` بدل وجود الكائن | ✅ | حارس الخطر الفعلي (نص عربي بـCourier) باقٍ بدقّة أعلى |
| 28 | `test/unit/spec_084b_self_heal_startup_test.dart` | 2 | TEST-DEFECT | `dart format` لفّ `RoleGrantPreflightService(\n this,\n).grantMissingDefaultsOnce()` (`database_startup.dart:1527`) | تنسيق | تطبيع المسافات/الفاصلة الأخيرة قبل المطابقة | ✅ | — |
| 29 | `test/widget/screens_contrast_audit_test.dart` | 1 (إعدادات العرض light) | **PRODUCT-DEFECT** | نص «العرض» 4.49:1 (<4.5 AA) على خلفية `primary α0.08` — `picpos_display_settings.dart:53` | (مصدر) | `α 0.08 → 0.04` | ✅ DEFECT-009 | شدّة بصرية أخفّ للزر؛ يلزم مراجعة تصميم |

## ما لم يُعدَّل عمداً

- `AppConstants.decimalPlaces` (الافتراضي JOD=3) — قرار موثّق، لم يُمسّ.
- جداول Drift، و`build_runner`، و`pubspec` — لم يُلمسوا.

## الملفات المعدَّلة (نُسخت أصولها إلى `D:\qa\backup-triage\`)

lib: `exchange_screen.dart`، `linked_devices_section.dart`، `label_item_sample.dart`، `picpos_display_settings.dart`، `scale_barcode_handler.dart`، + نقل `scale_barcode_{config,encoder}.dart` إلى `lib/domain/printing/` وتعديل استيرادات 5 ملفات.
test: انظر الجدول؛ `test/helpers/fleet_harness.dart`؛ `dart_test.yaml` (وسم `needs_postgres`).

## مجموعات opt-in (لا تظهر في تشغيل `flutter test` الافتراضي — تظهر «skipped» بسببها)

| الوسم | الملفات | التشغيل |
|---|---|---|
| `needs_postgres` | `test/e2e/desktop_cloud_e2e_test.dart` | `flutter test test/e2e --tags needs_postgres --run-skipped` (Docker Postgres :55432 و`dart` في PATH) |
| `pg` (قائم سابقاً) | `test/integration_pg/` | `melos test:pg` |

## نتائج التحقق (ما شُغِّل فعلاً)

| الأمر | النتيجة |
|---|---|
| تشغيل منفرد لكل الـ28 ملفاً (`alone_summary.txt`) | قبل الإصلاح: 25 فاشل، 3 ناجح (i18n_runtime_safety، permission_audit_invariants، no_bare بعد التعديل) |
| `batch4` (30 ملفاً مُعدَّلاً/متأثراً + `test/e2e_fleet`) | 221 ناجح، 4 فاشل ← 3 أخطاء ترجمة بسبب استيراد `scale_barcode_handler` (أُصلحت) + F11.3 مرة واحدة (FLAKY) |
| `batch5` (ما فشل في batch4 + contrast) | 61 ناجح، 0 فاشل، 4 skipped |
| `batch6`: `test/structural` كاملاً + `permission_enforcement_coverage` + `printing_characterization` + `desktop_cloud_e2e` | 930 ناجح، 1 skipped (الـe2e الموسوم)، 0 فاشل — يشمل `file_size_ratchet_test` و`i18n_coverage_test` |
| `flutter analyze lib tool` | 3 issues (الـ3 infos المعروفة) |
| التشغيل الكامل `flutter test test -r compact` → `D:\qa\full_suite_after_triage.log` | **بدأ في الخلفية — النتيجة تُلحق أدناه عند الانتهاء** |

## نتيجة التشغيل الكامل بعد الفرز

_(قيد التشغيل عند كتابة هذا التقرير — `D:\qa\logs\full_after.done` يظهر عند الانتهاء.)_
