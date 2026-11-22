// ترويسةُ إذن التسليم: رقمُ الإذن، التاريخ، رقمُ الفاتورة (إلزاميّ، بحثٌ نصيّ)،
// العميل، المندوب، المخزن، ثمّ حالةُ التجهيز وعنوانُ/ملاحظاتُ التسليم.
//
// ثلاثةُ أعمدةٍ حين تضيق **الحاوية** بنفس نقطة تحوّل الفاتورة
// (`picPosHeaderIsThreeColumns`) وتتضاعف مع مقياس الخطّ. عرضٌ خالص.
part of 'delivery_note_form.dart';

class _DeliveryHeader extends StatelessWidget {
  const _DeliveryHeader({required this.state, required this.scale});
  final _DeliveryNoteFormState state;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = state._density;
    return Container(
      key: const Key('delivery_note_header'),
      padding: EdgeInsets.all(d.cellPad + 4),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final three = picPosHeaderIsThreeColumns(c.maxWidth, scale);
          final gap = d.gap + 4;
          final row1 = <(int, Widget)>[
            (3, _numberCell(context)),
            (3, _dateCell(context)),
            (5, _invoiceCell(context)),
            (
              4,
              _readonlyCell(
                context,
                tr('العميل'),
                PhosphorIconsBold.user,
                state._draft.invoice?.partyName ?? '',
                'delivery_note_party',
              ),
            ),
            (4, _repCell(context)),
            (
              4,
              _readonlyCell(
                context,
                tr('المخزن'),
                PhosphorIconsBold.warehouse,
                state._draft.invoice?.warehouseName ?? '',
                'delivery_note_warehouse',
              ),
            ),
          ];
          final row2 = <(int, Widget)>[
            (3, _prepCell(context)),
            (
              4,
              _textCell(
                context,
                tr('عنوان التسليم'),
                PhosphorIconsBold.mapPin,
                state._addressController,
                'delivery_note_address',
                (v) => state._draft = state._draft.copyWith(deliveryAddress: v),
                lines: 3,
              ),
            ),
            (
              5,
              _textCell(
                context,
                tr('ملاحظات إذن التسليم'),
                PhosphorIconsBold.notePencil,
                state._notesController,
                'delivery_note_notes',
                (v) => state._draft = state._draft.copyWith(notes: v),
              ),
            ),
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _grid(c.maxWidth, gap, three ? 3 : 6, row1, three),
              SizedBox(height: gap),
              _grid(c.maxWidth, gap, 3, row2, three),
            ],
          );
        },
      ),
    );
  }

  /// صفٌّ بالأوزان على العريض، وشبكةٌ بعددٍ ثابتٍ من الأعمدة حين تضيق.
  Widget _grid(
    double width,
    double gap,
    int perRow,
    List<(int, Widget)> cells,
    bool three,
  ) {
    if (!three && cells.length == perRow) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0) SizedBox(width: gap),
            Expanded(flex: cells[i].$1, child: cells[i].$2),
          ],
        ],
      );
    }
    final w = (width - gap * (perRow - 1)) / perRow;
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [for (final c in cells) SizedBox(width: w, child: c.$2)],
    );
  }

  Widget _label(
    BuildContext context,
    IconData icon,
    String text, {
    bool required = false,
  }) {
    final d = state._density;
    final muted = deliveryMuted(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Icon(icon, size: 13, color: muted),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: d.fieldLabel,
                fontWeight: FontWeight.w700,
                color: muted,
              ),
            ),
          ),
          if (required)
            const Text(
              ' *',
              style: TextStyle(
                color: AppColors.error,
                fontWeight: FontWeight.w800,
              ),
            ),
        ],
      ),
    );
  }

  double _h(BuildContext context) =>
      state._density.fieldHeightAt(MediaQuery.textScalerOf(context).scale(1));

  TextStyle _valueStyle({Color? color}) => TextStyle(
    fontSize: state._density.fieldText,
    fontWeight: FontWeight.w800,
    color: color,
    fontFeatures: const [ui.FontFeature.tabularFigures()],
  );

  Widget _numberCell(BuildContext context) {
    final muted = deliveryMuted(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(context, PhosphorIconsBold.hash, tr('رقم إذن التسليم')),
        // مقفولٌ: الخادمُ يخصّص `DO-` تسلسلياً (العرضُ فقط).
        DeliveryFieldBox(
          height: _h(context),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  state._numberPreview.isEmpty
                      ? tr('يُولَّد تلقائياً')
                      : state._numberPreview,
                  key: const Key('delivery_note_number'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _valueStyle(color: muted),
                ),
              ),
              Icon(PhosphorIconsBold.lockSimple, size: 13, color: muted),
            ],
          ),
        ),
      ],
    );
  }

  Widget _dateCell(BuildContext context) {
    final date = state._draft.deliveryDate ?? DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(context, PhosphorIconsBold.calendarBlank, tr('تاريخ التسليم')),
        DeliveryFieldBox(
          key: const Key('delivery_note_date'),
          height: _h(context),
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: date,
              firstDate: DateTime(2020),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (picked != null) {
              state.setState(
                () =>
                    state._draft = state._draft.copyWith(deliveryDate: picked),
              );
            }
          },
          child: Row(
            children: [
              Expanded(
                child: Text(
                  date.toString().substring(0, 10),
                  style: _valueStyle(),
                ),
              ),
              Icon(
                PhosphorIconsBold.caretDown,
                size: 13,
                color: deliveryMuted(context),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _invoiceCell(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(
          context,
          PhosphorIconsBold.fileText,
          tr('رقم الفاتورة'),
          required: true,
        ),
        DeliveryNoteInvoiceSearchField(
          port: state.widget.port,
          selectedNumber: state._draft.invoice?.invoiceNumber,
          height: _h(context),
          fontSize: state._density.fieldText,
          focusNode: state._invoiceFocus,
          onSelected: state._pickInvoice,
          onClear: state._clearInvoice,
        ),
      ],
    );
  }

  Widget _readonlyCell(
    BuildContext context,
    String label,
    IconData icon,
    String value,
    String key,
  ) {
    final muted = deliveryMuted(context);
    final empty = value.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(context, icon, label),
        DeliveryFieldBox(
          height: _h(context),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  empty ? '—' : value,
                  key: Key(key),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _valueStyle(color: empty ? muted : null),
                ),
              ),
              Icon(PhosphorIconsBold.lockSimple, size: 13, color: muted),
            ],
          ),
        ),
      ],
    );
  }

  Widget _repCell(BuildContext context) {
    final reps = state.widget.reps;
    final selected = state._draft.repEmployeeId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(context, PhosphorIconsBold.user, tr('المندوب')),
        DeliveryFieldBox(
          height: _h(context),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int?>(
              key: const Key('delivery_note_rep'),
              isExpanded: true,
              isDense: true,
              value: reps.any((r) => r.id == selected) ? selected : null,
              style: Theme.of(context).textTheme.bodyMedium!.merge(
                _valueStyle(color: Theme.of(context).colorScheme.onSurface),
              ),
              icon: Icon(
                PhosphorIconsBold.caretDown,
                size: 13,
                color: deliveryMuted(context),
              ),
              items: [
                DropdownMenuItem<int?>(value: null, child: Text(tr('بلا'))),
                for (final r in reps)
                  DropdownMenuItem<int?>(
                    value: r.id,
                    child: Text(
                      r.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => state.setState(
                () => state._draft = v == null
                    ? state._draft.copyWith(clearRep: true)
                    : state._draft.copyWith(repEmployeeId: v),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _prepCell(BuildContext context) {
    final cur = state._draft.prepStatus;
    final tone = cur == DeliveryPrepStatus.delivered
        ? AppColors.primary
        : (cur == DeliveryPrepStatus.ready
              ? AppColors.success
              : AppColors.warning);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(context, PhosphorIconsBold.truck, tr('حالة التجهيز')),
        DeliveryFieldBox(
          height: _h(context),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<DeliveryPrepStatus>(
              key: const Key('delivery_note_prep'),
              isExpanded: true,
              isDense: true,
              value: cur,
              style: Theme.of(context).textTheme.bodyMedium!.merge(_valueStyle(color: tone)),
              icon: Icon(
                PhosphorIconsBold.caretDown,
                size: 13,
                color: deliveryMuted(context),
              ),
              items: [
                for (final s in DeliveryPrepStatus.values)
                  DropdownMenuItem(
                    value: s,
                    child: Text(
                      deliveryPrepLabel(s),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) {
                  state.setState(
                    () => state._draft = state._draft.copyWith(prepStatus: v),
                  );
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _textCell(
    BuildContext context,
    String label,
    IconData icon,
    TextEditingController controller,
    String key,
    ValueChanged<String> set, {
    int lines = 1,
  }) {
    // متعدّدُ الأسطر: الارتفاعُ يتبع سطورَه ومقياسَ الخطّ فلا يُقصّ النصّ.
    final fs = state._density.fieldText;
    final lineH = MediaQuery.textScalerOf(context).scale(fs) * 1.7;
    final h = lines > 1 ? lineH * lines + 12 : _h(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(context, icon, label),
        DeliveryFieldBox(
          height: h < _h(context) ? _h(context) : h,
          child: TextField(
            key: Key(key),
            controller: controller,
            minLines: lines > 1 ? lines : null,
            maxLines: lines > 1 ? lines : 1,
            keyboardType: lines > 1 ? TextInputType.multiline : null,
            textInputAction: lines > 1 ? TextInputAction.newline : null,
            onChanged: (v) => state.setState(() => set(v)),
            style: TextStyle(
              fontSize: state._density.fieldText,
              fontWeight: FontWeight.w600,
            ),
            decoration: const InputDecoration(
              isDense: true,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ),
      ],
    );
  }
}

/// شريطُ بيانات الفاتورة المرجعية: رقمُها وإجماليُّها وتاريخُها، والأذونُ
/// السابقةُ المعتمدة (عدّةُ أذونٍ للفاتورة الواحدة).
class _DeliveryInvoiceStrip extends StatelessWidget {
  const _DeliveryInvoiceStrip({required this.state});
  final _DeliveryNoteFormState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = state._density;
    final muted = deliveryMuted(context);
    final inv = state._draft.invoice!;
    final notes = inv.approvedNotes;

    Widget stat(String label, String value, {Key? key}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: TextStyle(
            fontSize: d.fieldLabel,
            fontWeight: FontWeight.w600,
            color: muted,
          ),
        ),
        Text(
          value,
          key: key,
          style: TextStyle(
            fontSize: d.number,
            fontWeight: FontWeight.w800,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
      ],
    );

    return Container(
      key: const Key('delivery_note_invoice_strip'),
      padding: EdgeInsets.all(d.cellPad + 4),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: .05),
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Wrap(
        spacing: 22,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                PhosphorIconsBold.fileText,
                size: 15,
                color: AppColors.primary,
              ),
              const SizedBox(width: 6),
              stat(tr('بيانات الفاتورة'), inv.invoiceNumber),
            ],
          ),
          stat(
            tr('إجمالي الفاتورة'),
            inv.total.toStringAsFixed(3),
            key: const Key('delivery_note_invoice_total'),
          ),
          if (inv.invoiceDate != null)
            stat(
              tr('تاريخ الفاتورة'),
              inv.invoiceDate.toString().substring(0, 10),
            ),
          if (state.widget.onViewInvoice != null)
            OutlinedButton.icon(
              key: const Key('delivery_note_view_invoice'),
              onPressed: () => state.widget.onViewInvoice!(inv.invoiceId),
              icon: const Icon(PhosphorIconsBold.arrowSquareOut, size: 14),
              label: Text(
                tr('عرض الفاتورة'),
                style: TextStyle(
                  fontSize: d.button,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (notes.isNotEmpty)
            Wrap(
              key: const Key('delivery_note_prior_notes'),
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  tr('أذون سابقة معتمدة:'),
                  style: TextStyle(
                    fontSize: d.fieldLabel,
                    fontWeight: FontWeight.w700,
                    color: muted,
                  ),
                ),
                for (final n in notes)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: .10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${n.noteNumber} · ${fmtDeliveryQty(n.total)}',
                      style: TextStyle(
                        fontSize: d.fieldLabel,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
