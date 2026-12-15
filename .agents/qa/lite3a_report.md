# LITE-3a (د-1 + د-2): عقد الإصدار وحمله في جلسات الخادم

**المنفِّذ:** فريق المطورين (Avalon). **الحالة:** منجَز (دون commit/push).

## (1) السلوك بعد التغيير
- `lib/services/api/edition_route_gate.dart`: `kLiteBlockedModules` = وحدات `_kRules` بلا تكرار وبترتيب ظهورها (`final List<String>` مشتقة بمجموعة `{for (final r in _kRules) r.module}`؛ لا قائمة ثانية)، و`editionInfoJson()` ترجع `{edition_effective, edition_blocked_modules}`: في «لايت» الوحدات الأربع (`accounting, fixed_assets, hr, einvoice`)، وفي «الكاملة» `full` وقائمة فارغة. الإصدار من `EffectiveEdition` (ترخيص/بناء) لا من الطلب.
- الدمج (إضافة فقط عبر `...editionInfoJson()`):
  - `POST /api/auth/session` (`api_auth_handler.dart`): `{token, userId, expiresInMs, edition_effective, edition_blocked_modules}`.
  - `GET /api/m1/wh/session` (`m1_wh/wh_read_handlers.dart`): الحقلان في أعلى الاستجابة بعد `serverTime`.
  - `policy` في `GET /api/m1/pos/bootstrap` (`routes/api_routes_m1_pos.dart`): الحقلان داخل `policy` فقط.
  - `api_handler.dart`: سطر استيراد واحد (الملف الأب لـ`part`).
- مثال (لايت): `{"token":"<t>","userId":1,"expiresInMs":43200000,"edition_effective":"lite","edition_blocked_modules":["accounting","fixed_assets","hr","einvoice"]}`؛ (كاملة): `"edition_effective":"full","edition_blocked_modules":[]`.

## الاختبارات المضافة
- `test/unit/edition_info_contract_test.dart` (عقد منع الانحراف)، `test/unit/auth_session_edition_test.dart` (خادم LAN حقيقي: session/wh/pos، لايت/كاملة، توافق، عدم قراءة الإصدار من الطلب).

## (2) الصلاحيات والقيود
لا رموز صلاحية جديدة؛ لا Drift/مخطط/`database.dart`/`*.g.dart`/`pubspec*`/`packages/**`/`server/**`/`mobile*/**`/شاشات مجمَّدة. المسارات الثلاثة تحتفظ ببوابات الصلاحية والنطاق كما هي (الحقلان يُضافان بعد اجتيازها). الإصدار من `EffectiveEdition` فقط؛ لا يُقرأ من جسم/رأس/استعلام (اختبارات صريحة). لا ملف تجاوز سقف `file_size_ratchet` (الإضافة 23 سطراً كلها).

## (3) الحالات
- لايت: الوحدات الأربع. كاملة: `full` وقائمة فارغة. توافق عكسي: لا حذف ولا تغيير نوع (`token/userId/expiresInMs` و`user/device/permissions/warehouses/serverTime` ومفاتيح `policy` كلها باقية ومُختبَرة).
- فشل الدخول (401) بلا حقول إصدار ولا رمز؛ مسار الدخول لم يتغير سوى إضافة الحقلين عند النجاح.
- ملاحظة: `edition_route_gate.dart` وحده يملك قواعد `_kRules`؛ وحدات `sync/pull` المحجوبة داخل القائمة بالاختبار.

## (4) النتائج الفعلية (عبر `D:\qa\tools\flutter_serial.ps1`)
- الجديدة: `edition_info_contract_test.dart` (8) + `auth_session_edition_test.dart` (10): كلها ناجحة (`+10: All tests passed` للثانية؛ الأولى ضمن مجموعة المرتبطة).
- المرتبطة القائمة + الجديدتان (13 ملفاً: edition_route_gate، lite2b، api_session_auth، api_auth_throttle، lan_device_pairing_and_scope، m1_pos_catalog_effective_tax، cond_grant_lan_pos_guard، warehouse_item_catalog، m1_wh_read_scope، api_handler_perm_gate_grep، conditional_grant_gate_structure): `+118: All tests passed`.
- `permission_audit_invariants_test.dart`: `+6` ناجح. `test/structural` كاملاً: `+1222 ~7` ناجح. `test/security`: `+194` ناجح.
- `dart analyze lib`: 0 أخطاء (4 ملاحظات غير أخطاء، لم أفحص أصلها)؛ `dart analyze test`: 0 أخطاء (351 ملاحظة، المخرج 2 لوجود تحذيرات/معلومات؛ لم أفصّلها).
- `dart run tool/gen_assistant_kb.dart --check`: exit 0.
- `verify_delivery.ps1` (بلا `-Fix`): FAIL=0 WARN=1 (عمليات dart تعمل لسبب الخلفية). الفرق الحقيقي 5 ملفات +23 سطراً بلا حذف؛ الملفات الخمسة حوّلتُها إلى LF (نسخة العمل كانت CRLF).
- الطفرات (بتطابق SHA-256 للملف `edition_route_gate.dart`): الأصل `37F5818C…D7CE`. طفرة 1 (استثناء `einvoice` من الاشتقاق) SHA `E736E95B…15C0` ⇒ فشل 4 اختبارات عقد. طفرة 2 (`full` دائماً وقائمة فارغة) SHA `6689D36C…8D31` ⇒ فشل 7 من 18. استُعيد الملف بايتاً ببايت من نسخة الذاكرة. تنبيه صدق: سكربت الطفرات لم يطبع تجزئة الملف (فشل `Get-FileHash` هناك)، فحُسبت التجزئتان بنفس التحويل خارجياً؛ تجزئة الأصل المطبوعة حالياً مطابقة للملف المستعاد.

## (5) الأثر
- تطبيقات الهاتف القائمة: `DeviceLanClient.login` يقرأ `token`/`userId` فقط (`packages/picpos_api_client/lib/src/device_lan_client.dart:113-120`، بحسب التصميم؛ لم أعدّه هنا) فتتجاهل الحقول الجديدة. **لم أتحقق** من `server_proxy_auth.dart:43` و`main_auth_port.dart:74` ولا من `WhSessionInfo.fromJson` أنها تتجاهل الزائد.
- لم يُنجز: استهلاك الحقلين في الحزمة/الهواتف (دفعة لاحقة بإذن)، د-3..د-10. لم أفحص أصل ملاحظات `dart analyze` الـ4/351.