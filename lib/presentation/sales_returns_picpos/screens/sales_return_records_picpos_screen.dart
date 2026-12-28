import 'package:picpos_erp/core/i18n/tr.dart';
// شاشةُ **سجلّ مرتجعات المبيعات** — J2 (قرارُ المالك).
//
// ═══ ما كان، وما صار ═══
//
// مدخلُ «مرتجع المبيعات» كان يفتح استمارةَ الإنشاء مباشرةً، ولمطالعة ما
// مضى **حوارٌ** خلف زرّ «سجل المرتجعات». فصار المدخلُ هذا السجلّ — كسجلّ
// فواتير البيع وسجلّ المشتريات: مدىً وبحثٌ (بالرقم/العميل/السبب)، وشرائحُ
// حالةٍ (الكلّ · مسودة · معتمد · ملغى)، وجدولٌ بمجاميعه، وأفعالُ صفٍّ بحسب
// الحالة والصلاحية. و«جديد» يدفع الاستمارةَ صفحةً، وبعد الاعتماد تعود إلى
// هنا والصفُّ الجديدُ مختار.
//
// ⚠️ **المعتمدُ صفٌّ لكلّ فاتورةٍ أصل** — هي القراءةُ نفسُها التي كان يعرضها
//    الحوار (`getSalesReturnHistoryEntries`)، وهي ما يعمل عليه الإلغاءُ
//    القائم (`cancelSalesReturn` يلغي مرتجعاتِ الفاتورة كلَّها معاً).
//    والمسوّداتُ والملغاةُ من `return_drafts` (v189).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_error_handler.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/return_records_providers.dart';
import '../../../data/providers/return_reversal_providers.dart';
import '../../../data/providers/sales_return_details_providers.dart';
import '../../../domain/models/sales_return_filter.dart';
import '../../../domain/models/return_draft.dart';
import '../../../services/returns/return_cancel_host_only.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../providers/sales_return_provider.dart';
import '../../shared_widgets/return_draft_support.dart';
import '../../shared_widgets/return_records_view.dart';
import '../../shared_widgets/sales_return_details_dialog.dart';
import '../../shared_widgets/sales_return_filters_bar.dart';
import '../../widgets/permission_guard.dart';
import '../widgets/return_reversal_dialog.dart';
import 'sales_returns_picpos_screen.dart';

class SalesReturnRecordsPicPosScreen extends ConsumerStatefulWidget {
  const SalesReturnRecordsPicPosScreen({super.key});

  @override
  ConsumerState<SalesReturnRecordsPicPosScreen> createState() =>
      _SalesReturnRecordsPicPosScreenState();
}

class _SalesReturnRecordsPicPosScreenState
    extends SalesReturnRecordActionsState<SalesReturnRecordsPicPosScreen> {
  late DateTime _from;
  late DateTime _to;
  String _search = '';
  final _searchController = TextEditingController();
  int _statusChip = 0;
  SalesReturnFilter _filter = const SalesReturnFilter();
  String? _selectedKey;

  /// بعد العودة من الاستمارة: اختيارُ صفّ الفاتورة المرحَّلة متى ظهر.
  int? _selectPostedInvoice;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _from = DateTime(now.year, now.month, 1);
    _to = now;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  ReturnRecordWindow get _window => (
    from: DateTime(_from.year, _from.month, _from.day),
    // آخرُ اللحظة لا أوّلُها — وإلّا سقطت مرتجعاتُ اليوم.
    to: DateTime(_to.year, _to.month, _to.day, 23, 59, 59, 999),
  );

  void _refresh() => ref.invalidate(salesReturnRecordsProvider);

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(salesReturnRecordsProvider(_window));
    final entries = async.asData?.value ?? const <SalesReturnRecordEntry>[];
    final all = [
      for (final e in entries)
        if (e.row.matches(_search) && _filter.matches(e.row)) e,
    ];
    final lookups = ref.watch(returnRecordLookupsProvider).asData?.value;
    final customers = <int, String>{
      for (final e in entries)
        if (e.row.partyId != null)
          e.row.partyId!: e.row.partyName ?? '#${e.row.partyId}',
    };
    final users = <int, String>{
      for (final e in entries)
        if (e.row.userId != null)
          e.row.userId!: lookups?.users[e.row.userId] ?? '#${e.row.userId}',
    };
    final branches = <int, String>{
      for (final e in entries)
        if (e.row.branchId != null)
          e.row.branchId!:
              lookups?.branches[e.row.branchId] ?? '#${e.row.branchId}',
    };
    final rows = [for (final e in all) e.row];

    if (_selectPostedInvoice != null && async.hasValue) {
      final hit = rows
          .where(
            (r) =>
                r.originalInvoiceId == _selectPostedInvoice &&
                r.status == ReturnRecordStatus.posted,
          )
          .firstOrNull;
      if (hit != null) {
        _selectedKey = hit.key;
        _selectPostedInvoice = null;
      }
    }

    final shown = ReturnRecordsTable.shownRows(rows, _statusChip);
    final selected = all
        .where(
          (e) =>
              e.row.key == _selectedKey && shown.any((r) => r.key == e.row.key),
        )
        .firstOrNull;

    return PermissionGuard(
      permission: PermissionCodes.salesReturnView,
      child: PicPosScreenScaffold(
        title: tr('مرتجع المبيعات'),
        subtitle: tr('تسجيل ومتابعة مرتجعات البيع'),
        icon: PhosphorIconsBold.arrowUUpLeft,
        headerActions: [
          FilledButton.icon(
            key: const Key('return_records_new'),
            onPressed: _openNew,
            icon: const Icon(PhosphorIconsBold.plus, size: IconScale.action),
            label: Text(tr('جديد')),
          ),
        ],
        toolbar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ReturnRecordsFilterBar(
              from: _from,
              to: _to,
              onPickFrom: () => _pickDate(isFrom: true),
              onPickTo: () => _pickDate(isFrom: false),
              searchController: _searchController,
              onSearchChanged: (v) => setState(() => _search = v.trim()),
              searchHint: tr('الرقم · العميل · السبب'),
            ),
            SalesReturnFiltersBar(
              filter: _filter,
              customers: customers,
              users: users,
              branches: branches,
              onChanged: (f) => setState(() {
                _filter = f;
                _selectedKey = null;
              }),
            ),
          ],
        ),
        body: async.hasError
            ? PicPosEmptyState(
                icon: PhosphorIconsBold.warning,
                title: tr('تعذّرت قراءةُ السجلّ'),
                hint: '${async.error}',
              )
            : PicPosSplitLayout(
                list: ReturnRecordsTable(
                  title: tr('مرتجعات المبيعات'),
                  rows: rows,
                  statusChip: _statusChip,
                  onStatusChip: (i) => setState(() {
                    _statusChip = i;
                    _selectedKey = null;
                  }),
                  selectedKey: _selectedKey,
                  onSelect: (k) => setState(() => _selectedKey = k),
                  partyLabel: tr('العميل'),
                  loading: async.isLoading,
                ),
                panel: ReturnRecordActionBar(
                  row: selected?.row,
                  actions: selected == null ? const [] : _actionsFor(selected),
                  partyLabel: tr('العميل'),
                  emptyTitle: tr('مرتجع المبيعات'),
                ),
              ),
      ),
    );
  }

  List<Widget> _actionsFor(SalesReturnRecordEntry e) {
    final r = e.row;
    final view = returnRowActionButton(
      key: const Key('return_row_view'),
      icon: PhosphorIconsBold.eye,
      label: tr('عرض'),
      tint: AppColors.primary,
      onPressed: () => _view(e),
    );
    switch (r.status) {
      case ReturnRecordStatus.draft:
        return [
          view,
          returnRowActionButton(
            key: const Key('return_row_edit'),
            icon: PhosphorIconsBold.pencilSimple,
            label: tr('تعديل المسودة'),
            tint: AppColors.warning,
            onPressed: () => _openDraft(r.draftId!, approve: false),
          ),
          // ظاهرٌ دوماً ومعطَّلٌ بلا `sales_return_approve` — يقول ما ينقص.
          returnRowActionButton(
            key: const Key('return_row_approve'),
            icon: PhosphorIconsBold.checkCircle,
            label: tr('مراجعة واعتماد'),
            tint: AppColors.success,
            onPressed:
                watchReturnPermission(ref, PermissionCodes.salesReturnApprove)
                ? () => _openDraft(r.draftId!, approve: true)
                : null,
          ),
          returnRowActionButton(
            key: const Key('return_row_delete'),
            icon: PhosphorIconsBold.trash,
            label: tr('حذف المسودة'),
            tint: AppColors.error,
            onPressed: () => _deleteDraft(r),
          ),
        ];
      case ReturnRecordStatus.posted:
        return [
          view,
          // نفسُ الحارسَين اللذين كانا في الحوار (`sales_return_print` و
          // `sales_return_delete`، بتجاوز مدير).
          postedReturnPrintButton(
            onPrint: () => reprintPostedReturn(
              originalInvoiceNumber: r.originalInvoiceNumber ?? '',
              returnTotal: r.total,
              originalInvoiceId: r.originalInvoiceId,
            ),
          ),
          // مرتجعُ الاستمارة/المسودة (الشكل أ) يُعكس بسنده `SRET-N` بعينه؛
          // وما سواه يبقى على الإلغاء القائم كما هو.
          if (_reversibleVoucher(r) != null)
            ..._reverseAction(r, _reversibleVoucher(r)!)
          else if (e.originalInvoice != null)
            postedReturnCancelButton(onCancel: () => _cancel(e)),
        ];
      case ReturnRecordStatus.cancelled:
      case ReturnRecordStatus.rejected:
        return [view];
    }
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isFrom ? _from : _to,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 1, 12, 31),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _from = picked;
        if (_to.isBefore(_from)) _to = _from;
      } else {
        _to = picked;
        if (_to.isBefore(_from)) _from = _to;
      }
      _selectedKey = null;
    });
  }

  Future<void> _openNew() async {
    ref.read(salesReturnProvider.notifier).resetForm();
    await _push(const SalesReturnsPicposScreen(popOnDone: true));
  }

  Future<void> _openDraft(int draftId, {required bool approve}) => _push(
    SalesReturnsPicposScreen(
      draftId: draftId,
      approveOnOpen: approve,
      popOnDone: true,
    ),
  );

  Future<void> _push(Widget form) async {
    final result = await Navigator.of(
      context,
    ).push<ReturnFormResult>(MaterialPageRoute(builder: (_) => form));
    if (!mounted) return;
    setState(() {
      if (result != null && result.posted) {
        _selectPostedInvoice = result.originalInvoiceId;
        _statusChip = 0;
        // المرتجعُ الجديدُ مؤرَّخٌ اليوم — يجب أن يقع في المدى.
        final now = DateTime.now();
        if (_to.isBefore(DateTime(now.year, now.month, now.day))) _to = now;
      }
    });
    _refresh();
  }

  Future<void> _deleteDraft(ReturnRecordRow r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('حذف المسودة')),
        content: Text(
          tr('تُحذف المسودة {p0} — لم يتحرّك بها مخزونٌ ولا قيد.', {
            'p0': r.number,
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('تراجع')),
          ),
          FilledButton(
            key: const Key('return_row_delete_confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            child: Text(tr('حذف')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(returnDraftsRepositoryProvider).deleteDraft(r.draftId!);
      if (!mounted) return;
      AppToast.show(context, tr('حُذفت المسودة'), type: ToastType.success);
      setState(() => _selectedKey = null);
      _refresh();
    } catch (e, stack) {
      if (mounted) AppErrorHandler.handle(context, e, stack);
    }
  }

  Future<void> _cancel(SalesReturnRecordEntry e) async {
    final invoice = e.originalInvoice;
    if (invoice == null || _refusedOnThisDevice()) return;
    final cancelled = await cancelPostedReturn(
      originalInvoiceNumber:
          e.row.originalInvoiceNumber ?? invoice.invoiceNumber,
      returnAmount: e.row.total,
      invoice: invoice,
    );
    if (!cancelled || !mounted) return;
    try {
      await ref
          .read(returnDraftsRepositoryProvider)
          .markSalesCancelled(invoice.id);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _selectedKey = null);
    _refresh();
  }

  /// على جهازٍ فرعيّ: الرسالةُ قبل حوار السبب، لا بعد كتابته.
  bool _refusedOnThisDevice() {
    final refusal = returnCancelRefusal();
    if (refusal == null) return false;
    AppToast.show(context, refusal, type: ToastType.warning);
    return true;
  }

  /// سندُ `SRET-N` لصفٍّ من الشكل (أ): ما ليس مستندَ مرتجعٍ (`documentId`)
  /// ورقمُه سندُ استمارة. عدا ذلك `null` فيبقى مسارُ الإلغاء القائم.
  String? _reversibleVoucher(ReturnRecordRow r) =>
      r.documentId != null ? null : RegExp(r'^SRET-\d+').stringMatch(r.number);

  /// زرُّ «عكس»؛ يغيب إن كان الحدثُ معكوساً أصلاً (قيدٌ بمفتاح `-rev`).
  List<Widget> _reverseAction(ReturnRecordRow r, String voucher) {
    final reversed = ref
        .watch(
          returnReversedProvider((
            invoiceId: r.originalInvoiceId,
            voucher: voucher,
          )),
        )
        .asData
        ?.value;
    if (reversed == true) return const [];
    return [
      postedReturnReverseButton(
        onReverse: () => _reverse(r, voucher),
      ),
    ];
  }

  Future<void> _reverse(ReturnRecordRow r, String voucher) async {
    if (_refusedOnThisDevice()) return;
    final result = await showReturnReversalDialog(
      context,
      ReturnReversalSubject(
        originalInvoiceId: r.originalInvoiceId,
        originalInvoiceNumber: r.originalInvoiceNumber ?? '—',
        voucher: voucher,
        amount: r.total,
      ),
    );
    if (result == null || !mounted) return;
    ref.invalidate(
      returnReversedProvider((
        invoiceId: r.originalInvoiceId,
        voucher: voucher,
      )),
    );
    List<String> numbers = const [];
    try {
      numbers = await ref.read(
        returnReversalEntryNumbersProvider((
          mirrorId: result.mirrorEntryId,
          cashId: result.cashEntryId,
        )).future,
      );
    } catch (_) {}
    if (!mounted) return;
    AppToast.show(
      context,
      tr('عُكس المرتجع {p0}: قيد العكس {p1} وقيد الطرف النقدي {p2}', {
        'p0': voucher,
        'p1': numbers.isEmpty ? '#${result.mirrorEntryId}' : numbers[0],
        'p2': numbers.length < 2 ? '#${result.cashEntryId}' : numbers[1],
      }),
      type: ToastType.success,
    );
    setState(() => _selectedKey = null);
    _refresh();
  }

  Future<void> _view(SalesReturnRecordEntry e) =>
      showSalesReturnDetailsDialog(context, e.row);
}
