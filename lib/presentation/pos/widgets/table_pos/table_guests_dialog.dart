import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/design_system/type_scale.dart';
import '../../../../core/i18n/tr.dart';
import '../../../tables_picpos/widgets/restaurant_style.dart';

/// عددُ ضيوف الجلسة. فوق [capacity] ينبّه ويطلب موافقةً صريحةً ثم يقبل. يعيد
/// العددَ، أو `null` عند التراجع.
Future<int?> showTableGuestsDialog(
  BuildContext context, {
  required int guests,
  required int capacity,
}) =>
    showDialog<int>(
      context: context,
      builder: (_) => _TableGuestsDialog(guests: guests, capacity: capacity),
    );

class _TableGuestsDialog extends StatefulWidget {
  const _TableGuestsDialog({required this.guests, required this.capacity});
  final int guests;
  final int capacity;

  @override
  State<_TableGuestsDialog> createState() => _TableGuestsDialogState();
}

class _TableGuestsDialogState extends State<_TableGuestsDialog> {
  late final _count = TextEditingController(text: '${widget.guests}');

  int get _value => int.tryParse(_count.text) ?? 0;

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  void _step(int by) => setState(() => _count.text = '${_value + by}');

  @override
  Widget build(BuildContext context) {
    final over = widget.capacity > 0 && _value > widget.capacity;
    return Directionality(
      textDirection:
          uiLocaleCode == 'en' ? TextDirection.ltr : TextDirection.rtl,
      child: AlertDialog(
        title: Text(tr('عدد الضيوف')),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    key: const Key('guests_plus'),
                    tooltip: tr('زيادة'),
                    onPressed: () => _step(1),
                    icon: const Icon(PhosphorIconsBold.plus),
                  ),
                  SizedBox(
                    width: 96,
                    child: TextField(
                      key: const Key('guests_count'),
                      controller: _count,
                      autofocus: true,
                      textAlign: TextAlign.center,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(3),
                      ],
                      style: const TextStyle(
                          fontSize: FontScale.section,
                          fontWeight: FontWeight.w800),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  IconButton(
                    key: const Key('guests_minus'),
                    tooltip: tr('إنقاص'),
                    onPressed: _value > 1 ? () => _step(-1) : null,
                    icon: const Icon(PhosphorIconsBold.minus),
                  ),
                ],
              ),
              if (over)
                Container(
                  key: const Key('guests_over_capacity'),
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: context.restaurantAmberFill,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    tr('العدد {p0} يتجاوز سعة الطاولة ({p1}).',
                        {'p0': _value, 'p1': widget.capacity}),
                    style: TextStyle(
                        color: context.restaurantAmberInk,
                        fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('إلغاء')),
          ),
          ElevatedButton(
            key: const Key('guests_save'),
            onPressed:
                _value > 0 ? () => Navigator.pop(context, _value) : null,
            child: Text(over ? tr('اعتماد رغم تجاوز السعة') : tr('حفظ')),
          ),
        ],
      ),
    );
  }
}
