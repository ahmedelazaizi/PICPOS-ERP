# LITE-2b — تقرير (أربعة بنود تتمم «لايت»)

الأساس: `003d62f4`، فرع `lane/lite2b`. لا commit. التعريف المرجعي: `D:\qa\lite_edition\lite_definition.md`.

## ملخص
راجعتُ كل تعديل بالقراءة والتشغيل. التنفيذ السابق مطابق للمطلوب في البنود الأربعة. وجدتُ عيبين فقط وأصلحتهما:
1. اختبار `lite2b_einvoice_obligation_test.dart`: اسما المستخدمَين `co`/`pl` أقصر من 3 أحرف فرفضتهما قاعدة `users` (8 اختبارات فاشلة) ← صارا `company1`/`plain1`.
2. نهايات الأسطر: الملفات الـ12 المعدَّلة كانت CRLF في الشجرة (الأساس LF) فرسب `verify_delivery.ps1` بـ12 FAIL ← حُوِّلت إلى LF. الآن: 12 ملفاً، +116/−6 فعلياً، `FAIL=0`.

## (1) ف-6 — تذكرة مطبخ من البيع السريع
- التعريف: `picpos_pos_invoice_actions.dart:284-285` (`onPrintKitchen: (_) {}`) و`picpos_pos_checkout.dart` بلا طباعة مطبخ — **يؤكد** وصف ف-6.
- المنفَّذ: `quick_sale_kitchen_print_policy.dart` (قاعدة خالصة): مطعم/كافيه (`industryImpliesTables`) ⇒ تشغيل افتراضي والمفتاح `pos_quick_sale_kitchen_print` بقيمة `0`/`false` يُطفئه؛ أي وضع آخر ⇒ إيقاف دائماً ولو كان المفتاح 1 (لا أثر على التجزئة).
- «نفس آلية الطباعة»: استدعاء `KitchenService.printKitchenOrders(invoiceId)` (طابعة تصنيف الصنف) — هي ذاتها التي يستدعيها `PosController.printKitchenOrders`. **ملاحظة:** طباعة الطاولات الفعلية تمر بـ`TableKitchenDispatch` (تفاضلي)، فلا تطابق حرفياً؛ اخترتُ الخدمة القائمة لأن فاتورة البيع السريع كاملة وليست فرقاً. لا خدمة ولا قالب جديد.
- لا ازدواج: نداء واحد `await _printQuickSaleKitchenTicket()` في `picpos_pos_checkout.dart` بعد نجاح الحفظ وقبل حلقة نسخ الإيصال (فلا يتكرر بتكرار النسخ). شاشة picpos لا تتعامل مع طلبات الطاولات (بحث `tableId|orderId|table_order` في `pos_picpos`: لا شيء سوى استرجاع المعلّق)، فلا تُطبع فاتورة طاولة ثانيةً. المرتجع والاستبدال لا يستدعيانها. فشل الطابعة يُبتلع فلا تسقط البيعة.
- الواجهة: `quick_sale_kitchen_print_card.dart` في قسم البيع السريع، تظهر لمطعم/كافيه ولمن يملك `settings_edit` فقط، وتسجّل التبديل في سجل النشاط.
- قبل: لا تذكرة مطبخ من البيع السريع. بعد: مرة واحدة لبيعة المطعم/الكافيه، صفر للتجزئة.
- تنبيه: `test/structural/kitchen_work_orders_from_tables_only_test.dart` (قرار 2026-08-18 «الطاولات وحدها تُحضَّر») يحرس **توليد أوامر العمل** لا الطباعة؛ نجح. هذا البند لا يُنشئ أمر عمل، فقط يطبع.

## (2) ف-7 — التوصيل
- التعريف: `feature_policy.dart:115` `deliveryEnabled:false` و`industry_tables_policy.dart:16-19` لا يشعله — **يؤكد**.
- المنفَّذ: `industry_delivery_policy.dart` + وصلة في `featureFlagsProvider` (`business_profile_provider.dart`): في «لايت» فقط `FeatureKey.posDelivery = industryImpliesTables(industry_mode)` (مطعم/كافيه تشغيل، غيرهما إطفاء صريح حتى لو خُزّن `true`). ملف `litePicpos` الثابت لم يُمَسّ؛ غير «لايت» يعيد نفس الخريطة. الجسر `AppConfig.updateFeatures` يوصله لزر التوصيل (`showDeliveryButtonProvider`) وقسم إعدادات التوصيل.
- بوابة الخادم `edition_route_gate.dart`: قواعدها (محاسبة/أصول/موارد بشرية/فوترة) لا تطابق أي مسار توصيل ولا جدول توصيل في `sync/pull`؛ مغطّى باختبار (`/api/delivery-notes`، `/api/regions`، `/api/delivery`، `/api/couriers`… كلها `null`). **لم أعدّل الخادم.**
- قبل: مطعم على «لايت» بلا إعدادات التوصيل. بعد: ظاهر ومفعّل للمطعم/الكافيه، مطفأ للتجزئة والغائب.

## (3) ف-11 — النُّدُل في «لايت»
- التعريف: `table_order_dialogs.dart:68,137` يقرأ `hrRepositoryProvider.getAllEmployees` — **يؤكد** (قائمة فارغة في «لايت»). الحوار المجمَّد لم يُعدَّل (اختبار يقرأ مصدره ويثبت ذلك).
- المنفَّذ: `hrRepositoryProvider` (`repository_providers.dart`) يرجع `LiteWaiterHrRepository` عند `EffectiveEdition.isLite` وإلا `HRRepositoryImpl` كما كان (الكاملة بلا تغيير، مختبَر: الراتب 777 يبقى).
- المصدر: المستخدمون النشطون غير المحذوفين الحاملون `tables_add_items` (رمز قائم؛ لا رموز جديدة)، مع حصر الفروع. **الاسم والمعرّف فقط**: الراتب 0 والهاتف والفرع وجهاز البصمة فارغة.
- **قرار تسجيل النادل في الطلب:** المعرّف المُرجَع هو `users.id`، ويمرّره الحوار كما هو إلى `TableSessionService.openTable(waiterId:)` فيُكتب في `table_orders.user_id` — وهو مفتاح أجنبي إلى `users.id` أصلاً، فلا تحويل ولا مخطط. (في الكاملة يمرّر الحوار `employees.id` إلى نفس العمود كما كان؛ سلوك قائم لم أمسّه.)
- قبل: قائمة فارغة فيُنسب الطلب للمستخدم الداخل. بعد: النُّدُل النشطون يُختارون بالاسم.

## (4) «ملزم بالفوترة الإلكترونية؟»
- في «الإعدادات» لا معالج التشغيل الأول: كتلة في `settings_picpos_sections_core.dart` قرب «معلومات الشركة» محروسة بـ`settingsCompany`، تظهر في «لايت» والكاملة.
- المفاتيح: `einvoice_obligation_status` (`not_obliged` الافتراضي | `letter_received` | `registered`) و`einvoice_obligation_letter_date` و`einvoice_obligation_registration_no`؛ التاريخ والرقم لا يظهران ولا يُخزَّنان للحالة الأولى. النص الثابت مطابق حرفياً (في البطاقة وفي `en.json` آخر الملف يدوياً).
- الحراسة: مجموعة `einvoice_obligation` في `kSensitiveSettingGroups` (صلاحية `settings_company` القائمة، لا رمز جديد) + تدقيق قبل/بعد عبر `screenSensitiveSettings`/`auditAppliedSensitiveSettings`؛ المحاولة المرفوضة تُدقَّق (`settings_change_denied`). الخدمة `einvoice_obligation_service.dart` ترفض الجهاز العميل وتتحقق من التاريخ `yyyy-MM-dd`.
- نمط المفاتيح المملوكة للمضيف: `isEInvoiceObligationSettingKey` داخل `isEditionConfigSettingKey` (تهبط بالمزامنة ولا تصعد)؛ عبر `POST /api/settings` تُحجب الثلاثة حتى لمن يملك الصلاحية (مختبَر).
- المزوِّد `einvoiceObligationProvider` (قراءة فقط) — اختبار بنيوي يثبت أن لا ملف في `lib` خارج البطاقة/المزوِّد/الخدمة/البوابة يقرأها، ولا شيء من وحدة الفوترة.
- تعديل `sec1_host_enforcement_test.dart`: إضافة حالة المجموعة الجديدة وإخراجها من الحالتين العامتين (لأنها تُحجب كمفاتيح مضيف قبل الفرز) مع تغطيتها في الاختبار الجديد.

## الاختبارات (كلها شُغِّلت عبر `flutter_serial.ps1`)
- `test/unit/lite2b_*` الأربعة: نجحت (بعد إصلاح أسماء المستخدمين؛ قبله 8 فاشلة في ملف الفوترة).
- 25 ملفاً قائماً مرتبطاً (sec1/sec3، edition، host_owned، industry، kitchen، quick_sale، einvoice، lite_edition…): `+215` نجحت.
- `test/structural` كاملاً: `+1200 ~7` نجحت (يشمل file_size_ratchet).
- `test/widget` ما اسمه يطابق settings|pos|sale (188 ملفاً، 4 دفعات): نجحت كلها.
- `dart analyze lib`: 0 أخطاء (4 info سابقة لا تخص ملفاتي). `dart analyze test`: 0 أخطاء (351 info سابقة).
- `dart run tool/gen_assistant_kb.dart` ثم `--check`: خرج 0، ولم يتغير أي ملف (لم أمسّ `signoffs.json` ولا نصوص البطاقات).
- `verify_delivery.ps1` بلا `-Fix`: `FAIL=0 WARN=1` (تحذير: عمليات dart لغيري تعمل).
- فحص الهوية (أسماء نماذج/أدوات) في الملفات المتغيرة: لا شيء. لا تغيير في pubspec/packages/server/database.dart/`*.g.dart`.

## الطفرات (استُعيد الملف بعد كل طفرة وتطابق SHA-256 قبل/بعد)
1. الحراسة: شرط وضع المطعم في `quick_sale_kitchen_print_policy.dart` ← `if (false)`: الاختبار فشل (قُتلت).
2. `industry_delivery_policy.dart`: `industryImpliesTables(...)` ← `true`: فشل (قُتلت).
3. `lite_waiter_hr_repository.dart`: `isActive.equals(true)` ← `false`: فشل (قُتلت).
4. `host_owned_setting_keys.dart`: `isEInvoiceObligationSettingKey(key)` ← `false`: فشل (قُتلت). (حراسة المجموعة الحساسة تغطيها حالة sec1 المعدّلة؛ لم أُجرِ طفرة منفصلة لها.)

## ما لم يتحقق
- لم أشغّل التطبيق فعلياً (لا طابعة مطبخ فعلية، لا تجربة يدوية للواجهة)؛ التحقق بالاختبارات فقط.
- لم أشغّل بقية `test/widget` (ما لا يطابق الاسم)، ولا `test/integration_devices` ولا `integration_pg`.
- طفرة منفصلة لمجموعة `einvoice_obligation` في `sensitive_settings_guard.dart` لم تُنفَّذ.
- لا تحقق من سلوك مزامنة المفاتيح الثلاثة بين جهازين فعليين.
