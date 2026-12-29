// نموذجا «قوائم الأسعار»: القائمةُ والسعر.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/constants/app_constants.dart';
import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/number_utils.dart';
import '../../data/providers/price_list_providers.dart';
import '../../domain/entities/product_entity.dart';
import '../../domain/models/price_list_admin.dart';
import '../../domain/pricing/line_price_resolver.dart';
import '../picpos_shell/picpos_dialog.dart';
import '../widgets/unified_product_search_field.dart';

/// اسمُ القناة كما يعرفه المستخدم.
String priceChannelLabel(String? channel) => switch (channel) {
      null => tr('بلا قناة (لا تُسعّر البيع)'),
      PriceChannel.pos => tr('نقطة البيع'),
      PriceChannel.delivery => tr('توصيل'),
      PriceChannel.tables => tr('الطاولات'),
      PriceChannel.talabat => tr('طلبات'),
      PriceChannel.careem => tr('كريم'),
      PriceChannel.ashyae => tr('أشيائي'),
      _ => channel,
    };

/// ينشئ قائمةً أو يعدّل [list]. يعيد معرّفَها، أو `null` عند الإلغاء.
Future<int?> showPriceListDialog(BuildContext context,
        {PriceListSummary? list}) =>
    showDialog<int>(
        context: context, builder: (_) => _PriceListDialog(list: list));

/// يضيف سعراً إلى القائمة أو يعدّل [line]. `true` إن حُفظ.
Future<bool> showPriceDialog(BuildContext context,
        {required int listId, PriceListLine? line}) async =>
    await showDialog<bool>(
        context: context,
        builder: (_) => _PriceDialog(listId: listId, line: line)) ??
    false;

/// حفظٌ واحدٌ في كلّ مرّة، ورفضُ الرئيسي يظهر داخل النموذج.
mixin _Saving<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool busy = false;
  String? error;

  Future<void> save(Future<Object?> Function() run) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await run();
      if (mounted) Navigator.of(context).pop(result);
    } on PriceListFailure catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e.message;
        });
      }
    }
  }

  void refuse(String message) => setState(() => error = message);

  List<Widget> get errorBanner => [
        if (error case final message?)
          PicPosDialogBanner(
            key: const Key('price-dialog-error'),
            icon: PhosphorIconsBold.warningCircle,
            text: message,
            color: AppColors.error,
          ),
      ];

  PicPosDialogAction saveAction(VoidCallback onPressed) => PicPosDialogAction(
        label: tr('حفظ'),
        icon: PhosphorIconsBold.check,
        busy: busy,
        onPressed: busy ? null : onPressed,
      );
}

/// الإطارُ والحشوُ من `PicPosDialogField`.
const _fieldDecoration = InputDecoration(
  isDense: true,
  filled: false,
  contentPadding: EdgeInsets.zero,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
);

class _PriceListDialog extends ConsumerStatefulWidget {
  const _PriceListDialog({this.list});
  final PriceListSummary? list;

  @override
  ConsumerState<_PriceListDialog> createState() => _PriceListDialogState();
}

class _PriceListDialogState extends ConsumerState<_PriceListDialog>
    with _Saving {
  late final _name = TextEditingController(text: widget.list?.name);
  late final _priority =
      TextEditingController(text: '${widget.list?.priority ?? 0}');
  late String? _channel =
      widget.list == null ? PriceChannel.delivery : widget.list!.channel;
  late int? _branchId = widget.list?.branchId;
  late bool _active = widget.list?.isActive ?? true;
  late DateTime? _start = widget.list?.startDate;
  late DateTime? _end = widget.list?.endDate;

  @override
  void dispose() {
    _name.dispose();
    _priority.dispose();
    super.dispose();
  }

  void _submit() {
    final priority = int.tryParse(_priority.text.trim());
    if (_name.text.trim().isEmpty) return refuse(tr('اسم القائمة مطلوب'));
    if (priority == null) return refuse(tr('الأولوية رقم صحيح'));
    save(() => ref.read(priceListsRepositoryProvider).saveList((
          name: _name.text.trim(),
          channel: _channel,
          branchId: _branchId,
          priority: priority,
          isActive: _active,
          startDate: _start,
          endDate: _end,
        ), id: widget.list?.id));
  }

  Widget _date(String label, Key key, DateTime? value,
      ValueChanged<DateTime?> onChanged) {
    final text = value?.toIso8601String().split('T').first;
    return PicPosDialogField(
      label: label,
      child: Row(children: [
        Expanded(
          child: InkWell(
            key: key,
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: value ?? DateTime.now(),
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
              );
              if (picked != null && mounted) setState(() => onChanged(picked));
            },
            child: Text(text ?? tr('بلا تحديد'),
                style: const TextStyle(fontSize: FontScale.bodySmall)),
          ),
        ),
        if (value != null)
          IconButton(
            tooltip: tr('مسح التاريخ'),
            onPressed: () => setState(() => onChanged(null)),
            icon: const Icon(PhosphorIconsBold.x, size: IconScale.compact),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final branches = ref.watch(priceListBranchesProvider).value ?? const {};
    final channels = <String?>{null, ...PriceChannel.all, _channel};
    final branchIds = <int?>{null, ...branches.keys, _branchId};
    return PicPosDialog(
      icon: PhosphorIconsBold.currencyCircleDollar,
      title:
          widget.list == null ? tr('قائمة أسعار جديدة') : tr('تعديل القائمة'),
      onCancel: () => Navigator.of(context).pop(),
      primaryAction: saveAction(_submit),
      body: [
        ...errorBanner,
        PicPosDialogField(
          label: tr('الاسم'),
          required: true,
          child: TextField(
            key: const Key('price-list-name'),
            controller: _name,
            autofocus: true,
            maxLength: 100,
            decoration: _fieldDecoration.copyWith(counterText: ''),
          ),
        ),
        PicPosDialogField(
          label: tr('القناة'),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String?>(
              key: const Key('price-list-channel'),
              isExpanded: true,
              value: _channel,
              items: [
                for (final c in channels)
                  DropdownMenuItem(value: c, child: Text(priceChannelLabel(c))),
              ],
              onChanged: (v) => setState(() => _channel = v),
            ),
          ),
        ),
        PicPosDialogField(
          label: tr('الفرع'),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int?>(
              key: const Key('price-list-branch'),
              isExpanded: true,
              value: _branchId,
              items: [
                for (final id in branchIds)
                  DropdownMenuItem(
                    value: id,
                    child: Text(id == null
                        ? tr('كل الفروع')
                        : branches[id] ?? tr('الفرع #{p0}', {'p0': id})),
                  ),
              ],
              onChanged: (v) => setState(() => _branchId = v),
            ),
          ),
        ),
        PicPosDialogField(
          label: tr('الأولوية (الأعلى يُقدَّم بين قوائم القناة نفسها)'),
          child: TextField(
            key: const Key('price-list-priority'),
            controller: _priority,
            keyboardType: const TextInputType.numberWithOptions(signed: true),
            decoration: _fieldDecoration,
          ),
        ),
        Row(children: [
          Expanded(
            child: _date(tr('من تاريخ'), const Key('price-list-start'), _start,
                (v) => _start = v),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _date(tr('إلى تاريخ'), const Key('price-list-end'), _end,
                (v) => _end = v),
          ),
        ]),
        SwitchListTile(
          key: const Key('price-list-active'),
          contentPadding: EdgeInsets.zero,
          value: _active,
          onChanged: (v) => setState(() => _active = v),
          title: Text(tr('القائمة فعّالة'),
              style: const TextStyle(
                  fontSize: FontScale.bodySmall, fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

class _PriceDialog extends ConsumerStatefulWidget {
  const _PriceDialog({required this.listId, this.line});
  final int listId;
  final PriceListLine? line;

  @override
  ConsumerState<_PriceDialog> createState() => _PriceDialogState();
}

class _PriceDialogState extends ConsumerState<_PriceDialog> with _Saving {
  late final _price = TextEditingController(text: _money(widget.line?.price));
  late final _minQuantity = TextEditingController(
      text: NumberUtils.formatQuantity(widget.line?.minQuantity ?? 1));
  ProductEntity? _product;
  late int? _unitId = widget.line?.productUnitId;
  List<PriceListUnit> _units = const [];

  static String _money(double? v) =>
      v == null ? '' : v.toStringAsFixed(AppConstants.decimalPlaces);

  int? get _productId => widget.line?.productId ?? _product?.id;

  @override
  void initState() {
    super.initState();
    final line = widget.line;
    if (line != null) _loadUnits(line.productId);
  }

  @override
  void dispose() {
    _price.dispose();
    _minQuantity.dispose();
    super.dispose();
  }

  Future<void> _loadUnits(int productId) async {
    final units =
        await ref.read(priceListsRepositoryProvider).unitsOf(productId);
    if (mounted && _productId == productId) setState(() => _units = units);
  }

  void _pick(ProductEntity product) {
    setState(() {
      _product = product;
      _unitId = null;
      _units = const [];
    });
    _loadUnits(product.id);
  }

  void _submit() {
    final productId = _productId;
    final price = NumberUtils.tryParseLocale(_price.text);
    final minQuantity = NumberUtils.tryParseLocale(_minQuantity.text);
    if (productId == null) return refuse(tr('اختر الصنف'));
    if (price == null || price <= 0) {
      return refuse(tr('السعر يجب أن يكون أكبر من صفر'));
    }
    if (minQuantity == null || minQuantity <= 0) {
      return refuse(tr('الحد الأدنى للكمية يجب أن يكون أكبر من صفر'));
    }
    save(() async {
      await ref.read(priceListsRepositoryProvider).saveItem(
            listId: widget.listId,
            productId: productId,
            productUnitId: _unitId,
            price: price,
            minQuantity: minQuantity,
            id: widget.line?.id,
          );
      return true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final product = _product;
    final unit = _units.where((u) => u.id == _unitId).firstOrNull;
    final cardPrice = unit?.salePrice ?? product?.salePrice;
    return PicPosDialog(
      icon: PhosphorIconsBold.tag,
      title: line == null ? tr('إضافة سعر') : tr('تعديل السعر'),
      subtitle: line?.productName ?? product?.name,
      onCancel: () => Navigator.of(context).pop(false),
      primaryAction: saveAction(_submit),
      body: [
        ...errorBanner,
        if (line == null)
          PicPosDialogField(
            label: tr('الصنف'),
            required: true,
            boxed: false,
            child: UnifiedProductSearchField<ProductEntity>(
              textFieldKey: const Key('price-product'),
              items: ref.watch(priceListProductsProvider).value ?? const [],
              nameOf: (p) => p.name,
              codeOf: (p) => p.code,
              barcodesOf: (p) => [?p.barcode],
              priceOf: (p) => p.salePrice,
              onSelected: _pick,
              hintText: tr('ابحث بالاسم أو امسح الباركود'),
            ),
          ),
        PicPosDialogField(
          label: tr('الوحدة'),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int?>(
              key: const Key('price-unit'),
              isExpanded: true,
              value: unit?.id,
              items: [
                DropdownMenuItem(child: Text(tr('الوحدة الأساسية'))),
                for (final u in _units)
                  DropdownMenuItem(value: u.id, child: Text(u.name)),
              ],
              onChanged: (v) => setState(() => _unitId = v),
            ),
          ),
        ),
        PicPosDialogField(
          label: cardPrice == null
              ? tr('السعر')
              : tr('السعر (في البطاقة {p0})', {'p0': _money(cardPrice)}),
          required: true,
          child: TextField(
            key: const Key('price-value'),
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onSubmitted: (_) => _submit(),
            decoration: _fieldDecoration,
          ),
        ),
        PicPosDialogField(
          label: tr('الحد الأدنى للكمية'),
          child: TextField(
            key: const Key('price-min-quantity'),
            controller: _minQuantity,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: _fieldDecoration,
          ),
        ),
      ],
    );
  }
}
