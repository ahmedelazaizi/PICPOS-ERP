/// Phone side of the restaurant tables (`/api/m1/tables/**`): a waiter reads the
/// floor, opens, adds items and sends them to the kitchen. No collection.
///
/// Online only: nothing is queued or stored. Every write is an [M1TableCommand]
/// that owns its idempotency key, so sending the SAME object again after a lost
/// reply returns the first result instead of repeating it.
library;

import 'api_error.dart';
import 'contracts.dart';
import 'headers.dart';
import 'm1_pos_client.dart';
import 'transport.dart';

class M1TableSection {
  M1TableSection.fromJson(Map<String, Object?> m)
    : gid = '${m['gid']}',
      name = '${m['name']}',
      sortOrder = (m['sortOrder'] as num?)?.toInt() ?? 0;
  final String gid, name;
  final int sortOrder;
}

class M1Table {
  M1Table.fromJson(Map<String, Object?> m)
    : gid = '${m['gid']}',
      sectionGid = m['sectionGid'] as String?,
      name = '${m['name']}',
      capacity = (m['capacity'] as num?)?.toInt() ?? 0,
      status = '${m['status']}',
      isActive = m['isActive'] != false;
  final String gid, name, status;
  final String? sectionGid;
  final int capacity;
  final bool isActive;
}

class M1TableItem {
  M1TableItem.fromJson(Map<String, Object?> m)
    : gid = '${m['gid']}',
      productId = (m['productId'] as num).toInt(),
      productGid = m['productGid'] as String?,
      productName = '${m['productName']}',
      quantity = _d(m['quantity']),
      unitPrice = _d(m['unitPrice']),
      total = _d(m['total']),
      notes = m['notes'] as String?,
      unitName = m['unitName'] as String?,
      quantityInBase = (m['quantityInBase'] as num?)?.toDouble() ?? 1,
      config = m['config'] as String?;
  final String gid, productName;
  final int productId;
  final String? productGid, notes;
  final double quantity, unitPrice, total;

  /// The selling unit and the pieces in one of it (1 for a piece or an older
  /// main).
  final String? unitName;
  final double quantityInBase;

  /// The additions of the line as the main stored them. Sent back untouched.
  final String? config;

  /// The product, named by its unit when it is not a piece.
  String get title => quantityInBase == 1 || (unitName ?? '').isEmpty
      ? productName
      : '$productName ($unitName)';
}

class M1TableOrder {
  M1TableOrder.fromJson(Map<String, Object?> m)
    : gid = '${m['gid']}',
      tableGid = '${m['tableGid']}',
      status = '${m['status']}',
      guestCount = (m['guestCount'] as num?)?.toInt() ?? 0,
      subtotal = _d(m['subtotal']),
      discount = _d(m['discount']),
      tax = _d(m['tax']),
      total = _d(m['total']),
      paidAmount = _d(m['paidAmount']),
      items = _list(m['items'], M1TableItem.fromJson),
      kitchenSent = {
        for (final row in m['kitchenSent'] as List? ?? const [])
          ((row as Map)['productId'] as num).toInt(): _d(row['quantity']),
      };
  final String gid, tableGid, status;
  final int guestCount;
  final double subtotal, discount, tax, total, paidAmount;
  final List<M1TableItem> items;

  /// `productId` to the quantity that reached the kitchen.
  final Map<int, double> kitchenSent;

  /// The `base` of a cart command: what the order held when it was read.
  Map<int, double> get quantities {
    final out = <int, double>{};
    for (final item in items) {
      out[item.productId] = (out[item.productId] ?? 0) + item.quantity;
    }
    return out;
  }
}

class M1TablesSnapshot {
  M1TablesSnapshot.fromJson(Map<String, Object?> m)
    : serverTime = DateTime.parse(m['serverTime'] as String),
      sections = _list(m['sections'], M1TableSection.fromJson),
      tables = _list(m['tables'], M1Table.fromJson),
      orders = _list(m['orders'], M1TableOrder.fromJson);
  final DateTime serverTime;
  final List<M1TableSection> sections;
  final List<M1Table> tables;
  final List<M1TableOrder> orders;
}

/// What an order command changed on the main.
class M1TablesResult {
  M1TablesResult.fromJson(Map<String, Object?> m)
    : tables = _list(m['tables'], M1Table.fromJson),
      orders = _list(m['orders'], M1TableOrder.fromJson),
      orderGid = m['orderGid'] as String?;
  final List<M1Table> tables;
  final List<M1TableOrder> orders;
  final String? orderGid;
}

class M1KitchenTicket {
  M1KitchenTicket.fromJson(Map<String, Object?> m)
    : workOrderGid = '${m['workOrderGid']}',
      orderNumber = '${m['orderNumber']}',
      station = '${m['station']}',
      isCancel = m['isCancel'] == true,
      printed = m['printed'] == true,
      printError = m['printError'] as String?;
  final String workOrderGid, orderNumber, station;
  final bool isCancel;

  /// `false`: show a warning and offer a reprint, never "done".
  final bool printed;
  final String? printError;
}

class M1TableCartResult {
  M1TableCartResult.fromJson(Map<String, Object?> m)
    : order = M1TableOrder.fromJson(
        (m['order'] as Map).cast<String, Object?>(),
      ),
      tickets = _list(m['tickets'], M1KitchenTicket.fromJson);
  final M1TableOrder order;
  final List<M1KitchenTicket> tickets;
  bool get allPrinted => tickets.every((t) => t.printed);
}

/// One line of the wanted order. A new one carries no price: the main prices
/// it. One already on the order ([M1TableCartLine.of]) names the price it was
/// ordered at, and the main keeps that line as it is.
class M1TableCartLine {
  const M1TableCartLine({
    required this.productId,
    this.productGid,
    required this.productName,
    required this.quantity,
    this.note,
    this.unitPrice = 0,
    this.unitName,
    this.quantityInBase = 1,
    this.config,
  });

  M1TableCartLine.of(M1TableItem item)
    : this(
        productId: item.productId,
        productGid: item.productGid,
        productName: item.productName,
        quantity: item.quantity,
        note: item.notes,
        unitPrice: item.unitPrice,
        unitName: item.unitName,
        quantityInBase: item.quantityInBase,
        config: item.config,
      );

  final int productId;
  final String? productGid, note, unitName, config;
  final String productName;
  final double quantity, unitPrice, quantityInBase;

  Map<String, Object?> toJson() => {
    'productId': productId,
    'productGid': ?productGid,
    'productName': productName,
    'quantity': quantity,
    // Required by the wire format; it only identifies a line already ordered.
    'unitPrice': unitPrice,
    'note': ?note,
    'unitName': ?unitName,
    if (quantityInBase != 1) 'quantityInBase': quantityInBase,
    'config': ?config,
  };
}

/// One user action on the main. Keep the object until it is answered.
class M1TableCommand<T> {
  M1TableCommand._(this.path, this.body, this._parse)
    : idempotencyKey = newM1IdempotencyKey();

  final String idempotencyKey, path;
  final Map<String, Object?> body;
  final T Function(Map<String, Object?>) _parse;
}

abstract final class M1TableCommands {
  static M1TableCommand<M1TablesResult> open(
    String tableGid, {
    required int guestCount,
    bool onPaidTable = false,
  }) => _order(
    onPaidTable
        ? M1TableRoutes.openOnPaid(tableGid)
        : M1TableRoutes.open(tableGid),
    {'guestCount': guestCount},
  );

  /// [lines] is the WHOLE wanted order and [base] the quantities it was built
  /// on ([M1TableOrder.quantities]; empty for a new order). [baseLines] are the
  /// lines it was built on: with them the main matches line by line, so a carton
  /// or a configured dish is never taken for a plain one.
  static M1TableCommand<M1TableCartResult> cart(
    String orderGid, {
    required Map<int, double> base,
    required List<M1TableCartLine> lines,
    List<M1TableCartLine>? baseLines,
    bool sendToKitchen = true,
    String? orderNote,
  }) => M1TableCommand._(M1TableRoutes.cart(orderGid), {
    'base': [
      for (final e in base.entries) {'productId': e.key, 'quantity': e.value},
    ],
    'lines': [for (final line in lines) line.toJson()],
    if (baseLines != null)
      'baseLines': [for (final line in baseLines) line.toJson()],
    'sendToKitchen': sendToKitchen,
    'orderNote': ?orderNote,
  }, M1TableCartResult.fromJson);

  static M1TableCommand<M1TablesResult> discardEmptyOrder(String orderGid) =>
      _order(M1TableRoutes.discard(orderGid), const {});

  static M1TableCommand<M1TablesResult> itemNotes(
    String orderGid,
    String itemGid,
    String? notes,
  ) => _order(M1TableRoutes.itemNotes(orderGid, itemGid), {'notes': notes});

  static M1TableCommand<M1TablesResult> requestBill(String orderGid) =>
      _order(M1TableRoutes.billRequest(orderGid), const {});

  static M1TableCommand<M1KitchenTicket> reprint(String workOrderGid) =>
      M1TableCommand._(
        M1TableRoutes.reprint(workOrderGid),
        const {},
        M1KitchenTicket.fromJson,
      );

  static M1TableCommand<M1TablesResult> _order(
    String path,
    Map<String, Object?> body,
  ) => M1TableCommand._(path, body, M1TablesResult.fromJson);
}

/// Every failure is an [M1PosApiError]; `code` is the wire code
/// (`table_order_changed`, `table_busy`, ...). `retryable` means the outcome is
/// unknown: send the same command again.
class M1TablesClient {
  M1TablesClient({
    required this.transport,
    required this.headers,
    required this.credentials,
  });
  final ApiTransport transport;
  final ApiHeaderBuilder headers;
  final ApiCredentials credentials;

  /// Whether the paired desktop serves tables; an older one hides the tab.
  Future<bool> hostSupportsTables() async {
    final json = await _call('GET', '/api/health');
    return (json['hostFeatures'] as List? ?? const []).contains(
      M1TableRoutes.hostFeature,
    );
  }

  Future<M1TablesSnapshot> live() async =>
      M1TablesSnapshot.fromJson(await _call('GET', M1TableRoutes.live));

  Future<T> send<T>(M1TableCommand<T> command) async => command._parse(
    await _call(
      'POST',
      command.path,
      body: command.body,
      idempotencyKey: command.idempotencyKey,
    ),
  );

  Future<Map<String, Object?>> _call(
    String method,
    String path, {
    Object? body,
    String? idempotencyKey,
  }) async {
    try {
      final response = await transport.send(
        ApiRequest(
          method,
          path,
          body: body,
          headers: {
            ...headers.build(credentials),
            'x-idempotency-key': ?idempotencyKey,
          },
        ),
      );
      final json = response.json;
      if (json is! Map) {
        throw const FormatException('M1 tables response is not an object');
      }
      return json.cast<String, Object?>();
    } on ApiError catch (e) {
      throw M1PosApiError(e);
    }
  }
}

double _d(Object? value) => (value as num?)?.toDouble() ?? 0;

List<T> _list<T>(Object? value, T Function(Map<String, Object?>) parse) => [
  for (final row in value as List? ?? const [])
    parse((row as Map).cast<String, Object?>()),
];
