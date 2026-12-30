# fixn: `IS` / `IS NOT` مع متغير على PostgreSQL

الشجرة `lane/fixn`، الأساس `acbd39abe`. لا commit ولا push، ولا مخطط ولا pubspec.

## الإصلاحات

| الموضع | العطب على PostgreSQL | الإصلاح |
|---|---|---|
| `bank_reconciliation_dao.dart` `manualMatchStatement` | `42601 syntax error at or near "$2"` | `l.id.equals(statementLineId).not()` |
| `bank_reconciliation_dao.dart` `autoMatchStatementLines`، سطر كشف بلا مرجع | `42P18 could not determine data type of parameter $5` من `? IS NOT NULL` | `CAST(? AS TEXT) IS NOT NULL` |
| `delta_pull_service.dart` `_pendingOutboxForRow` | `IS NOT $n` | `o.status.isNotIn(const ['synced'])` |

`syncOutbox.status` و`bankStatementLines.id` لا يقبلان `NULL`، فالدلالة مطابقة للسابقة على المحركين.

الخلل الثاني لم يرد في التكليف. ظهر في اختبار المطابقة الآلية، وحالته مع مرجع تمر.

## البحث عن أنماط مشابهة في `lib/`

- لا استدعاء لـ`isValue` أو `isExp` أو `isNotExp` أو `isNot(`.
- `accounting_dao_writes.dart` (`IS NOT 0`): داخل فرع SQLite فقط.
- `report_builder_dao.dart`: يبثّ `IS DISTINCT FROM` على PostgreSQL أصلاً.
- `$col IS NULL` و`$expr IS NULL`: المتغير اسم عمود أو تعبير، لا معامل.
- البحث نصّي، ولا يشمل SQL يُركَّب عامله وقت التشغيل بصيغة لم يلتقطها.

## الاختبارات الجديدة

- `test/integration_pg/pg_bank_reconciliation_match_pg_test.dart`: ثلاث حالات تمر بدالتَي الـDAO.
- `test/structural/no_is_value_on_postgres_test.dart`: يمنع `isNotValue(` و`isValue(` (يبثّ `IS $n`) في `lib/`. تعبيره النمطي يطابق السطرين القديمين في الأساس (`delta_pull_service.dart:850` و`bank_reconciliation_dao.dart:201`).

## التحقق

| الفحص | النتيجة | السجل في `.agents/qa/logs` |
|---|---|---|
| اختبار المطابقة على PG قبل الإصلاح | `+1 -2` (`42601`، `42P18`) | `fixn_bank_pg_red.log` |
| اختبار المطابقة على PG بعد الإصلاح | `+3` | `fixn_bank_pg_green.log` |
| `phase6_statements_pg_parity_test.dart` | `+1` | `fixn_phase6_parity.log` |
| SQLite، 20 ملفاً (`bank_reconc`، `delta_pull`، وملفات تمر بالمسارين، والحارس، وسقف الحجم) | `+124 ~16` | `fixn_sqlite.log` |
| `dart analyze` على الملفات الأربعة | `No issues found!` | |
| `verify_delivery.ps1` | `FAIL=0 WARN=1` | |

- المتخطّى: 15 حالة مجموعة PostgreSQL في `cart_channel_prices_test.dart` وحالة `j11_delta_pull_http_test.dart`. لم أشغّلها.
- أول تشغيل لـ`verify_delivery.ps1` فشل بنهايات CRLF في الملفين المعدّلين (`core.autocrlf=true`). حوّلتهما إلى LF بـ`-Fix` بعد الاختبارات.
- تحذير `verify_delivery.ps1` الباقي: عمليات `dart/flutter` شغّالة على الجهاز.
- البوابة الكاملة لم تُشغَّل.
