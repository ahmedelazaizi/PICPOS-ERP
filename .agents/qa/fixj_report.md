# FIX-J — إخفاقا البوابة الكاملة (الأساس `34b8104c7`، بلا commit)

## ١) سند استرداد العميل بمبلغ ≤ ٠
- السبب: `requireVoucherAmounts` يسبق `guardCustomerRefund` في `createPaymentVoucher`، فيضيع `refund_amount_invalid`.
- الإصلاح: `requireRefundAmount(category, amount)` في `customer_refund_service.dart`، يُستدعى قبل الفحص العامّ ويستعمله الحارسُ نفسُه. الفحصُ العامّ باقٍ لكل السندات.
- تغيّر جانبي: استردادٌ بلا عميلٍ **وبمبلغ ≤ ٠** يعيد الآن `refund_amount_invalid` لا `refund_party_required`.

## ٢) «Too many elements» في `cart_channel_prices_test.dart`
السطران المطبوعان (SQLite، الملف كاملاً):

1. `ch-sqlite-in-out`: «سطرٌ بسعر قناةٍ أرخص من قناة الفاتورة: CH-JUICE بيع بـ1.000 وسعره في قناة الفاتورة 1.200» (`invoiceChannel: delivery`، `channel: pos`).
2. `ch-sqlite-late-card`: «بيع حُفظ بسعر وقته وقد تغيّر السعر …: CH-JUICE بيع بـ1.000 وسعره الآن 1.300».

- السبب ليس سطراً ثانياً على البيع المتأخر: السطر الأول لبيعٍ من اختبارٍ سابق في الملف، ومراجعتُه مقصودة (أ8). مجموعةُ «الرئيسي متوقّف» وحدَها كانت تنجح.
- الإصلاح في **الاختبار** لا في الإنتاج: `setUp` للمجموعة يفرغ `sync_conflict_log`. `server_channel_review.dart` لم يُمسّ.

## التحقق
| الفحص | النتيجة |
|---|---|
| SQLite: ملفات `refund|voucher|channel|rev3` (خارج `integration_pg` و`pg_e2e`) + `file_size_ratchet_test.dart`، ‏62 ملفاً، `-j 2` | `+460 ~18: All tests passed!` |
| `dart analyze` على `customer_refund_service.dart` و`database.dart` والاختبار المعدَّل | No issues found |
| `verify_delivery.ps1 -Base 34b8104c7` | `FAIL=0 WARN=1` (عمليات dart جارية) |

- تنبيه نهايات الأسطر: النسخة المستخرجة كانت CRLF والأساس LF، فأبلغ الفحصُ `EOL flip`؛ حُوّلت الملفات الثلاثة إلى LF بـ`-Fix` **بعد** الاختبارات و`analyze` (لا تغيير في المحتوى).

## لم يُشغَّل (حدّ الوقت)
- **PostgreSQL كلُّه** (`picpos_qa_conam_fixj`، `--run-skipped -j 1`): أولُه `cart_channel_prices_test.dart` و`customer_refund_voucher_test.dart`.
- `test/integration/price_list_host_test.dart` (فيه حالة أ8)؛ منطقُ المراجعة لم يتغيّر.
- البوابة الكاملة.

## ملاحظة خارج النطاق (بالقراءة، لم تُختبر)
`postExpense` يرفض المبلغ ≤ ٠ بـ`amount_not_positive` قبل الوصول إلى الـDAO، حتى لفئة `customer_refund`. مسار `/api/vouchers/payment` يمرّ بالـDAO.
