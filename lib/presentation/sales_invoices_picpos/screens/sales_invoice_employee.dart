// SELL-1 — «موظف البيع» في شاشة فواتير المبيعات: تحميلُ الخيارات، وسطرُه في
// لوحة الفاتورة، وقائمتُه في حوار التعديل. غيرُ «البائع» (المستخدمُ الداخل).
part of 'sales_invoices_picpos_screen.dart';

/// خياراتُ الحقل بنطاق فروع المستخدم. إخفاقُها يُسجَّل ويُخفي الحقلَ: فاتورةٌ
/// بلا موظفٍ أهونُ من نموذجٍ لا يُفتح.
Future<List<PicPosNamedOption>> _loadSalesEmployees(
    ProviderContainer container) async {
  try {
    final scope = await container.read(branchScopeProvider.future);
    final options = await container.read(databaseProvider).salesEmployeeOptions(
          allowedBranchIds: scope.hasFullAccess ? null : scope.allowedBranchIds,
        );
    return [
      for (final o in options) PicPosNamedOption(id: o.id, name: o.name),
    ];
  } catch (e) {
    unawaited(DiagnosticLogger.log(
        'SALES-FORM', 'تعذّر تحميل قائمة موظفي البيع: $e'));
    return const [];
  }
}

/// سطرُ «موظف البيع» في لوحة الفاتورة المختارة — لا يظهر بلا موظف.
class _SalesEmployeeLine extends ConsumerStatefulWidget {
  const _SalesEmployeeLine({required this.invoiceId});

  final int invoiceId;

  @override
  ConsumerState<_SalesEmployeeLine> createState() => _SalesEmployeeLineState();
}

class _SalesEmployeeLineState extends ConsumerState<_SalesEmployeeLine> {
  late final Future<String?> _name = _load();

  Future<String?> _load() async {
    try {
      return await ref
          .read(databaseProvider)
          .salesEmployeeNameOf(widget.invoiceId);
    } catch (e) {
      debugPrint('[SalesPanel] sales employee of #${widget.invoiceId}: $e');
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
        future: _name,
        builder: (context, snapshot) => snapshot.data == null
            ? const SizedBox.shrink()
            : PicPosLedgerLines(
                lines: [PicPosLedgerLine(tr('موظف البيع'), snapshot.data!)],
              ),
      );
}

/// «موظف البيع» في حوار تعديل الفاتورة: القيمةُ الحاليّةُ واختيارُ غيرها.
class _SalesEmployeeEdit {
  _SalesEmployeeEdit._(this.original, this.options) : selected = original;

  /// يضمّ الموظفَ الحاليَّ إلى الخيارات ولو خرج منها (موقوفٌ أو فرعٌ آخر)، كي
  /// لا يمحوه حفظُ تعديلٍ لم يمسّه.
  static Future<_SalesEmployeeEdit> load(
      ProviderContainer container, int invoiceId) async {
    final db = container.read(databaseProvider);
    final options = await _loadSalesEmployees(container);
    final current =
        (await db.getDocumentRepStamp('sales_invoices', invoiceId))
            .repEmployeeId;
    return _SalesEmployeeEdit._(current, [
      ...options,
      if (current != null && !options.any((o) => o.id == current))
        PicPosNamedOption(
          id: current,
          name: await db.salesEmployeeNameOf(invoiceId) ?? '#$current',
        ),
    ]);
  }

  final int? original;
  final List<PicPosNamedOption> options;
  int? selected;

  bool get changed => selected != original;

  Widget field() => options.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<int?>(
            key: const Key('sales_edit_sales_employee'),
            initialValue: selected,
            decoration: InputDecoration(
              labelText: tr('موظف البيع'),
              prefixIcon: const Icon(
                PhosphorIconsBold.identificationBadge,
                size: IconScale.small,
              ),
              border: const OutlineInputBorder(),
            ),
            items: [
              DropdownMenuItem<int?>(value: null, child: Text(tr('بلا'))),
              for (final o in options)
                DropdownMenuItem<int?>(value: o.id, child: Text(o.name)),
            ],
            onChanged: (v) => selected = v,
          ),
        );
}
