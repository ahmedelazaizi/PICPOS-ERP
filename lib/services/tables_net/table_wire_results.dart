// نتائجُ الأوامر واللقطةُ الحيّة. تُستورَد عبر `table_wire.dart`.
//
// كلُّ `gid` هنا غيرُ فارغ: الرئيسي يولّد الناقصَ قبل أن يعيد الصفّ.
import '../../domain/models/line_extras.dart';
import '../table_merge_discount.dart' show MergeDiscountPlan;

double _d(Object? v) => (v as num?)?.toDouble() ?? 0;
int _i(Object? v) => (v as num).toInt();
DateTime? _t(Object? v) => v == null ? null : DateTime.parse(v as String);
List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) parse) => [
      for (final e in (v as List? ?? const []))
        parse(Map<String, dynamic>.from(e as Map)),
    ];

class TableSectionView {
  const TableSectionView({
    required this.gid,
    required this.id,
    required this.name,
    this.sortOrder = 0,
  });
  final String gid;
  final int id;
  final String name;
  final int sortOrder;

  Map<String, dynamic> toJson() =>
      {'gid': gid, 'id': id, 'name': name, 'sortOrder': sortOrder};
  factory TableSectionView.fromJson(Map<String, dynamic> m) => TableSectionView(
        gid: m['gid'] as String,
        id: _i(m['id']),
        name: m['name'] as String,
        sortOrder: (m['sortOrder'] as num?)?.toInt() ?? 0,
      );
}

class TableView {
  const TableView({
    required this.gid,
    required this.id,
    this.sectionGid,
    required this.name,
    required this.capacity,
    required this.status,
    this.isActive = true,
  });
  final String gid;

  /// معرّفُ الرئيسي، للعرض والتشخيص. المطابقةُ المحلّيةُ بالـ[gid].
  final int id;
  final String? sectionGid;
  final String name;
  final int capacity;
  final String status;
  final bool isActive;

  Map<String, dynamic> toJson() => {
        'gid': gid,
        'id': id,
        'sectionGid': ?sectionGid,
        'name': name,
        'capacity': capacity,
        'status': status,
        'isActive': isActive,
      };
  factory TableView.fromJson(Map<String, dynamic> m) => TableView(
        gid: m['gid'] as String,
        id: _i(m['id']),
        sectionGid: m['sectionGid'] as String?,
        name: m['name'] as String,
        capacity: _i(m['capacity']),
        status: m['status'] as String,
        isActive: m['isActive'] as bool? ?? true,
      );
}

class TableItemView {
  const TableItemView({
    required this.gid,
    required this.id,
    required this.productId,
    this.productGid,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    required this.taxRate,
    required this.total,
    this.notes,
    this.extras = LineExtras.plain,
  });
  final String gid;
  final int id;
  final int productId;
  final String? productGid;
  final String productName;
  final double quantity;
  final double unitPrice;
  final double taxRate;
  final double total;
  final String? notes;
  final LineExtras extras;

  Map<String, dynamic> toJson() => {
        'gid': gid,
        'id': id,
        'productId': productId,
        'productGid': ?productGid,
        'productName': productName,
        'quantity': quantity,
        'unitPrice': unitPrice,
        'taxRate': taxRate,
        'total': total,
        'notes': ?notes,
        ...extras.toJson(),
      };
  factory TableItemView.fromJson(Map<String, dynamic> m) => TableItemView(
        gid: m['gid'] as String,
        id: _i(m['id']),
        productId: _i(m['productId']),
        productGid: m['productGid'] as String?,
        productName: m['productName'] as String,
        quantity: _d(m['quantity']),
        unitPrice: _d(m['unitPrice']),
        taxRate: _d(m['taxRate']),
        total: _d(m['total']),
        notes: m['notes'] as String?,
        extras: LineExtras.fromJson(m),
      );
}

enum TablePaymentStatus {
  /// ليس على الرئيسي (لم يصل الحجز، أو حُرِّر). ليس خطأً.
  notFound('not_found'),
  pending('pending'),
  settled('settled');

  const TablePaymentStatus(this.wire);
  final String wire;
}

class TablePaymentState {
  const TablePaymentState({
    required this.paymentGid,
    required this.status,
    this.orderGid,
    this.amount = 0,
    this.splitLabel,
    this.invoiceId,
    this.invoiceGlobalId,
    this.invoiceNumber,
    this.heldBy,
    this.heldAt,
    this.unlinkedInvoiceGid,
    this.unlinkedInvoiceNumber,
  });
  final String paymentGid;
  final TablePaymentStatus status;
  final String? orderGid;
  final double amount;
  final String? splitLabel;

  /// ثلاثتُها للدفعة المثبَّتة: يعرض بها الجهازُ الفاتورةَ ويطبعها.
  final int? invoiceId;
  final String? invoiceGlobalId;
  final String? invoiceNumber;

  /// للمعلّقة في ردّ الاستعلام (`GET /payments/<gid>`) وحدَه: من حجزها ومتى.
  final String? heldBy;
  final DateTime? heldAt;

  /// فاتورةٌ بمبلغها صدرت بعدها ولم تُربط: تُربط ولا تُحرَّر الدفعة.
  final String? unlinkedInvoiceGid;
  final String? unlinkedInvoiceNumber;

  Map<String, dynamic> toJson() => {
        'paymentGid': paymentGid,
        'status': status.wire,
        'orderGid': ?orderGid,
        'amount': amount,
        'splitLabel': ?splitLabel,
        'invoiceId': ?invoiceId,
        'invoiceGlobalId': ?invoiceGlobalId,
        'invoiceNumber': ?invoiceNumber,
        'heldBy': ?heldBy,
        'heldAt': ?heldAt?.toUtc().toIso8601String(),
        'unlinkedInvoiceGid': ?unlinkedInvoiceGid,
        'unlinkedInvoiceNumber': ?unlinkedInvoiceNumber,
      };
  factory TablePaymentState.fromJson(Map<String, dynamic> m) =>
      TablePaymentState(
        paymentGid: m['paymentGid'] as String,
        status: TablePaymentStatus.values
            .firstWhere((s) => s.wire == m['status']),
        orderGid: m['orderGid'] as String?,
        amount: _d(m['amount']),
        splitLabel: m['splitLabel'] as String?,
        invoiceId: (m['invoiceId'] as num?)?.toInt(),
        invoiceGlobalId: m['invoiceGlobalId'] as String?,
        invoiceNumber: m['invoiceNumber'] as String?,
        heldBy: m['heldBy'] as String?,
        heldAt: _t(m['heldAt']),
        unlinkedInvoiceGid: m['unlinkedInvoiceGid'] as String?,
        unlinkedInvoiceNumber: m['unlinkedInvoiceNumber'] as String?,
      );
}

/// صنفٌ وصل المطبخَ (نظيرُ `TableKitchenDispatch.sentQuantities`).
class KitchenSentQuantity {
  const KitchenSentQuantity(this.productId, this.quantity);
  final int productId;
  final double quantity;
  Map<String, dynamic> toJson() =>
      {'productId': productId, 'quantity': quantity};
  factory KitchenSentQuantity.fromJson(Map<String, dynamic> m) =>
      KitchenSentQuantity(_i(m['productId']), _d(m['quantity']));
}

/// طلبٌ بكاملِ بنوده ودفعاته. قوائمُه **حصرية**: ما غاب عنها من صفوف هذا الطلب
/// على الفرعي صفٌّ ميتٌ يُشذَّب.
class TableOrderView {
  const TableOrderView({
    required this.gid,
    required this.id,
    required this.tableGid,
    required this.status,
    required this.guestCount,
    this.waiterUserId,
    this.discountType,
    this.discountValue = 0,
    this.taxEnabled = false,
    this.taxRate = 0,
    this.paidAmount = 0,
    required this.subtotal,
    required this.discount,
    required this.tax,
    required this.total,
    this.notes,
    this.openedAt,
    this.items = const [],
    this.payments = const [],
    this.kitchenSent = const [],
  });
  final String gid;
  final int id;
  final String tableGid;
  final String status;
  final int guestCount;
  final int? waiterUserId;
  final String? discountType;
  final double discountValue;
  final bool taxEnabled;

  /// كسريّةٌ (0.16) كما في `table_orders.tax_rate`.
  final double taxRate;
  final double paidAmount;

  /// من `TableOrderTotals` على الرئيسي.
  final double subtotal;
  final double discount;
  final double tax;
  final double total;
  final String? notes;
  final DateTime? openedAt;
  final List<TableItemView> items;
  final List<TablePaymentState> payments;
  final List<KitchenSentQuantity> kitchenSent;

  Map<String, dynamic> toJson() => {
        'gid': gid,
        'id': id,
        'tableGid': tableGid,
        'status': status,
        'guestCount': guestCount,
        'waiterUserId': ?waiterUserId,
        'discountType': ?discountType,
        'discountValue': discountValue,
        'taxEnabled': taxEnabled,
        'taxRate': taxRate,
        'paidAmount': paidAmount,
        'subtotal': subtotal,
        'discount': discount,
        'tax': tax,
        'total': total,
        'notes': ?notes,
        'openedAt': ?openedAt?.toIso8601String(),
        'items': [for (final i in items) i.toJson()],
        'payments': [for (final p in payments) p.toJson()],
        'kitchenSent': [for (final k in kitchenSent) k.toJson()],
      };
  factory TableOrderView.fromJson(Map<String, dynamic> m) => TableOrderView(
        gid: m['gid'] as String,
        id: _i(m['id']),
        tableGid: m['tableGid'] as String,
        status: m['status'] as String,
        guestCount: _i(m['guestCount']),
        waiterUserId: (m['waiterUserId'] as num?)?.toInt(),
        discountType: m['discountType'] as String?,
        discountValue: _d(m['discountValue']),
        taxEnabled: m['taxEnabled'] as bool? ?? false,
        taxRate: _d(m['taxRate']),
        paidAmount: _d(m['paidAmount']),
        subtotal: _d(m['subtotal']),
        discount: _d(m['discount']),
        tax: _d(m['tax']),
        total: _d(m['total']),
        notes: m['notes'] as String?,
        openedAt: _t(m['openedAt']),
        items: _list(m['items'], TableItemView.fromJson),
        payments: _list(m['payments'], TablePaymentState.fromJson),
        kitchenSent: _list(m['kitchenSent'], KitchenSentQuantity.fromJson),
      );
}

/// `GET /live`: الأقسامُ والطاولاتُ والطلباتُ الحيّة، ومعها الطلباتُ المسمّاةُ في
/// الاستعلام ولو أُغلقت (`?orders=gid1,gid2`).
class TableLiveSnapshot {
  const TableLiveSnapshot({
    required this.serverTime,
    this.sections = const [],
    this.tables = const [],
    this.orders = const [],
  });
  final DateTime serverTime;
  final List<TableSectionView> sections;
  final List<TableView> tables;
  final List<TableOrderView> orders;

  Map<String, dynamic> toJson() => {
        'serverTime': serverTime.toIso8601String(),
        'sections': [for (final s in sections) s.toJson()],
        'tables': [for (final t in tables) t.toJson()],
        'orders': [for (final o in orders) o.toJson()],
      };
  factory TableLiveSnapshot.fromJson(Map<String, dynamic> m) =>
      TableLiveSnapshot(
        serverTime: DateTime.parse(m['serverTime'] as String),
        sections: _list(m['sections'], TableSectionView.fromJson),
        tables: _list(m['tables'], TableView.fromJson),
        orders: _list(m['orders'], TableOrderView.fromJson),
      );
}

Map<String, dynamic> _planToJson(MergeDiscountPlan p) => {
      'type': p.type,
      'value': p.value,
      'amount': p.amount,
      'sourceHadDiscount': p.sourceHadDiscount,
      'targetHadDiscount': p.targetHadDiscount,
      'subtotal': p.subtotal,
      'sourceType': p.sourceType,
      'sourceValue': p.sourceValue,
      'targetType': p.targetType,
      'targetValue': p.targetValue,
    };

MergeDiscountPlan _planFromJson(Map<String, dynamic> m) => MergeDiscountPlan(
      type: m['type'] as String?,
      value: _d(m['value']),
      amount: _d(m['amount']),
      sourceHadDiscount: m['sourceHadDiscount'] as bool,
      targetHadDiscount: m['targetHadDiscount'] as bool,
      subtotal: _d(m['subtotal']),
      sourceType: m['sourceType'] as String?,
      sourceValue: _d(m['sourceValue']),
      targetType: m['targetType'] as String?,
      targetValue: _d(m['targetValue']),
    );

/// نتيجةُ كلِّ أمرِ طاولةٍ: ما تغيّر من طاولاتٍ وطلبات (ومنها المغلقة).
class TableCommandResult {
  const TableCommandResult({
    this.tables = const [],
    this.orders = const [],
    this.orderGid,
    this.mergeDiscount,
  });
  final List<TableView> tables;
  final List<TableOrderView> orders;

  /// الطلبُ المقصود: المفتوحُ حديثاً، أو هدفُ النقل والدمج، أو المعدَّل.
  final String? orderGid;

  /// للدمج فقط.
  final MergeDiscountPlan? mergeDiscount;

  Map<String, dynamic> toJson() => {
        'tables': [for (final t in tables) t.toJson()],
        'orders': [for (final o in orders) o.toJson()],
        'orderGid': ?orderGid,
        if (mergeDiscount != null) 'mergeDiscount': _planToJson(mergeDiscount!),
      };
  factory TableCommandResult.fromJson(Map<String, dynamic> m) =>
      TableCommandResult(
        tables: _list(m['tables'], TableView.fromJson),
        orders: _list(m['orders'], TableOrderView.fromJson),
        orderGid: m['orderGid'] as String?,
        mergeDiscount: m['mergeDiscount'] == null
            ? null
            : _planFromJson(
                Map<String, dynamic>.from(m['mergeDiscount'] as Map)),
      );
}

/// نتيجةُ أمرِ دفع.
class TablePaymentResult {
  const TablePaymentResult({required this.payments, this.order});
  final List<TablePaymentState> payments;
  final TableOrderView? order;

  Map<String, dynamic> toJson() => {
        'payments': [for (final p in payments) p.toJson()],
        if (order != null) 'order': order!.toJson(),
      };
  factory TablePaymentResult.fromJson(Map<String, dynamic> m) =>
      TablePaymentResult(
        payments: _list(m['payments'], TablePaymentState.fromJson),
        order: m['order'] == null
            ? null
            : TableOrderView.fromJson(
                Map<String, dynamic>.from(m['order'] as Map)),
      );
}

/// تذكرةُ مطبخٍ ونتيجةُ طباعتها على الرئيسي.
class KitchenTicketResult {
  const KitchenTicketResult({
    required this.workOrderGid,
    required this.orderNumber,
    required this.station,
    this.isCancel = false,
    required this.printed,
    this.printError,
  });
  final String workOrderGid;
  final String orderNumber;
  final String station;
  final bool isCancel;

  /// `false` = لم تتأكّد الطباعة: تحذيرٌ وزرُّ «أعد الطباعة»، لا «تم».
  final bool printed;
  final String? printError;

  Map<String, dynamic> toJson() => {
        'workOrderGid': workOrderGid,
        'orderNumber': orderNumber,
        'station': station,
        'isCancel': isCancel,
        'printed': printed,
        'printError': ?printError,
      };
  factory KitchenTicketResult.fromJson(Map<String, dynamic> m) =>
      KitchenTicketResult(
        workOrderGid: m['workOrderGid'] as String,
        orderNumber: m['orderNumber'] as String,
        station: m['station'] as String,
        isCancel: m['isCancel'] as bool? ?? false,
        printed: m['printed'] as bool,
        printError: m['printError'] as String?,
      );
}

/// نتيجةُ أمرِ السلّة.
class TableCartResult {
  const TableCartResult({required this.order, this.tickets = const []});
  final TableOrderView order;

  /// فارغةٌ: لا جديدَ للمطبخ، أو لم يُطلَب الإرسال.
  final List<KitchenTicketResult> tickets;
  bool get allPrinted => tickets.every((t) => t.printed);

  Map<String, dynamic> toJson() => {
        'order': order.toJson(),
        'tickets': [for (final t in tickets) t.toJson()],
      };
  factory TableCartResult.fromJson(Map<String, dynamic> m) => TableCartResult(
        order: TableOrderView.fromJson(
            Map<String, dynamic>.from(m['order'] as Map)),
        tickets: _list(m['tickets'], KitchenTicketResult.fromJson),
      );
}

class WorkOrderState {
  const WorkOrderState({required this.workOrderGid, required this.status});
  final String workOrderGid;
  final String status;
  Map<String, dynamic> toJson() =>
      {'workOrderGid': workOrderGid, 'status': status};
  factory WorkOrderState.fromJson(Map<String, dynamic> m) => WorkOrderState(
        workOrderGid: m['workOrderGid'] as String,
        status: m['status'] as String,
      );
}
