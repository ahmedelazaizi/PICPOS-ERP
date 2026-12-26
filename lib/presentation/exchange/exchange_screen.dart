import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../domain/entities/product_entity.dart';
import '../../domain/models/exchange_payment.dart';
import '../../domain/models/exchange_settlement.dart';
import '../../domain/models/returnable_line.dart';
import '../widgets/unified_product_search_field.dart';
import 'exchange_draft.dart';

/// فاتورةٌ مرشَّحةٌ في بحث المرتجَع.
class ExchangeInvoiceHit {
  final int id;
  final String number;
  final double total;
  final double deliveryFee;
  final DateTime date;
  final String? customerName;
  final Future<List<ReturnableLine>> Function() loadLines;

  const ExchangeInvoiceHit({
    required this.id,
    required this.number,
    required this.total,
    required this.date,
    required this.loadLines,
    this.deliveryFee = 0,
    this.customerName,
  });
}

/// مصادرُ بيانات الشاشة — تُحقن كي تُختبر بلا قاعدة ولا Riverpod.
class ExchangeScreenDeps {
  final List<ProductEntity> products;
  final List<({int id, String name})> customers;

  /// بحثٌ برقم الفاتورة أو باركود الإيصال أو اسم العميل أو التاريخ.
  final Future<List<ExchangeInvoiceHit>> Function(String query) searchInvoices;

  const ExchangeScreenDeps({
    required this.products,
    required this.searchInvoices,
    this.customers = const [],
  });
}

/// شاشةُ الاستبدال: **الصنفُ المُرجَع** · **الصنفُ البديل** · **الملخّص**.
///
/// [onConfirm] تنفّذ العمليةَ الذرّيةَ وتُرجع نصَّ الخطأ أو `null` عند النجاح
/// (فتُغلق الشاشةُ). الشاشةُ نفسُها لا تلمس قاعدةَ البيانات.
class ExchangeScreen extends StatefulWidget {
  final ExchangeDraft draft;
  final ExchangeScreenDeps deps;
  final Future<String?> Function(bool printReceipt) onConfirm;

  const ExchangeScreen({
    super.key,
    required this.draft,
    required this.deps,
    required this.onConfirm,
  });

  @override
  State<ExchangeScreen> createState() => _ExchangeScreenState();
}

class _ExchangeScreenState extends State<ExchangeScreen> {
  bool _busy = false;
  bool _print = true;
  String? _error;

  ExchangeDraft get d => widget.draft;

  @override
  void initState() {
    super.initState();
    d.addListener(_rebuild);
  }

  @override
  void dispose() {
    d.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await widget.onConfirm(_print);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
    if (err == null && Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('استبدال الصنف')),
          leading: IconButton(
            key: const ValueKey('exchange-close'),
            icon: const Icon(Icons.close),
            onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
          ),
        ),
        body: LayoutBuilder(builder: (context, c) {
          final returned = _ReturnedPanel(draft: d, deps: widget.deps);
          final replacement = _ReplacementPanel(draft: d, deps: widget.deps);
          final summary = _SummaryCard(
            draft: d,
            customers: widget.deps.customers,
            busy: _busy,
            error: _error,
            printReceipt: _print,
            onPrintChanged: (v) => setState(() => _print = v),
            onConfirm: _confirm,
          );
          if (c.maxWidth >= 900) {
            return Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 3, child: returned),
                  const SizedBox(width: 8),
                  Expanded(flex: 3, child: replacement),
                  const SizedBox(width: 8),
                  Expanded(flex: 3, child: summary),
                ],
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(8),
            children: [
              SizedBox(height: 420, child: returned),
              const SizedBox(height: 8),
              SizedBox(height: 420, child: replacement),
              const SizedBox(height: 8),
              SizedBox(height: 560, child: summary),
            ],
          );
        }),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// الشقّ الأول: الصنف المُرجَع
// ─────────────────────────────────────────────────────────────────────────

class _PanelFrame extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final Widget child;
  const _PanelFrame({
    required this.title,
    required this.icon,
    required this.color,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: color.withValues(alpha: 0.12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                Icon(icon, color: color, size: IconScale.medium),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(title,
                      style: TextStyle(
                          fontWeight: FontWeight.bold, color: color)),
                ),
              ]),
            ),
            Expanded(
              child: Padding(padding: const EdgeInsets.all(10), child: child),
            ),
          ],
        ),
      );
}

class _ReturnedPanel extends StatefulWidget {
  final ExchangeDraft draft;
  final ExchangeScreenDeps deps;
  const _ReturnedPanel({required this.draft, required this.deps});

  @override
  State<_ReturnedPanel> createState() => _ReturnedPanelState();
}

class _ReturnedPanelState extends State<_ReturnedPanel> {
  final _query = TextEditingController();
  List<ExchangeInvoiceHit> _hits = const [];
  bool _searched = false;
  String? _qtyError;

  ExchangeDraft get d => widget.draft;

  Future<void> _search() async {
    final hits = await widget.deps.searchInvoices(_query.text.trim());
    if (!mounted) return;
    setState(() {
      _hits = hits;
      _searched = true;
    });
  }

  Future<void> _pick(ExchangeInvoiceHit h) async {
    final lines = await h.loadLines();
    if (!mounted) return;
    d.selectInvoice(
      id: h.id,
      number: h.number,
      total: h.total,
      deliveryFee: h.deliveryFee,
      lines: lines,
    );
    setState(() => _hits = const []);
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _PanelFrame(
      title: tr('الصنف المُرجَع'),
      icon: PhosphorIconsBold.arrowUUpLeft,
      color: Colors.red.shade700,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            key: const ValueKey('exchange-mode'),
            segments: [
              ButtonSegment(
                value: false,
                label: Text(tr('بفاتورة'), key: const ValueKey('exchange-mode-invoice')),
              ),
              ButtonSegment(
                value: true,
                label: Text(tr('بدون فاتورة'),
                    key: const ValueKey('exchange-mode-no-invoice')),
              ),
            ],
            selected: {d.noInvoice},
            onSelectionChanged: (s) => d.noInvoice = s.first,
          ),
          const SizedBox(height: 8),
          Expanded(child: d.noInvoice ? _noInvoiceBody() : _invoiceBody()),
        ],
      ),
    );
  }

  Widget _noInvoiceBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UnifiedProductSearchField<ProductEntity>(
          textFieldKey: const ValueKey('exchange-returned-search'),
          items: widget.deps.products,
          nameOf: (p) => p.name,
          codeOf: (p) => p.code,
          barcodesOf: (p) => [p.barcode ?? ''],
          priceOf: (p) => p.salePrice,
          stockOf: (p) => p.currentStock,
          hintText: tr('ابحث بالاسم أو الباركود للصنف المُرجَع'),
          onSelected: d.addNoInvoiceReturned,
        ),
        const SizedBox(height: 6),
        Text(
          tr('السعرُ هو ما يُحتسب للعميل عند الإرجاع. فوق الحدّ يلزم مسؤول.'),
          style: TextStyle(
              fontSize: FontScale.micro,
              color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: ListView(
            children: [
              for (final l in d.noInvoiceReturned)
                _LineRow(
                  key: ObjectKey(l),
                  line: l,
                  showDiscount: false,
                  onChanged: d.touch,
                  onRemove: () => d.removeNoInvoiceReturned(l),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _invoiceBody() {
    if (d.invoiceId != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                tr('فاتورة #{p0}', {'p0': d.invoiceNumber}),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            TextButton(
              key: const ValueKey('exchange-change-invoice'),
              onPressed: () => setState(() => d.invoiceId = null),
              child: Text(tr('تغيير الفاتورة')),
            ),
          ]),
          if (_qtyError != null)
            Text(_qtyError!, style: const TextStyle(color: Colors.red, fontSize: FontScale.caption)),
          Expanded(
            child: ListView(
              children: [
                for (final l in d.invoiceLines)
                  ListTile(
                    dense: true,
                    title: Text(l.productName),
                    subtitle: Text(tr(
                        'المباع {p0} · سبق إرجاعه {p1} · المتاح {p2}', {
                      'p0': l.soldQty,
                      'p1': l.alreadyReturnedQty,
                      'p2': l.availableQty,
                    })),
                    trailing: SizedBox(
                      width: 70,
                      child: TextFormField(
                        key: ValueKey('exchange-return-qty-${l.invoiceItemId}'),
                        initialValue:
                            (d.returnQty[l.invoiceItemId] ?? 0).toString(),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        textAlign: TextAlign.center,
                        decoration: const InputDecoration(isDense: true),
                        onChanged: (v) {
                          final q = double.tryParse(v) ?? 0;
                          final ok = d.setReturnQty(l.invoiceItemId, q);
                          setState(() => _qtyError = ok
                              ? null
                              : tr('لا يمكن إرجاع أكثر من المتاح ({p0}) للصنف {p1}',
                                  {'p0': l.availableQty, 'p1': l.productName}));
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('exchange-returned-search'),
          controller: _query,
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            hintText:
                tr('رقم الفاتورة / باركود الإيصال / العميل / التاريخ'),
            suffixIcon: IconButton(
              key: const ValueKey('exchange-invoice-search-btn'),
              icon: const Icon(Icons.search),
              onPressed: _search,
            ),
          ),
          onSubmitted: (_) => _search(),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: _hits.isEmpty
              ? Center(
                  child: Text(_searched
                      ? tr('لا توجد فواتير مطابقة')
                      : tr('ابحث عن الفاتورة الأصلية، أو اختر «بدون فاتورة»')),
                )
              : ListView(
                  children: [
                    for (final h in _hits)
                      ListTile(
                        key: ValueKey('exchange-hit-${h.id}'),
                        dense: true,
                        leading: const Icon(PhosphorIconsBold.receipt),
                        title: Text(tr('فاتورة #{p0}', {'p0': h.number})),
                        subtitle: Text(
                            '${h.customerName ?? ''} ${h.date.toIso8601String().substring(0, 10)}'),
                        trailing: Text(h.total.toStringAsFixed(3)),
                        onTap: () => _pick(h),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// الشقّ الثاني: الصنف البديل
// ─────────────────────────────────────────────────────────────────────────

class _ReplacementPanel extends StatelessWidget {
  final ExchangeDraft draft;
  final ExchangeScreenDeps deps;
  const _ReplacementPanel({required this.draft, required this.deps});

  @override
  Widget build(BuildContext context) {
    return _PanelFrame(
      title: tr('الصنف البديل'),
      icon: PhosphorIconsBold.arrowsLeftRight,
      color: Colors.green.shade700,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UnifiedProductSearchField<ProductEntity>(
            textFieldKey: const ValueKey('exchange-replacement-search'),
            items: deps.products,
            nameOf: (p) => p.name,
            codeOf: (p) => p.code,
            barcodesOf: (p) => [p.barcode ?? ''],
            priceOf: (p) => p.salePrice,
            stockOf: (p) => p.currentStock,
            hintText: tr('ابحث بالاسم أو الباركود للصنف البديل'),
            onSelected: draft.addReplacement,
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView(
              children: [
                for (final l in draft.replacement)
                  _LineRow(
                    key: ObjectKey(l),
                    line: l,
                    showDiscount: true,
                    onChanged: draft.touch,
                    onRemove: () => draft.removeReplacement(l),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  final ExchangeDraftLine line;
  final bool showDiscount;
  final VoidCallback onChanged;
  final VoidCallback onRemove;
  const _LineRow({
    super.key,
    required this.line,
    required this.showDiscount,
    required this.onChanged,
    required this.onRemove,
  });

  Widget _field(String label, double value, void Function(double) set,
      {double width = 64}) {
    return SizedBox(
      width: width,
      child: TextFormField(
        initialValue: value.toString(),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        textAlign: TextAlign.center,
        decoration: InputDecoration(isDense: true, labelText: label),
        onChanged: (v) {
          set(double.tryParse(v) ?? 0);
          onChanged();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(line.product.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline, size: IconScale.action),
              onPressed: onRemove,
            ),
          ]),
          Wrap(spacing: 6, runSpacing: 4, children: [
            _field(tr('الكمية'), line.quantity, (v) => line.quantity = v),
            _field(tr('السعر'), line.unitPrice, (v) => line.unitPrice = v,
                width: 80),
            if (showDiscount)
              _field(tr('خصم %'), line.discountPercent,
                  (v) => line.discountPercent = v.clamp(0, 100).toDouble()),
          ]),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// الشقّ الثالث: الملخّص الحيّ
// ─────────────────────────────────────────────────────────────────────────

class _SummaryCard extends StatelessWidget {
  final ExchangeDraft draft;
  final List<({int id, String name})> customers;
  final bool busy;
  final String? error;
  final bool printReceipt;
  final ValueChanged<bool> onPrintChanged;
  final VoidCallback onConfirm;

  const _SummaryCard({
    required this.draft,
    required this.customers,
    required this.busy,
    required this.error,
    required this.printReceipt,
    required this.onPrintChanged,
    required this.onConfirm,
  });

  Widget _row(String label, double v, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(label)),
          Text(v.toStringAsFixed(3),
              style: TextStyle(fontWeight: FontWeight.w600, color: color)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = draft.summary;
    final blocked = draft.blockingReason;
    final verdictColor = switch (s.direction) {
      ExchangeCashDirection.collect => Colors.green.shade800,
      ExchangeCashDirection.refund => Colors.red.shade800,
      ExchangeCashDirection.none => Colors.blueGrey,
    };
    return _PanelFrame(
      title: tr('ملخّص الاستبدال'),
      icon: PhosphorIconsBold.calculator,
      color: Colors.blue.shade800,
      child: ListView(
        children: [
          _row(tr('قيمة المُرجَع'), s.returnedValue),
          _row(tr('قيمة البديل'), s.replacementValue),
          if (s.replacementDiscount > 0)
            _row(tr('خصومات البديل'), s.replacementDiscount),
          if (s.replacementTax > 0 || s.returnedTax > 0)
            _row(tr('الضريبة (بديل / مُرجَع)'),
                s.replacementTax - s.returnedTax),
          const Divider(),
          Text(tr('الفرق'), style: const TextStyle(fontSize: FontScale.caption)),
          Text(
            s.difference.toStringAsFixed(3),
            key: const ValueKey('exchange-difference'),
            style: TextStyle(
                fontSize: FontScale.metricLarge, fontWeight: FontWeight.bold, color: verdictColor),
          ),
          Container(
            margin: const EdgeInsets.only(top: 4, bottom: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: verdictColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              s.displayVerdict,
              key: const ValueKey('exchange-verdict'),
              style: TextStyle(
                  fontSize: FontScale.title, fontWeight: FontWeight.bold, color: verdictColor),
            ),
          ),
          if (s.direction == ExchangeCashDirection.collect) ...[
            Text(tr('وسيلة دفع الفرق')),
            Wrap(spacing: 6, children: [
              for (final p in ExchangeDifferencePayment.values)
                ChoiceChip(
                  key: ValueKey('exchange-pay-${p.name}'),
                  label: Text(switch (p) {
                    ExchangeDifferencePayment.cash => tr('نقداً'),
                    ExchangeDifferencePayment.card => tr('بطاقة'),
                    ExchangeDifferencePayment.transfer => tr('تحويل'),
                    ExchangeDifferencePayment.credit => tr('آجل (حساب العميل)'),
                  }),
                  selected: draft.payment == p,
                  onSelected: (_) => draft.setPayment(p),
                ),
            ]),
          ],
          if (s.direction == ExchangeCashDirection.refund)
            Text(tr('يُردّ الفرق نقداً من درج الوردية.'),
                key: const ValueKey('exchange-refund-method')),
          if (draft.payment == ExchangeDifferencePayment.credit ||
              customers.isNotEmpty) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<int?>(
              key: const ValueKey('exchange-customer'),
              initialValue: draft.customerId,
              isExpanded: true,
              decoration: InputDecoration(
                  isDense: true,
                  labelText: tr('العميل'),
                  border: const OutlineInputBorder()),
              items: [
                DropdownMenuItem<int?>(value: null, child: Text(tr('بدون'))),
                for (final c in customers)
                  DropdownMenuItem<int?>(value: c.id, child: Text(c.name)),
              ],
              onChanged: draft.setCustomer,
            ),
          ],
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('exchange-notes'),
            decoration: InputDecoration(
                isDense: true,
                labelText: tr('ملاحظات'),
                border: const OutlineInputBorder()),
            onChanged: (v) => draft.notes = v,
          ),
          if (draft.needsManagerApproval)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr('قيمة المرتجع بلا فاتورة فوق الحدّ ({p0}) — سيُطلب اعتماد مسؤول عند التأكيد.',
                    {'p0': draft.noInvoiceCap.toStringAsFixed(0)}),
                key: const ValueKey('exchange-approval-note'),
                style: const TextStyle(color: Colors.orange),
              ),
            ),
          CheckboxListTile(
            key: const ValueKey('exchange-print'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: printReceipt,
            onChanged: (v) => onPrintChanged(v ?? false),
            title: Text(tr('طباعة إيصال الاستبدال')),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(error!,
                  key: const ValueKey('exchange-error'),
                  style: const TextStyle(color: Colors.red)),
            ),
          if (blocked != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(blocked,
                  style: TextStyle(
                      fontSize: FontScale.caption,
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ),
          FilledButton.icon(
            key: const ValueKey('exchange-confirm'),
            onPressed: (blocked == null && !busy) ? onConfirm : null,
            icon: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.check),
            label: Text(tr('تأكيد الاستبدال')),
          ),
        ],
      ),
    );
  }
}
