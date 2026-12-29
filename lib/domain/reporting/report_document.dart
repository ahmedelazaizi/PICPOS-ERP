/// مستندات تُعاين من التقارير، وآخر مستوى في مسار التفاصيل.
enum ReportDocumentKind {
  sale,
  purchase;

  /// نوع مستند مصدر البيانات، أو `null` حين لا معاينة لمستنداته.
  static ReportDocumentKind? ofDataset(String datasetId) => switch (datasetId) {
        'sales_documents' ||
        'sales_lines' ||
        'sales_payments' ||
        'material_consumption' =>
          sale,
        'purchase_documents' || 'purchase_lines' => purchase,
        _ => null,
      };
}

/// مستند للقراءة: رأسه وأصنافه وقيوده. المال وحدات صغرى.
class ReportDocument {
  const ReportDocument({
    required this.kind,
    required this.id,
    required this.number,
    required this.date,
    required this.isReturn,
    required this.currencyCode,
    required this.decimalPlaces,
    required this.beforeTax,
    required this.tax,
    required this.discount,
    required this.total,
    required this.paid,
    required this.lines,
    required this.entries,
    this.cost,
    this.party,
    this.branch,
    this.warehouse,
    this.user,
    this.paymentMethod,
  });

  final ReportDocumentKind kind;
  final int id;
  final String number;
  final DateTime date;
  final bool isReturn;
  final String currencyCode;
  final int decimalPlaces;
  final int beforeTax;
  final int tax;
  final int discount;
  final int total;
  final int paid;

  /// `null` لمن لا يرى التكلفة.
  final int? cost;
  final String? party;
  final String? branch;
  final String? warehouse;
  final String? user;
  final String? paymentMethod;
  final List<ReportDocumentLine> lines;

  /// `null` لمن لا يفتح المحاسبة؛ والفارغة = مستند بلا قيد.
  final List<ReportDocumentEntry>? entries;
}

class ReportDocumentLine {
  const ReportDocumentLine({
    required this.product,
    required this.quantity,
    required this.unitPrice,
    required this.discount,
    required this.tax,
    required this.total,
    this.code,
    this.unit,
  });

  final String product;
  final String? code;
  final double quantity;
  final String? unit;
  final int unitPrice;
  final int discount;
  final int tax;
  final int total;
}

class ReportDocumentEntry {
  const ReportDocumentEntry({
    required this.number,
    required this.date,
    required this.lines,
    this.description,
  });

  final String number;
  final DateTime date;
  final String? description;
  final List<ReportEntryLine> lines;
}

class ReportEntryLine {
  const ReportEntryLine({
    required this.accountCode,
    required this.account,
    required this.debit,
    required this.credit,
  });

  final String accountCode;
  final String account;
  final int debit;
  final int credit;
}

abstract interface class ReportDocumentSource {
  /// [reportId] التقرير الذي فُتح منه المستند: صلاحيته ونطاقه شرط للمعاينة.
  Future<ReportDocument> open(String reportId, int documentId);

  /// مستندات رقمها [number] مما يحق للمستخدم فتحه. الموجود المحجوب لا يعود، فلا
  /// يُعرف وجوده.
  Future<List<ReportDocumentMatch>> find(String number);
}

/// مستند وُجد برقمه، والتقرير الذي يُفتح منه.
class ReportDocumentMatch {
  const ReportDocumentMatch({
    required this.kind,
    required this.id,
    required this.reportId,
    required this.number,
    required this.date,
    required this.isReturn,
    this.party,
    this.branch,
  });

  final ReportDocumentKind kind;
  final int id;
  final String reportId;
  final String number;
  final DateTime date;
  final bool isReturn;
  final String? party;
  final String? branch;
}
