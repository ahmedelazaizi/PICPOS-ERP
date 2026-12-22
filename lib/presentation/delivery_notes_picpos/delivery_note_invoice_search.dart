// خانةُ «رقم الفاتورة» الإلزاميّة — **بحثٌ نصيٌّ** لا قائمةٌ منسدلة (ص7).
//
// بلا فاتورةٍ تُرسَم بإطارٍ أحمر ونجمة، وبعد الاختيار تُقفل وتُظهر رقمَها مع
// زرّ مسحٍ (يسأل المستدعي قبل فقد ما أُدخل). عرضٌ خالصٌ: البحثُ كلُّه عبر
// [DeliveryNotePort.searchInvoices].
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/repositories/delivery_note_port.dart';
import 'delivery_note_format.dart';

class DeliveryNoteInvoiceSearchField extends StatefulWidget {
  const DeliveryNoteInvoiceSearchField({
    super.key,
    required this.port,
    required this.selectedNumber,
    required this.height,
    required this.fontSize,
    required this.onSelected,
    this.onClear,
    this.focusNode,
  });

  final DeliveryNotePort port;

  /// رقمُ الفاتورة المختارة — `null` ⇒ لم تُختَر.
  final String? selectedNumber;
  final double height;
  final double fontSize;
  final ValueChanged<DeliveryInvoiceSummary> onSelected;
  /// `null` ⇒ الفاتورةُ مقفلةٌ نهائياً (إذنٌ صادر): لا زرَّ مسح.
  final VoidCallback? onClear;
  final FocusNode? focusNode;

  @override
  State<DeliveryNoteInvoiceSearchField> createState() =>
      _DeliveryNoteInvoiceSearchFieldState();
}

class _DeliveryNoteInvoiceSearchFieldState
    extends State<DeliveryNoteInvoiceSearchField> {
  final _controller = TextEditingController();
  late final FocusNode _focus = widget.focusNode ?? FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    if (widget.focusNode == null) _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selectedNumber;
    final muted = deliveryMuted(context);
    final style = TextStyle(
      fontSize: widget.fontSize,
      fontWeight: FontWeight.w800,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );

    if (selected != null) {
      return DeliveryFieldBox(
        key: const Key('delivery_note_invoice_locked'),
        height: widget.height,
        child: Row(
          children: [
            Icon(PhosphorIconsBold.lockSimple, size: 13, color: muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                selected,
                key: const Key('delivery_note_invoice_number'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            if (widget.onClear != null)
              InkWell(
                key: const Key('delivery_note_invoice_clear'),
                onTap: widget.onClear,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(PhosphorIconsBold.x, size: 13, color: muted),
                ),
              ),
          ],
        ),
      );
    }

    return RawAutocomplete<DeliveryInvoiceSummary>(
      textEditingController: _controller,
      focusNode: _focus,
      displayStringForOption: (o) => o.invoiceNumber,
      optionsBuilder: (v) => widget.port.searchInvoices(v.text.trim()),
      onSelected: (o) {
        _controller.clear();
        widget.onSelected(o);
      },
      fieldViewBuilder: (context, controller, focusNode, onSubmit) {
        return DeliveryFieldBox(
          key: const Key('delivery_note_invoice_box'),
          height: widget.height,
          invalid: true,
          child: Row(
            children: [
              Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.compact, color: muted),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('delivery_note_invoice_field'),
                  controller: controller,
                  focusNode: focusNode,
                  style: style,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.start,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText: tr('ابحث برقم الفاتورة أو العميل'),
                    hintStyle: TextStyle(
                      fontSize: widget.fontSize - 1,
                      fontWeight: FontWeight.w500,
                      color: muted,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        return Align(
          alignment: AlignmentDirectional.topStart,
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380, maxHeight: 260),
              child: ListView.builder(
                key: const Key('delivery_note_invoice_options'),
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (context, i) {
                  final o = options.elementAt(i);
                  return InkWell(
                    key: Key('delivery_note_invoice_option_${o.invoiceId}'),
                    onTap: () => onSelected(o),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Text(
                            o.invoiceNumber,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: widget.fontSize,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              o.partyName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: widget.fontSize - 1,
                                color: muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
