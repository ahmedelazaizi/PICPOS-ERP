part of 'add_product_dialog.dart';

/// حقلُ «المخزن الافتراضي»: يُعبّأ من الإعدادات ويبقى قابلاً للتغيير (WHDEF).
mixin _AddProductWarehouse on ConsumerState<AddProductDialog> {
  int? _selectedWarehouseId;
  List<Warehouse> _warehouses = const [];
  bool _warehouseChosen = false;
  bool _savePending = false;
  late final Future<void> _warehouseReady;

  @override
  void initState() {
    super.initState();
    _warehouseReady = _loadDefaultWarehouse();
  }

  // المخازنُ على نطاقِ النسبة: الرصيدُ الافتتاحيُّ يُكتب حركةَ مخزونٍ في
  // المخزن المعبَّأ، فمخزنُ فرعٍ آخرَ يلوّث تقييمَه.
  Future<void> _loadDefaultWarehouse() async {
    try {
      final loaded = await ref.read(defaultItemWarehouseProvider)();
      if (!mounted) return;
      setState(() {
        _warehouses = loaded.warehouses;
        if (!_warehouseChosen) _selectedWarehouseId = loaded.warehouseId;
      });
    } catch (e, st) {
      await DiagnosticLogger.log(
          'ADD-PROD', 'default warehouse FAILED: $e\n$st');
    }
  }

  /// لا يُحفظ قبل وصول القائمة، فالمعبَّأُ الظاهرُ هو المحفوظ.
  Future<void> _saveWhenWarehouseReady(Future<void> Function() save) async {
    if (_savePending) return;
    _savePending = true;
    try {
      await _warehouseReady;
      // «إلغاء» أثناء الانتظار يُلغي الحفظ.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) await save();
    } finally {
      _savePending = false;
    }
  }

  Widget _buildWarehouseField() => SizedBox(
        height: 44,
        child: DropdownButtonFormField<int?>(
          // المفتاحُ يعيد بناءَ الحقل حين تصل القيمةُ المعبَّأة.
          key: ValueKey(
              'warehouse-${_warehouses.length}-$_selectedWarehouseId'),
          initialValue: _selectedWarehouseId,
          decoration: InputDecoration(
            labelText: tr('المخزن الافتراضي (يُضبط من الإعدادات ← البيع السريع)'),
            prefixIcon: const Icon(PhosphorIconsBold.warehouse,
                size: IconScale.action),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            isDense: true,
          ),
          items: [
            DropdownMenuItem<int?>(
                value: null,
                child: Text(tr('بدون'),
                    style: const TextStyle(fontSize: FontScale.bodySmall))),
            ..._warehouses.map((w) => DropdownMenuItem<int?>(
                value: w.id,
                child: Text(trData(w.name),
                    style: const TextStyle(fontSize: FontScale.bodySmall)))),
          ],
          onChanged: (v) => setState(() {
            _warehouseChosen = true;
            _selectedWarehouseId = v;
          }),
        ),
      );
}
