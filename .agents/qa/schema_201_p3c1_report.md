# تقرير P3-ج1 — إذن التسليم من الطرف إلى الطرف (schema 201 §2)

لا commit ولا push. لم يُمسّ جدول Drift ولا `database.dart` ولا ترحيل ولا `*.g.dart`، ولا build_runner.

## ما نُفِّذ
- **الخدمة/DAO** `lib/services/delivery_note_service.dart` (بدل `@DriftAccessor`/part جديد: ممنوع تعديل `database.dart`): `issue` و`confirm` و`cancel` و`loadInvoice` و`loadNote` و`listNotes` و`searchInvoices`. المتبقي = المطلوب (كمية السطر − المرتجع بالصنف/الأساسية عبر `allocateReturnedToLines`) − Σ qty أذون غير ملغاة وغير محذوفة (مسلَّمة ومفتوحة)؛ `FOR UPDATE` على صف الفاتورة على PG؛ ترقيم `allocateDocumentNumber(prefix:'DO-',width:7)` داخل المعاملة؛ التأكيد يعيد الفحص؛ الإلغاء بسبب إلزامي (≤500) والحالة تبقى `not_delivered`؛ المسلَّم لا يُلغى؛ تكرار `clientRequestId` يعيد الإذن نفسه. لا `adjustStock` ولا `createJournalEntry` ولا كتابة على مخزون/قيود/أرصدة.
- **المسارات** `lib/services/api/api_delivery_notes_handler.dart` + `routes/api_routes_delivery_notes.dart` (مسجَّلة في `api_handler.dart`): `GET /api/delivery-notes`، `GET /api/delivery-notes/<id>`، `POST /api/delivery-notes`، `POST …/<id>/confirm`، `POST …/<id>/cancel`، ومسارا قراءة إضافيان لازمان لوضع العميل: `GET …/invoice-search` و`GET …/invoice/<id>` (قبل `/<id>`). لا PUT/DELETE. الكودان `delivery_notes_view/issue/confirm/cancel` بـ`requirePermission(..., documentBranchId: فرع الفاتورة/الإذن)` (أول استعمال حقيقي). Golden محدَّث.
- **قاعدتا الفاتورة**: `requireNoActiveDeliveryNote` في `sales_invoice_edit_dao.dart` تُستدعى من `assertSalesInvoiceVoidable` (إلغاء/حذف) و`updateSalesInvoice`/`requireNoSalesReturnForEdit` (تعديل) — حتى تحت `open`، الرسالة «ألغِ إذن التسليم أولاً» (`kDeliveryNoteBlocksInvoiceMessage`، وتُعامل فشلاً دائماً في `isTerminalBusinessConflict`).
- `DO-` أُضيف لاستثناء `auditNumberingGaps` (`database_numbering.dart`).
- حالة `delivery_notes`/`delivery_note_items` في `offline_sync_worker_replay_admin.dart` (تسجيل وطيّ بدل `StateError`).
- المستودع `data/repositories/delivery_note_repository_impl.dart` (+`delivery_note_json.dart`) ينفّذ الميناء محلياً (بفحص الصلاحية بفرع الفاتورة) أو عبر HTTP على العميل؛ `data/providers/delivery_note_providers.dart`.
- **الصلاحيات**: الأكواد الأربعة كانت معرَّفة في P1 (الاسم الفعلي `delivery_notes_issue` لا `_create`)، لم يُعرَّف شيء مكرر؛ أُزيلت من `kV201UnenforcedPermissionCodes` وحُدِّث `permission_nontoggleable_registry_test` (16→12).
- **الواجهة (تعديل الموجود)**: النموذج صار حالتين (`DeliveryNoteStatus{notDelivered,delivered}` + علامة `cancelled`)؛ إصدار (F9) ثم تأكيد/إلغاء بحوار سبب إلزامي؛ قفل كل شيء بعد الإصدار؛ تقدّم التسليم (متوسط نسب الأسطر، من المؤكَّد فقط) في شريط الفاتورة؛ شرائح الأذون السابقة بالحالات الجديدة؛ المندوب للقراءة فقط. شاشة جديدة `presentation/delivery_notes_picpos/screens/delivery_notes_screen.dart` (قائمة + فراغ + نموذج) بـ`PermissionGuard`، مسجَّلة تحت «إدارة المندوبين» كـ`ScreenId/AppScreen.deliveryNotes(98)` (شاشة في مجلد فرعي لأن حارس `delivery_note_form_test` يمنع أي استيراد `data/` في المجلد نفسه). 37 مفتاحاً أُضيفت يدوياً في آخر `en.json`.

## ما حُذف من الواجهة القائمة (بدليل §2)
`DeliveryPrepStatus`/حقل «حالة التجهيز»، حالتا `draft`/`approved`/`cancelled` كحالات، «حفظ مسودة»، «اعتماد»، `approveNote/saveDraft/saveAndApprove`، `approvedNotes`. اختبارات شارة «مسودة/معتمد» و«حفظ مسودة» و`DeliveryPrepStatus` استُبدلت بما يقابلها (حالتان، إصدار، قفل). `peekNoteNumber` أُبقي. زر «طباعة معاينة» يظهر فقط إن `supportsPreview` (المستودع الحقيقي: false — لا مُصيِّر طباعة).

## النتائج (البوابة الرسمية، كل ملف على حدة)
- ملفات جديدة/محدَّثة تحت picpos **وdefault** كلاهما ناجح: `delivery_note_service_test` (19) و`delivery_note_routes_test` (13: HTTP حقيقي، منع فردي بفرع الفاتورة مقابل فرع آخر حتى مع فرع جهاز مخالف، لا PUT، لا outbox، تزامن DO-) و`delivery_note_draft_test` (49) و`delivery_note_form_test` (38) و`workflow` (26) و`quantities` (14) و`keyboard_layout` (19) و`delivery_notes_screen_test` (8) و`screenshots` (28) و`p2_delivery_note_grant_sync_test` (4، أُضيف اختبار إصدار→تأكيد→إلغاء على المضيف ثم سحب دلتا للعميل) وgolden المسارات (3) وcoverage الصلاحيات (5) وnontoggleable (3).
- `test/structural` كاملاً: 956 ناجح تحت picpos وdefault (بعد إصلاح i18n وwithBroadcast وتحديث `rep_distribution_screen_wiring_test` لإضافة `deliveryNotes`).
- بعض ملفات الجولة الموسّعة تحت picpos فقط (19 ملفاً: api_permission_guards، invoice_edit_policy_api_p3a، sales_return*، sales_void*، schema_v201*، edit_guard_live_path، cumulative_returns_cap، numbering_serial، p3a_invoice_lock، qa_sales_return*) ناجحة.
- `tool/pg/run_http_e2e.ps1`: 64 ناجح، exit 0. `flutter analyze lib`: بلا أخطاء (إشارتا info سابقتان لملفين غير ملموسين). `dart analyze test`: 0 أخطاء (319 info/warning قائمة).
- اختبار الطفرة: حذف `documentBranchId` من الإصدار أسقط حالة 002 (ثم أُعيد الكود).
- اللقطات في `D:\qa\screens\p3c1\` (1366 و1920 وغيرهما): `26_main_screen_list_1366.png`، `27_main_screen_list_1920.png`، `23_issue_partial_1920.png`، `20_confirm_1366.png`/`21_confirm_1920.png`، `22_cancel_with_reason_1366.png`، `24_over_remaining_1920.png`/`03_over_remaining_1366.png`، `25_prior_notes_progress_1366.png`، `28_empty_state_1366.png`، `01_empty_1366.png`، `14_delivered_readonly_1366.png`، `15_cancelled_readonly_1024.png`، `16_conflict_1366.png` وغيرها (28 ملفاً).

## ما لم يتحقق (بصدق)
- الجولة الموسّعة (delivery_note*/sales_invoice*/sales_return*/permission_*/role_*) **لم تكتمل**: أوقفتُها بعد 19 ملفاً لضيق الوقت (≈99 ملفاً × علامتين). لم يُشغَّل تحت default غير ما ذُكر؛ ولم تُشغَّل بقية ملفات permission_*/role_*/rep_*/nav وملفات PG المنفصلة. الجولة الكاملة عند القائد.
- لم يُجرَّب `FOR UPDATE` على PG (التزامن اختُبر على SQLite)؛ ولم تُجرَّب الشاشة عبر عميل شبكة حقيقي ولا من «إدارة المندوبين» تشغيلياً (فقط التسجيل واختبارات الشاشة).
- مرحلة المزامنة: اختبار دلتا على SQLite بين قاعدتين فقط.

## تناقضات تحتاج قرار
1. مثال القائد «إذن 6 ثم مرتجع 3 ⇒ يُرفض التأكيد»: ينطبق فقط إن كانت الفاتورة 6 (متبقي المطلوب 3 < 6). مع فاتورة 10 يبقى المطلوب 7 ≥ 6 فيُقبل. اختُبرت الحالتان (005 و006). التأكيد يقارن كمية الإذن بالمتبقي **دون الإذن نفسه** (وإلا رُفض كل تأكيد).
2. DEFECT-123: لا عمود مندوب على `sales_invoices`؛ المندوب مشتق من طلب البيع المصدر.
3. DEFECT-122: مرتجع صنف غير متتبَّع المخزون لا يظهر في المطلوب (اختبار 019 يوثّق السلوك الحالي).
4. تقدّم التسليم متوسط نسب الأسطر (لا مجموع كميات بوحدات مختلفة) — قرار تصميم أحتاج تأكيده.
5. قناة الإذن على هاتف المندوب: لم تُبنَ (ش-2 للشركة).
