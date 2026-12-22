import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../providers/product_location_labels_provider.dart';

/// «تحديد الموقع»: يختار المستخدمُ مواقعَ الصنف من شجرة مواقع المستودع، ويعلّم
/// واحداً رئيسيّاً. الكميةُ بجانب كلّ موقعٍ للعرض فقط (من `location_stock`)؛ لا
/// تُحرّك المخزون. الحفظُ يستبدل التخصيصَ كاملاً عبر
/// [productLocationsSaverProvider].
class AssignLocationDialogPicpos extends ConsumerStatefulWidget {
  const AssignLocationDialogPicpos({
    super.key,
    required this.productId,
    required this.productName,
    required this.warehouseId,
  });

  final int productId;
  final String productName;
  final int warehouseId;

  static Future<bool?> show(
    BuildContext context, {
    required int productId,
    required String productName,
    required int warehouseId,
  }) => showDialog<bool>(
    context: context,
    builder: (_) => AssignLocationDialogPicpos(
      productId: productId,
      productName: productName,
      warehouseId: warehouseId,
    ),
  );

  @override
  ConsumerState<AssignLocationDialogPicpos> createState() =>
      _AssignLocationDialogState();
}

class _AssignLocationDialogState
    extends ConsumerState<AssignLocationDialogPicpos> {
  final _selected = <int>{};
  int? _primary;
  bool _seeded = false;
  bool _saving = false;
  String? _error;

  /// يزرع الاختيارَ من التخصيص الحاليّ مرّةً واحدة (بعد وصول الخريطة).
  void _seed(LocationLabel current) {
    if (_seeded) return;
    _seeded = true;
    for (final e in current.entries) {
      _selected.add(e.locationId);
      if (e.isPrimary) _primary = e.locationId;
    }
    _primary ??= current.primary?.locationId;
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final primary = _selected.contains(_primary)
          ? _primary
          : (_selected.isEmpty ? null : _selected.first);
      await ref.read(productLocationsSaverProvider)(
        productId: widget.productId,
        warehouseId: widget.warehouseId,
        locations: [
          for (final id in _selected) (locationId: id, isPrimary: id == primary),
        ],
      );
      ref.invalidate(productLocationLabelsProvider(widget.warehouseId));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = tr('تعذّر حفظ الموقع: {e}', {'e': e});
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final choices = ref.watch(assignableLocationsProvider(widget.warehouseId));
    final labels = ref.watch(productLocationLabelsProvider(widget.warehouseId));
    final current = labels.value?[widget.productId] ?? LocationLabel.none;
    if (labels.hasValue) _seed(current);
    final qty = {for (final e in current.entries) e.locationId: e.quantity};

    return AlertDialog(
      title: Text(
        tr('تحديد الموقع — {p0}', {'p0': widget.productName}),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: SizedBox(
        width: 440,
        height: 360,
        child: choices.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
          data: (list) {
            if (list.isEmpty) {
              return Center(
                child: Text(tr('لا توجد مواقع في هذا المستودع بعد')),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('اختر المواقع وعلّم الرئيسيّ بالنجمة'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final l = list[i];
                      final on = _selected.contains(l.id);
                      return Row(
                        key: ValueKey('assign_loc_${l.id}'),
                        children: [
                          Checkbox(
                            value: on,
                            onChanged: _saving
                                ? null
                                : (v) => setState(() {
                                    if (v == true) {
                                      _selected.add(l.id);
                                      _primary ??= l.id;
                                    } else {
                                      _selected.remove(l.id);
                                      if (_primary == l.id) {
                                        _primary = _selected.isEmpty
                                            ? null
                                            : _selected.first;
                                      }
                                    }
                                  }),
                          ),
                          Expanded(
                            child: Text(
                              l.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (qty.containsKey(l.id))
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                end: 4,
                              ),
                              child: Text(
                                tr('الكمية: {p0}', {
                                  'p0': qty[l.id]!.toStringAsFixed(
                                    qty[l.id]! == qty[l.id]!.roundToDouble()
                                        ? 0
                                        : 2,
                                  ),
                                }),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          IconButton(
                            key: ValueKey('assign_primary_${l.id}'),
                            tooltip: tr('موقع رئيسي'),
                            icon: Icon(
                              _primary == l.id && on
                                  ? Icons.star
                                  : Icons.star_border,
                              size: IconScale.medium,
                              color: _primary == l.id && on
                                  ? AppColors.warning
                                  : null,
                            ),
                            onPressed: on && !_saving
                                ? () => setState(() => _primary = l.id)
                                : null,
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (_error != null)
                  Text(
                    _error!,
                    key: const ValueKey('assign_location_error'),
                    style: const TextStyle(color: AppColors.error),
                  ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(tr('إلغاء')),
        ),
        ElevatedButton(
          key: const ValueKey('assign_location_save'),
          onPressed: _saving || !labels.hasValue || !choices.hasValue
              ? null
              : _save,
          child: Text(tr('حفظ')),
        ),
      ],
    );
  }
}
