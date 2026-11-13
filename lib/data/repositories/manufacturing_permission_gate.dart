import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../../domain/repositories/manufacturing_repository.dart';
import '../database/database.dart';
import 'manufacturing_repository_impl.dart';

/// مصدر الصلاحية: يعيد `true` إن كان المستخدم الحالي يملك [code]
/// (مع تجاوز مدير النظام الذي يطبّقه `userHasPermission`).
typedef MfgHasPermission = Future<bool> Function(String code);

/// مستودع التصنيع مع فرض `manufacturing_manage` على كل فعلٍ يغيّر المخزون أو
/// القيود أو القوائم — نفس الكود الذي تستعمله الشاشات القديمة و`POST
/// /api/manufacturing/action`. الفحص يجري **قبل** أي أثر جانبي.
///
/// القراءة (المشاهدة) تبقى على `manufacturing_view` ولا تمرّ من هنا.
///
/// `createBOM` غير محروس هنا عن قصد: نافذة «إضافة صنف» تنشئ قائمة مكوّنات
/// بصلاحية الأصناف، وتحريمُه هنا يكسر ذلك المسار؛ وزرّ القائمة في شاشة
/// التصنيع محروسٌ على مستوى الواجهة.
class PermissionGatedManufacturingRepository
    extends ManufacturingRepositoryImpl {
  PermissionGatedManufacturingRepository(super.db, this._has);

  final MfgHasPermission _has;

  Future<void> _require(String action) async {
    if (await _has(PermissionCodes.manufacturingManage)) return;
    throw PermissionDeniedException(
      PermissionCodes.manufacturingManage,
      tr('ليست لديك صلاحية {p0} (manufacturing_manage).', {'p0': action}),
    );
  }

  @override
  Future<int> createManufacturingOrder({
    required int bomId,
    required double orderedQty,
    required int warehouseId,
    required DateTime startDate,
    String? notes,
  }) async {
    await _require(tr('إنشاء أمر إنتاج'));
    return super.createManufacturingOrder(
      bomId: bomId,
      orderedQty: orderedQty,
      warehouseId: warehouseId,
      startDate: startDate,
      notes: notes,
    );
  }

  @override
  Future<void> updateManufacturingOrder({
    required int orderId,
    int? bomId,
    double? orderedQty,
    int? warehouseId,
    String? notes,
  }) async {
    await _require(tr('تعديل أمر إنتاج'));
    return super.updateManufacturingOrder(
      orderId: orderId,
      bomId: bomId,
      orderedQty: orderedQty,
      warehouseId: warehouseId,
      notes: notes,
    );
  }

  @override
  Future<void> startProduction(int orderId) async {
    await _require(tr('بدء الإنتاج وصرف الخامات'));
    return super.startProduction(orderId);
  }

  @override
  Future<void> completeProduction(int orderId,
      {double? actualProducedQty}) async {
    await _require(tr('إكمال أمر الإنتاج'));
    return super.completeProduction(orderId,
        actualProducedQty: actualProducedQty);
  }

  @override
  Future<void> cancelManufacturingOrder(int orderId) async {
    await _require(tr('إلغاء أمر الإنتاج'));
    return super.cancelManufacturingOrder(orderId);
  }

  @override
  Future<void> reverseManufacturingOrder(int orderId) async {
    await _require(tr('عكس أمر الإنتاج'));
    return super.reverseManufacturingOrder(orderId);
  }

  @override
  Future<void> addMfgOrderCost({
    required int orderId,
    required String costType,
    required String description,
    required double amount,
    int? expenseCategoryId,
    int? expenseId,
  }) async {
    await _require(tr('إضافة تكلفة إلى أمر إنتاج'));
    return super.addMfgOrderCost(
      orderId: orderId,
      costType: costType,
      description: description,
      amount: amount,
      expenseCategoryId: expenseCategoryId,
      expenseId: expenseId,
    );
  }

  @override
  Future<void> allocateMonthlyExpenses({required DateTime month}) async {
    await _require(tr('توزيع التكاليف الشهرية'));
    return super.allocateMonthlyExpenses(month: month);
  }

  @override
  Future<void> updateBOM({
    required int bomId,
    required int finishedProductId,
    required String bomCode,
    double expectedQuantity = 1,
    String? notes,
    required List<Map<String, dynamic>> components,
    bool? autoDepleteOnSale,
    String? depletionPolicy,
    bool? isActive,
    double? overheadPercent,
    double? profitPercent,
    String? profitBasis,
    double? pieceWeight,
    double? outputQuantityOverride,
    String? outputUnit,
  }) async {
    await _require(tr('تعديل قائمة المكوّنات'));
    return super.updateBOM(
      bomId: bomId,
      finishedProductId: finishedProductId,
      bomCode: bomCode,
      expectedQuantity: expectedQuantity,
      notes: notes,
      components: components,
      autoDepleteOnSale: autoDepleteOnSale,
      depletionPolicy: depletionPolicy,
      isActive: isActive,
      overheadPercent: overheadPercent,
      profitPercent: profitPercent,
      profitBasis: profitBasis,
      pieceWeight: pieceWeight,
      outputQuantityOverride: outputQuantityOverride,
      outputUnit: outputUnit,
    );
  }

  @override
  Future<void> deleteBOM(int bomId) async {
    await _require(tr('حذف قائمة المكوّنات'));
    return super.deleteBOM(bomId);
  }

  @override
  Future<int> createButcheryOrder({
    required int carcassProductId,
    required int warehouseId,
    required double carcassQuantity,
    required double carcassWeight,
    required double carcassTotalCost,
    required List<Map<String, dynamic>> outputs,
    int? templateId,
    String weightUnit = 'g',
    String? notes,
  }) async {
    await _require(tr('إنشاء أمر تشفية'));
    return super.createButcheryOrder(
      carcassProductId: carcassProductId,
      warehouseId: warehouseId,
      carcassQuantity: carcassQuantity,
      carcassWeight: carcassWeight,
      carcassTotalCost: carcassTotalCost,
      outputs: outputs,
      templateId: templateId,
      weightUnit: weightUnit,
      notes: notes,
    );
  }

  @override
  Future<Map<String, dynamic>> postButcheryOrder(int orderId) async {
    await _require(tr('ترحيل أمر التشفية'));
    return super.postButcheryOrder(orderId);
  }

  @override
  Future<void> reverseButcheryOrder(int orderId) async {
    await _require(tr('عكس أمر التشفية'));
    return super.reverseButcheryOrder(orderId);
  }
}

/// يبني المستودع المحروس. [ManufacturingRepository] هو نوع الإرجاع ليبقى
/// مستهلكو المزوّد على الواجهة لا على التنفيذ.
ManufacturingRepository buildGatedManufacturingRepository(
  AppDatabase db,
  MfgHasPermission has,
) =>
    PermissionGatedManufacturingRepository(db, has);
