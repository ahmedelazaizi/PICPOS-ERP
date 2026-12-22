// S4.4 — قواعدُ البيع النقديّ في فاتورة المبيعات (قرارُ المالك هـ).
//
// • «نقدي» (وهو الافتراضيّ) بلا عميل ⇒ يُختار العميلُ النقديّ النظاميّ، وتصير
//   خانةُ العميل حقلاً نصّيّاً لاسمه (لا حسابَ يُفتح — الاسمُ على الفاتورة).
// • مع العميل النقديّ يُعطَّل «آجل» ويُرفض النقصُ في المدفوع قبل الحفظ؛ وهذا
//   يطابق ما يفرضه `SaleCreditPartyGuard` في الخادم (خطُّ الدفاع الباقي).
//
// ⚠️ المنطقُ هنا مستقلٌّ عن موضع الودجت: المرحلةُ ٥ تنقل طريقةَ الدفع إلى
// الترويسة فلا يتغيّر إلّا مَن ينادي هذه الدوالّ.
part of 'picpos_invoice_form.dart';

/// هل المدفوعُ يغطّي الصافيَ ضمن تسامح النقص؟
///
/// **حدٌّ واحد:** `kSettlementEpsilon` (0.01 = ١٠ فلسات بثلاث خانات) — قاعدةُ
/// النظام نفسُها: `SaleCreditPartyGuard.kUnpaidEpsilon` وحالةُ الفاتورة في DAO
/// المبيعات و`FinancialUtils.balanceTolerance` كلُّها 0.01، فالواجهةُ تطابق
/// الخادمَ حرفاً. والباقي يُقرَّب إلى خانات العملة (`remainingAfter`) قبل
/// المقارنة فلا يُخطئ الحدُّ بكسور الفاصلة العائمة (10 − 9.99 = 0.0099999…).
bool picPosPaidInFull(PicPosInvoiceTotals totals, double paidRaw) =>
    totals.remainingAfter(paidRaw) <= kSettlementEpsilon;

extension _CashRulesState on _PicPosInvoiceFormState {
  /// العميلُ النقديّ النظاميّ بين الأطراف المعروضة — `null` إن لم يُمرَّر.
  PicPosPartyOption? get _cashParty =>
      widget.parties.where((p) => p.isCashParty).firstOrNull;

  /// «آجل» ممنوعٌ: الطرفُ المختار هو العميلُ النقديّ.
  bool get _creditBlocked =>
      widget.kind.isSales && (_party?.isCashParty ?? false);

  /// فاتورةٌ جديدة بالنقد الافتراضيّ ولا طرفَ بعد ⇒ العميلُ النقديّ.
  void _preselectCashParty() {
    if (widget.initial != null ||
        _partyId != null ||
        _paymentMethod != 'cash' ||
        !widget.kind.isSales ||
        widget.onOneTimeCustomerChanged == null) {
      return;
    }
    _partyId = _cashParty?.id;
  }

  /// اختيارُ طرفٍ من البحث أو الحوار. العميلُ النقديّ يُخرج «آجل» إلى «نقدي»
  /// ويعيد المدفوعَ إلى الصافي؛ والخروجُ منه يمحو الاسمَ الحرّ.
  void _selectParty(int id) {
    // الخانةُ قد تُستبدَل بحقل الاسم النقديّ: يُسحَب التركيزُ أولاً فتُغلق
    // قائمةُ الاقتراحات وهي مركَّبة، ثمّ يُطبَّق الاختيار (وإلّا أُغلقت بعد
    // فكّ الـOverlay فسقط تأكيدُ الإطار).
    FocusManager.instance.primaryFocus?.unfocus();
    Future.microtask(() {
      if (mounted) _applyParty(id);
    });
  }

  void _applyParty(int id) {
    setState(() {
      _partyId = id;
      final cash = _party?.isCashParty ?? false;
      if (cash && widget.kind.isSales) {
        if (_paymentMethod == 'credit') _paymentMethod = 'cash';
        _paidTouched = false;
      } else {
        _oneTimeName = '';
        _oneTimePhone = '';
      }
    });
    _syncAutoPaid();
  }

  /// «اختيار عميل مسجّل» من حقل اسم العميل النقديّ: يُفرَّغ الطرفُ فيعود البحث.
  void _useRegisteredCustomer() {
    setState(() {
      _partyId = null;
      _oneTimeName = '';
      _oneTimePhone = '';
    });
  }

  /// المتبقي الذي سيُسجَّل ذمّةً بصمتٍ لو حُفظت الفاتورة الآن، أو `null`.
  ///
  /// يلزم التأكيدُ حين: بيعٌ + عميلٌ مسجَّل (غير النقديّ) + طريقةُ «نقدي» أو
  /// «تحويل» + مدفوعٌ دون الصافي. أمّا «آجل» فقصدٌ صريحٌ فلا يُسأل عنه.
  /// الحقلُ الفارغ أو النصُّ غير الرقميّ يُقرأ صفراً فيظهر هنا ذمّةً كاملة.
  double? _silentReceivable() {
    if (!widget.kind.isSales ||
        _partyId == null ||
        _creditBlocked ||
        _paymentMethod == 'credit') {
      return null;
    }
    final t = _totals;
    if (picPosPaidInFull(t, _paidRaw)) return null;
    return t.remainingAfter(_paidRaw);
  }

  /// تأكيدٌ صريحٌ قبل حفظ دفعٍ جزئيٍّ باسم «نقدي/تحويل» لعميلٍ مسجَّل.
  /// الدفعُ الجزئيُّ المشروعُ يبقى مسموحاً؛ المطلوبُ ألّا يصير ذمّةً بلا علم.
  Future<bool> _confirmPartialPayment(double remaining) async {
    final r = remaining.toStringAsFixed(AppConstants.decimalPlaces);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('picpos_partial_confirm'),
        title: Text(tr('مدفوع أقل من الصافي')),
        content: Text(tr(
          'المدفوع أقل من صافي الفاتورة، وسيُسجَّل المتبقي {r} ذمّةً على العميل. متابعة الحفظ؟',
          {'r': r},
        )),
        actions: [
          TextButton(
            key: const Key('picpos_partial_confirm_cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('رجوع للتعديل')),
          ),
          FilledButton(
            key: const Key('picpos_partial_confirm_ok'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('حفظ بالمتبقي ذمّة')),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  /// منعٌ مبكرٌ: البيعُ على العميل النقديّ يُسدَّد كاملاً.
  String? _cashShortPaymentReason() {
    if (!_creditBlocked) return null;
    if (picPosPaidInFull(_totals, _paidRaw)) return null;
    return tr('البيع النقدي يُسدَّد كاملاً');
  }
}

/// حبّاتُ طريقة الدفع — «آجل» معطَّلةٌ مع العميل النقديّ.
class _PicPosPaymentMethods extends StatelessWidget {
  const _PicPosPaymentMethods({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  Widget build(BuildContext context) {
    final methods = [
      ('cash', tr('نقدي'), PhosphorIconsBold.money),
      ('credit', tr('آجل'), PhosphorIconsBold.calendarDot),
      ('transfer', tr('تحويل'), PhosphorIconsBold.squaresFour),
    ];
    final muted = _fMuted(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _fField(context),
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          for (final (key, label, icon) in methods)
            Expanded(child: _pill(key, label, icon, muted)),
        ],
      ),
    );
  }

  Widget _pill(String key, String label, IconData icon, Color muted) {
    final selected = state._paymentMethod == key;
    final blocked = key == 'credit' && state._creditBlocked;
    final fg = selected
        ? Colors.white
        : (blocked ? muted.withValues(alpha: .4) : muted);
    final pill = Material(
      color: selected ? AppColors.primary : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        key: ValueKey('picpos_method_$key'),
        borderRadius: BorderRadius.circular(8),
        // ‏«آجل» يُصفِّر المدفوع و«نقدي» يملؤه بالكامل — **تهيئةً لا إلزاماً**.
        // الحقلُ يبقى مصدرَ الحقيقة لِما يُحفَظ، واختيارُ الطريقةِ صراحةً
        // يُعيد تسليحَ التهيئة (من نقر الحبّةَ يطلب رقمَها).
        onTap: blocked
            ? null
            : () {
                state.setState(() {
                  state._paymentMethod = key;
                  state._paidTouched = false;
                });
                state._syncAutoPaid();
              },
        child: SizedBox(
          // ≥ ٣٦ (٤٤ للمس) — كثافةُ المرحلة ٢.
          height: state._density.buttonHeight,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 13, color: fg),
              const SizedBox(width: 6),
              // مرنٌ: الشريطُ السفليُّ يلتفّ والحبّةُ لا تفيض على عرضٍ ضيّق.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: FontScale.caption,
                      fontWeight:
                          selected ? FontWeight.w800 : FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return blocked
        ? Tooltip(message: tr('البيع النقدي يُسدَّد كاملاً'), child: pill)
        : pill;
  }
}
