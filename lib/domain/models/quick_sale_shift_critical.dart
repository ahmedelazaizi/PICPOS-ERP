part of 'quick_sale_policy.dart';

// «الحد الحرج» لفرق الوردية — §٤ `critdiff` (قرار المالك).
//
// ثلاث طبقات لا رفضَ فيها أبداً:
//   (أ) أيُّ فرقٍ يُغلَق ويُرحَّل له قيدُ تسويةٍ تلقائيّ؛
//   (ب) فوق `diffmax` يلزم سببٌ مكتوب؛
//   (ج) فوق هذا الحد يلزم اعتمادُ مدير — مسارُ موافقةٍ لا رفض.
// الافتراضُ «بلا حد» فيبقى السلوكُ (أ)+(ب) إلى أن يضبطه المالك.
//
// ملفٌّ جزئيٌّ (`part`) كي يصل إلى `_rowById` الخاصّ، ولأن
// `quick_sale_policy.dart` عند سقفِ حجمِ الملفات (file_size_ratchet).

/// صفُّ الإعداد — يُدرَج بعد `diffmax` في مجموعة «الإغلاق».
const QuickSaleRow kQuickSaleCritDiffRow = QuickSaleRow(
  id: 'critdiff',
  settingKey: 'pos_shift_critical_threshold',
  kind: QuickSaleControl.pill,
  title: 'الحد الحرج (يتطلب موافقة مدير)',
  sub: 'فوقه يلزم موافقة مدير بكلمة مروره قبل الإغلاق — لا رفض',
  options: ['بلا حد', '١٠٠', '٥٠٠', '١٠٠٠'],
  defaultIndex: 0,
  enforced: true,
);

/// الحدُّ الحرج بعملة المحل — `null` بلا حد.
double? quickSaleShiftCriticalLimit(QuickSalePolicyValues v) =>
    const <double?>[null, 100, 500, 1000][v.indexOf(_rowById('critdiff'))];

/// هل يحتاج فرقُ الوردية اعتمادَ مدير؟ بالقيمة المطلقة، و`null` بلا حد.
bool quickSaleShiftNeedsApproval({
  required double difference,
  required double? limit,
}) =>
    limit != null && difference.abs() > limit;

const QuickSaleRow kQuickSaleDrawerShiftRow = QuickSaleRow(
  id: 'drawerShiftOpen',
  settingKey: 'pos_open_drawer_on_shift_open',
  kind: QuickSaleControl.toggle,
  title: 'فتح الدرج عند فتح الوردية',
  sub: 'اختياري؛ مغلق افتراضياً',
  defaultIndex: 0,
  enforced: true,
);
