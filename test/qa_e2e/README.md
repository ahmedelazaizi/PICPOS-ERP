# test/qa_e2e — اختبار شامل داخلي قبل أي بناء

طبقة سيناريوهات تعمل على **قاعدة حقيقية في الذاكرة** وبالخدمات نفسها التي تستعملها الشاشات
(`SalesTransactionOrchestrator` · `ReturnsRepositoryImpl` · `ExchangeRepositoryImpl` · `PurchasesRepositoryImpl` ·
`WhDeskTransfers` · `InventoryService`). الكتابة لا تتم بـSQL مباشر؛ SQL للقراءة والتحقق فقط.

| الملف | المحتوى |
|---|---|
| `qa_world.dart` | واجهة `QaWorld` فوق `test/scenarios/scenario_world.dart`: بذر كتالوج، مستخدمو أدوار `RoleGrantMatrix` (`QaRole`) مع `grant/revoke`، ورديات، بيع (نقد/بطاقة/مختلط/آجل)، مرتجع بفاتورة وسريع، استبدال، شراء/مرتجع شراء/إلغائه، تحويل مباشر ومرحلي، سندات، وتأكيدات (مخزون، تكلفة، توازن القيود، رصيد حساب/خزنة/طرف، ملخص الوردية، أرقام التقارير، سجل النشاط، لقطة «لا أثر») |
| `mst_retail_chain_test.dart` | السلسلة الرئيسية MST-001…016 متسلسلة على عالَم واحد + متغيرات (بطاقة/مختلط، استبدال بلا فاتورة، إلغاء مدفوعة، فروق الإغلاق) |
| `int_scenarios_test.dart` | INT-001 · 002 · 003 · 004 · 008 · 010 |
| `p0c_p0_gaps_test.dart` | P0-C: INT-009 · QUO-005 · PTY-006 · SAL-014 · SEC-004 (عبر معالج الخادم `ApiSalesHandler` بلا مقبس HTTP؛ حالات SEC-004 الأربع المحجوبة بـDEFECT-026) |
| `p0c_int_tables_test.dart` | INT-005: طاولتان ← مطبخ ← دمج بخصم ← إضافة ← تقسيم بالأشخاص ← دفع |
| `p0c_p1_test.dart` | P1: SAL-016 · RET-014/015/017 · PTY-007/010 · PRD-005 · TRS-003 · PUR-006 · PRR-007/008 · TRF-008 · MFG-004/005/007 · INT-006/007/013 |
| `consistency_invariants_test.dart` | مجموعة الاتساق العامة: 5 بذور × 40 عملية عشوائية ثابتة البذرة ثم ثوابت (قيود/مستندات/مخزون/تكلفة/خزائن/أطراف/تقارير/ورديات/ولاء) + حالتا العيب 027/028 |

## التشغيل

```powershell
flutter test test/qa_e2e                          # الحزمة كاملة
flutter test test/qa_e2e/mst_retail_chain_test.dart --run-skipped   # تأكيد أن العيوب المسجَّلة ما زالت تفشل (الملف كاملاً؛ حالات السلسلة تعتمد على بعضها)
dart run tool/qa_report.dart --suite p0 --out D:\qa\qa_report.md                      # تقرير Markdown (يشغّل الاختبارات + analyze)
dart run tool/qa_report.dart --sections MST,INT --no-analyze --out D:\qa\qa_small.md  # تشغيل جزئي
```

> أوامر flutter تُشغَّل **تسلسلياً**: تعارض نسخ `sqlite3.dll` (errno 183) يعني جلسة flutter أخرى تعمل — انتظر وأعد.

## كيف تضيف سيناريو

1. **الاسم = رقم السيناريو** من `.agents/qa/scenario_catalog.md`: اسم الحالة يبدأ بـ`[MST-006]` أو `[INT-004]` أو `[SAL-003]`
   (والمجموعة `group('[INT-004] …')`). الملف: `test/qa_e2e/<sec>_<slug>_test.dart` أو أضف إلى الملف القائم للقسم.
2. ابدأ بـ`final q = await QaWorld.create(); addTearDown(q.dispose);` ثم `seedCatalog()` و`user(QaRole.cashier)` و`openShift`.
3. نفِّذ العملية عبر مساعدات `QaWorld` (`sell`, `returnInvoice`, `exchange`, `purchase`, `deskAct`…)، وبعد **كل خطوة** تحقق من:
   المخزون (`stockOf`) · القيود (`refLines(refType, id, '4121')` + `journalBalanced()`) · الخزنة/الوردية (`safeBalance`, `shiftTotals`) ·
   رصيد الطرف · التقارير (`reportTotals`) · التدقيق (`auditLogHas`/`auditCount`).
4. **العمليات الممنوعة:** `final before = await q.snapshot();` ثم العملية ثم `await q.expectNoEffect(before);`.
5. أضف الملف/المسار إلى قسمه في `tool/qa/suites.json` ليدخل التقرير.
6. وسم الملف `@Tags(['qa', 'p0'])` (أو `p1`).
7. الصلاحيات في هذا النظام **على مستوى الدور**: `grant/revoke` يسري على كل مستخدمي الدور داخل ذلك العالَم فقط (قاعدة جديدة لكل اختبار).

## أين تذهب العيوب

لا تضعِّف التأكيد ولا تُصلح `lib/` من داخل الاختبار. عند كشف عيب منتج:

1. سجِّله في `.agents/qa/defects_register.md`: ID `DEFECT-NNN` + القسم + الخطورة S1–S4 + الخطوات + المتوقع/الفعلي + الدليل (ملف/سطر الاختبار) + فرضية السبب الجذري (ملف:سطر).
2. **افصل** التأكيد الذي يكشف العيب في حالة مستقلة بالتأكيد الصحيح كاملاً، وعلِّمها:
   `test('[SAL-014] [DEFECT-001] …', skip: 'DEFECT-001: <سبب مختصر>', () async { … });` — وأبقِ بقية الخطوات التي تنجح في حالات غير مُتخطّاة كي لا تنهار السلسلة.
3. تحقّق أن الحالة تفشل فعلاً: `flutter test <file> --run-skipped` (وإن كانت مستقلة بعالمها: `--plain-name DEFECT-001`). ضع حالة العيب التي **تنفّذ** العملية الممنوعة في عالَم مستقل لا في السلسلة، كي لا يلوّث نجاحُها (عند ظهور العيب) أرقامَ بقية الخطوات.
4. `tool/qa_report.dart` يسرد كل `skip: 'DEFECT-…'` تحت «العيوب المفتوحة» ويطابقها مع السجل (عيب بلا صف في السجل يُحذَّر منه).
5. عند الإصلاح: أزِل `skip` (تصبح اختبار الانحدار) وحدِّث حالة الصف في السجل.

## حالة التغطية (INT)

| المعرّف | الحالة |
|---|---|
| INT-001 · 002 · 003 · 004 · 008 · 010 | منفَّذة هنا (S) |
| INT-009 | منفَّذة: `p0c_p0_gaps_test.dart` |
| INT-005 | منفَّذة: `p0c_int_tables_test.dart` |
| INT-006 · 007 · 013 | منفَّذة: `p0c_p1_test.dart` (007: خطوة «استبدال النقاط» غير مفعّلة في POS بقرار المالك المعلّق) |
| INT-011 · 012 · 014 · 015 · MST-017 | **غير منفَّذة** (حجز/عربون، طابور هاتف/H+C، فاتورة إلكترونية بجهة خارجية، جرد بتطبيق المخازن — انظر `automation_gap_report.md`) |

