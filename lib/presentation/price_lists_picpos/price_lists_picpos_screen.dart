import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/constants/app_constants.dart';
import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/number_utils.dart';
import '../../core/widgets/app_toast.dart';
import '../../data/providers/price_list_providers.dart';
import '../../domain/models/price_list_admin.dart';
import '../picpos_shell/b/picpos_b.dart';
import '../picpos_shell/picpos_dialog.dart';
import '../picpos_shell/picpos_empty_state.dart';
import '../picpos_shell/picpos_screen_scaffold.dart';
import '../picpos_shell/picpos_surface.dart';
import 'price_list_dialogs.dart';

/// «قوائم الأسعار»: القوائمُ على جانب، وأسعارُ المختارة بجانبها سعرُ البطاقة.
/// الفتحُ والكتابةُ بـ`price_lists_manage`، يفرضها الرئيسي.
class PriceListsPicPosScreen extends ConsumerStatefulWidget {
  const PriceListsPicPosScreen({super.key});

  @override
  ConsumerState<PriceListsPicPosScreen> createState() =>
      _PriceListsPicPosScreenState();
}

class _PriceListsPicPosScreenState
    extends ConsumerState<PriceListsPicPosScreen> {
  int? _selectedId;
  String _query = '';

  void _refresh() {
    ref.invalidate(priceListsProvider);
    ref.invalidate(priceListItemsProvider);
  }

  Future<void> _editList([PriceListSummary? list]) async {
    final id = await showPriceListDialog(context, list: list);
    if (id == null || !mounted) return;
    setState(() => _selectedId = id);
    _refresh();
  }

  Future<void> _editPrice(PriceListSummary list, [PriceListLine? line]) async {
    final saved = await showPriceDialog(context, listId: list.id, line: line);
    if (saved) _refresh();
  }

  Future<void> _delete({
    required String title,
    required String message,
    required Future<void> Function() run,
  }) async {
    final agreed = await showPicPosConfirm(
      context,
      icon: PhosphorIconsBold.trash,
      title: title,
      message: message,
      confirmLabel: tr('حذف'),
      danger: true,
    );
    if (!agreed) return;
    try {
      await run();
    } on PriceListFailure catch (e) {
      if (mounted) AppToast.show(context, e.message, type: ToastType.error);
    }
    if (mounted) _refresh();
  }

  Future<void> _deleteList(PriceListSummary list) => _delete(
        title: tr('حذف قائمة الأسعار'),
        message: tr(
            'ستُحذف «{p0}» وأسعارها ({p1})، ويعود البيع إلى سعر العميل أو سعر المفرق.',
            {'p0': list.name, 'p1': list.itemCount}),
        run: () => ref.read(priceListsRepositoryProvider).deleteList(list.id),
      );

  Future<void> _deletePrice(PriceListLine line) => _delete(
        title: tr('حذف السعر من القائمة'),
        message: tr('سيعود «{p0}» ({p1}) إلى سعره خارج هذه القائمة.', {
          'p0': line.productName,
          'p1': line.unitName ?? tr('الوحدة الأساسية'),
        }),
        run: () => ref.read(priceListsRepositoryProvider).deleteItem(line.id),
      );

  Widget _failure(Object error) => PicPosEmptyState(
        key: const Key('price-lists-error'),
        icon: PhosphorIconsBold.warningCircle,
        title: error is PriceListFailure
            ? error.message
            : tr('تعذّر تحميل قوائم الأسعار'),
        action: OutlinedButton.icon(
          key: const Key('price-lists-retry'),
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded, size: IconScale.small),
          label: Text(tr('إعادة المحاولة')),
        ),
      );

  static const _loading = Center(child: CircularProgressIndicator());

  @override
  Widget build(BuildContext context) {
    final addList = ElevatedButton.icon(
      key: const Key('price-list-add'),
      onPressed: _editList,
      icon: const Icon(PhosphorIconsBold.plus, size: IconScale.small),
      label: Text(tr('قائمة جديدة')),
    );
    return PicPosScreenScaffold(
      title: tr('قوائم الأسعار'),
      subtitle: tr('سعر كل قناة بيع يسبق سعر العميل وسعر المفرق'),
      icon: PhosphorIconsBold.currencyCircleDollar,
      headerActions: [addList],
      body: ref.watch(priceListsProvider).when(
            loading: () => _loading,
            error: (e, _) => _failure(e),
            data: (lists) {
              if (lists.isEmpty) {
                return PicPosEmptyState(
                  icon: PhosphorIconsBold.currencyCircleDollar,
                  title: tr('لا توجد قوائم أسعار'),
                  hint: tr(
                      'أنشئ قائمة لقناة بيع كالتوصيل، ثم أضف أسعار الأصناف التي تختلف فيها.'),
                );
              }
              final selected =
                  lists.where((l) => l.id == _selectedId).firstOrNull ??
                      lists.first;
              return PicPosSplitLayout.masterData(
                list: PicPosListBox(
                  child: ListView.builder(
                    itemCount: lists.length,
                    itemBuilder: (_, i) =>
                        _listRow(lists[i], lists[i].id == selected.id),
                  ),
                ),
                form: _prices(selected),
              );
            },
          ),
    );
  }

  Widget _listRow(PriceListSummary list, bool selected) {
    final branches = ref.watch(priceListBranchesProvider).value ?? const {};
    final branchId = list.branchId;
    final details = [
      priceChannelLabel(list.channel),
      branchId == null
          ? tr('كل الفروع')
          : branches[branchId] ?? tr('الفرع #{p0}', {'p0': branchId}),
      if (!list.isActive) tr('موقوفة'),
    ].join(' · ');
    return ListTile(
      key: Key('price-list-${list.id}'),
      selected: selected,
      selectedTileColor: AppColors.primary.withValues(alpha: .08),
      onTap: () => setState(() {
        _selectedId = list.id;
        _query = '';
      }),
      title: Text(list.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontSize: FontScale.body, fontWeight: FontWeight.w800)),
      subtitle: Text(details,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: FontScale.caption, color: context.picposMuted)),
      trailing: Text('${list.itemCount}',
          style: TextStyle(
              fontSize: FontScale.bodySmall, color: context.picposMuted)),
    );
  }

  Widget _prices(PriceListSummary list) {
    final async = ref.watch(priceListItemsProvider(list.id));
    final all = async.value ?? const <PriceListLine>[];
    final query = _query.trim().toLowerCase();
    final shown = [
      for (final l in all)
        if (l.productName.toLowerCase().contains(query)) l,
    ];
    return PicPosListBox(
      key: Key('price-list-items-${list.id}'),
      toolbar: [
        SizedBox(
          width: 200,
          child: TextField(
            key: Key('price-search-${list.id}'),
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              isDense: true,
              hintText: tr('بحث باسم الصنف'),
              prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass,
                  size: IconScale.small),
            ),
          ),
        ),
        TextButton.icon(
          key: const Key('price-add'),
          onPressed: () => _editPrice(list),
          icon: const Icon(PhosphorIconsBold.plus, size: IconScale.small),
          label: Text(tr('إضافة سعر')),
        ),
        TextButton.icon(
          key: const Key('price-list-edit'),
          onPressed: () => _editList(list),
          icon: const Icon(PhosphorIconsBold.pencilSimple, size: IconScale.small),
          label: Text(tr('تعديل القائمة')),
        ),
        TextButton.icon(
          key: const Key('price-list-delete'),
          onPressed: () => _deleteList(list),
          icon: const Icon(PhosphorIconsBold.trash,
              size: IconScale.small, color: AppColors.error),
          label: Text(tr('حذف القائمة')),
        ),
      ],
      summary: tr('{p0} سعر', {'p0': shown.length}),
      child: async.when(
        skipLoadingOnRefresh: true,
        loading: () => _loading,
        error: (e, _) => _failure(e),
        data: (_) => shown.isEmpty
            ? PicPosEmptyState(
                icon: PhosphorIconsBold.package,
                title: all.isEmpty
                    ? tr('لا أسعار في هذه القائمة')
                    : tr('لا صنف يطابق البحث'),
                hint: all.isEmpty
                    ? tr('الصنف غير المسعّر هنا يباع بسعر العميل أو سعر المفرق.')
                    : null,
              )
            : ListView.separated(
                itemCount: shown.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: context.picposHairline),
                itemBuilder: (_, i) => _priceRow(list, shown[i]),
              ),
      ),
    );
  }

  Widget _priceRow(PriceListSummary list, PriceListLine line) {
    String money(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);
    final details = [
      line.unitName ?? tr('الوحدة الأساسية'),
      if (line.minQuantity != 1)
        tr('من كمية {p0}', {'p0': NumberUtils.formatQuantity(line.minQuantity)}),
      tr('سعر البطاقة {p0}', {'p0': money(line.currentPrice)}),
    ].join(' · ');
    return ListTile(
      key: Key('price-${line.id}'),
      onTap: () => _editPrice(list, line),
      title: Text(line.productName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontSize: FontScale.body, fontWeight: FontWeight.w700)),
      subtitle: Text(details,
          style: TextStyle(
              fontSize: FontScale.caption, color: context.picposMuted)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(money(line.price),
              style: const TextStyle(
                  fontSize: FontScale.title, fontWeight: FontWeight.w800)),
          IconButton(
            key: Key('price-delete-${line.id}'),
            tooltip: tr('حذف'),
            onPressed: () => _deletePrice(line),
            icon: const Icon(PhosphorIconsBold.trash,
                size: IconScale.small, color: AppColors.error),
          ),
        ],
      ),
    );
  }
}
