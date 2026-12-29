// إدارةُ قوائم الأسعار (تصميم 203، ب3): قواعدُ واحدةٌ لمسارات الرئيسي
// (`api_data_price_lists.dart`) وللمستودع المحلّي على الرئيسي والمستقلّ.
//
//  • سعرٌ واحدٌ لكلّ (قائمة، صنف، وحدة، حدّ كمية): تعديلُه لا يمسّ سعرَ وحدةٍ
//    أخرى ولا شريحةً أخرى، ويُبقي الصفَّ نفسَه.
//  • الحذفُ ناعم: السحبُ لا يحمل صفّاً محذوفاً فعلياً إلى الأجهزة.
//  • كلُّ تغيير سعرٍ أو قائمةٍ يُكتب في `field_audit_logs` في المعاملة نفسِها.
import 'package:drift/drift.dart';

import '../core/constants/app_constants.dart';
import '../core/i18n/tr.dart';
import '../core/utils/number_utils.dart';
import '../core/utils/uuid_v7.dart';
import '../data/database/database.dart';
import '../domain/models/price_list_admin.dart';

class PriceListAdminService {
  PriceListAdminService(this.db);
  final AppDatabase db;

  static PriceListFailure _refuse(int status, String code, String message) =>
      PriceListFailure(message, code: code, status: status);

  // ── القراءة ─────────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> lists() async {
    final rows = await (db.select(db.priceLists)
          ..where((l) => l.deletedAt.isNull())
          ..orderBy([(l) => OrderingTerm.asc(l.name)]))
        .get();
    final count = db.priceListItems.id.count();
    final counted = await (db.selectOnly(db.priceListItems)
          ..addColumns([db.priceListItems.priceListId, count])
          ..where(db.priceListItems.deletedAt.isNull())
          ..groupBy([db.priceListItems.priceListId]))
        .get();
    final counts = {
      for (final r in counted)
        r.read(db.priceListItems.priceListId)!: r.read(count)!,
    };
    return [
      for (final l in rows)
        {
          'id': l.id,
          'globalId': l.globalId,
          'name': l.name,
          'code': l.code,
          'channel': l.channel,
          'branchId': l.branchId,
          'priority': l.priority,
          'isActive': l.isActive,
          'startDate': l.startDate?.toIso8601String(),
          'endDate': l.endDate?.toIso8601String(),
          'itemCount': counts[l.id] ?? 0,
        },
    ];
  }

  Future<List<Map<String, dynamic>>> items(int listId) async {
    await _liveList(listId);
    final unit = db.productUnits;
    final rows = await (db.select(db.priceListItems).join([
      innerJoin(db.products,
          db.products.id.equalsExp(db.priceListItems.productId)),
      leftOuterJoin(unit, unit.id.equalsExp(db.priceListItems.productUnitId)),
    ])
          ..where(db.priceListItems.priceListId.equals(listId) &
              db.priceListItems.deletedAt.isNull())
          ..orderBy([
            OrderingTerm.asc(db.products.name),
            OrderingTerm.asc(db.products.id),
            OrderingTerm.asc(coalesce([unit.quantityInBase, const Constant(1)])),
            OrderingTerm.asc(db.priceListItems.minQuantity),
          ]))
        .get();
    return [
      for (final r in rows)
        _itemJson(r.readTable(db.priceListItems), r.readTable(db.products),
            r.readTableOrNull(unit)),
    ];
  }

  Map<String, dynamic> _itemJson(
          PriceListItemData i, Product p, ProductUnit? u) =>
      {
        'id': i.id,
        'globalId': i.globalId,
        'productId': i.productId,
        'productName': p.name,
        'productCode': p.code,
        'productUnitId': i.productUnitId,
        'unitName': u?.unitName,
        'price': i.price,
        'minQuantity': i.minQuantity,
        'maxDiscount': i.maxDiscount,
        'currentPrice': u?.salePrice ?? p.salePrice,
      };

  // ── القوائم ─────────────────────────────────────────────────────────────

  /// ينشئ قائمةً من [data]. إعادةُ الإرسال بالـ`globalId` نفسِه تعيد القائمةَ
  /// القائمة.
  Future<({int id, String globalId})> createList(
      int actorId, Map<String, dynamic> data) async {
    final sentGid = '${data['globalId'] ?? ''}'.trim();
    final gid = sentGid.isEmpty ? UuidV7.generate() : sentGid;
    final existing = await (db.select(db.priceLists)
          ..where((l) => l.globalId.equals(gid)))
        .getSingleOrNull();
    if (existing != null) return (id: existing.id, globalId: gid);

    final fields = await _listFields(data, current: null);
    final sentCode = '${data['code'] ?? ''}'.trim();
    final code = sentCode.isEmpty ? gid.substring(gid.length - 8) : sentCode;
    if (code.length > 20) {
      throw _refuse(422, 'invalid_code', tr('رمز القائمة لا يتجاوز 20 حرفاً'));
    }
    final isDefault = data['isDefault'] == true;
    final id = await db.transaction(() async {
      if (isDefault) {
        await (db.update(db.priceLists)..where((l) => l.isDefault.equals(true)))
            .write(const PriceListsCompanion(isDefault: Value(false)));
      }
      final id = await db.into(db.priceLists).insert(fields.copyWith(
            code: Value(code),
            globalId: Value(gid),
            isDefault: Value(isDefault),
            currencyId: Value((data['currencyId'] as num?)?.toInt()),
          ));
      await _audit(actorId, 'price_list', id, [
        _change('قائمة أسعار', 'created', null, fields.name.value),
      ]);
      return id;
    });
    return (id: id, globalId: gid);
  }

  /// يغيّر ما ورد مفتاحُه في [data] وحدَه؛ `null` صريحٌ يمحو القناةَ أو الفرعَ أو
  /// التاريخ.
  Future<void> updateList(
      int actorId, int id, Map<String, dynamic> data) async {
    final current = await _liveList(id);
    final fields = await _listFields(data, current: current);
    await db.transaction(() async {
      await (db.update(db.priceLists)..where((l) => l.id.equals(id)))
          .write(fields);
      final next = await _liveList(id);
      String? day(DateTime? d) => d?.toIso8601String().split('T').first;
      await _audit(actorId, 'price_list', id, [
        _change('الاسم', 'name', current.name, next.name),
        _change('القناة', 'channel', current.channel, next.channel),
        _change('الفرع', 'branch_id', current.branchId, next.branchId),
        _change('الأولوية', 'priority', current.priority, next.priority),
        _change('فعّالة', 'is_active', current.isActive, next.isActive),
        _change('من تاريخ', 'start_date', day(current.startDate),
            day(next.startDate)),
        _change('إلى تاريخ', 'end_date', day(current.endDate),
            day(next.endDate)),
      ]);
    });
  }

  Future<void> deleteList(int actorId, int id) async {
    final list = await _liveList(id);
    final now = Value(DateTime.now());
    await db.transaction(() async {
      await (db.update(db.priceListItems)
            ..where((i) => i.priceListId.equals(id) & i.deletedAt.isNull()))
          .write(PriceListItemsCompanion(deletedAt: now));
      await (db.update(db.priceLists)..where((l) => l.id.equals(id)))
          .write(PriceListsCompanion(deletedAt: now));
      await _audit(actorId, 'price_list', id, [
        _change('قائمة أسعار', 'deleted', list.name, null),
      ]);
    });
  }

  Future<PriceListsCompanion> _listFields(Map<String, dynamic> data,
      {required PriceListData? current}) async {
    final isNew = current == null;
    final name = '${data['name'] ?? ''}'.trim();
    if ((isNew || data.containsKey('name')) &&
        (name.isEmpty || name.length > 100)) {
      throw _refuse(422, 'name_required', tr('اسم القائمة مطلوب ولا يتجاوز 100 حرف'));
    }

    final channel = '${data['channel'] ?? ''}'.trim().toLowerCase();
    if (channel.length > 30) {
      throw _refuse(422, 'invalid_channel', tr('اسم القناة طويل'));
    }
    // سعرُ القناة يُباع به كما هو: لا تحويلَ عملةٍ في التسعير.
    final onChannel = data.containsKey('channel')
        ? channel.isNotEmpty
        : current?.channel != null;
    final currencyId =
        isNew ? (data['currencyId'] as num?)?.toInt() : current.currencyId;
    if (onChannel && currencyId != null) {
      final currency = await (db.select(db.currencies)
            ..where((c) => c.id.equals(currencyId)))
          .getSingleOrNull();
      if (currency == null || !currency.isDefault) {
        throw _refuse(422, 'invalid_currency',
            tr('قائمة القناة تكون بالعملة الأساسية'));
      }
    }

    final branchId = data['branchId'];
    if (branchId != null) {
      final branch =
          branchId is num ? await db.getBranchById(branchId.toInt()) : null;
      if (branch == null || branch.deletedAt != null) {
        throw _refuse(422, 'invalid_branch', tr('الفرع غير موجود'));
      }
    }

    DateTime? date(String key, DateTime? stored) {
      final sent = data[key];
      if (!data.containsKey(key)) return stored;
      if (sent == null || '$sent'.isEmpty) return null;
      return DateTime.tryParse('$sent') ??
          (throw _refuse(422, 'invalid_period', tr('تاريخ غير صالح')));
    }

    final start = date('startDate', current?.startDate);
    final end = date('endDate', current?.endDate);
    if (start != null && end != null && end.isBefore(start)) {
      throw _refuse(422, 'invalid_period',
          tr('تاريخ البداية يجب ألا يكون بعد تاريخ النهاية'));
    }

    Value<T> sent<T>(String key, T value) =>
        data.containsKey(key) ? Value(value) : const Value.absent();
    return PriceListsCompanion(
      name: sent('name', name),
      channel: sent('channel', channel.isEmpty ? null : channel),
      branchId: sent('branchId', (branchId as num?)?.toInt()),
      priority: sent('priority', (data['priority'] as num?)?.toInt() ?? 0),
      isActive: sent('isActive', data['isActive'] != false),
      startDate: Value(start),
      endDate: Value(end),
    );
  }

  // ── الأسعار ─────────────────────────────────────────────────────────────

  /// يضبط سعراً في القائمة: يعدّل الصفَّ الذي يحمل `id` أو `globalId`، وإلا
  /// سعرَ (الصنف، الوحدة، الحدّ الأدنى) القائم، وإلا يضيفه.
  Future<({int id, String? globalId})> saveItem(
      int actorId, Map<String, dynamic> data) async {
    int idOf(String key) => int.tryParse('${data[key]}') ?? 0;
    double numberOf(String key, double fallback) => data[key] == null
        ? fallback
        : double.tryParse('${data[key]}') ?? double.nan;

    final price = NumberUtils.roundCurrency(numberOf('price', double.nan));
    if (!(price.isFinite && price > 0)) {
      throw _refuse(422, 'invalid_price', tr('السعر يجب أن يكون أكبر من صفر'));
    }
    final minQuantity = numberOf('minQuantity', 1);
    if (!(minQuantity.isFinite && minQuantity > 0)) {
      throw _refuse(422, 'invalid_min_quantity',
          tr('الحد الأدنى للكمية يجب أن يكون أكبر من صفر'));
    }
    final listId = idOf('priceListId');
    final productId = idOf('productId');
    final unitId = await _soldUnit(productId, idOf('productUnitId'));
    final sentId = idOf('id');
    final sentGid = '${data['globalId'] ?? ''}'.trim();

    return db.transaction(() async {
      await _liveList(listId, lock: true);
      final siblings = await (db.select(db.priceListItems)
            ..where((i) =>
                i.priceListId.equals(listId) &
                i.productId.equals(productId) &
                i.deletedAt.isNull()))
          .get();
      final sameTier = siblings
          .where((i) =>
              i.productUnitId == unitId &&
              (i.minQuantity - minQuantity).abs() < 1e-9)
          .firstOrNull;
      final named = siblings
          .where((i) =>
              i.id == sentId || (sentGid.isNotEmpty && i.globalId == sentGid))
          .firstOrNull;
      if (sentId > 0 && named == null) {
        throw _refuse(404, 'price_not_found', tr('السعر غير موجود في القائمة'));
      }
      if (named != null && sameTier != null && sameTier.id != named.id) {
        throw _refuse(409, 'price_tier_exists',
            tr('لهذه الوحدة سعر بالحد الأدنى نفسه في القائمة'));
      }

      final current = named ?? sameTier;
      final values = PriceListItemsCompanion(
        productUnitId: Value(unitId),
        price: Value(price),
        minQuantity: Value(minQuantity),
        maxDiscount: data['maxDiscount'] == null
            ? const Value.absent()
            : Value(numberOf('maxDiscount', 0)),
      );
      if (current == null) {
        final gid = sentGid.isEmpty ? UuidV7.generate() : sentGid;
        final replayed = await (db.select(db.priceListItems)
              ..where((i) => i.globalId.equals(gid)))
            .getSingleOrNull();
        // إعادةُ إرسالٍ لسعرٍ حُذف بعدها: لا تُحييه.
        if (replayed != null) return (id: replayed.id, globalId: gid);
        final id = await db.into(db.priceListItems).insert(values.copyWith(
              priceListId: Value(listId),
              productId: Value(productId),
              globalId: Value(gid),
            ));
        await _auditPrice(actorId, id, null, price);
        return (id: id, globalId: gid);
      }
      await (db.update(db.priceListItems)..where((i) => i.id.equals(current.id)))
          .write(values);
      await _audit(actorId, 'price_list_item', current.id, [
        _change('السعر', 'price', _money(current.price), _money(price)),
        _change('الحد الأدنى للكمية', 'min_quantity', current.minQuantity,
            minQuantity),
        _change('الوحدة', 'product_unit_id', current.productUnitId, unitId),
      ]);
      return (id: current.id, globalId: current.globalId);
    });
  }

  Future<void> deleteItem(int actorId, int id) async {
    await db.transaction(() async {
      final item = await (db.select(db.priceListItems)
            ..where((i) => i.id.equals(id) & i.deletedAt.isNull()))
          .getSingleOrNull();
      if (item == null) {
        throw _refuse(404, 'price_not_found', tr('السعر غير موجود في القائمة'));
      }
      await (db.update(db.priceListItems)..where((i) => i.id.equals(id)))
          .write(PriceListItemsCompanion(deletedAt: Value(DateTime.now())));
      await _auditPrice(actorId, id, item.price, null);
    });
  }

  // ── مشترك ───────────────────────────────────────────────────────────────

  /// القائمةُ غيرُ المحذوفة. [lock] يسلسل كتابتَي سعرٍ متزامنتين على PostgreSQL:
  /// لا فهرسَ فريداً يمنع صفَّين لوحدةٍ واحدة.
  Future<PriceListData> _liveList(int id, {bool lock = false}) async {
    if (lock && db.isPostgres) {
      await db.customSelect('SELECT id FROM price_lists WHERE id = ? FOR UPDATE',
          variables: [Variable.withInt(id)]).get();
    }
    return await (db.select(db.priceLists)
              ..where((l) => l.id.equals(id) & l.deletedAt.isNull()))
            .getSingleOrNull() ??
        (throw _refuse(404, 'price_list_not_found', tr('قائمة الأسعار غير موجودة')));
  }

  /// وحدةُ البيع المسعَّرة، و`null` للأساسية.
  Future<int?> _soldUnit(int productId, int unitId) async {
    final product = await (db.select(db.products)
          ..where((p) => p.id.equals(productId) & p.deletedAt.isNull()))
        .getSingleOrNull();
    if (product == null) {
      throw _refuse(404, 'product_not_found', tr('الصنف غير موجود'));
    }
    if (unitId == 0) return null;
    final unit = await (db.select(db.productUnits)
          ..where((u) =>
              u.id.equals(unitId) &
              u.productId.equals(productId) &
              u.deletedAt.isNull()))
        .getSingleOrNull();
    if (unit == null) {
      throw _refuse(422, 'invalid_unit', tr('الوحدة ليست من وحدات هذا الصنف'));
    }
    return unit.isBaseUnit ? null : unit.id;
  }

  static String _money(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);

  static FieldChange? _change(
          String name, String key, Object? before, Object? after) =>
      before == after
          ? null
          : FieldChange(
              fieldName: name,
              fieldKey: key,
              oldValue: before?.toString(),
              newValue: after?.toString(),
            );

  Future<void> _auditPrice(
          int actorId, int itemId, double? before, double? after) =>
      _audit(actorId, 'price_list_item', itemId, [
        _change('السعر', 'price', before == null ? null : _money(before),
            after == null ? null : _money(after)),
      ]);

  Future<void> _audit(int actorId, String type, int id,
      List<FieldChange?> changes) async {
    final made = [for (final c in changes) ?c];
    if (made.isEmpty) return;
    final user = await db.getUserByIdRaw(actorId);
    await db.logBatchFieldChanges(
      entityType: type,
      entityId: id,
      changedBy: actorId,
      changedByName: user?.displayName ?? '#$actorId',
      transactionId: UuidV7.generate(),
      changes: made,
    );
  }
}
