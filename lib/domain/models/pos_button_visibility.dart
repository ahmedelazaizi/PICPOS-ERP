/// سجلُّ أزرار نقطة البيع القابلة للإظهار/الإخفاء — **مصدرٌ واحدٌ** للمعرّف
/// والتسمية والمفتاح والافتراضيّ وقفلِ الإخفاء.
///
/// شاشةُ الإعدادات تُبنى من [kPosButtons]، ومزوّدات القراءة تأخذ الافتراضيَّ
/// منه، وحارسُ «محفوظٌ ولا يُقرأ» يمشي عليه. فلا يبقى افتراضيّان مختلفان
/// لنفس الزرّ (كان `show_delivery_button` كذلك بين حوار الإعدادات والشاشة).
library;

/// الواجهاتُ التي تعرض الزرّ.
enum PosLayout { picpos, classic }

/// مجموعاتُ العرض في شاشة الإعدادات.
enum PosButtonGroup { checkout, invoices, returns, cart, topBar }

/// معرّفاتُ الأزرار. الأقفالُ ([PosButtonSpec.locked]) لا مفتاحَ لها.
enum PosButton {
  pay,
  saveAndPrint,
  shiftClose,
  saveOnly,
  lastInvoice,
  previousInvoices,
  quickReturn,
  noInvoiceReturn,
  exchange,
  hold,
  drawer,
  expense,
  tax,
  discount,
  customer,
  adhocCustomer,
  orderType,
  delivery,
  offers,
  keyboard,
  clearCart,
  invoiceEdit,
  invoiceReprint,
  kitchenPrint,
}

class PosButtonSpec {
  const PosButtonSpec({
    required this.id,
    required this.labelAr,
    required this.group,
    required this.layouts,
    this.settingKey,
    this.defaultShown = true,
    this.defaultFollowsDeliveryFeature = false,
    this.locked = false,
    this.shortcuts = const <String>[],
  }) : assert(
         locked ? settingKey == null : settingKey != null,
         'الزرّ المقفول بلا مفتاح، وغيرُ المقفول لا بدّ له من مفتاح',
       );

  final PosButton id;

  /// التسميةُ العربيّة؛ تمرُّ على `tr()` عند العرض (المفتاحُ = النصُّ العربيّ).
  final String labelAr;
  final PosButtonGroup group;
  final Set<PosLayout> layouts;

  /// مفتاحُ جدول `settings` (`'true'`/`'false'`)، أو `null` للمقفول.
  final String? settingKey;

  /// القيمةُ حين لا يوجد مفتاحٌ مخزَّن. كلُّها «ظاهر» فلا يتغيّر سلوكُ
  /// التنصيبات القائمة، عدا التوصيل (تتبع ميزةَ التوصيل في الملفّ).
  final bool defaultShown;

  /// `true` للتوصيل وحده: الافتراضيُّ = `AppConfig.features.deliveryEnabled`.
  final bool defaultFollowsDeliveryFeature;

  /// أزرار الدفع/الإغلاق الحرجة: تظهر مهما خُزِّن، وتُعرض معطَّلةً في الشاشة.
  final bool locked;

  /// اختصاراتُ لوحة المفاتيح المرتبطة (للعرض فقط) — تتعطّل مع إخفاء الزرّ.
  final List<String> shortcuts;
}

const kPosButtons = <PosButtonSpec>[
  // ── الدفع والسلة ──
  PosButtonSpec(
    id: PosButton.pay,
    labelAr: 'دفع',
    group: PosButtonGroup.checkout,
    layouts: {PosLayout.picpos},
    locked: true,
    shortcuts: ['F4'],
  ),
  PosButtonSpec(
    id: PosButton.saveAndPrint,
    labelAr: 'حفظ وطباعة',
    group: PosButtonGroup.checkout,
    layouts: {PosLayout.classic},
    locked: true,
    shortcuts: ['F12'],
  ),
  PosButtonSpec(
    id: PosButton.shiftClose,
    labelAr: 'إغلاق الوردية',
    group: PosButtonGroup.checkout,
    layouts: {PosLayout.picpos, PosLayout.classic},
    locked: true,
    shortcuts: ['F10 (Classic)'],
  ),
  PosButtonSpec(
    id: PosButton.saveOnly,
    labelAr: 'الحفظ فقط',
    group: PosButtonGroup.checkout,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'pos_show_save_only',
    shortcuts: ['F2 (PicPos)', 'F9'],
  ),
  PosButtonSpec(
    id: PosButton.tax,
    labelAr: 'زر الضريبة',
    group: PosButtonGroup.checkout,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'show_tax_button_pos',
  ),
  PosButtonSpec(
    id: PosButton.discount,
    labelAr: 'زر الخصم',
    group: PosButtonGroup.checkout,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'show_discount_button_pos',
    shortcuts: ['F8 (PicPos)'],
  ),
  PosButtonSpec(
    id: PosButton.drawer,
    labelAr: 'زر الدرج',
    group: PosButtonGroup.checkout,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'show_drawer_button_pos',
  ),
  PosButtonSpec(
    id: PosButton.expense,
    labelAr: 'زر المصاريف',
    group: PosButtonGroup.checkout,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'show_expense_button_pos',
    shortcuts: ['F7 (Classic)'],
  ),
  PosButtonSpec(
    id: PosButton.customer,
    labelAr: 'إضافة عميل',
    group: PosButtonGroup.checkout,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'pos_show_add_customer',
    shortcuts: ['F5 (PicPos)', 'F4 (Classic)'],
  ),
  PosButtonSpec(
    id: PosButton.adhocCustomer,
    labelAr: 'اسم العميل بالسلة',
    group: PosButtonGroup.checkout,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'pos_show_adhoc_customer',
  ),
  PosButtonSpec(
    id: PosButton.orderType,
    labelAr: 'نوع الطلب',
    group: PosButtonGroup.checkout,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'pos_show_order_type',
  ),
  PosButtonSpec(
    id: PosButton.delivery,
    labelAr: 'زر التوصيل',
    group: PosButtonGroup.checkout,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'show_delivery_button',
    defaultFollowsDeliveryFeature: true,
  ),
  PosButtonSpec(
    id: PosButton.clearCart,
    labelAr: 'زر مسح الكل',
    group: PosButtonGroup.cart,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'pos_show_clear_cart_button',
    shortcuts: ['Delete (Classic)'],
  ),
  // ── الفواتير ──
  PosButtonSpec(
    id: PosButton.lastInvoice,
    labelAr: 'زر الفاتورة السابقة',
    group: PosButtonGroup.invoices,
    layouts: {PosLayout.picpos},
    settingKey: 'pos_show_last_invoice_button',
    shortcuts: ['F3'],
  ),
  PosButtonSpec(
    id: PosButton.previousInvoices,
    labelAr: 'زر الفواتير السابقة',
    group: PosButtonGroup.invoices,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'pos_show_previous_invoices_button',
    shortcuts: ['F11'],
  ),
  PosButtonSpec(
    id: PosButton.invoiceEdit,
    labelAr: 'تعديل الفاتورة (في الفواتير السابقة)',
    group: PosButtonGroup.invoices,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'pos_show_invoice_edit_button',
  ),
  PosButtonSpec(
    id: PosButton.invoiceReprint,
    labelAr: 'إعادة الطباعة (في الفواتير السابقة)',
    group: PosButtonGroup.invoices,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'pos_show_invoice_reprint_button',
  ),
  PosButtonSpec(
    id: PosButton.kitchenPrint,
    labelAr: 'طباعة المطبخ (في الفواتير السابقة)',
    group: PosButtonGroup.invoices,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'pos_show_kitchen_print_button',
  ),
  // ── المرتجع والاستبدال والتعليق ──
  PosButtonSpec(
    id: PosButton.quickReturn,
    labelAr: 'زر المرتجعات',
    group: PosButtonGroup.returns,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'show_return_button_pos',
    shortcuts: ['F10 (PicPos)', 'F5 (Classic)'],
  ),
  PosButtonSpec(
    id: PosButton.noInvoiceReturn,
    labelAr: 'زر مرتجع بدون فاتورة',
    group: PosButtonGroup.returns,
    layouts: {PosLayout.picpos},
    settingKey: 'pos_show_no_invoice_return_button',
  ),
  PosButtonSpec(
    id: PosButton.exchange,
    labelAr: 'زر الاستبدال',
    group: PosButtonGroup.returns,
    layouts: {PosLayout.picpos},
    settingKey: 'show_exchange_button_pos',
  ),
  PosButtonSpec(
    id: PosButton.hold,
    labelAr: 'أزرار التعليق',
    group: PosButtonGroup.returns,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'show_hold_button_pos',
    shortcuts: ['F6', 'F7 (PicPos)', 'F2 (Classic)'],
  ),
  // ── الشريط العلوي ──
  PosButtonSpec(
    id: PosButton.offers,
    labelAr: 'زر العروض',
    group: PosButtonGroup.cart,
    layouts: {PosLayout.picpos, PosLayout.classic},
    settingKey: 'show_offers_button_pos',
    shortcuts: ['F3 (Classic)'],
  ),
  PosButtonSpec(
    id: PosButton.keyboard,
    labelAr: 'لوحة المفاتيح',
    group: PosButtonGroup.topBar,
    layouts: {PosLayout.classic},
    settingKey: 'show_keyboard_button_pos',
  ),
];

final Map<PosButton, PosButtonSpec> _byId = {
  for (final s in kPosButtons) s.id: s,
};

/// المواصفةُ بحسب مفتاح الإعداد (للأزرار غير المقفولة).
final Map<String, PosButtonSpec> posButtonSpecsByKey = {
  for (final s in kPosButtons)
    if (s.settingKey != null) s.settingKey!: s,
};

/// مواصفةُ الزرّ [id]. كلُّ قيمةٍ من [PosButton] مسجَّلة (يحرس ذلك اختبار).
PosButtonSpec posButtonSpec(PosButton id) => _byId[id]!;

/// هل يظهر الزرّ؟ [raw] = القيمةُ المخزَّنة (أو `null` إن لم تُحفظ).
///
/// المقفولُ يظهر دائماً. [deliveryFeatureEnabled] هو الافتراضيُّ لزرّ
/// التوصيل حين لا قيمةَ مخزَّنة (`AppConfig.features.deliveryEnabled`).
bool isPosButtonVisible(
  PosButtonSpec spec,
  String? raw, {
  bool deliveryFeatureEnabled = false,
}) {
  if (spec.locked) return true;
  if (raw == null) {
    return spec.defaultFollowsDeliveryFeature
        ? deliveryFeatureEnabled
        : spec.defaultShown;
  }
  return raw != 'false';
}

/// الأزرارُ المعروضة في [layout] (للشاشة).
Iterable<PosButtonSpec> posButtonsFor(PosLayout layout) =>
    kPosButtons.where((s) => s.layouts.contains(layout));
