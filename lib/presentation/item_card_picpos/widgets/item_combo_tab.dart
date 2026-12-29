import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/utils/number_utils.dart';
import '../../../data/providers/combo_providers.dart';
import '../../../data/providers/providers.dart';
import '../../../data/repositories/combo_repository.dart'
    show ProductSetupFailure;
import '../../../domain/entities/product_entity.dart';
import '../../../domain/models/combo_setup.dart';
import '../../picpos_shell/b/picpos_b_tokens.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../providers/item_card_actions.dart';
import 'item_card_common.dart';

/// ينفّذ [write] ويعرض نتيجتَه؛ `false` إن رُفض.
Future<bool> runProductSetup(
    BuildContext context, Future<void> Function() write) async {
  String? refusal;
  try {
    await write();
  } on ProductSetupFailure catch (e) {
    refusal = e.message;
  } catch (e) {
    debugPrint('[ItemCard] setup not saved: $e');
    refusal = tr('تعذّر حفظ التغييرات');
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(refusal ?? tr('تم الحفظ'))));
  }
  return refusal == null;
}

/// قبل أن تُقرأ بياناتُ التبويب، أو حين تتعذّر قراءتُها.
Widget productSetupPending(AsyncValue<Object?> value) => Text(value.hasError
    ? tr('تعذّر تحميل البيانات')
    : tr('جاري التحميل...'));

/// «الوجبة»: مجموعاتُ الاختيار وبدائلُها. السعرُ سعرُ الصنف نفسِه، والمخزونُ
/// مخزونُ المكوّنات.
class ItemComboTab extends ConsumerWidget {
  const ItemComboTab({super.key, required this.product});

  final ProductEntity product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(comboSetupProvider(product.id));
    final groups = setup.value;
    final editable = ref.watch(itemCardPermsProvider).value?.edit ?? false;
    if (groups == null) return productSetupPending(setup);
    void refresh() => ref.invalidate(comboSetupProvider(product.id));
    final repo = ref.read(comboRepositoryProvider);
    final muted = TextStyle(
        color: context.picposMuted, fontSize: FontScale.bodySmall);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          groups.isEmpty
              ? tr('أضف مجموعة ليصير هذا الصنف وجبة يختار الكاشير مكوّناتها.')
              : tr('الوجبة بسعر الصنف {p0}، ويُخصم المخزون من المكوّنات.',
                  {'p0': money(product.salePrice)}),
          style: muted,
        ),
        if (product.trackInventory)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr('أوقف «تتبع المخزون» لهذا الصنف من «الإعدادات» أولاً: الوجبة لا مخزون لها.'),
              key: const Key('combo_tracks_stock'),
              style: TextStyle(
                  color: context.picposInk(PicPosTone.warn),
                  fontWeight: FontWeight.w700),
            ),
          ),
        const SizedBox(height: 12),
        for (final g in groups)
          _GroupBox(
            key: ValueKey('combo-group-${g.id}'),
            group: g,
            product: product,
            editable: editable,
            onChanged: refresh,
          ),
        if (editable && !product.trackInventory)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.icon(
              key: const Key('combo_add_group'),
              onPressed: () async {
                final rule = await _askRule(context);
                if (rule == null || !context.mounted) return;
                await runProductSetup(
                    context,
                    () => repo.addGroup(product.id,
                        name: rule.name,
                        minSelect: rule.min,
                        maxSelect: rule.max,
                        sortOrder: groups.length));
                refresh();
              },
              icon: const Icon(PhosphorIconsBold.plus, size: IconScale.small),
              label: Text(tr('مجموعة جديدة')),
            ),
          ),
      ],
    );
  }
}

typedef _Rule = ({String name, int min, int max});

Future<_Rule?> _askRule(BuildContext context, {ComboSetupGroup? of}) =>
    showDialog<_Rule>(
        context: context, builder: (_) => _RuleDialog(group: of));

class _RuleDialog extends StatefulWidget {
  const _RuleDialog({this.group});

  final ComboSetupGroup? group;

  @override
  State<_RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<_RuleDialog> {
  late final _name = TextEditingController(text: widget.group?.name ?? '');
  late final _min =
      TextEditingController(text: '${widget.group?.minSelect ?? 1}');
  late final _max =
      TextEditingController(text: '${widget.group?.maxSelect ?? 1}');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _save() {
    int? whole(TextEditingController c) {
      final v = NumberUtils.tryParseLocale(c.text.trim());
      return v == null || v != v.roundToDouble() ? null : v.round();
    }

    final (min, max) = (whole(_min), whole(_max));
    if (_name.text.trim().isEmpty ||
        min == null ||
        max == null ||
        min < 0 ||
        max < 1 ||
        min > max) {
      setState(() => _error =
          tr('اسمُ المجموعة مطلوب، وأقلُّ الاختيار لا يزيد على أكثره.'));
      return;
    }
    Navigator.pop(context, (name: _name.text.trim(), min: min, max: max));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.group == null
            ? tr('مجموعة جديدة')
            : tr('تعديل المجموعة')),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('combo_group_name'),
                controller: _name,
                autofocus: true,
                decoration: InputDecoration(
                    labelText: tr('اسم المجموعة'),
                    hintText: tr('المشروب، الطبق الجانبي…')),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: TextField(
                    key: const Key('combo_group_min'),
                    controller: _min,
                    keyboardType: TextInputType.number,
                    decoration:
                        InputDecoration(labelText: tr('أقل ما يُختار')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const Key('combo_group_max'),
                    controller: _max,
                    keyboardType: TextInputType.number,
                    decoration:
                        InputDecoration(labelText: tr('أكثر ما يُختار')),
                  ),
                ),
              ]),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    style: TextStyle(color: context.picposInk(PicPosTone.bad))),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('إلغاء'))),
          FilledButton(
              key: const Key('combo_group_save'),
              onPressed: _save,
              child: Text(tr('حفظ'))),
        ],
      );
}

class _GroupBox extends ConsumerWidget {
  const _GroupBox({
    super.key,
    required this.group,
    required this.product,
    required this.editable,
    required this.onChanged,
  });

  final ComboSetupGroup group;
  final ProductEntity product;
  final bool editable;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(comboRepositoryProvider);
    Future<void> run(Future<void> Function() write) async {
      await runProductSetup(context, write);
      onChanged();
    }

    final rule = group.minSelect == group.maxSelect
        ? tr('يُختار {p0}', {'p0': group.minSelect})
        : tr('يُختار من {p0} إلى {p1}',
            {'p0': group.minSelect, 'p1': group.maxSelect});
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      decoration: BoxDecoration(
        color: context.picposField,
        border: Border.all(color: context.picposHairline),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(
                    text: group.name,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                TextSpan(
                    text: '  ·  $rule',
                    style: TextStyle(
                        color: context.picposMuted,
                        fontSize: FontScale.bodySmall)),
              ])),
            ),
            if (editable) ...[
              IconButton(
                key: ValueKey('combo-group-edit-${group.id}'),
                tooltip: tr('تعديل المجموعة'),
                icon: const Icon(PhosphorIconsBold.pencilSimple,
                    size: IconScale.small),
                onPressed: () async {
                  final next = await _askRule(context, of: group);
                  if (next == null || !context.mounted) return;
                  await run(() => repo.updateGroup(group.id,
                      name: next.name,
                      minSelect: next.min,
                      maxSelect: next.max));
                },
              ),
              IconButton(
                key: ValueKey('combo-group-delete-${group.id}'),
                tooltip: tr('حذف المجموعة'),
                icon: Icon(PhosphorIconsBold.trash,
                    size: IconScale.small,
                    color: context.picposInk(PicPosTone.bad)),
                onPressed: () async {
                  final sure = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(tr('حذف «{p0}» من الوجبة؟',
                          {'p0': group.name})),
                      content: Text(tr(
                          'الفواتير والطلبات القائمة تبقى كما هي.')),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Text(tr('إلغاء'))),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(tr('حذف'))),
                      ],
                    ),
                  );
                  if (sure == true && context.mounted) {
                    await run(() => repo.deleteGroup(group.id));
                  }
                },
              ),
            ],
          ]),
          if (group.items.isEmpty)
            Text(
              tr('لا مكوّن فيها بعد: لا تُباع الوجبة حتى تضيف واحداً.'),
              style: TextStyle(color: context.picposInk(PicPosTone.warn)),
            ),
          for (final item in group.items)
            _ItemRow(
              key: ValueKey('combo-item-${item.id}'),
              item: item,
              editable: editable,
              run: run,
            ),
          if (editable)
            _AddItem(
              key: ValueKey('combo-add-${group.id}'),
              taken: {product.id, for (final i in group.items) i.productId},
              onAdd: (p, quantity, extra) => run(() => repo.addItem(group.id,
                  productId: p.id,
                  quantity: quantity,
                  extraPrice: extra,
                  sortOrder: group.items.length)),
            ),
        ],
      ),
    );
  }
}

class _ItemRow extends ConsumerStatefulWidget {
  const _ItemRow({
    super.key,
    required this.item,
    required this.editable,
    required this.run,
  });

  final ComboSetupItem item;
  final bool editable;
  final Future<void> Function(Future<void> Function()) run;

  @override
  ConsumerState<_ItemRow> createState() => _ItemRowState();
}

class _ItemRowState extends ConsumerState<_ItemRow> {
  late final _quantity =
      TextEditingController(text: NumberUtils.formatQuantity(widget.item.quantity));
  late final _extra = TextEditingController(text: money(widget.item.extraPrice));

  @override
  void dispose() {
    _quantity.dispose();
    _extra.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final repo = ref.read(comboRepositoryProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(
          child: Text(trData(item.name),
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        ItemField(
          controller: _quantity,
          label: tr('الكمية'),
          enabled: widget.editable,
          number: true,
          width: 84,
        ),
        const SizedBox(width: 8),
        ItemField(
          controller: _extra,
          label: tr('فرق السعر'),
          enabled: widget.editable,
          number: true,
          width: 96,
        ),
        const SizedBox(width: 8),
        FilterChip(
          key: ValueKey('combo-default-${item.id}'),
          label: Text(tr('افتراضي')),
          selected: item.isDefault,
          onSelected: widget.editable
              ? (v) => widget.run(() => repo.updateItem(item.id, isDefault: v))
              : null,
        ),
        if (widget.editable) ...[
          IconButton(
            key: ValueKey('combo-item-save-${item.id}'),
            tooltip: tr('حفظ'),
            icon: const Icon(PhosphorIconsBold.floppyDisk,
                size: IconScale.small),
            onPressed: () => widget.run(() => repo.updateItem(item.id,
                quantity:
                    NumberUtils.tryParseLocale(_quantity.text.trim()) ?? 0,
                extraPrice:
                    NumberUtils.tryParseLocale(_extra.text.trim()) ?? -1)),
          ),
          IconButton(
            key: ValueKey('combo-item-delete-${item.id}'),
            tooltip: tr('حذف'),
            icon: Icon(PhosphorIconsBold.x,
                size: IconScale.small,
                color: context.picposInk(PicPosTone.bad)),
            onPressed: () => widget.run(() => repo.deleteItem(item.id)),
          ),
        ],
      ]),
    );
  }
}

class _AddItem extends ConsumerStatefulWidget {
  const _AddItem({super.key, required this.taken, required this.onAdd});

  final Set<int> taken;
  final Future<void> Function(ProductEntity product, double quantity,
      double extra) onAdd;

  @override
  ConsumerState<_AddItem> createState() => _AddItemState();
}

class _AddItemState extends ConsumerState<_AddItem> {
  final _name = TextEditingController();
  final _focus = FocusNode();
  final _quantity = TextEditingController(text: '1');
  final _extra = TextEditingController(text: '0');
  ProductEntity? _picked;

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    _quantity.dispose();
    _extra.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(allProductsProvider).value ?? const [];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        Expanded(
          child: RawAutocomplete<ProductEntity>(
            textEditingController: _name,
            focusNode: _focus,
            displayStringForOption: (p) => trData(p.name),
            optionsBuilder: (value) {
              final text = value.text.trim().toLowerCase();
              if (text.isEmpty) return const [];
              return products
                  .where((p) =>
                      p.isActive &&
                      !widget.taken.contains(p.id) &&
                      (p.name.toLowerCase().contains(text) ||
                          p.code.toLowerCase().contains(text)))
                  .take(20);
            },
            onSelected: (p) => setState(() => _picked = p),
            fieldViewBuilder: (_, controller, focus, submit) => TextField(
              controller: controller,
              focusNode: focus,
              onSubmitted: (_) => submit(),
              onChanged: (_) {
                if (_picked != null) setState(() => _picked = null);
              },
              decoration: InputDecoration(
                labelText: tr('أضف مكوّناً بالاسم أو الرقم'),
                isDense: true,
              ),
            ),
            optionsViewBuilder: (_, onSelected, options) => Align(
              alignment: AlignmentDirectional.topStart,
              child: Material(
                elevation: 4,
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: 340, maxHeight: 240),
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: [
                      for (final p in options)
                        ListTile(
                          key: ValueKey('combo-pick-${p.id}'),
                          dense: true,
                          title: Text(trData(p.name)),
                          subtitle: Text('${p.code} · ${money(p.salePrice)}'),
                          onTap: () => onSelected(p),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        ItemField(
            controller: _quantity,
            label: tr('الكمية'),
            number: true,
            width: 84),
        const SizedBox(width: 8),
        ItemField(
            controller: _extra,
            label: tr('فرق السعر'),
            number: true,
            width: 96),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: _picked == null
              ? null
              : () async {
                  await widget.onAdd(
                      _picked!,
                      NumberUtils.tryParseLocale(_quantity.text.trim()) ?? 0,
                      NumberUtils.tryParseLocale(_extra.text.trim()) ?? -1);
                  if (!mounted) return;
                  setState(() {
                    _picked = null;
                    _name.clear();
                    _quantity.text = '1';
                    _extra.text = '0';
                  });
                },
          child: Text(tr('إضافة')),
        ),
      ]),
    );
  }
}
