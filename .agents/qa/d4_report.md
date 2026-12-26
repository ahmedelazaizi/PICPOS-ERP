# د-4: مسارات أجهزة الكاشير للطاولات على الرئيسي

الفرع `lane/t4`، الأساس `c67902ef3`، بلا commit.

## ما بُني

| الملف | المحتوى |
|---|---|
| `lib/services/api/routes/api_routes_tables.dart` (جديد) | كل مسارات `TableOp` من حلقة واحدة وبوابة واحدة: جلسة ← صلاحية ← القاعدة البديلة (`503 host_degraded`) ← المنفّذ |
| `lib/services/api/api_handler.dart` | `TableCommandService`، ونقطة ربط الدفع والمطبخ، وتسجيل المسارات |
| `lib/services/api/routes/api_get_system.dart` | `tables_host_v1` في `hostFeatures` |
| `lib/services/api/lan_device_route_policy.dart` | المرآة محجوبة عن `/api/tables` و`/api/kitchen` و`/api/m1/tables` |
| `assets/i18n/en.json` | سطر واحد لرسالة «غير مفعّلة» |
| `test/integration/tables_net_routes_test.dart`، `test/structural/table_net_routes_are_gated_test.dart` | اختبارات المحركين والاختبار البنيوي |

- خطّاف البث `_publishTableChanges` وحده، ويمر بـ`ApiHandlerBase.withBroadcast`.
- حجز أكثر من حصة أو حصة مسمّاة يشترط `tables_split_bill` أيضاً.
- هوية الفاعل من الجلسة والجهاز، و`canDiscount` من منح `tables_discount` غير المشروط.

## الربط عند الدمج

في `api_handler.dart` (تعليق `MERGE POINT`)، سطر لكل منفّذ مع استيراده:

```dart
late final TablePaymentApi? _wiredTablePayments = <منفّذ د-2>(_db, onCommitted: _publishTableChanges);
late final TableKitchenApi? _wiredTableKitchen = <منفّذ د-3>(_db, onCommitted: _publishTableChanges);
```

حتى ذلك ترد مساراتهما `503` بالكود `not_enabled` ولا تكتب شيئاً. `TableSaleLink` ليس مساراً: يربطه د-2 داخل `api_sales_handler.dart`.

## يلزم الانتباه له

1. **الميزة تُعلَن من الآن** كما طُلب، والدفع والمطبخ غير مربوطين. إضافة الأصناف (`cart`) ضمن المطبخ، فلا يُشحن رئيسي قبل الربط.
2. `GET /api/tables/live?alsoOrderGids=a,b`: اسم المعامل اخترته هنا (العقد لا يسمّيه). على د-6 استعماله.
3. `not_enabled` ليس في `TableErrorCode` (ملف العقد ليس لي)، فيقرؤه العميل `hostDegraded` لأنه 503. لا يظهر بعد الربط.
4. على `/api/tables` يكون `origin = branch` دائماً. جهاز `pos` (ومنه الهاتف) يصلها بأسعاره، ولا يعاد تسعيره إلا على `/api/m1/tables` (د-5).
5. `api_rate_limiter.dart` لا يصنّف المسارات الجديدة: تقع على الفئة الافتراضية مع تحذير مرة واحدة. لم ألمسه.
6. لم أختبر مسار موافقة المدير (`X-Approval-Proof`)، ومنه إعادة أمر بإثبات سبق استعماله.

## التحقق

**التسليم غير مكتمل التحقق.** انتظر التشغيل قفل flutter المشترك 4545 ث (من 21:51 إلى 23:07)، وأوقفته 23:12 عند حد الوقت قبل مرحلة الأحمر.

| الفحص | النتيجة |
|---|---|
| `tables_net_routes_test.dart` (SQLite وPG) | 22/22 ناجحة |
| `table_net_routes_are_gated_test.dart` | 3 ناجحة و1 فاشلة: خطأ في الاختبار نفسه (كان يبحث من نداء `_tableRequest` في حلقة التسجيل لا من تعريفه). أصلحته **ولم أُعد تشغيله**؛ راجعت المواضع نصياً فكل نداء للمنفّذين يلي فحص الصلاحية |
| `table_wire_test.dart` | 4/4 ناجحة |
| `fleet_harness_smoke_test.dart` | SQLite 3/3؛ PG **لم يكتمل** |
| `dart analyze lib` | exit 0، 10 ملاحظات `info` خارج ملفاتي |
| `verify_delivery.ps1` | `FAIL=0 WARN=1` بعد `-Fix` لنهايات أسطر 3 ملفات |
| الأحمر قبل التعديل | **لم يُشغَّل**: لا دليل تشغيلياً على أن الاختبارات تفشل أولاً |
| `test/structural` و`test/security` وجيران الملفات المعدَّلة | **لم تُشغَّل** |

السجل: `.dart_tool/d4/green.log`. للإكمال (الأحمر والباقي)، عبر `flutter_serial` و`with_sqlcipher`: `.dart_tool/d4/run.ps1`. يبدّل أربعة ملفات مصدر مؤقتاً في مرحلة الأحمر ويستردها، فلا تعدّلها أثناءه ولا توقفه فيها (نسخ الاسترداد في `.dart_tool/d4/green`). وإيقافي للتشغيل قد يترك DLL المبدَّل في `build/` داخل هذه الشجرة.
