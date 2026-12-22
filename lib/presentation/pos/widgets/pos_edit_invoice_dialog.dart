import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../domain/printing/cash_tender_tag.dart';
import '../../../data/providers/providers.dart';
import '../providers/pos_notification_provider.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../pos_picpos/widgets/picpos_pos_text.dart';

/// Dialog for editing invoice payment details and notes
class PosEditInvoiceDialog extends ConsumerStatefulWidget {
  final SalesInvoiceData invoice;

  const PosEditInvoiceDialog({super.key, required this.invoice});

  /// Static helper to show the dialog
  static Future<void> show(
    BuildContext context, {
    required SalesInvoiceData invoice,
  }) async {
    return showDialog<void>(
      context: context,
      builder: (context) => PosEditInvoiceDialog(invoice: invoice),
    );
  }

  @override
  ConsumerState<PosEditInvoiceDialog> createState() =>
      _PosEditInvoiceDialogState();
}

class _PosEditInvoiceDialogState extends ConsumerState<PosEditInvoiceDialog> {
  late TextEditingController _reasonController;
  late TextEditingController _cashController;
  late TextEditingController _bankController;
  late String _selectedPaymentMethod;

  /// Labels match the checkout dialog's chips (`pos_payment_dialogs.dart`) so a
  /// method is never called two different things on two screens.
  ///
  /// ── 'card' and 'click' were missing, and that was a crash ─────────────
  /// `DropdownButtonFormField` asserts that its value is among its items. With
  /// only {cash, transfer, credit, multiple} here, opening this dialog on any
  /// invoice saved as `card`, `click` or `mixed` — i.e. every bank or split
  /// sale — threw. The POS writes exactly those values, so the pencil icon in
  /// the previous-invoices dialog was broken for a large share of real
  /// invoices on BOTH tills. Adding the two keys plus the normalisation in
  /// [initState] is a fix for both, not a PicPos feature.
  ///
  /// Verified against `SalesPaymentCalculator.getSafeType`, which already
  /// accepts every key offered here, so the DAO can post all of them.
  final Map<String, String> _paymentMethods = {
    'cash': tr('نقدي'),
    'card': tr('بطاقة (بنك)'),
    'transfer': tr('تحويل'),
    'click': tr('كليك'),
    'multiple': tr('متعدد'),
  };

  /// Historic spellings the POS and this dialog disagree on.
  ///
  /// The checkout dialog maps its 'multiple' chip to `'mixed'` before saving,
  /// while this dialog writes `'multiple'`. Both are understood downstream, so
  /// normalising the stored column is a separate migration-shaped task; here we
  /// only need the dropdown to be able to render what it was handed.
  static const _methodAliases = {
    'mixed': 'multiple',
    'bank': 'transfer',
  };

  @override
  void initState() {
    super.initState();
    // و-2: لا ملاحظات تُعدَّل على فاتورةٍ صادرة؛ الحقلُ سببُ التصحيح الإلزامي.
    _reasonController = TextEditingController();
    _cashController = TextEditingController(
      text: widget.invoice.cashPaid.toStringAsFixed(AppConstants.decimalPlaces),
    );
    _bankController = TextEditingController(
      text: widget.invoice.bankPaid.toStringAsFixed(AppConstants.decimalPlaces),
    );

    final stored = widget.invoice.paymentMethod;
    final normalized = _methodAliases[stored] ?? stored;
    if (_paymentMethods.containsKey(normalized)) {
      _selectedPaymentMethod = normalized;
    } else {
      // Truly unknown value (bad import, older build, hand-edited row): keep it
      // selectable and visible rather than asserting. Showing the raw string
      // also tells whoever reports the bug what the column actually holds.
      _paymentMethods[stored] = tr('غير معروف ({stored})', {'stored': stored});
      _selectedPaymentMethod = stored;
    }
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _cashController.dispose();
    _bankController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(
              PhosphorIconsBold.pencilSimple,
              color: PicPosText.readableOn(context, AppColors.warning),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                tr('تعديل فاتورة #{p0}', {'p0': widget.invoice.invoiceNumber}),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 450,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Invoice Info
                _buildInvoiceInfoCard(),
                const SizedBox(height: 16),

                // Payment Method
                DropdownButtonFormField<String>(
                  initialValue: _selectedPaymentMethod,
                  // `isExpanded` + ellipsis: the fallback label for an unknown
                  // stored method embeds the raw column value, whose length we
                  // do not control. Without this the selected-item row
                  // overflowed the 450 px dialog instead of truncating.
                  isExpanded: true,
                  decoration:  InputDecoration(
                    labelText: tr('طريقة الدفع'),
                    prefixIcon: const Icon(PhosphorIconsBold.wallet),
                  ),
                  items: _paymentMethods.entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: _handlePaymentMethodChange,
                ),

                // The split fields below only cover cash and bank. For 'click'
                // the DAO resolves the click safe from the method, so say so
                // rather than leaving the operator to wonder which field it is.
                if (_selectedPaymentMethod == 'click')
                   Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Icon(PhosphorIconsBold.info,
                            size: IconScale.compact,
                            color: PicPosText.readableOn(context, AppColors.info)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            tr('مبلغ كليك يُرحَّل بالكامل على صندوق كليك تلقائياً'),
                            style: TextStyle(
                                fontSize: FontScale.micro, color: context.picposMuted),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Multiple payment fields
                if (_selectedPaymentMethod == 'multiple') ...[
                  const SizedBox(height: 16),
                   Text(
                    tr('تقسيم المبالغ:'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _cashController,
                          keyboardType: TextInputType.number,
                          decoration:  InputDecoration(
                            labelText: tr('نقدي'),
                            prefixIcon: Icon(
                              PhosphorIconsBold.money,
                              color: PicPosText.readableOn(context, AppColors.success),
                            ),
                          ),
                          onChanged: (val) => _recalculateSplit(fromCash: true),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _bankController,
                          keyboardType: TextInputType.number,
                          decoration:  InputDecoration(
                            labelText: tr('بطاقة/تحويل'),
                            prefixIcon: Icon(
                              PhosphorIconsBold.creditCard,
                              color: PicPosText.readableOn(context, AppColors.info),
                            ),
                          ),
                          onChanged: (val) =>
                              _recalculateSplit(fromCash: false),
                        ),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 16),

                // سببُ التصحيح (إلزامي) — يُسجَّل في سجل الرقابة.
                TextField(
                  controller: _reasonController,
                  decoration:  InputDecoration(
                    labelText: tr('سبب التصحيح (إلزامي)'),
                    prefixIcon: const Icon(PhosphorIconsBold.notepad),
                    hintText: tr('اكتب سبب تصحيح طريقة الدفع...'),
                  ),
                  maxLines: 2,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child:  Text(tr('إلغاء')),
          ),
          ElevatedButton.icon(
            onPressed: _saveChanges,
            icon: const Icon(PhosphorIconsBold.check),
            label:  Text(tr('حفظ التغييرات')),
          ),
        ],
      ),
    );
  }

  /// الألوان الدلالية تُقرأ على خلفية بطاقة المعلومات (picposField).
  Color _ink(Color c) => PicPosText.readableOn(context, c, on: context.picposField);

  Widget _buildInvoiceInfoCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.picposField,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.picposHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
               Text(
                tr('الإجمالي:'),
                style: TextStyle(color: context.picposMuted),
              ),
              Text(
                '${widget.invoice.total.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolAr}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: _ink(AppColors.success),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
               Text(
                tr('المدفوع حالياً:'),
                style: TextStyle(color: context.picposMuted),
              ),
              Text(
                '${widget.invoice.paid.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolAr}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
               Text(
                tr('المتبقي:'),
                style: TextStyle(color: context.picposMuted),
              ),
              Text(
                '${(widget.invoice.total - widget.invoice.paid).toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolAr}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: _ink((widget.invoice.total - widget.invoice.paid) > 0
                      ? AppColors.error
                      : AppColors.success),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _handlePaymentMethodChange(String? value) {
    if (value == null) return;
    setState(() {
      _selectedPaymentMethod = value;
      final paid =
          widget.invoice.paid.toStringAsFixed(AppConstants.decimalPlaces);
      // Auto-fill amounts based on payment method
      if (value == 'cash' || value == 'credit') {
        _cashController.text = paid;
        _bankController.text = '0.00';
      } else if (value == 'transfer' || value == 'card') {
        // 'card' lands in the bank column exactly like 'transfer' — it was
        // absent from this branch only because it was absent from the dropdown.
        _cashController.text = '0.00';
        _bankController.text = paid;
      } else if (value == 'click') {
        // Deliberately leaves both fields at zero: the DAO derives the click
        // safe from the METHOD itself (`getDefaultSafeByType('click')`), and
        // these two fields only control cash and bank. Pre-filling one of them
        // would suggest the operator can steer the click amount from here.
        _cashController.text = '0.00';
        _bankController.text = '0.00';
      }
    });
  }

  void _recalculateSplit({required bool fromCash}) {
    final cash = double.tryParse(_cashController.text) ?? 0;
    final bank = double.tryParse(_bankController.text) ?? 0;

    if (fromCash) {
      final remaining = widget.invoice.paid - cash;
      _bankController.text = remaining.toStringAsFixed(AppConstants.decimalPlaces);
    } else {
      final remaining = widget.invoice.paid - bank;
      _cashController.text = remaining.toStringAsFixed(AppConstants.decimalPlaces);
    }
  }

  Future<void> _saveChanges() async {
    try {
      final cashAmount = double.tryParse(_cashController.text) ?? 0;
      final bankAmount = double.tryParse(_bankController.text) ?? 0;
      final salesRepo = ref.read(salesRepositoryProvider);

      // 'multiple' يُحفَظ كـ'mixed' (نفسُ ما يكتبه الدفع في نقطة البيع).
      final method =
          _selectedPaymentMethod == 'multiple' ? 'mixed' : _selectedPaymentMethod;
      final stored = widget.invoice.paymentMethod;
      final unchanged =
          _selectedPaymentMethod == (_methodAliases[stored] ?? stored) &&
          (cashAmount - widget.invoice.cashPaid).abs() < 0.005 &&
          (bankAmount - widget.invoice.bankPaid).abs() < 0.005;
      await salesRepo.updateSalesInvoicePayment(
        widget.invoice.id,
        method,
        // الملاحظات لا تُحرَّر على فاتورةٍ صادرة؛ وسمُ المستلَم/الباقي يسقط
        // حين يتغيّر الجانبُ المالي فلا يبقى باقٍ قديمٌ على وسيلةٍ جديدة.
        CashTenderTag.keepAfterEdit(
          CashTenderTag.strip(widget.invoice.notes) ?? '',
          CashTenderTag.parse(widget.invoice.notes),
          financialUnchanged: unchanged,
        ),
        newCashAmount: cashAmount,
        newBankAmount: bankAmount,
        reason: _reasonController.text,
      );

      if (mounted) {
        Navigator.pop(context);
        showPosToast(
          context,
          ref,
          tr('تم تحديث الفاتورة والمبالغ بنجاح'),
          type: PosNotificationType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showPosToast(
          context,
          ref,
          tr('خطأ تحديث الفاتورة: {e}', {'e': e}),
          type: PosNotificationType.error,
        );
      }
    }
  }
}
