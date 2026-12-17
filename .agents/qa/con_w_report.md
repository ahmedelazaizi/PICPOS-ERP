# CON-W — خادم + حزمة لقطة `ops.recent` (فريق المطورين / Avalon)

الفرع: `lane/conW` من `5f19952a`. الحالة: منجز بالكامل.

## تنبيه نشر
**الخادم قبل المكتب والهاتف.** الخادم القديم يرفض الطلب كله بـ `unknown_snapshot_kind` إذا دفع مكتب جديد لقطة `ops.recent`.
ملاحظة للمكتب: حد الخادم 200 عنصراً في الطلب الواحد (`maxSnapshotItems`)؛ لقطة `ops.recent` تضيف (1 + عدد الفروع) عنصراً إلى كل دفعة، فعلى المكتب ألا يتجاوز مجموع عناصر الدفعة 200 (أو يقسّمها). حجم الحمولة 50 صفاً ≈ 12 ك.ب ≪ 512 ألف حرف، والجسم ≪ 10 م.ب.

## 1) ما الذي تغيّر
- `server/lib/src/service/admin_service.dart`: سطر واحد في `kindCodes`: `'ops.recent': [Perm.dashboardSalesToday]` (رمز موجود)؛ لم يُضف إلى `dailyKinds`. `canRead`/`storeSnapshots`/`snapshots` دون تغيير: النص الحر `kind` يُقبل ما دام في الخريطة؛ لا فحص لحقول الحمولة.
- `packages/picpos_api_client/lib/src/manage_client.dart`: `SnapshotKinds.opsRecent = 'ops.recent'` (لا قائمة «كل الأنواع» في الحزمة لتُدرج فيها؛ `approvals` تخص الموافقات فقط).
- `packages/picpos_api_client/lib/src/ops_recent.dart` (جديد، مُصدَّر): `OpsRecentTypes`, `OpsRecentRow.tryParse`, `OpsRecentPayload.parse` — متسامح: صف ناقص (key/type/at) يُتخطى ويُعدّ في `skipped`، نوع مجهول يُحمل كما هو (`isKnownType == false`)، حمولة غير صالحة ⇒ فارغة، لا استثناء.
- اختبارات جديدة: `server/test/con_w_ops_recent_test.dart` (9)، `packages/picpos_api_client/test/con_w_ops_recent_test.dart` (8)، `packages/picpos_api_client/test/e2e/con_w_ops_recent_e2e_test.dart` (3).
- لا مخطط/هجرة/pubspec/رموز صلاحية جديدة/تغيير في الأوامر الموقَّعة.

## 2) الاختبارات تفشل أولاً ثم تمر
قبل التنفيذ: `con_w_ops_recent_test.dart` للخادم: 3 نجحت و6 فشلت (النوع مرفوض `unknown_snapshot_kind` والقراءة فارغة). بعده: 9/9.

## 3) الطفرتان (تطابق SHA-256، الملف يُستعاد بالبايتات الأصلية)
- الأصل `7BB8353EF576D4108B94CEF0E3ADF8073C677BE061CE702D2C8EE46E8C9F97EE`.
- (أ) ربط الصلاحية → `Perm.mobileAdminAccess` (يقرؤه الجميع): sha `E7F800921151CB4356E1507D5F54A20AABFF532585F30A0B5E4EB3EB8234718A` ⇒ **فشل** (7 نجح، 2 فشل).
- (ب) إدخال النوع في `dailyKinds`: sha `31AA26EF484766699B1FB455D5E97931EAB47CA1F2224E79B062D20E36BF35B5` ⇒ **فشل** (7 نجح، 2 فشل).
- بعد الاستعادة: التجزئة = الأصل (True).

## 4) نتائج التشغيل (القاعدة المؤقتة `picpos_qa_conw_*` على 127.0.0.1:55432)
- `server`: `dart test` كاملة: **260 ناجحة** (251 + 9)، `dart analyze`: لا مشاكل.
- `packages/picpos_api_client`: الاختبارات غير الشبكية (ملفات `test/*_test.dart`): **344 ناجحة** (336 + 8) و1 متخطّى قديم؛ `test/e2e` (شبكة محلية): 15 ناجحة؛ `dart analyze`: لا مشاكل.

- انحدار تطبيقات الهاتف على الحزمة المعدّلة (`flutter test --no-pub` كاملة، بلا `test/e2e`): `mobile_admin` **489 ناجحة**؛ `mobile_pos` **475 ناجحة**؛ `mobile_warehouse` **419 ناجحة + 1 فاشل** هو `domain_errors_test.dart` القديم المعروف (أُعيد تشغيله منفرداً: يفشل، لا صلة له بعملي).
- الجذر: `test/security` **194 ناجحة**؛ `test/structural` **1224 ناجحة (7 متخطاة)** مرة واحدة في النهاية؛ `dart run tool/gen_assistant_kb.dart --check` خرج 0.
- القاعدة المؤقتة حُذفت (`DROP DATABASE` نجح). كلمة المرور قُرئت داخل العملية من ملف compose ولم تُطبع ولم تُكتب في أي ملف جديد (الاختبارات تستعمل `TEST_DB_*` القائمة).

## 5) التسليم
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conW -Base 5f19952a -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` (بلا `-Fix`): **FAIL=0**، تحذير وحيد: عمليات dart/flutter لعاملين آخرين تعمل. (ظهر فشل EOL أولاً لأن شجرة العمل CRLF والفهرس LF؛ حُوِّلت الملفات الثلاثة المعدَّلة إلى LF يدوياً ثم نجح الفحص.)
- `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD`: `picpos_api_client.dart` +1، `manage_client.dart` +5، `admin_service.dart` +3؛ والملفات الجديدة الخمسة (مع هذا التقرير) LF بلا أحرف تحكم.
- لم تُلمس `lib/**` ولا `mobile_*/**` ولا `test/**` في الجذر؛ ملفات `.dart_tool` المنسوخة مُتجاهَلة من git؛ لا commit.

## ما لم يتحقق / حدود
- لم تُشغَّل مجموعة `test/e2e` لتطبيقات الهاتف (مستثناة بالتكليف)؛ لم يُقَس تطبيق المكتب (خارج النطاق): لم يُتحقق من بناء المكتب للحمولة ولا من تقسيم الدفعة تحت حد 200 عنصر.
- بعد تحويل الملفات الثلاثة إلى LF لم أُعد تشغيل الاختبارات (المحتوى نفسه بايت-ببايت عدا نهايات الأسطر) لأن القاعدة المؤقتة حُذفت.
- لا فحص يمنع المحتوى الحساس في الحمولة (اسم عميل/هاتف): الخادم لا يفحص حقول الحمولة (حسب التكليف)؛ المسؤولية على باني اللقطة في المكتب.