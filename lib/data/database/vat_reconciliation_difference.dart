// م-ح-54: فرقُ فواتير↔أستاذ في تسوية الضريبة بالوحدات الصغرى — «يوجد فرق»
// لأيّ فرقٍ غير صفر بدقّة العملة (لا هامش 0.01). امتدادٌ في ملفٍّ مستقلٍّ كي لا
// يكبر `accounting_reports_dao.dart` (سقفُ file_size_ratchet)؛ تقرؤه الشاشةُ
// بدل مقارنتها الثابتة.
import '../../core/utils/financial_utils.dart';
import 'database.dart';

extension VatReconciliationDifference on VatReconciliationResult {
  double get outputDifference => invoiceOutputVat - glOutputVat;
  double get inputDifference => invoiceInputVat - glInputVat;
  bool get outputHasDifference =>
      FinancialUtils.hasMinorUnitDifference(outputDifference);
  bool get inputHasDifference =>
      FinancialUtils.hasMinorUnitDifference(inputDifference);
  bool get hasDifference => outputHasDifference || inputHasDifference;
}
