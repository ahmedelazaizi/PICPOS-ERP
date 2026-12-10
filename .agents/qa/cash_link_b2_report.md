# الدفعة ب2 — مفتاح تشغيل الربط النقدي + تنبيه الاسم الحرّ (cash-link-b2)

الشجرة: `D:\PICPOS-lanes\cash-link-b2` (فرع `lane/cash-link-b2`، من `eba8a050`). لا commit ولا نشر.

## ما غُيّر وأين
| الملف | التغيير |
|---|---|
| `lib/presentation/settings_picpos/widgets/walk_in_cash_link_card.dart` (جديد) | بطاقة بمفتاحين: «ربط المبيعات النقدية بعميل نقدي» (`cash_link_walk_in_sales`) و«تنبيه الكاشير عند تطابق الاسم الحر» (`walk_in_name_match_prompt`). تقرأ/تكتب `1`/`0` عبر `settingsRepositoryProvider`، وتستدعي `invalidateCashLinkCache()` عند تبديل مفتاح الربط، وتسجّل في `activity_logs` (`logSettingsChange`: المستخدم + القيمة القديمة/الجديدة). مخفية كلياً لمن لا يملك `settings_edit` (رمز قائم، بتجاوز مدير النظام الذي يطبّقه `hasPermissionProvider`). على جهاز عميل (`isClientModeProvider` = `SyncInterceptor.isClientMode`) مفتاح الربط **معطّل مع سبب ظاهر**. نص التحذير الثابت حرفياً كما في المهمة. |
| `settings_picpos_sections_core.dart` (+10) و`settings_picpos_screen.dart` (+1 import) | البطاقة كبلوك جديد في قسم «البيع السريع». |
| `lib/services/walk_in_name_match_service.dart` (جديد) | `WalkInNameMatcher.find`: لا يقرأ شيئاً ما لم يوجد اسم/هاتف حر غير فارغ؛ ثم يقرأ الإعداد (مطفأ ⇒ لا استعلام)؛ ثم عميل حقيقي مختار ⇒ لا تنبيه؛ ثم استعلام واحد؛ والحكم النهائي مطابقة **تامة** (`ArabicUtils.normalize` للاسم، `samePhone` للهاتف) ومطابق **واحد** بالضبط. أي خطأ ⇒ `null` (البيع لا ينهار). |
| `lib/data/database/daos/walk_in_name_match_dao.dart` (جديد) | استعلام واحد (حدّ 20): عملاء نشطون، غير محذوفين، `system_role IS NULL`، ليسوا شركات توصيل، ضمن نطاق الفروع (نفس نمط منتقي العميل: `branch_ids`/`is_global`، نطاق فارغ ⇒ لا شيء). تضييق الاسم في SQL بنفس تطبيع `ArabicUtils` (REPLACE)، والهاتف بآخر 4 خانات. |
| `lib/data/providers/walk_in_name_match_provider.dart` (جديد) | `walkInNameMatcherProvider` (قاعدة البيانات + نطاق فروع المستخدم) كي لا تستورد الواجهة `data/database`. |
| `lib/presentation/widgets/dialogs/walk_in_match_prompt.dart` (جديد) | `promptWalkInNameMatch`: الحوار بالنص المطلوب وزرّي «نعم، سجّلها عليه» / «لا، متابعة بلا عميل»؛ الإغلاق بالنقر خارجه = «لا». (وُضع خارج `pos_picpos` لأن `web_entry_scope_test` يمنع وصول مسار الويب إليه.) |
| `picpos_pos_checkout.dart` (+10/-1) | نقطة البيع السريع: استدعاء واحد قبل `runWithOpenShiftPrompt`، ويمرَّر الناتج في `customerId: linkedId ?? resultCustomerId ?? …`. |
| `sales_invoice_dialogs.dart` (+3/-1) | فاتورة A4: نفس الاستدعاء قبل `_saveInvoice`، و`customerId: linked ?? partyId`. الحجم 39123 من سقف 39134 (لم يُرفع السقف). |
| `picpos_pos_screen.dart`، `sales_invoices_picpos_screen.dart` | سطر import واحد لكلٍّ. |
| `assets/i18n/en.json` | 12 مفتاحاً يدوياً في آخر الملف. |

الملفات المعدَّلة حُوِّلت يدوياً إلى LF؛ `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD` يطابق 7 ملفات متتبَّعة فقط (+ الجديدة غير المتتبَّعة). `verify_delivery.ps1` بلا `-Fix`: **FAIL=0 WARN=0**.

## قرارات تنفيذ (للعلم)
1. **«بلا عميل مُحدَّد»** = `customerId == null` **أو** «عميل نقدي» النظامي المختار (زرّ الاسم لمرة واحدة يظهر لهذين الحالين أصلاً، وفي A4 لا يظهر إلا مع «عميل نقدي»). أي عميل حقيقي مختار ⇒ لا تنبيه.
2. **لا تنبيه لبيع غير مسدَّد بالكامل أو آجل** (`method == 'credit'` أو المدفوع < الإجمالي): ربط بيع ناقص السداد بعميل يحوّل بيعاً مرفوضاً إلى دَين، وهذا قرار ليس لهذه الدفعة.
3. الاسم الحر يبقى مكتوباً على الفاتورة حتى بعد «نعم» (الطباعة تعتمد العميل الحقيقي حين يوجد، ولا أثر محاسبي له).
4. في A4 أُضيف `if (!ctx.mounted) return;` بعد الحوار (تفادياً لتحذير `use_build_context_synchronously`): لو أُغلق النموذج أثناء الحوار لا يُحفظ شيء.

## مسارات التنبيه
**مغطاة:** (أ) البيع السريع PicPos (`picpos_pos_checkout.dart`، F2/F4)، (ب) الفاتورة اليدوية A4 (`sales_invoice_dialogs.dart`) — المساران الوحيدان اللذان يحملان اسماً/هاتفاً حراً من الواجهة (`adhocCustomerName/Phone`).
**غير مغطاة وسببها:**
- الاستبدال والمرتجع السريع ومرتجع بلا فاتورة: القاعدة لا تربط المرتجع أصلاً (تصميم 3-هـ).
- الطاولات وتقسيم الفاتورة (`table_pos_operations.dart`، `split_*_dialog.dart`): لا حقل اسم حر في مسارها.
- سلة POS القديمة (`lib/presentation/pos/widgets/cart/cart_totals_panel.dart`): لا شاشة PicPos تستدعيها، ولم أمسّ مسارها.
- `/api/sales` و`/api/m1/pos/sales` (الهاتف/السحابة): لا واجهة كاشير، والاسم الحر يمرّ هناك كما هو (سؤال س11 في التصميم).
- مطابقة الهاتف تضيّق بآخر 4 خانات متجاورة؛ هاتف مخزَّن بتنسيق متقطّع جداً قد يفوت (النتيجة «لا حوار»، الجانب الآمن).
- لم أخترع حقلاً جديداً.

## الاختبارات (كلها جديدة، fail-first بالاستعمال: المطفأ/غير المصرّح لا يمرّ)
- `test/unit/walk_in_name_match_test.dart` (18): الإعداد المطفأ ⇒ لا قراءة ولا استعلام؛ لا اسم/هاتف ⇒ لا قراءة إعداد؛ اسم تام؛ هاتف تام بتنسيقات (`+20 …`، أرقام عربية)؛ تطبيع الهمزة والتاء المربوطة والياء والتشكيل (للطرفين)؛ جزئي ≠ تام؛ أكثر من مطابق ⇒ لا؛ اسم لعميل وهاتف لآخر ⇒ لا؛ «عميل نقدي» النظامي ⇒ لا؛ شركة توصيل مزروعة ⇒ لا؛ محذوف/معطّل/مورّد فقط ⇒ لا؛ نطاق الفروع (خارج/داخل/عام/فارغ)؛ خطأ ⇒ لا شيء.
- `test/widget/walk_in_cash_link_card_test.dart` (12): قراءة المفتاحين، الكتابة بالمفتاح الصحيح، `invalidateCashLinkCache` (مرة لكل تبديل ربط، صفر لمفتاح التنبيه)، سجل التدقيق (المستخدم/القديمة/الجديدة)، الإخفاء لغير `settings_edit`، التعطيل مع السبب على جهاز عميل، نص التحذير حرفياً، وتخطيط (فاتح/داكن × RTL/LTR × خط ×1.3 × عرض 360 بلا overflow).
- `test/widget/picpos_walk_in_match_prompt_test.dart` (6): «نعم» ⇒ المعرّف، «لا» والنقر خارجاً ⇒ `null`، لا مطابق/أكثر من مطابق ⇒ لا حوار، بيع غير مسدّد/إعداد مطفأ/عميل حقيقي ⇒ لا استعلام.
- `test/structural/walk_in_name_match_wiring_test.dart` (4): الاستدعاءان قبل الحفظ، البطاقة في القسم، الواجهة لا تستورد `data/database`.

### الطفرات (كل ملف أُعيد بالبايتات الأصلية؛ SHA-256 مطابق بعد الاستعادة في كل مرة)
| الطفرة | النتيجة |
|---|---|
| M1 المطابقة التامة ← `contains` | قُتلت (1 فشل) |
| M2 «مطابق وحيد» ← «أي مطابق» | قُتلت (2) — بعد استبدال `.single` بـ`.first` لأن `.single` كان يرمي فيلتقطه `catch` فتنجو الطفرة |
| M3 قيمة مفتاح التنبيه | قُتلت (2) |
| M3b البطاقة تقرأ مفتاحاً خاطئاً للربط | نجت أولاً (قيم متماثلة في الاختبار)؛ بعد جعل القيم غير متناظرة **قُتلت** (2) |
| M4 إظهار البطاقة لغير المدير (حذف حارس `canEdit`) | قُتلت (1) |
| M5 حذف شرط «مسدَّد بالكامل» | قُتلت (1) |
| M6 حذف نطاق الفرع | قُتلت (1) |
| M7 حذف «عميل حقيقي مختار ⇒ لا تنبيه» | قُتلت (2) |
| M8 حذف استبعاد `system_role` | قُتلت (1) |
| M9 مفتاح الربط غير معطّل على جهاز عميل | قُتلت (1) |

## التحقق (ما شُغِّل فعلاً)
- الجديدة: 40 اختباراً نجحت.
- القائمة التي تمسّ الملفات (بحث `test/**` عن `settings_picpos|picpos_pos_checkout|adhoc|cash_link|system_parties|sales_invoice_actions|pos_picpos|sales_invoice_dialogs|sales_invoices_picpos|…` عدا `*_pg_*` وstructural): **139 ملفاً، 1635 نجح، 1 تخطّي، 0 فشل**.
- `flutter test test/structural` كاملاً: **1164 نجح، 7 تخطّي، 0 فشل** (فشل أولاً `i18n_coverage_test` لنقص مفاتيح en.json و`web_entry_scope_test` لموضع ملف الحوار؛ أُصلحا).
- `dart analyze lib`: 0 أخطاء، 4 معلومات (لا شيء في ملفاتي؛ ظهر لي تحذير `use_build_context_synchronously` وعولج). `dart analyze test`: 0 أخطاء (340 معلومة/تحذير قائمة، لا شيء في ملفاتي).
- إعداد البيئة: `flutter pub get --offline` في الشجرة (يُنتج `.dart_tool` المتجاهَل فقط، لا تعديل في `pubspec`)، ونُسخ `sqlite3.dll` قراءةً فقط إلى `build\native_assets\windows\`.

## ما لم يتحقق / تنبيهات
- **لا فحص بصري**: لم يُشغَّل التطبيق؛ الحوار والبطاقة مُختبَران بـwidget tests فقط (لا لقطات).
- لم يُجرَّب شيء على PostgreSQL (استعلام `REPLACE`/`LIKE ?` مطابق لنمط منتقي العميل لكن لم أشغّله).
- مفتاح التنبيه `walk_in_name_match_prompt` قابل للتعديل من أي جهاز فيه `settings_edit` (لم يُقيَّد بالمضيف كما طُلب لمفتاح الربط فقط)؛ **وصوله لأجهزة الكاشير عبر مزامنة الإعدادات لم يُتحقق منه**.
- `cash_link_walk_in_sales` **ليس** في `kHostOwnedSettingKeys` (`services/sync/host_owned_setting_keys.dart`)، فيمكن نظرياً كتابته من عميل عبر API/مزامنة؛ الإخفاء في الواجهة لا يمنع ذلك. لم أمسّ الملف (خارج نطاق الدفعة) — أقترح بنداً لاحقاً.
- مفتاح الربط ما زال **قيد اعتماد المحاسب**؛ لا يُفعَّل في بيئة حقيقية.

## تصحيح بعد المراجعة
**المشكلة:** المفتاحان `cash_link_walk_in_sales` و`walk_in_name_match_prompt` كانا يُكتبان من جهاز عميل عبر `POST /api/settings` أو المزامنة الصاعدة، فيقلب العميلُ سلوكَ المضيف المالي (ربط الفواتير) دون سلطة المدير.

**الإصلاح (بنمط `isEditionConfigSettingKey`):**
- `lib/core/config/cash_link_gate.dart` (جديد، خالص): `kCashLinkSettingKeys` و`isCashLinkSettingKey`.
- `lib/services/sync/host_owned_setting_keys.dart` (+4/-1): `isEditionConfigSettingKey` تستدعي `isCashLinkSettingKey`. **لم يُضفا إلى `kHostOwnedSettingKeys`** (تحجب الهبوط أيضاً). الملف حُوِّل إلى LF.
- النتيجة: `postSettings` يرفضهما (`blocked`) ويدقّق الرفض كحرج، والهبوط بالمزامنة يعمل، والكتابة المحلية (`db.setSetting` وبطاقة الإعدادات) تعمل.

**اختبار جديد:** `test/security/cash_link_settings_not_writable_test.dart` (7): رفض المفتاحين مع حفظ غيرهما، الرفض لا يغيّر قيمة المضيف، `SettingSyncStrategy` الهابط يطبّق القيمتين، الكتابة المحلية، ليسا في `kHostOwnedSettingKeys` ومصنَّفان edition-config، تطابق القيم مع ثوابت التطبيق، تدقيق الرفض. (يحاكي `POST` بمستخدم `admin` كما في الاختبار القائم؛ الحجب مطلق على المسار الصاعد ولا يفرّق بين مضيف وعميل.)

**الطفرتان (SHA-256 مطابق بعد الاستعادة):** تفريغ قائمة المفاتيح ⇒ قُتلت (4 فشل)؛ فصل الدالة عن `isEditionConfigSettingKey` ⇒ قُتلت (4 فشل).

**إعادة التحقق:** 26 ملف اختبار (الجديدة + كل ما يذكر `isEditionConfigSettingKey`/`isHostOwnedSettingKey`/`postSettings`/`SettingSyncStrategy` بما فيها `edition_config_not_writable_test` و`host_owned_setting_keys_test`) ⇒ 223 نجح؛ `test/structural` كاملاً ⇒ 1164 نجح و7 تخطّي؛ `dart analyze lib`: 0 أخطاء (4 معلومات قائمة)؛ `dart analyze test`: 0 أخطاء؛ `verify_delivery.ps1` بلا `-Fix`: FAIL=0 WARN=0 (8 ملفات متتبَّعة).

**ما لم يتحقق:** هبوط مفتاح التنبيه إلى أجهزة الكاشير مُثبَت على مستوى `SettingSyncStrategy` فقط لا في بيئة مضيف+عميل فعلية. بند «غير مقيَّد بالمضيف» في قسم التنبيهات أعلاه حُلّ بهذا التصحيح.