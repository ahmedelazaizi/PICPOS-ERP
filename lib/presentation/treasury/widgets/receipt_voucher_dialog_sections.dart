part of 'receipt_voucher_dialog.dart';

extension _ReceiptVoucherDialogSectionsX on _ReceiptVoucherDialogState {
  Widget _buildCalcRow(String label, String value,
      {Color? color, bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: FontScale.bodySmall,
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        Text(
          '$value ${AppConstants.currencySymbolEn}',
          style: TextStyle(
            fontSize: FontScale.bodySmall,
            color: color,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
