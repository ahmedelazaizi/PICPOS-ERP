// نسبةُ الضريبة على مستوى سطر الفاتورة + «صنف جديد» في المشتريات.
//
// ═══ قرارُ المالك ═══
// نسبةُ الصنف تُسجَّل عليه (شاشةُ الأصناف أو استيراد Excel) وتظهر في الفواتير
// **حسب الصنف**؛ وتعديلُها على السطر **استثناءٌ مسموحٌ** (القانونُ الأردنيّ).
// وفي المشتريات يُسجَّل الصنفُ الجديدُ من الفاتورة نفسها فتُحفَظ نسبتُه على
// الصنف وعلى السطر معاً.
//
// ═══ الاختيار ═══
// النقرُ على الحبّة يبقى «تبديلَ التفعيل» كما كان. والاختيارُ بالنقر المطوَّل
// أو بالزرّ الأيمن (لا قائمةَ منبثقةً في هذا النموذج؛ حوارُ الاختيار هو منتقي
// PicPos الموحَّد `showPicPosOptionPicker`). والنسبُ من [TaxRatePolicy] وحدَها.
//
// ═══ الصلاحيّة ═══
// [_lineTaxEditable]: المشتريات بصلاحيّة تعديل التكلفة القائمة
// (`purchases_cost_edit` عبر purchaseCostEditable)؛ والمبيعات بصلاحيّة تعديل
// سعر السطر القائمة `pos_price_edit` (يمرّرها المنادي من النطاق
// `PicPosInvoiceScope.canEditLineTax`). لا كودَ جديد؛ ومن لا يملكها يرى
// النسبةَ ولا يغيّرها، والافتراضيّ للمبيعات «لا».
//
// ═══ التدقيق ═══
// يُلحَق بالسطر المخالِف لنسبة صنفه المفتاحُ [kProductTaxRateKey] في خريطة
// الحفظ ([_saveItems])؛ والشاشةُ المستضيفةُ تكتب سجلَّ التدقيق بعد الحفظ.
part of 'picpos_invoice_form.dart';

bool _sameRate(double a, double b) => (a - b).abs() < 1e-9;

extension _PicPosLineTax on _PicPosInvoiceFormState {
  /// النسبةُ المطبَّقةُ فعلاً — صفرٌ حين تُطفأ الحبّة.
  double _effectiveRateOf(PicPosInvoiceLine l) => l.taxEnabled ? l.taxRate : 0.0;

  PicPosProductOption? _productOf(int id) =>
      [...widget.products, ..._extraProducts]
          .where((p) => p.id == id)
          .firstOrNull;

  /// نسبةُ الصنف كما تُملأ على سطرٍ جديد — `null` لصنفٍ أُنشئ من هذه الفاتورة
  /// (نسبتُه ليست مخالفة) أو غيرِ معروف.
  double? _baselineRateOf(PicPosInvoiceLine l) {
    if (_newProductIds.contains(l.productId)) return null;
    final p = widget.products.where((x) => x.id == l.productId).firstOrNull;
    if (p == null) return null;
    return effectiveItemTaxRate(
      rate: p.taxRate,
      exempt: p.taxExempt,
      companyDefault: widget.systemTaxRate,
    );
  }

  /// سطرٌ خالفت نسبتُه المطبَّقةُ نسبةَ صنفه — **ولم تكن** هي نفسَها
  /// المخزَّنةَ على فاتورةٍ مفتوحةٍ للتعديل (لا تُتَّهَم فاتورةٌ قديمةٌ بتغيّرٍ
  /// لم يفعله أحد، كأن تتغيّر نسبةُ الصنف بعدها).
  bool _isOverride(PicPosInvoiceLine l) {
    final base = _baselineRateOf(l);
    if (base == null) return false;
    final now = _effectiveRateOf(l);
    if (_sameRate(now, base)) return false;
    final stored = _storedRates[l.productId];
    return stored == null || !_sameRate(now, stored);
  }

  /// تُنادى من `initState` حين تُفتَح الشاشةُ على فاتورةٍ قائمة.
  void _rememberStoredRates(List<PicPosInvoiceLine> lines) {
    for (final l in lines) {
      _storedRates[l.productId] = _effectiveRateOf(l);
    }
  }

  /// خريطةُ الحفظ — `toSaveMap` كما هي، ويُضاف لمخالِف النسبة نسبةُ صنفه.
  List<Map<String, dynamic>> _saveItems() => [
        for (final l in _lines)
          {
            ...l.toSaveMap(widget.kind),
            if (_isOverride(l)) kProductTaxRateKey: _baselineRateOf(l),
          },
      ];

  /// سببُ المنع إن حملت مخالفةٌ نسبةً خارج السلّم (`TaxRatePolicy`).
  String? _taxRateBlockingReason() {
    for (final l in _lines) {
      if (_isOverride(l) && !TaxRatePolicy.isAllowed(_effectiveRateOf(l))) {
        return tr('نسبة الضريبة {p0}% على الصنف «{p1}» غير مسموح بها', {
          'p0': _effectiveRateOf(l),
          'p1': l.productName,
        });
      }
    }
    return null;
  }

  bool get _lineTaxEditable =>
      widget.lineTaxRateEditable ??
      (!widget.kind.isSales && widget.purchaseCostEditable);

  /// يفتح اختيارَ نسبةِ السطر [i].
  Future<void> _pickLineTaxRate(int i) async {
    if (i < 0 || i >= _lines.length) return;
    if (!_lineTaxEditable) {
      _toast(tr('لا تملك صلاحية تعديل نسبة الضريبة على السطر'));
      return;
    }
    final line = _lines[i];
    if (_productOf(line.productId)?.taxExempt ?? false) {
      _toast(tr('الصنف معفى من الضريبة — لا تُعدَّل نسبته على السطر'));
      return;
    }
    final current = _effectiveRateOf(line);
    final chosen = await showPicPosOptionPicker<double>(
      context: context,
      title: tr('نسبة الضريبة على السطر'),
      subtitle: line.productName,
      icon: PhosphorIconsBold.percent,
      options: [
        for (final r in TaxRatePolicy.activeRates)
          PicPosOption<double>(
            value: r,
            label: r > 0
                ? '${r == r.roundToDouble() ? r.toStringAsFixed(0) : r}%'
                : tr('بلا ضريبة (0%)'),
          ),
      ],
      selected: current,
      width: 380,
    );
    if (chosen == null || !mounted) return;
    _applyLineTaxRate(i, chosen);
  }

  /// يطبّق نسبةً على السطر بعد فحص السلّم — صفرٌ يُطفئ الحبّة (معفىً) فيصل
  /// المحرّكَ كما يُعرَض.
  void _applyLineTaxRate(int i, double rate) {
    if (!_lineTaxEditable) return;
    try {
      TaxRatePolicy.assertAllowed(rate);
    } on ArgumentError catch (e) {
      _toast('${e.message}');
      return;
    }
    _updateLine(i, _lines[i].copyWith(taxRate: rate, taxEnabled: rate > 0));
  }

  bool get _canCreateProduct =>
      !widget.kind.isSales && widget.onCreateProduct != null;

  /// «صنف جديد» — الحوارُ ينفّذه المنادي (يفتح `AddProductDialog` الحيَّ
  /// ويحرس صلاحيّةَ إضافة صنف)، والنموذجُ يُدرج الصنفَ سطراً بنسبته.
  Future<void> _createProductFromInvoice() async {
    final create = widget.onCreateProduct;
    if (create == null) return;
    final p = await create(context);
    if (p == null || !mounted) return;
    _extraProducts.add(p);
    _newProductIds.add(p.id);
    _addProduct(p);
  }
}

/// زرُّ «صنف جديد» في سطر الإضافة السريعة (المشتريات وحدَها).
class _PicPosNewProductButton extends StatelessWidget {
  const _PicPosNewProductButton({required this.state, required this.height});
  final _PicPosInvoiceFormState state;
  final double height;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      key: const Key('picpos_new_product_button'),
      onPressed: state._createProductFromInvoice,
      icon: const Icon(PhosphorIconsBold.plusCircle, size: 15),
      label: Text(tr('صنف جديد')),
      style: OutlinedButton.styleFrom(
        minimumSize: Size(0, height),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
    );
  }
}
