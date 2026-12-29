// نافذةُ حجز طاولة. الرفضُ (تداخلٌ، أو وقتٌ مضى) يظهر داخلها فلا يضيع ما كُتب.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/spacing.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/table_desk_providers.dart';
import '../../../services/table_session_service.dart'
    show TableTransitionException;
import 'restaurant_style.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// `19:00`، ومعه اليومُ إن لم يكن يومَ [now].
String bookingTimeText(DateTime at, DateTime now) {
  final time = '${_two(at.hour)}:${_two(at.minute)}';
  return DateUtils.isSameDay(at, now)
      ? time
      : '${_two(at.day)}/${_two(at.month)} $time';
}

/// يعيد `true` إن سُجِّل الحجز.
Future<bool> showTableBookingDialog(
    BuildContext context, RestaurantTable table) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _TableBookingDialog(table: table),
    ) ??
    false;

class _TableBookingDialog extends ConsumerStatefulWidget {
  const _TableBookingDialog({required this.table});
  final RestaurantTable table;

  @override
  ConsumerState<_TableBookingDialog> createState() =>
      _TableBookingDialogState();
}

class _TableBookingDialogState extends ConsumerState<_TableBookingDialog> {
  static const _lengths = [60, 90, 120, 180];

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _notes = TextEditingController();
  late final _guests = TextEditingController(
      text: '${widget.table.capacity > 0 ? widget.table.capacity : 1}');
  late DateTime _startsAt = _nextQuarter(ref.read(tableBookingClockProvider)());
  int _minutes = 90;
  bool _saving = false;
  String? _refusal;

  static DateTime _nextQuarter(DateTime now) => DateTime(
      now.year, now.month, now.day, now.hour, (now.minute ~/ 15 + 1) * 15);

  int get _count => int.tryParse(_guests.text) ?? 0;

  @override
  void dispose() {
    for (final c in [_name, _phone, _notes, _guests]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = ref.read(tableBookingClockProvider)();
    final day = await showDatePicker(
      context: context,
      initialDate: _startsAt,
      firstDate: DateUtils.dateOnly(now),
      lastDate: DateUtils.dateOnly(now).add(const Duration(days: 365)),
    );
    if (day == null || !mounted) return;
    setState(() => _startsAt = DateTime(
        day.year, day.month, day.day, _startsAt.hour, _startsAt.minute));
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startsAt),
    );
    if (time == null || !mounted) return;
    setState(() => _startsAt = DateTime(_startsAt.year, _startsAt.month,
        _startsAt.day, time.hour, time.minute));
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _refusal = null;
    });
    final user = ref.read(authProvider).user;
    String? refusal;
    try {
      await ref.read(tableBookingServiceProvider).book(
            TableBookingDraft(
              tableId: widget.table.id,
              guestName: _name.text,
              guestCount: _count,
              startsAt: _startsAt,
              durationMin: _minutes,
              phone: _phone.text,
              notes: _notes.text,
            ),
            userId: user?.id,
            userName: user?.displayName ?? tr('مجهول'),
          );
    } on TableTransitionException catch (e) {
      refusal = e.message;
    } catch (e) {
      refusal = tr('تعذّر تسجيل الحجز: {e}', {'e': e});
    }
    if (!mounted) return;
    if (refusal == null) return Navigator.pop(context, true);
    setState(() {
      _saving = false;
      _refusal = refusal;
    });
  }

  @override
  Widget build(BuildContext context) {
    final capacity = widget.table.capacity;
    final over = capacity > 0 && _count > capacity;
    final ready = !_saving && _name.text.trim().isNotEmpty && _count > 0;
    const gap = SizedBox(height: Spacing.sm);
    return Directionality(
      textDirection:
          uiLocaleCode == 'en' ? TextDirection.ltr : TextDirection.rtl,
      child: AlertDialog(
        title: Text(tr('حجز {p0}', {'p0': widget.table.name})),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('booking_name'),
                  controller: _name,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: tr('اسم الضيف')),
                ),
                gap,
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        key: const Key('booking_phone'),
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        decoration:
                            InputDecoration(labelText: tr('الهاتف (اختياري)')),
                      ),
                    ),
                    const SizedBox(width: Spacing.md),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        key: const Key('booking_guests'),
                        controller: _guests,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(3),
                        ],
                        onChanged: (_) => setState(() {}),
                        decoration:
                            InputDecoration(labelText: tr('عدد الضيوف')),
                      ),
                    ),
                  ],
                ),
                if (over) ...[
                  gap,
                  _note(context, tr('العدد {p0} يتجاوز سعة الطاولة ({p1}).',
                      {'p0': _count, 'p1': capacity})),
                ],
                const SizedBox(height: Spacing.md),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('booking_day'),
                        onPressed: _pickDay,
                        style: RestaurantButtons.outlined(context),
                        icon: const Icon(PhosphorIconsBold.calendarBlank,
                            size: IconScale.small),
                        label: Text('${_startsAt.year}/'
                            '${_two(_startsAt.month)}/${_two(_startsAt.day)}'),
                      ),
                    ),
                    const SizedBox(width: Spacing.md),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('booking_time'),
                        onPressed: _pickTime,
                        style: RestaurantButtons.outlined(context),
                        icon: const Icon(PhosphorIconsBold.clock,
                            size: IconScale.small),
                        label: Text(
                            '${_two(_startsAt.hour)}:${_two(_startsAt.minute)}'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Spacing.md),
                Wrap(
                  spacing: Spacing.sm,
                  runSpacing: Spacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(tr('المدة')),
                    for (final m in _lengths)
                      ChoiceChip(
                        key: Key('booking_minutes_$m'),
                        label: Text(tr('{p0} دقيقة', {'p0': m})),
                        selected: _minutes == m,
                        onSelected: (_) => setState(() => _minutes = m),
                      ),
                  ],
                ),
                gap,
                TextField(
                  key: const Key('booking_notes'),
                  controller: _notes,
                  decoration:
                      InputDecoration(labelText: tr('ملاحظات (اختياري)')),
                ),
                if (_refusal != null) ...[
                  gap,
                  _note(context, _refusal!,
                      key: const Key('booking_refusal'), refused: true),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('إلغاء')),
          ),
          ElevatedButton(
            key: const Key('booking_save'),
            onPressed: ready ? _save : null,
            child: Text(tr('تسجيل الحجز')),
          ),
        ],
      ),
    );
  }

  static Widget _note(BuildContext context, String text,
          {Key? key, bool refused = false}) =>
      Container(
        key: key,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color:
              refused ? context.restaurantRedFill : context.restaurantAmberFill,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          style: TextStyle(
            color:
                refused ? context.restaurantRedInk : context.restaurantAmberInk,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
}
