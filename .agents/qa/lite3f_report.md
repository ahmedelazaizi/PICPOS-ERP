# LITE-3f: عقد الإصدار بين المكتب وتطبيق الإدارة

## 1. السلوك
- الخلل تحقق منه: `lib/services/admin_snapshots/admin_snapshot_builder.dart` كان يضع `'edition': EffectiveEdition.current` (نص `lite`/`full`) في لقطة `admin.devices`، بينما `packages/picpos_api_client/lib/src/admin_devices_snapshot.dart:89` يقرأ `EditionInfo.fromJson(payload['edition'])`، و`edition_info.dart` (`fromJson`) يعيد `full` لأي شيء ليس خريطة فيها `edition_effective == 'lite'`. فكان التطبيق يرى المضيف «كاملاً» دائماً.
- الإصلاح: `'edition': editionInfoJson()` (من `lib/services/api/edition_route_gate.dart`) فيصبح الحقل `{edition_effective, edition_blocked_modules}`. التعديل في ملف واحد (استيراد + سطر الحقل + تعليق).
- التوافق مع المحلل القديم: `AdminDevicesSnapshot.fromPayload` (`admin_devices_snapshot.dart:67-90`) يقرأ `devices` و`capabilities` فقط، وأي حقل زائد يُتجاهل. والتوقيع يُحسب على الحمولة كاملة فيبقى صالحاً (يغطيه اختبار).

## 2. الصلاحيات والقيود
- لا رموز صلاحية جديدة، ولا Drift أو مخطط أو `*.g.dart`، ولا `packages/**` أو `server/**` أو `mobile*/**` أو `pubspec*` أو `presentation/screens/**`.
- اختبار الحزمة `edition_info_test.dart` (النص `'lite'` يُقرأ كاملاً) لم يُمس.
- ملاحظة: `admin_snapshot_builder.dart` مفهرس بنهايات CRLF في git فأبقيته CRLF.

## 3. الحالات
- lite: `isLite == true` وقائمة المحجوب = `kLiteBlockedModules` (تحوي `hr` و`accounting`).
- full: `isLite == false` وقائمة فارغة.
- المحلل القديم يتجاهل الحقل (اختبار قائم في `admin_snapshot_builder_lite_test.dart` ما زال ينجح).

## 4. نتائج الاختبار الفعلية
- ملفات جديدة/معدّلة: `test/unit/admin_devices_edition_contract_test.dart` (3 اختبارات: lite وfull عبر `AdminDevicesSnapshot.fromPayload` الحقيقية، والتوقيع). وفي `test/unit/admin_snapshot_builder_lite_test.dart` عدّلتُ تأكيدين فقط (كانا يثبتان `edition` نصاً) ليقرآ `edition['edition_effective']`.
- الجديد + `admin_snapshot_builder_lite_test`: `+11` نجاح.
- المرتبطة (11 ملفاً: admin_snapshot/admin_command/admin_devices/edition وغيرها بالأسماء): `+108` نجاح.
- `test/structural` + `test/security` + `permission_audit_invariants_test.dart`: `+1422 ~7` نجاح (كلها في تشغيل واحد، والمتخطاة 7 قائمة سابقاً).
- `dart analyze lib`: 4 ملاحظات info فقط، بلا أخطاء. `dart analyze test`: 0 أخطاء (352 ملاحظة info/warning قائمة، لا واحدة في ملفاتي).
- `dart run tool/gen_assistant_kb.dart --check`: خروج 0.
- الطفرات (تحقق SHA-256 من استعادة الملف الأصلي بعد كل طفرة): (أ) إرجاع النص ⇒ فشل اختبار العقد (`+2 -1`)؛ (ب) إرجاع `full` دائماً ⇒ فشل (`+2 -1`). والاستعادة طابقت `BBF05CA6…D0D4`.
- `verify_delivery.ps1`: `FAIL=0 WARN=1` (التحذير: عمليات dart/flutter قيد التشغيل على الجهاز وليست لي). و`numstat` يطابق: builder `4/2`، الاختبار القائم `8/2` (بتجاهل CR)، إضافة ملف الاختبار الجديد.

## 5. الأثر وما لم يتحقق
- الأثر: تطبيق الإدارة الذي يقرأ `edition` سيرى lite فعلاً ويخفي الفئات المحجوبة؛ المحللات القديمة لا تتأثر.
- بحث `lib/` عن `'edition'` نصاً: لا مكان آخر من النوع نفسه في الحمولات المرسلة. وجدتُ غير معالَج عمداً:
  - `lib/services/api/edition_route_gate.dart:154`: جسم `403 edition_not_enabled` يحمل `'edition': 'lite'` نصاً، وهو استجابة خطأ لا لقطة، وقد يعتمد عليها عملاء حاليون (لم أغيّره).
  - `lib/core/edition/license_payload.dart:16` و`license_claims.dart:69-70`: حمولة الترخيص الموقَّعة (عقد آخر، لا تُرسل للهاتف).
  - لا شيء في `lib/services/cloud_sync/**`.
- لم يتحقق: تجربة حية على هاتف أو تطبيق الإدارة الفعلي، ولا `dart format`. ولم أتحقق من تحذير `verify_delivery` عن العمليات سوى أنها ليست لي.
