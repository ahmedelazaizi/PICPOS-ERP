# CON-AF — الإرجاع الزائد عبر مسارين (العيب 377)

الشجرة: `D:\PICPOS-lanes\conAF` (فرع `lane/conAF`، من `43a7b5c1`). لا commit ولا push.

## 1. ما تغيّر

- `lib/data/database/daos/sales_return_cap_dao.dart`: دالة DAO واحدة جديدة `getReturnedBaseQtyByProduct(originalId)` تجمع الشكلين بوحدة الأساس:
  - بنود فواتير `sale_type='return'` غير المحذوفة المرتبطة بالأصل (من البنود لا من حركات المخزون).
  - حركات `sales_return` بمرجع الأصل ناقصاً `return_cancel`.
  - ترتيب الربط بالأصل: gid في `notes` أولاً إن وُجد على الطرفين (كما يفعل الخادم)، ثم العمود `original_invoice_id`، ثم الرقم في `notes` للصفوف القديمة التي لم يُعبَّأ عمودها.
  - `getReturnedQuantitiesForInvoice` و`getReturnedQuantityForInvoiceItem` صارا يفوّضان إليها. التوقيعات كما هي.
- `lib/data/database/daos/sales_actions_dao.dart`: `getAlreadyReturnedQty` يفوّض إلى الدالة نفسها (الملف أصغر بـ9 أسطر). التوقيع كما هو.
- `lib/services/api/server_return_exchange_guard.dart`: `returnedBaseQtyByProduct(db, original)` يفوّض إلى الدالة نفسها. هذا يضيف طرح `return_cancel` إلى حدّ الخادم. `linkedReturnDocs` و`returnValueCapViolations` لم تُمسّ.
- اختبار جديد: `test/phase1/returns_cap/cross_path_returns_cap_test.dart` (7 اختبارات).

**عدم العدّ المزدوج:** قرأتُ `sales_mutations_dao.dart:467-476` و`returns_repository_impl.dart` (سطر 412-418). مرتجع الاستمارة والمسودات والاستبدال يكتب حركة `sales_return` بمرجع الأصل ولا يُنشئ فاتورة مرتجع. مرتجع الهاتف والمرتجع السريع يُنشئ فاتورة، وحركته `sales_invoice` بمرجع فاتورة المرتجع. فالشكلان متنافيان لكل مرتجع.

**تغيير سلوكي مقصود:** حذفتُ `reference_type='sales_invoice'` من استعلام الحركات القديم (كان يطابق `reference_id = <الأصل>`). حركة المرتجع السريع مرجعها فاتورة المرتجع لا الأصل، فكان الشرط يطابق بالصدفة فقط حين يتساوى رقم فاتورة مرتجع مع رقم الأصل المسؤول عنه.

## 2. الاختبارات (SQLite، `ScenarioWorld`)

| الاختبار | ما يثبته |
|---|---|
| (أ) السيناريو الحقيقي | بيع 1، مرتجع بشكل الهاتف (`createSalesInvoice(deferAutoPost)` + `reverseAndPostReturnLeg`)، ثم `processSalesReturn` يرمي «المتاح للإرجاع». عدد قيود `sales_return` وحركاتها والمخزون والخزنة لا تتغيّر |
| (ب) الاتجاه المعاكس | مرتجع مكتب ثم فحص الخادم `evaluateReturnAgainstOriginal` يعطي `returnQtyOverRemaining` |
| (ج) الجزئي المشروع | بيع 3، هاتف 1، مكتب 2 ينجح، مكتب 1 يُرفض، والمجموع 3 |
| (د) و(د2) `return_cancel` | إلغاء مرتجع مكتب يعيد المتاح (حركة `return_cancel`). إلغاء مستند هاتف يعيده أيضاً (المستند يُحذف) |
| (و) فواتير قديمة | العمود `original_invoice_id` مفرَّغ: الرابط بـ gid وبالرقم في `notes` يُحتسب، ومرتجع أصل آخر لا يُحتسب، والخادم يطابق |
| (هـ) تكافؤ الدفتر + حارس دائم | مدين `4211` و`2121` في قيود `sales_return` = 200 = مستندات الهاتف (200) + مردودات خزنة المكتب (200). واستعلام «المرتجع > المباع» من §5 يعيد صفرَ صفوف بعد السيناريوهات |

**الطفرتان (SHA-256 للملف مطابق بعد الاستعادة: `21E71BB9DAF3CEF3C4861BB82CE7BCD0B1EAB3C46E4B245DF1BCD935DD8188B7`):**
1. تعطيل جمع فواتير المرتجع (`if (false && linked.isNotEmpty)`): فشل 5 من 7 اختبارات، منها (أ).
2. عدّ مرتجع الاستمارة مرتين (`2 * net`): فشل اختبار (ج) وحده.

**«يفشل أولاً»:** لم أشغّل (أ) على كود `43a7b5c1` الأصلي حرفياً. الطفرة 1 تعيد الدالة إلى سلوك «لا ترى فواتير المرتجع» وفشل (أ) معها.

## 3. الأوامر المشغَّلة (كلها عبر `flutter_serial.ps1`)

- اختباراتي: 7/7 نجحت.
- `test/phase1` كاملاً: 75 نجح، 1 فشل: `edit_reversal_live_path_test.dart` («unchanged repository edit…»، المتوقع 1 والفعلي 3). **الفشل قائم على الأصل**: شغّلتُه بعد استعادة الملفات الثلاثة من `HEAD` مؤقتاً ففشل بالرسالة نفسها، ثم أعدتُ ملفاتي وتحققتُ بالـhash. لا علاقة له بالمرتجعات، ولم أُصلحه.
- 113 ملف اختبار خارج `phase1` أسماؤها `*return*|*exchange*|*cap*` (من دون `_pg_test`): 727 نجحت و23 تخطّت ولا فشل.
- `test/security` و`test/structural` (مرة واحدة): 1428 نجحت و7 تخطّت وفشل واحد: `test/security/pos_device_pairing_test.dart`. أعدتُ تشغيله منفرداً فنجح (7/7)، فهو متقطع تحت الحمل، ولا صلة له بتغييري.
- `dart analyze lib`: 0 أخطاء `^\s+error` (6 ملاحظات، لا واحدة في ملفاتي).
- `dart run tool/gen_assistant_kb.dart --check`: خروج 0.
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conAF -Base 43a7b5c1 -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` (بلا `-Fix`): `FAIL=0 WARN=1`. التحذير: عمليات dart/flutter ليست لي كانت تعمل أثناء الفحص.
- `git diff --ignore-cr-at-eol --numstat HEAD`: 8/17 و75/35 و6/44 على الملفات الثلاثة، والاختبار الجديد غير متتبَّع.

## 4. بند اختياري لم يُنفَّذ (قرار المحاسب)

حدّ **القيمة** في `processSalesReturn` مماثل لـ`returnValueCapViolations` (الخادم وحده يطبّقه، `server_return_exchange_guard.dart:105`)، وقفل مشترك بين `ReturnInvoiceLock` (الخادم) و`_returnLockTails` (المستودع). لم أمسّهما. الأول يغيّر سلوك المرتجع بالقيمة، والثاني يغيّر آلية التزامن.

## 5. ما لم يتحقق / قيود

- لم أشغّل الاختبارات على PostgreSQL (`*_pg_test` مستبعدة بالتعليمات).
- لم أغطِّ مسار اعتماد المسودة عبر `approve.sales_return_draft` بنسخة مستقلة. هو يمرّ بـ`ReturnsRepositoryImpl.processSalesReturn` نفسه الذي يغطيه (أ).
- ثغرة قائمة لم تُغيَّر: أصناف الوصفات (`componentsOnly`) في مرتجع الاستمارة لا تكتب حركة مخزون، فلا يحسبها حدّ الاستمارة (على شكل المستند تُحسب من البنود). هذا خارج نطاق المهمة.
- بيانات الخلل القائمة (`SRET-3` في قاعدة QA) لا تُصلحها الشيفرة: تحتاج قيداً عكسياً بإذن المحاسب كما في التحقيق §6.
- لم أعدّل أي ملف مجمَّد ولا `database.dart` ولا `*.g.dart` ولا المخطط ولا `pubspec`. نسخت `.dart_tool/package_config.json` و`package_graph.json` (بلا BOM) و`sqlite3.dll` إلى `build/native_assets/windows` (كلها مُتجاهَلة في git).
