# DEFECT-312: زرّ المساعد لكشف الحساب يترك المستخدم في «مركز التقارير»

> الشجرة: `D:\PICPOS-lanes\fix-sup` (فرع `lane/fix-sup` من `66acc71c`). لا commit ولا push. لم أفتح `D:\qa\asst_heldout`. لم أمسّ الحزمة ولا `server` ولا `mobile` ولا Drift ولا `pubspec.yaml` ولا `lib/presentation/screens/**` ولا ملفات FROZEN_KEEP.

## 1. السبب الجذري (بالدليل)

الاشتباهات التي فُحصت بالكود فاستُبعدت:

- `actionWith` لـ`cust_statement` و`sup_statement` متماثلان (`_customerStatement(p)` / `_supplierStatement(p)` ← `PartyStatementPicposScreen(isSupplier:…, prefill:)`)، فالشاشة تُبنى لنوع المورد بنفس الأسلوب.
- عقد الحزمة سليم: بطاقة `report.supplier_statement` تحمل `reportCategoryId: suppliers` و`reportId: sup_statement` و`partyKind: supplier`، والمضيف يمرّر `categoryId/reportId/prefill` كاملة (وإشعار اللوحة في اللقطة يؤكد وصول الإجراء).
- صلاحية `reports_suppliers` لا تُلغي الفتح (مفحوصة في المضيف بلا موافقة مدير، و`ensurePermission` يمرّ لمن يملكها)، وهي لا تفسّر فشل العميل بلا طرف (`cust_statement` بلا صلاحية في الكتالوج).
- «مطابق واحد» يُعالَج داخل الشاشة بعد فتحها (`_loadShell`) فلا يُلغي الفتح.

السبب الفعلي (مثبت بتجربة): **سباق ترتيب بين طلب المساعد و`popUntil` بعد الإطار في `AppShell`**.
`AppShell.didUpdateWidget` يسجّل عند تغيّر `currentIndex` استدعاء `popUntil(isFirst)` بعد الإطار. المضيف كان يستدعي `onNavigate` ثم `pendingPicposReport.request(...)` **في نفس اللحظة**. حين تكون شاشة التقارير **مبنيّة أصلاً في تاب خلفيّ** (الاستعمال الثاني فصاعداً بعد أن فتح المستخدم التقارير مرة) يفتح مستمِعها (`pendingPicposReport.addListener(_consumePending)`) الكشف فوراً، ثم يأتي `popUntil` بعد الإطار فيمسحه، فيبقى «مركز التقارير» على الفئة المطلوبة والإشعار يقول «فُتح…». أما حين لا تكون الشاشة مبنيّة فيقرأ `initState` الطلب في `postFrame` **بعد** استدعاء `popUntil` فينجح — وهذا سبب نجاح اللقطة (1). والسبب لا يخص المورد: العميل بلا طرف وبطرف يفشلان بالمثل في الحالة نفسها.

الإثبات: `test/widget/assistant_statement_open_test.dart` (هيكل `AppShell` حقيقي + لوحة المساعد + المحرّك الحقيقي + `ReportsPicposScreen` بكتالوجها الحقيقي): على الكود الأصلي (بإزالة الإصلاح) فشلت اختبارات «تاب خلفيّ» الثلاثة (مورد بطرف، عميل بطرف، عميل بلا طرف) ونجحت حالات «غير مبنيّة»؛ وبالإصلاح تنجح الكل (7/7).

## 2. ما غُيّر

| الملف | التغيير |
|---|---|
| `lib/presentation/assistant_picpos/assistant_shell_host.dart` | في `_openAction` للنوع (ب): `await WidgetsBinding.instance.endOfFrame` + فحص `mounted` **بين التنقّل وطلب `pendingPicposReport.request`** (6 أسطر بتعليل). يكتمل `endOfFrame` بعد كل استدعاءات post-frame للإطار (ومنها `popUntil` الخاص بالهيكل) فيفتح الطلب فوق المسار النظيف. الترتيب «تنقّل ثم طلب» باقٍ. |
| `test/widget/assistant_statement_open_test.dart` (جديد) | 7 اختبارات (انظر 4). |
| `.agents/qa/defect_312_fix_report.md` | هذا التقرير. |

لم تلزم تغييرات في الحزمة ولا الكتالوج ولا `ReportsPicposScreen` ولا شاشة الكشف (سلوكها بلا طرف/بطرف/مورد مغطّى أصلاً باختبارات `party_statement_prefill_test` و`reports_picpos_consume_prefill_test`).

## 3. الحالات

| الحالة | السلوك الآن |
|---|---|
| مورد بطرف | تُفتح شاشة كشف المورد (`isSupplier: true`) بالفترة وبنصّ الطرف؛ مطابق واحد ⇒ يُختار، متعدد/لا شيء ⇒ المنتقي بالنص (منطق الشاشة القائم). |
| عميل بطرف | كشف العميل بالفترة والطرف كما كان (وصار يعمل أيضاً حين تكون التقارير في الخلف). |
| عميل بلا طرف | تُفتح شاشة كشف العميل على الفترة المطلوبة، `prefill.partyQuery == null`، وتعرض «اختر عميلاً» (لا مركز التقارير). |
| مورد بلا طرف | الإدخال نفسه (`supplier` ⇒ `isSupplier: true`) بلا طرف؛ غير مغطّى باختبار منفصل (نفس المسار الكودي). |
| الصلاحية | بلا تغيير: فحص المدخل غير المشروط في المضيف قبل التنقّل (`assistantActionBlockMessage`) ثم `ensurePermission` في `_consumePending`. اختبار `assistant_action_host_test` القائم للمشروط ⇒ لا زر ولا طلب. |
| الإشعار | يُعرض بعد تسليم الطلب، والشاشة المفتوحة الآن مطابقة له (فُتح كشف المورد ⇒ شاشة المورد). ما لم أعالجه: لو سُحبت الصلاحية بين الفحص والفتح لا يتحقق الإشعار من نتيجة `ensurePermission` داخل الشاشة. |

## 4. الاختبارات

`test/widget/assistant_statement_open_test.dart`: لكل من «التقارير غير مبنيّة» و«تاب خلفيّ»: مورد بطرف (نوع `PartyStatementPicposScreen` و`isSupplier == true` وفترة 1/1–31/1/2026 ونص «شركة النور»)، عميل بطرف، عميل بلا طرف (`partyQuery == null` والمدى موجود)؛ + استعمالان متتاليان (عميل ثم مورد). التعرّف على الشاشة بنوع الودجت وحقوله لا بالنص.

### Mutation (تطابق SHA-256)

- الطفرة: حذف `await WidgetsBinding.instance.endOfFrame; if (!mounted) return;` من المضيف ⇒ **KILLED**: فشل 3 اختبارات «تاب خلفيّ». (اختبار «استعمالان متتاليان» لم يفشل بها: لا يميّز، وجوده للتغطية فقط.)
- الاستعادة: SHA-256 قبل وبعد = `96BC5FFC834C6FA03781576FD9A8716CA56648D9B67974B93F6E2DC84C2DAB0D` (مطابق). ثم ضبط نهايات الأسطر بـ`verify_delivery -Fix` (الملف أصله LF).

## 5. التحقق

- `verify_delivery.ps1` بلا `-Fix` أولاً: FAIL=1 (قلب EOL في المضيف بعد تعديلي)؛ بـ`-Fix` ثم إعادة بلا `-Fix`: FAIL=0 (WARN=1: عمليات dart/flutter قائمة). الفرق الحقيقي: 6 أسطر في ملف واحد + ملف الاختبار الجديد.
- النتائج التفصيلية للبوابات والتحليل: انظر الملحق أدناه.

## 6. ما لم يتحقق

- الفحص البصري في التطبيق الحقيقي لم يُنفَّذ؛ التكرار تمّ بهيكل اختبار يحاكي `IndexedStack` داخل `AppShell` لا بـ`AppMainScreen` الكاملة.
- لم يُشغَّل `flutter test test` كاملاً ولا `eval_runner` (الحزمة لم تُمسّ).
- حالة «مورد بلا طرف» وحالة سحب الصلاحية أثناء الفتح غير مغطّاتين باختبار.

## ????: ????? ??????

- ???? ??????? `run_full_gate.ps1 -Target` (??? `D:\qa\logs\fix_sup_gate_loop.txt`): `test/structural` ?????? ?`test/static` ?36 ????? ??????? (?? `test/widget/assistant_*` ?`party_statement_*` ?`reports_picpos_*` ?`rep_reports*` ?`test/unit/*assistant*|party_statement*|pending_*|presentation_db_import*`) ? exit=0 ????.
- `dart analyze lib` ?`dart analyze test`: 0 ????? (??????? info/warning ?????? ???? ??????? ??? ?????? ?? ????????? ?????? `prefer_null_aware_operators` ?? ?????? ??? 157 ????? ????? ?? ??????).
- ?? ????? `file_size_ratchet` ??? ???? `presentation_db_import` (???? ??? ??????).
