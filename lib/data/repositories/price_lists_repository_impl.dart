import 'package:drift/drift.dart';

import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../../domain/models/price_list_admin.dart';
import '../../domain/repositories/price_lists_repository.dart';
import '../../services/api/api_handler_base.dart';
import '../../services/price_list_admin_service.dart';
import '../../services/server_proxy.dart';
import '../../services/server_rejected_exception.dart';
import '../database/database.dart';

/// على الرئيسي والمستقلّ: تنفيذٌ محلّيٌّ بقواعد الخدمة نفسِها. على الفرعي:
/// الرئيسي مباشرةً، بلا كتابةٍ محلّيةٍ ولا صندوقٍ صادر.
class PriceListsRepositoryImpl implements IPriceListsRepository {
  PriceListsRepositoryImpl(
    this._db, {
    required this.actorId,
    required this.viaHost,
  }) : _service = PriceListAdminService(_db);

  final AppDatabase _db;
  final PriceListAdminService _service;
  final int actorId;

  /// `true` على الفرعي.
  final bool viaHost;

  Future<T> _local<T>(Future<T> Function() run) async {
    if (!await _db.userHasPermission(
        actorId, PermissionCodes.priceListsManage)) {
      throw PriceListFailure(tr('ليس لديك صلاحية إدارة قوائم الأسعار'),
          code: 'permission_denied', status: 403);
    }
    return run();
  }

  Future<T> _localWrite<T>(Set<String> tables, Future<T> Function() run) =>
      _local(() => ApiHandlerBase.withBroadcast(
          endpointLabel: 'local.priceLists', tables: tables, body: run));

  Future<T> _remote<T>(Future<T> Function(ServerProxy host) run) async {
    try {
      return await run(ServerProxy.instance);
    } catch (e) {
      final refusal = serverRejectionOf(e);
      if (refusal == null) {
        throw PriceListFailure(
            tr('تعذّر الاتصال بالخادم، تحقّق من الشبكة وأعد المحاولة'),
            code: 'network');
      }
      // رئيسيٌّ أقدمُ بلا هذه المسارات: 404 عامٌّ، ورموزُ الخدمة `…_not_found`.
      final known = refusal.code?.endsWith('_not_found') ?? false;
      if (refusal.statusCode == 404 && !known) {
        throw PriceListFailure(tr('تتطلب ترقية الخادم إلى 203'),
            code: 'host_too_old', status: 404);
      }
      throw PriceListFailure(refusal.message,
          code: refusal.code ?? 'refused', status: refusal.statusCode);
    }
  }

  List<T> _rows<T>(Object? rows, T Function(Map<String, dynamic>) read) => [
        for (final r in rows as List? ?? const [])
          read((r as Map).cast<String, dynamic>()),
      ];

  @override
  Future<List<PriceListSummary>> lists() async => _rows(
      viaHost
          ? await _remote(
              (h) async => (await h.getJson('/api/price-lists'))['lists'])
          : await _local(_service.lists),
      PriceListSummary.fromJson);

  @override
  Future<List<PriceListLine>> items(int listId) async => _rows(
      viaHost
          ? await _remote((h) async =>
              (await h.getJson('/api/price-lists/$listId/items'))['items'])
          : await _local(() => _service.items(listId)),
      PriceListLine.fromJson);

  @override
  Future<List<PriceListUnit>> unitsOf(int productId) async {
    final units = await (_db.select(_db.productUnits)
          ..where((u) =>
              u.productId.equals(productId) &
              u.deletedAt.isNull() &
              u.isBaseUnit.equals(false))
          ..orderBy([(u) => OrderingTerm.asc(u.quantityInBase)]))
        .get();
    return [
      for (final u in units)
        (id: u.id, name: u.unitName, salePrice: u.salePrice),
    ];
  }

  @override
  Future<int> saveList(PriceListDraft draft, {int? id}) async {
    // التاريخُ يومٌ لا لحظة: يُرسل بلا وقتٍ ولا منطقةٍ زمنية.
    String? day(DateTime? d) => d?.toIso8601String().split('T').first;
    final data = <String, dynamic>{
      'name': draft.name,
      'channel': draft.channel,
      'branchId': draft.branchId,
      'priority': draft.priority,
      'isActive': draft.isActive,
      'startDate': day(draft.startDate),
      'endDate': day(draft.endDate),
    };
    if (id != null) {
      viaHost
          ? await _remote((h) => h.put('/api/price-lists/$id', data))
          : await _localWrite(const {'price_lists'},
              () => _service.updateList(actorId, id, data));
      return id;
    }
    return viaHost
        ? await _remote((h) async =>
            ((await h.post('/api/price-lists', data))['id'] as num).toInt())
        : (await _localWrite(const {'price_lists'},
                () => _service.createList(actorId, data)))
            .id;
  }

  @override
  Future<void> deleteList(int id) => viaHost
      ? _remote((h) => h.delete('/api/price-lists/$id'))
      : _localWrite(const {'price_lists', 'price_list_items'},
          () => _service.deleteList(actorId, id));

  @override
  Future<void> saveItem({
    required int listId,
    required int productId,
    required double price,
    int? productUnitId,
    double minQuantity = 1,
    int? id,
  }) {
    final data = <String, dynamic>{
      'id': ?id,
      'priceListId': listId,
      'productId': productId,
      'productUnitId': productUnitId,
      'price': price,
      'minQuantity': minQuantity,
    };
    return viaHost
        ? _remote((h) => h.post('/api/price-list-items', data))
        : _localWrite(const {'price_list_items'},
            () => _service.saveItem(actorId, data));
  }

  @override
  Future<void> deleteItem(int id) => viaHost
      ? _remote((h) => h.delete('/api/price-list-items/$id'))
      : _localWrite(const {'price_list_items'},
          () => _service.deleteItem(actorId, id));
}
