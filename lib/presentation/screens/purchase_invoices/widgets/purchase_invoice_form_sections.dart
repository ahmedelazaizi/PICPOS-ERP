part of 'purchase_invoice_form.dart';

extension _PurchaseInvoiceFormSectionsX on _PurchaseInvoiceFormState {
  Widget _buildSummaryRow(String label, double value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: context.picposMuted)),
          Text('${value.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}'),
        ],
      ),
    );
  }
}
