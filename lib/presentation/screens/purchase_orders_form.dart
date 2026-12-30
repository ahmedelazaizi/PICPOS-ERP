part of 'purchase_orders_screen.dart';

// «أمر شراء جديد» على ترتيب B4: عمودُ بيانات المستند، والبنودُ بجانبه، وشريطُ
// المجاميع والاعتماد أسفلَهما خارج التمرير.

class _PoFormData {
  const _PoFormData({
    required this.products,
    required this.suppliers,
    required this.warehouses,
    required this.costCenters,
    required this.exempt,
    required this.defaultTax,
  });

  final List<Product> products;
  final List<Party> suppliers;
  final List<Warehouse> warehouses;
  final List<CostCenter> costCenters;
  final Set<int> exempt;
  final double defaultTax;
}

/// سطرٌ قيدَ الإدخال. أرقامُه المشتقّةُ بقاعدة الخادم نفسِها (صافٍ مقرَّب ثمّ
/// ضريبتُه)، فلا يُرفَض أمرُ جهازِ عميلٍ لاختلاف تقريب.
class _PoLine {
  _PoLine(this.product, this.taxRate) : quantity = 1, unitCost = product.costPrice;

  final Product product;
  final double taxRate;
  double quantity;
  double unitCost;

  double get net => FinancialUtils.round(quantity * unitCost);
  double get tax => FinancialUtils.calculateTaxAmount(net, taxRate);
  double get total => FinancialUtils.round(net + tax);
}

class _PurchaseOrderForm extends ConsumerStatefulWidget {
  const _PurchaseOrderForm({required this.data, required this.branchRepo});

  final _PoFormData data;
  final IBranchRepository branchRepo;

  @override
  ConsumerState<_PurchaseOrderForm> createState() => _PurchaseOrderFormState();
}

class _PurchaseOrderFormState extends ConsumerState<_PurchaseOrderForm> {
  final _lines = <_PoLine>[];
  final _notes = TextEditingController();
  int? _supplierId;
  int? _warehouseId;
  int? _costCenterId;
  DateTime _orderDate = DateTime.now();
  DateTime? _expectedDate;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.data.warehouses.length == 1) _warehouseId = widget.data.warehouses.first.id;
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  String? get _blocker {
    if (_supplierId == null || _warehouseId == null) return tr('يجب اختيار المورد والمستودع');
    if (_lines.isEmpty) return tr('يرجى إضافة صنف واحد على الأقل');
    if (_lines.any((l) => l.quantity <= 0 || l.unitCost < 0)) return tr('الكمية أكبر من صفر والسعر لا يكون سالباً');
    return null;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(purchaseOrdersRepositoryProvider).createPurchaseOrder(
            supplierId: _supplierId!,
            warehouseId: _warehouseId!,
            orderDate: _orderDate,
            expectedDate: _expectedDate,
            notes: _notes.text.isEmpty ? null : _notes.text,
            costCenterId: _costCenterId,
            items: [
              for (final l in _lines)
                PurchaseOrderItemsCompanion.insert(
                  orderId: 0, // Will be set by repository
                  productId: l.product.id,
                  quantity: l.quantity,
                  unitCost: l.unitCost,
                  total: l.total,
                  taxRate: Value(l.tax > 0 ? l.taxRate : 0),
                  taxAmount: Value(l.tax),
                ),
            ],
          );
      if (!mounted) return;
      AppToast.show(context, tr('تم إنشاء أمر الشراء بنجاح'));
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppToast.show(context, tr('خطأ: {p0}', {'p0': e.toString()}), type: ToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final blocker = _blocker;
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PicPosPageHeader(
            title: tr('أمر شراء جديد'),
            icon: PhosphorIconsBold.clipboardText,
            document: true,
            onBack: () => Navigator.pop(context),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: PicPosDocumentLayout(
                side: _side(context),
                lines: _linesBox(context),
                bar: PicPosDocumentBar(
                  zones: [
                    PicPosDocumentTotal(label: tr('قبل الضريبة'), value: _money(_sum((l) => l.net))),
                    PicPosDocumentTotal(label: tr('الضريبة'), value: _money(_sum((l) => l.tax))),
                    PicPosDocumentTotal(
                      label: tr('الإجمالي'),
                      value: _money(_sum((l) => l.total)),
                      currency: AppConstants.currencySymbolEn,
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          key: const Key('po.save'),
                          onPressed: _saving || blocker != null ? null : _save,
                          icon: const Icon(PhosphorIconsBold.floppyDisk, size: IconScale.small),
                          label: Text(tr('إنشاء')),
                        ),
                        if (blocker != null)
                          Text(blocker,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  double _sum(double Function(_PoLine) of) =>
      FinancialUtils.round(_lines.fold<double>(0, (s, l) => s + of(l)));

  Widget _side(BuildContext context) {
    final data = widget.data;
    final warehouse = data.warehouses.where((w) => w.id == _warehouseId).firstOrNull;
    return PicPosBox(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Autocomplete<Party>(
            key: const Key('po.supplier'),
            optionsBuilder: (text) {
              final q = text.text.toLowerCase();
              return data.suppliers.where((s) => q.isEmpty || s.name.toLowerCase().contains(q) || (s.phone?.contains(q) ?? false));
            },
            displayStringForOption: (s) => s.name,
            fieldViewBuilder: (context, controller, focusNode, _) => TextField(
              controller: controller,
              focusNode: focusNode,
              decoration: InputDecoration(
                labelText: tr('المورد *'),
                hintText: tr('ابحث عن المورد...'),
                prefixIcon: const Icon(PhosphorIconsBold.truck, size: IconScale.action),
                isDense: true,
              ),
              // نصٌّ عُدِّل بعد الاختيار لا يبقى اختياراً.
              onChanged: (_) => setState(() => _supplierId = null),
            ),
            onSelected: (s) => setState(() => _supplierId = s.id),
          ),
          const SizedBox(height: 10),
          // Spec 103: مخازنُ نطاق الجهاز وحدَها (`getScopedWarehouses`).
          DropdownButtonFormField<int>(
            key: const Key('po.warehouse'),
            decoration: InputDecoration(labelText: tr('المستودع *'), isDense: true),
            initialValue: _warehouseId,
            isExpanded: true,
            items: [for (final w in data.warehouses) DropdownMenuItem(value: w.id, child: Text(trData(w.name)))],
            onChanged: (v) => setState(() => _warehouseId = v),
          ),
          PoWarehouseBranchHint(branchRepo: widget.branchRepo, warehouse: warehouse),
          const SizedBox(height: 10),
          _dateField(tr('تاريخ الأمر'), _dateFormat.format(_orderDate), _orderDate, (d) => _orderDate = d),
          const SizedBox(height: 10),
          _dateField(
            tr('تاريخ التسليم المتوقع'),
            _expectedDate == null ? tr('اختياري') : _dateFormat.format(_expectedDate!),
            _expectedDate ?? DateTime.now().add(const Duration(days: 7)),
            (d) => _expectedDate = d,
          ),
          // GAP-10: Cost Center dropdown
          if (data.costCenters.isNotEmpty && editionAllows(EditionFeature.costCenters)) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<int?>(
              initialValue: _costCenterId,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('مركز التكلفة'), isDense: true),
              items: [
                DropdownMenuItem<int?>(value: null, child: Text(tr('بدون'))),
                for (final c in data.costCenters) DropdownMenuItem<int?>(value: c.id, child: Text(trData(c.name))),
              ],
              onChanged: (v) => setState(() => _costCenterId = v),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _notes,
            maxLines: 2,
            decoration: InputDecoration(labelText: tr('ملاحظات'), isDense: true),
          ),
        ],
      ),
    );
  }

  Widget _dateField(String label, String text, DateTime initial, void Function(DateTime) set) => InkWell(
        onTap: () async {
          final picked = await showDatePicker(
              context: context, initialDate: initial, firstDate: DateTime(2020), lastDate: DateTime(2050));
          if (picked != null && mounted) setState(() => set(picked));
        },
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, isDense: true),
          child: Text(text),
        ),
      );

  Widget _linesBox(BuildContext context) {
    final head = TextStyle(fontSize: FontScale.micro, fontWeight: FontWeight.w800, color: context.picposMuted);
    return PicPosBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.all(10), child: _productSearch()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(child: Text(tr('الصنف'), style: head)),
                SizedBox(width: 72, child: Text(tr('الكمية'), style: head)),
                const SizedBox(width: 8),
                SizedBox(width: 88, child: Text(tr('السعر'), style: head)),
                const SizedBox(width: 8),
                SizedBox(width: 64, child: Text(tr('الضريبة'), style: head)),
                SizedBox(width: 84, child: Text(tr('الإجمالي'), style: head)),
                const SizedBox(width: 36),
              ],
            ),
          ),
          Expanded(
            child: _lines.isEmpty
                ? Center(child: Text(tr('يرجى إضافة صنف واحد على الأقل'), style: TextStyle(color: context.picposMuted)))
                : ListView.builder(
                    itemCount: _lines.length,
                    itemBuilder: (context, i) => _lineRow(context, _lines[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _productSearch() {
    TextEditingController? field;
    return Autocomplete<Product>(
      key: const Key('po.product'),
      optionsBuilder: (text) {
        if (text.text.isEmpty) return const [];
        final q = text.text.toLowerCase();
        return widget.data.products.where((p) =>
            p.name.toLowerCase().contains(q) || p.code.toLowerCase().contains(q) || (p.barcode?.contains(text.text) ?? false));
      },
      displayStringForOption: (p) => '${p.name} (${p.code})',
      fieldViewBuilder: (context, controller, focusNode, _) {
        field = controller;
        return TextField(
          controller: controller,
          focusNode: focusNode,
          decoration: InputDecoration(
            hintText: tr('ابحث بالاسم أو الكود أو الباركود...'),
            prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.action),
            isDense: true,
          ),
        );
      },
      onSelected: (p) {
        setState(() => _lines.add(_PoLine(
              p,
              effectiveItemTaxRate(
                rate: p.taxRate,
                exempt: widget.data.exempt.contains(p.id),
                companyDefault: widget.data.defaultTax,
              ),
            )));
        WidgetsBinding.instance.addPostFrameCallback((_) => field?.clear());
      },
    );
  }

  Widget _lineRow(BuildContext context, _PoLine line) {
    Widget number(String initial, void Function(double) set) => TextFormField(
          initialValue: initial,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(isDense: true),
          onChanged: (v) => setState(() => set(double.tryParse(v) ?? 0)),
        );
    final text = TextStyle(fontSize: FontScale.caption, color: context.picposText);
    return Container(
      key: ObjectKey(line),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.picposHairline))),
      child: Row(
        children: [
          Expanded(child: Text(line.product.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: text)),
          SizedBox(width: 72, child: number('1', (v) => line.quantity = v)),
          const SizedBox(width: 8),
          SizedBox(width: 88, child: number(_money(line.unitCost), (v) => line.unitCost = v)),
          const SizedBox(width: 8),
          SizedBox(width: 64, child: Text(_money(line.tax), style: text)),
          SizedBox(width: 84, child: Text(_money(line.total), style: text.copyWith(fontWeight: FontWeight.w800))),
          SizedBox(
            width: 36,
            child: PicPosIconButton(
              icon: PhosphorIconsBold.trash,
              tooltip: tr('حذف'),
              onPressed: () => setState(() => _lines.remove(line)),
            ),
          ),
        ],
      ),
    );
  }
}
