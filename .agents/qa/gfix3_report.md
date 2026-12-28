# GFIX-3 — «عام» في المسح الإنجليزي، و`JOD` في الملفين المجمّدين

الشجرة `D:\PICPOS-lanes\gfix3` · الفرع `lane/gfix3` · القاعدة `8ba31f231` · بلا commit ولا push.

## 1) «عام» في `sales return form`

- أعيد السقوط قبل التعديل: `Actual: Set:['عام']`، وهو الوحيد في التقرير.
- ليست في نافذة المرتجع: المسح يقرأ التطبيق كله، ومنه كتالوج نقطة البيع خلفها. «عام» مجموعةٌ بذرية
  (`database_seeder.dart`) مدرجة في `trData`، و`PosCatalog` كان يعرض اسمها خاماً. (لم يلتقطها فحصُ شاشة البيع
  الأول، والأرجح أن المجموعات لم تكن حُمّلت بعد.)
- الإصلاح في `pos/widgets/catalog/pos_catalog.dart` (غير مجمّد): `trData()` في زرّ المجموعة، وعنوانها، ووصف
  بطاقة نتيجة البحث. الاسم الذي أنشأه المستخدم أو غيّره يبقى كما هو. لم يُعدَّل اختبار المسح.

## 2) العملة

- `cart/total_row.dart`: `currencySymbolAr` صار `currencySymbolEn`.
- `pos_deleted_items_dialog.dart`: المفتاح صار `{p0} × {p1} = {p2} {p3}` (موجود في `en.json`) و`p3` هو
  `currencySymbolEn`.
- `assets/i18n/en.json`: حُذف المفتاح القديم المنتهي بـ«د.أ» لأنه لم يعد مستعملاً. `catalog_ar.json` لم يُعدَّل
  وما زال يسرد القديم.
- **الحارس:** `pos_windows_currency_code_test.dart` كان يستثني الملفين؛ **أزلتُ الاستثناء** فصار يفحصهما.
- `pos_cart_test.dart`: التوقّع صار `currencySymbolEn` بدل `currencySymbolAr` (قرار المالك).
- **`verify_delivery` يبقى `FAIL=2`** للملفين المجمّدين نفسيهما. التعديل مأذون لسطر العملة في كلٍّ منهما، ولم
  أعدّل `FROZEN_KEEP` ولا السكربت.

## التشغيل

| الفحص | النتيجة |
|---|---|
| المسح قبل التعديل | `-1` («عام») |
| المسح، و`pos_cart`، `pos_buttons_visibility`، `screens_contrast_audit`، `round6a`، `restaurant_tables_screens`، `pos_catalog_rules`، و`test/structural` | `+1406 ~6: All tests passed!`، وتقرير المسح بلا مخالفات |
| بعد تحويل الأسطر إلى LF: خمسة ملفات مع `--file-reporter json` | 5 ملفات، 68 اختباراً، `success=True` |
| `dart analyze` للملفات الخمسة المعدّلة | `No issues found!` |
| `verify_delivery.ps1` | `FAIL=2` (المجمّدان) `WARN=1` (عمليات dart على الجهاز) |

- **ملاحظة على المخرج النصي:** لا يذكر أسماء كل الملفات (90 من 189 في `structural`، وغاب `round6a`
  و`pos_catalog_rules` من تشغيل صغير مع أنهما في تقرير JSON). تغطية `structural` في الدفعة الكبيرة مستندة إلى
  `exit=0` والعدد، لا إلى تعداد الملفات.
- كانت نهايات أسطر الملفات الخمسة CRLF بعد التعديل (القاعدة LF)، فأصلحها `verify_delivery.ps1 -Fix`.

## لم يُتحقق

- لا اختبار واجهة يفتح `pos_deleted_items_dialog` (ولا شيء في `lib` يستدعيه)، ولا يفحص وصف نتيجة البحث
  بالإنجليزية.
- لم تُشغَّل البوابة الكاملة، ولا تجربة على التطبيق نفسه.
