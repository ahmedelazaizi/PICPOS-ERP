# GFIX: إخفاقات البوابة، الدفعة 1

الفرع `lane/gfix` على `b561f0fe1`. بلا commit ولا push. لم يتغير شيء في `lib`؛ التغيير كله في أربعة ملفات اختبار (+34 −1).

## 1. من يرفض السند التحويلي، ومتى

`guardTreasuryAccount` في `lib/data/database/daos/treasury_safe_resolution_dao.dart`، وتُستدعى من `createAccountTransferVoucher` على طرف الخزينة.

ترفض حين تجتمع: للمستخدم صندوق مخصّص، وليست له `treasury_manage`، وحساب الخزينة المختار نقدي غير حساب صندوقه (ومنه `1111`).

الحكم: الرفض مطابق للقرار، وSAFE-1 وثّقه صراحة («السند المحاسبي على حساب نقدي غير حساب صندوقه مرفوض»). لم أعدّل المنتج.

العمليات المشروعة، وأثبتتها حالة جديدة في `safe1_user_drawer_cases.dart` (SQLite):

| المنفّذ | حساب الخزينة | النتيجة |
|---|---|---|
| كاشير بصندوق | حساب صندوقه | يمر |
| كاشير بصندوق | حساب البنك | يمر |
| كاشير بصندوق | `1111` | `cash_drawer_not_yours` |
| مدير له صندوق وله `treasury_manage` | `1111` | يمر |

المحاسب الذي له صندوق وليست له `treasury_manage` يُمنع من `1111` مثل الكاشير. إن أُريد له السداد منه فالمنح هو `treasury_manage`.

## 2. التعديلات

- `rounding_fix_b1_vouchers_test.dart` و`rounding_inventory_ledger_test.dart`: منفّذ السيناريو يُمنح `treasury_manage` (`letManageTreasury`). لم يتغير رقم ولا توقع.
- `ar1_raw_writes_reach_streams_test.dart`: الحالة تعمل على الصندوق الرئيسي (غير مخصّص) بدل صندوق المستخدم. التأكيدات الأربعة كما هي.
- `safe1_user_drawer_cases.dart`: الحالة المذكورة أعلاه.
- `pos_customer_receipt_permission_test.dart`: يمر على الأساس وبعد التعديل، بلا تغيير.

## 3. التشغيلات

السجلات في `build\gfix`.

| الفحص | النتيجة |
|---|---|
| الملفات الأربعة على الأساس | `+41 ~1 -20`: ‏17 في `rounding_fix_b1_vouchers` (12 عدائية و5 انحدار، لا 6)، و2 في `rounding_inventory_ledger`، و1 في `ar1` |
| الملفات الأربعة مع `safe1_user_drawer_test` بعد التعديل | `+74 ~1`، كلها نجحت |
| `voucher\|safe\|drawer\|receipt` (102 ملف، بلا `*_pg_test`) مع `test/structural` | `+2014 ~7 -2` |
| `dart analyze lib test` | 0 أخطاء، 460 ملاحظة info/warning، رمز الخروج 2 |
| `verify_delivery.ps1` | `FAIL=0 WARN=1` (عمليات dart/flutter لغيري) |

أول تشغيل لـ`verify_delivery.ps1` أعطى `FAIL=4` لأن ملفاتي الأربعة صارت `CRLF`. أعدتها إلى `LF` بعد تشغيل الاختبارات؛ الفرق نهايات أسطر فقط، ولم أُعد تشغيلها بعده.

## 4. إخفاقان خارج المهمة (لم أُصلحهما)

كلاهما في `test/unit/cheque_receipt_symmetry_test.dart`، وهو يبحث في مصدر `lib` داخل نافذة أحرف ثابتة. النص المطلوب موجود لكنه خرج من النافذة. `lib` مطابق للأساس.

| الحالة | النافذة | موضع النص (`CRLF`) | موضعه (`LF`) |
|---|---|---|---|
| `postReceipt` (`api_data_cash.dart`) | 8000 | 8307 | 8138 |
| `createReceiptVoucher` (`treasury_repository_impl.dart`) | 3000 | 3016 | 2946 |

فالأولى تفشل في الحالتين، والثانية في نسخ `CRLF` فقط. المقترح: قص المنطقة حتى بداية الدالة التالية بدل طول ثابت.

## 5. حدود وملاحظات

- لم تُشغّل اختبارات PostgreSQL، ومنها `safe1_user_drawer_pg_test` الذي يشارك الحالة الجديدة (`PG_TEST_DSN` غير مضبوط).
- لم تُشغّل البوابة الكاملة.
- من قراءة الكود بلا اختبار: `createAccountTransferVoucher` يحرس طرف الخزينة وحده. فمن له صندوق يستطيع تسمية حساب صندوق زميله **طرفاً مستفيداً**، فيتغير دفتر ذلك الحساب بلا حركة على الصندوق. يحتاج قراراً ومهمة مستقلة.
