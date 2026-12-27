# د-5: مسارات الهاتف للطاولات، ود-9: عميل الهاتف

الفرع `lane/d5`، الأساس `8ce23c308`، بلا commit. بدء العمل نحو 04:30.

## ما بُني

| الملف | المحتوى |
|---|---|
| `lib/services/api/routes/api_routes_m1_tables.dart` (جديد) | `/api/m1/tables/**` لعمليات `TableOp.phone` وحدها (لا مسار دفع)، نطاق الهاتف، رفض صنف مخزنُه خارج فرع الجهاز، ورفض فاتورة طاولة على مسار بيع الهاتف |
| `routes/api_routes_tables.dart` | البوابة نفسها تقبل `phoneBranchId`: الفاعل `TableOrigin.phone`، فيعيد الرئيسي تسعير كل سطر |
| `routes/api_routes_m1_pos_holds.dart` | استخراج `_m1PosDeviceScope` (نوع `pos`، `pos_access`، فرع) ليشترك فيه المساران |
| `routes/api_routes_m1_pos.dart` | سطر واحد: `saleType=table` من الهاتف ⇒ 403 |
| `api_handler.dart`، `api_rate_limiter.dart` | التسجيل، وتصنيف `/api/m1/tables` مع `/api/tables` |
| `packages/picpos_api_client/lib/src/m1_tables_client.dart` (جديد)، `contracts.dart`، `m1_pos_client.dart`، المُصدِّر | مسارات ونماذج وعميل. كل كتابة كائن `M1TableCommand` يملك مفتاح تكراره؛ لا طابور ولا حفظ. `hostSupportsTables()` من `/api/health` |
| `mobile_pos/lib/session/pos_session.dart` | `tablesApi` (طبقة بيانات فقط، بلا شاشات) |
| اختبارات | `test/integration/tables_net_m1_routes_test.dart` (المحركان)، `test/structural/table_m1_routes_are_gated_test.dart`، `packages/picpos_api_client/test/m1_tables_client_test.dart`، `mobile_pos/test/tables_data_test.dart`، وتوسيع `mobile_pos/test/fake_desktop.dart` |

لا مخطط ولا حزمة جديدة ولا نص جديد في `en.json`.

## يلزم قرار أو انتباه

1. **الحدّ «الهاتف لا يحصّل ويُعاد تسعيره» مفروض على `/api/m1/**` فقط.** جهاز `pos` (ومنه توكن الهاتف) ما زال يصل `/api/tables/**` بأسعاره وبمسارات الدفع، و`POST /api/sales`. لم أحجبه لأن جهاز كاشير مكتبي قد يقترن بنوع `pos` أيضاً (`client_link_service.dart`)، فالحجب بالنوع يعطّله. يحتاج قراراً: علامة تميّز الهاتف عند الاقتران.
2. اللقطة الحية لا تُصفّى بالفرع: لا عمود فرع للطاولات والأقسام. وفيها قائمة دفعات كل طلب كما في العقد.
3. لد-10: نصوص عربية لأكواد `table_*` في الهاتف لم تُكتب، والعميل يحمل الكود ورسالة الرئيسي.
4. خارج نطاقي: اختبارات `packages/picpos_api_client/test/e2e` لا تُترجم (`seedDemo` و`Demo` غير معرّفين).

## التحقق

**التسليم غير مكتمل التحقق: لم يُشغَّل أي اختبار flutter.** انتظر `build\verify.ps1` القفل من 05:03 إلى 05:18 ثم ألغيتُ تشغيلي وحده؛ لم يبدأ، ولا عمليات ولا ملفات مبدَّلة باقية.

| الفحص | النتيجة |
|---|---|
| `dart analyze lib test` (الجذر) | 0 أخطاء، 437 ملاحظة `info`/`warning`. التحذيرات في ملفات لم ألمسها؛ وفي `api_handler.dart` ملاحظتا `info` على سطرين من د-4. شُغِّل قبل آخر تعديل (أسطر 401)، وأُعيد بعده على `lib/services/api` وحده: الملاحظتان نفساهما |
| `dart analyze lib test` (`mobile_pos`) | لا ملاحظات |
| حزمة العميل: `dart analyze`، ‏`dart test` على `test/*_test.dart` | لا ملاحظات؛ 354 ناجحة و1 متخطاة، منها اختبارات د-9 الخمسة |
| `verify_delivery.ps1` | `FAIL=0 WARN=1` (عمليات dart لغيري)، بعد `-Fix` لنهايات أسطر 10 ملفات |
| اختبارات د-5 على SQLite وPG، والبنيوي، و`test/security`، وجيران الملفات، و`mobile_pos` | **لم تُشغَّل** |
| الأحمر قبل التعديل | **لم يُثبَت**. د-9 ملفات جديدة بلا أساس يُقاس عليه |

للتشغيل:

```
powershell -NoProfile -File D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File D:\PICPOS-lanes\d5\tool\qa\with_sqlcipher.ps1 powershell -NoProfile -File D:\PICPOS-lanes\d5\build\verify.ps1
```

النتائج في `.dart_tool/d5/summary.txt` وسجل لكل خطوة بجانبه. القاعدة `picpos_qa_conam_d5`. السطر `red_phone_routes_EXPECT_FAIL` المتوقع فيه فشل: يعطّل سطرين مؤقتاً ثم يستعيد الملفين (وإن قُتل أثناءه استعادهما التشغيل التالي). `build/` متجاهَل في git.

## للدمج

`sell1` يعدّل `api_handler.dart` أيضاً (سطر استيراد بعيد عن سطرَيّ)، و`d8` و`sell1` لا يمسّان غيره من ملفاتي.

