part of 'sales_by_classification_report.dart';

extension _SalesByClassificationReportSectionsX on _SalesByClassificationReportState {
  Widget _buildMiniStat(String label, double value, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted),
          ),
          const SizedBox(height: 2),
          Text(
            '${value.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}',
            style: TextStyle(
              fontSize: FontScale.bodySmall,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
