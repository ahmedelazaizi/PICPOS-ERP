# مكوّنات الأساس B — دليل عمّال الشاشات

استيرادٌ واحد لكل مكوّنات التخطيط: `import '../../picpos_shell/b/picpos_b.dart';`
والحوارات من `picpos_shell/picpos_dialog.dart` كما كانت.

- مثالٌ حيّ لكل نمط: `test/widget/design_b/design_b_demos.dart`.
- صورُ المعرض (فاتح/داكن): `build/design_b_shots/gallery/` بعد تشغيل `design_b_gallery_shots_test.dart` مع `PICPOS_GOLDENS=1`.
- مرجع القواعد: `docs/نظره تصميمية جديدة/الدفعة-2/01-قواعد-B.md`.

## قواعد الاستعمال

1. **لا تعدّل** `lib/core/theme/**` ولا `picpos_shell/**` ولا `shell/**`؛ اطلب التغيير من مالك الأساس.
2. **البيع السريع والطاولات وطلب الطاولة بالتصميم القديم** (ملاحظة الشركة ١)، يلفّها `QuickSaleClassicScope`. أيّ موضع جديد يبني إحداها يجب أن يلفّها، والاختبار يفشل إن نُسي. حوارٌ تفتحه من البيع السريع يُرسم بالقديم وحده، والحوار نفسه من شاشة أخرى يُرسم بـB؛ لا تكتب نسختين.
3. داخل مكوّن مشترك يختلف شكله: `PicPosMetrics.of(context).isClassic`. في الشاشات لا تحتاجه.
4. الصفحة لا تتمرّر. كل نمط هنا يتوقّع ارتفاعاً محدوداً: ضعه مباشرة في `PicPosScreenScaffold.body`، ولا تلفّه بـ`SingleChildScrollView`.
5. الحارس ينتقل مع زرّه: `PermissionGuard` حول الزر نفسه داخل `actions`، بالرمز نفسه.
6. المكوّنات لا تترجم: مرّر `tr('…')` في كل نص. المبلغ المحجوب يُمرَّر نصّه المحجوب، وبلا `tone`.
7. زرّ ممتلئ واحد ظاهر (`FilledButton`)، والباقي `OutlinedButton`/`TextButton`. الارتفاع ٣٦ يأتي من الثيم؛ لا `minimumSize` ولا `SizedBox(height:)` حول الزر.
8. اللون للحالة فقط عبر `PicPosTone`، لا `AppColors.success` نصّاً: تباينه على الأبيض أقل من ٣:١.

## أنماط التخطيط

| النمط | المكوّن | متى |
|---|---|---|
| B1 | `PicPosSplitLayout` + `PicPosListBox` + `PicPosDetailPanel` | قائمة لها تفاصيل: الأصناف، فواتير المبيعات، المستودعات |
| B2 | `PicPosKpiLine` + `PicPosFilterRow` + `PicPosDataTable` | يُقارَن كل شيء ولا تفاصيل: العملاء، الموردون |
| B3 | `PicPosSidebarLayout.filters` + `PicPosFilterSidebar` | فلاتر قليلة الخيارات: أرصدة المخزون |
| B4 | `PicPosDocumentLayout` + `PicPosDocumentBar` + `PicPosDocumentTotal` | الفواتير والسندات متعددة الأسطر |
| B5 | `PicPosFormLayout` + `PicPosSaveBar` | نموذج له أثر يُعرض أثناء الكتابة |
| B6 | `PicPosSidebarLayout.groups` + `PicPosFilterSidebar` | مجاميع مجمّعة تغيّر المحتوى: الخزينة |
| B7 | `PicPosSidebarLayout.report` + `PicPosFilterSidebar` | تقرير (معلّق على تصميم الشركة) |
| B8 | `PicPosSettingsBlock` | كتل الإعدادات: عنوان ٢٧٢ ومحتوى |
| B9 | `PicPosSplitLayout.masterData` | بيانات أساسية ≤ ٨ حقول: الوحدات، المستخدمون |
| B10 | `PicPosSplitLayout` + `PicPosTreeRow` | الأشجار: التصنيفات |
| B11 | `PicPosBoard` + `PicPosBoardColumn` | لوحة عمل: المطبخ |
| B12 | `PicPosEditorLayout` | المحرّرات: القالب، مصمم القاعة |
| B13 | `PicPosBlockingPage` | الدخول والقفل ومنع التشغيل |

**B1 — قائمة ولوحة المختار.** العرض ٤٠٠، و٣٦٠ حين يقلّ جسم الصفحة عن ١٠٠٠.

```dart
PicPosSplitLayout(
  list: PicPosListBox(
    toolbar: [searchField, categoryFilter],
    summary: tr('{n} صنفاً', {'n': count}),
    child: table,               // يملأ الارتفاع ويتمرّر وحده
    footer: [Text(totalLabel)], // اختياري
  ),
  panel: PicPosDetailPanel(
    title: item.name,
    subtitle: item.code,
    tags: [PicPosPill(tr('نشط'), tone: PicPosTone.ok)],
    empty: item == null ? PicPosEmptyState(icon: icon, title: screenTitle) : null,
    children: [
      PicPosFigureGrid(figures: [PicPosFigure(label: tr('سعر البيع'), value: price, unit: 'JOD')]),
      PicPosPanelSection(tr('البيانات')),
      PicPosLedgerLines(lines: [PicPosLedgerLine(tr('الباركود'), item.barcode)]),
    ],
    actions: [                  // زوجاً زوجاً، ثابتة أسفل اللوحة
      PicPosWideAction(FilledButton(onPressed: edit, child: Text(tr('تعديل')))),
      OutlinedButton(onPressed: card, child: Text(tr('بطاقة الصنف'))),
      OutlinedButton(onPressed: label, child: Text(tr('طباعة'))),
      PicPosWideAction(OutlinedButton(           // الخطر آخراً
        style: PicPosButtonStyles.dangerOutlined(context),
        onPressed: delete, child: Text(tr('حذف')))),
    ],
  ),
)
```

`PicPosWideAction` يُلفّ به الزر من الخارج (والحارس داخله)؛ لو كان داخل `PermissionGuard` لم يُعرف أنه عريض.

**B3/B6/B7 — عمود جانبي.**

```dart
PicPosSidebarLayout.filters(
  sidebar: PicPosFilterSidebar(
    children: [
      search,
      PicPosPanelSection(tr('المستودع')),
      PicPosOptionList<int?>(selected: id, onSelect: setWarehouse, options: [
        PicPosListOption(null, tr('الكل'), count: '128'),
      ]),
    ],
    totals: [PicPosLedgerLine(tr('الأصناف'), '128')],  // ثابتة أسفل العمود
  ),
  child: table,
)
```

**B4 — مستند.** مع `PicPosScreenScaffold(documentHeader: true)` (ترويسة ٤٨).

```dart
PicPosDocumentLayout(
  side: partyAndFields,       // ٢٧٦، يتمرّر وحده
  lines: linesTable,          // بارتفاع كامل
  bar: PicPosDocumentBar(     // ١٠٠، خارج التمرير دائماً
    flex: const [3, 2, 2, 3],
    zones: [subtotals, discount,
      PicPosDocumentTotal(label: tr('الصافي'), value: net, currency: 'JOD'), approve],
  ),
)
```

منطقة الشريط ارتفاعها ٩٨: سطران أو ثلاثة من `PicPosLedgerLines`، لا أكثر.

**B5 — نموذج وجانب حي.** سبب المنع نصّ ظاهر بجانب الزر المعطّل.

```dart
PicPosFormLayout(
  form: fields, live: preview,
  saveBar: PicPosSaveBar(
    reason: blockReason, blocked: blockReason != null,
    secondary: [printButton],
    primary: FilledButton(onPressed: blockReason == null ? save : null, child: Text(tr('حفظ'))),
  ),
)
```

**B8 · B10 · B11 · B12 · B13:** التواقيع في `picpos_b_pages.dart` و`picpos_b_panel.dart`، والأمثلة في `design_b_demos.dart`.

## قطع صغيرة

| المكوّن | متى |
|---|---|
| `PicPosPill(label, tone:)` | شارة حالة: نقطة ونص |
| `PicPosIconButton(icon:, tooltip:, dense:)` | زر أيقونة ٣٦ (٣٢ داخل الصف)؛ التلميح إلزامي |
| `PicPosKpiLine(figures:)` | مؤشرات الشاشة سطراً واحداً ٥٦. `PicPosKpiRow` القائم يرسمه تلقائياً |
| `PicPosFigureGrid` / `PicPosFigureView` | أرقام اللوحة ٢×٢ / رقم مفرد |
| `PicPosLedgerLines` | «تسمية … قيمة»؛ `child:` بدل القيمة لشارة أو زر |
| `PicPosPanelSection` | عنوان قسم داخل لوحة أو عمود |
| `PicPosFilterRow(children:, end:)` | صف فلاتر ٣٦ فوق الجدول |
| `PicPosSkeleton(rows:, rowHeight:)` | التحميل، بدل الدوّارة في الجداول واللوحات |
| `PicPosBox(radius:)` | إطار بطاقة بلا ظل (١٤، و١٧ للقائمة) |
| `PicPosButtonStyles` | `dense()` زر صف ٣٢ · `dangerOutlined(context)` · `danger()` داخل حوار · `pay()` |
| `context.picposInk/picposToneFill/picposToneBorder(tone)` · `picposSel` | ألوان الحالة والمختار في ودجت خاص |

## الجدول المشترك `PicPosDataTable`

التوقيع لم يتغيّر. في مكان محدود الارتفاع (`Expanded`، أو أي نمط أعلاه) يثبت رأس الأعمدة والمجاميع وتتمرّر الصفوف وحدها. داخل صفحة متمرّرة يمتد بطوله كما كان؛ فلإظهار الرأس الثابت ارفع عنه `SingleChildScrollView`.

## الحوارات

الحوار واحد (`PicPosDialog`)، وتختار مكانه **دالة الفتح**:

| العائلة | الفتح | متى |
|---|---|---|
| وسط | `showDialog(…)` | نموذج كبير أو خطر. العرض الافتراضي ٤٨٠؛ مرّر `width:` لغيره (٧٦٠، ١٠٨٠) |
| ورقة جانبية | `showPicPosSideSheet(context, width: 420 أو 560, builder: …)` | نموذج عادي: لا يغطي المستند |
| ملاصق لزره | `showPicPosAnchoredDialog(buttonContext, builder: …)` | تأكيد أو منتقٍ. مرّر سياق **الزر** (`Builder`) |
| خطر | `showPicPosDangerConfirm(…)` | عمودان: الأثر، وكلمة التأكيد |
| سؤال داخل الحوار | `PicPosDialog(ask: PicPosDialogAsk(…))` | بدل حوار ثالث فوق حوارين |

```dart
showPicPosSideSheet<void>(context, builder: (c) => PicPosDialog(
  icon: PhosphorIconsBold.arrowCircleDown,
  title: tr('سند قبض'),
  onCancel: () => Navigator.pop(c),
  primaryAction: PicPosDialogAction(label: tr('حفظ السند'), onPressed: save),
  body: fields,
));
```

- في الورقة والملاصق يُهمَل `PicPosDialog.width`؛ العرض من دالة الفتح.
- تذييل B: الثانوي · التلميح · «إلغاء» · الأساسي.
- الإغلاق بالنقر خارج الحوار كما كان (تغييره ينتظر قرار المالك). استعمل `barrierDismissible: false` حيث كان مستعملاً.
- `AlertDialog` الخام يأخذ من الثيم الزاوية والأزرار فقط؛ يُحوَّل مع شاشته.

## اختبار شاشتك

```powershell
$env:PICPOS_GOLDENS='1'; $env:PICPOS_SHOTS_TAG='my_wave'
flutter test --no-pub test/widget/design_b/quick_sale_classic_golden_test.dart   # يجب أن يبقى مطابقاً
flutter test --no-pub test/widget/design_b/lite_screens_shots_test.dart          # فيضان + صور كل شاشات لايت
```

لا تشغّل `--update-goldens` على ملف البيع السريع. العدّة تعمل بكثافة ويندوز (`TargetPlatform.windows`)؛ اختبار يقيس ارتفاع زر أو حقل بلا هذه المنصة يقيس شيئاً آخر.