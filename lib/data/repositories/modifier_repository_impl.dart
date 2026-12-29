import '../../core/permissions/permission_codes.dart';
import '../../core/i18n/tr.dart';
import 'ambient_permission_gate.dart';
import '../../domain/repositories/modifier_repository.dart';
import '../database/database.dart' as db;
import '../database/sync_interceptor.dart';

class ModifierRepositoryImpl implements IModifierRepository {
  final db.AppDatabase _db;

  ModifierRepositoryImpl(this._db);

  @override
  Future<List<db.ModifierGroupData>> getAllGroups() => _db.getAllModifierGroups();

  @override
  Future<void> ensureTables() => _db.ensureModifierTables();

  @override
  Future<void> createGroup({
    required String name,
    required String type,
    required int minSelect,
    required int maxSelect,
    required bool isRequired,
  }) async {
    await _db.requireAmbientPermission(PermissionCodes.modifiersManage, 'إدارة المعدِّلات');
    await _db.createModifierGroup(
      name: name,
      type: type,
      minSelect: minSelect,
      maxSelect: maxSelect,
      isRequired: isRequired,
    );
  }

  @override
  Future<void> deleteGroup(int id) async {
    await _db.requireAmbientPermission(PermissionCodes.modifiersManage, 'إدارة المعدِّلات');
    return _db.deleteModifierGroup(id);
  }

  @override
  Future<List<db.ModifierItemData>> getItems(int groupId) => _db.getModifierItems(groupId);

  @override
  Future<void> createItem({
    required int groupId,
    required String name,
    required double extraPrice,
    required bool isDefault,
  }) async {
    await _db.requireAmbientPermission(PermissionCodes.modifiersManage, 'إدارة المعدِّلات');
    await _db.createModifierItem(
      groupId: groupId,
      name: name,
      extraPrice: extraPrice,
      isDefault: isDefault,
    );
  }

  @override
  Future<void> deleteItem(int id) async {
    await _db.requireAmbientPermission(PermissionCodes.modifiersManage, 'إدارة المعدِّلات');
    return _db.deleteModifierItem(id);
  }

  @override
  Future<void> setItemStockLink(int itemId,
      {int? productId, double quantity = 0}) async {
    // الربطُ يغيّر المخزونَ والتكلفة: صلاحيةُ تعديل الأصناف (تصميم 203 §5).
    await _db.requireAmbientPermission(PermissionCodes.productsEdit, 'ربط الإضافة بمخزون');
    if (SyncInterceptor.isClientMode) {
      // تعديلٌ محلّيّ على الفرعي يمحوه السحبُ التالي ولا يصل الرئيسي.
      throw StateError(tr('يُضبط ربط الإضافة بالمخزون من الجهاز الرئيسي.'));
    }
    await _db.setModifierItemStockLink(itemId,
        linkedProductId: productId, stockQuantity: quantity);
  }

  @override
  Future<List<db.Product>> getAllProducts() => _db.getAllProducts();

  @override
  Future<List<db.Category>> getAllCategories() => _db.getAllCategories();

  @override
  Future<List<int>> getLinkedProductIdsForGroup(int groupId) => _db.getLinkedProductIdsForGroup(groupId);

  @override
  Future<void> linkModifierToProduct({required int productId, required int modifierGroupId}) =>
      _db.linkModifierToProduct(productId: productId, modifierGroupId: modifierGroupId);

  @override
  Future<void> unlinkModifierFromProduct({required int productId, required int modifierGroupId}) =>
      _db.unlinkModifierFromProduct(productId: productId, modifierGroupId: modifierGroupId);

  @override
  Future<List<db.ModifierGroupWithItems>> getProductModifiers(int productId) =>
      _db.getProductModifiers(productId);

  @override
  Future<db.ModifierGroupData?> getGroupByName(String name) async {
    final groups = await _db.getAllModifierGroups();
    for (final g in groups) {
      if (g.name == name) return g;
    }
    return null;
  }

  @override
  Future<int> getOrCreateGroupByName({
    required String name,
    required String type,
    int minSelect = 0,
    int maxSelect = 1,
    bool isRequired = false,
  }) async {
    final existing = await getGroupByName(name);
    if (existing != null) return existing.id;
    return _db.createModifierGroup(
      name: name,
      type: type,
      minSelect: minSelect,
      maxSelect: maxSelect,
      isRequired: isRequired,
    );
  }
}
