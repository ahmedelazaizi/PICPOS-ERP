// وضع العميل: كتابات المستودعات والمواقع تمرّ على الخادم (المعترض) أولاً، والمحلّي
// احتياطٌ عند التأجيل دون اتصال أو عند غياب المعرّف العالمي.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart' show Warehouse, WarehouseLocationNode;
import 'package:picpos_erp/data/repositories/client_warehouse_locations_repository.dart';
import 'package:picpos_erp/domain/repositories/warehouse_locations_repository.dart';

class _Local implements WarehouseLocationsRepository {
  final locs = <LocationDraft>[];
  final whs = <WarehouseDraft>[];
  final active = <(int, bool)>[];

  @override
  Future<int> saveLocation(LocationDraft d) async {
    locs.add(d);
    return 99;
  }

  @override
  Future<int> saveWarehouse(WarehouseDraft d) async {
    whs.add(d);
    return 98;
  }

  @override
  Future<void> setLocationActive(int id, bool a) async => active.add((id, a));

  @override
  Future<void> setWarehouseActive(int id, bool a) async => active.add((id, a));

  @override
  Future<Warehouse?> warehouse(int id) async => Warehouse(
        id: id, name: 'w', type: 'general', isDefault: false, isActive: true,
        isSystemDefault: false, rowVersion: 0);

  @override
  Future<List<Warehouse>> warehouses() async => const [];
  @override
  Future<List<WarehouseLocationNode>> locationTree(int w, {bool activeOnly = false}) async => const [];
  @override
  Future<Map<int, double>> locationQuantities(int w) async => const {};
  @override
  Future<WarehouseSummary> summary(int w) async => throw UnimplementedError();
}

class _Remote implements WarehouseLocationsRemote {
  int? createId = 500;
  bool handled = true;
  final calls = <String>[];
  Map<String, dynamic>? lastFields;
  String? lastGid;

  @override
  Future<int?> createLocation(LocationDraft d, String gid) async {
    calls.add('createLocation:${d.code}');
    lastGid = gid;
    return createId;
  }

  @override
  Future<bool> editLocation(int id, Map<String, dynamic> f) async {
    calls.add('editLocation:$id');
    lastFields = f;
    return handled;
  }

  @override
  Future<bool> deactivateLocation(int id) async {
    calls.add('deactivate:$id');
    return handled;
  }

  @override
  Future<int?> createWarehouse(WarehouseDraft d, String gid) async {
    calls.add('createWarehouse:${d.name}');
    lastGid = gid;
    return createId;
  }

  @override
  Future<bool> updateWarehouse(int id, Map<String, dynamic> f) async {
    calls.add('updateWarehouse:$id');
    lastFields = f;
    return handled;
  }
}

void main() {
  late _Local local;
  late _Remote remote;
  late ClientWarehouseLocationsRepository repo;
  setUp(() {
    local = _Local();
    remote = _Remote();
    repo = ClientWarehouseLocationsRepository(local, remote);
  });

  test('إضافة موقع: الخادم أولاً ولا كتابة محلية', () async {
    final id = await repo.saveLocation(
        const LocationDraft(warehouseId: 1, code: 'A-1'));
    expect(id, 500);
    expect(remote.calls, ['createLocation:A-1']);
    expect(local.locs, isEmpty);
  });

  test('إضافة موقع دون اتصال: كتابة محلية بنفس المعرّف العالمي', () async {
    remote.createId = null;
    await repo.saveLocation(const LocationDraft(warehouseId: 1, code: 'A-1'));
    expect(local.locs.single.globalId, remote.lastGid);
    expect(remote.lastGid, isNotEmpty);
  });

  test('تعديل موقع وتعطيله وتفعيله عبر المعترض', () async {
    await repo.saveLocation(const LocationDraft(
        id: 7, warehouseId: 1, code: ' B ', name: 'رف'));
    expect(remote.lastFields!['code'], 'B');
    await repo.setLocationActive(7, false);
    await repo.setLocationActive(7, true);
    expect(remote.calls, ['editLocation:7', 'deactivate:7', 'editLocation:7']);
    expect(remote.lastFields, {'isActive': true});
    expect(local.locs, isEmpty);
    expect(local.active, isEmpty);
  });

  test('تعديل غير قابل للتوجيه (لا معرّف عالمي) يسقط للمحلّي', () async {
    remote.handled = false;
    await repo.saveLocation(const LocationDraft(id: 7, warehouseId: 1, code: 'B'));
    expect(local.locs.single.id, 7);
  });

  test('مستودع جديد: الحقول الجديدة تُرسل للخادم', () async {
    await repo.saveWarehouse(const WarehouseDraft(
        name: ' رئيسي ', code: 'WH-1', address: 'عمّان', notes: 'ن',
        type: 'retail', costCenterId: 4));
    expect(remote.calls, ['createWarehouse: رئيسي ']);
    expect(local.whs, isEmpty);
  });

  test('تعديل مستودع يرسل code/address/notes/type/costCenterId', () async {
    await repo.saveWarehouse(const WarehouseDraft(
        id: 3, name: 'م', code: 'C', address: 'ع', notes: 'ن',
        type: 'retail', costCenterId: 4));
    expect(remote.lastFields, {
      'name': 'م', 'type': 'retail', 'code': 'C', 'address': 'ع',
      'notes': 'ن', 'costCenterId': 4,
    });
    await repo.setWarehouseActive(3, false);
    expect(remote.lastFields, {'isActive': false});
    expect(local.whs, isEmpty);
  });
}
