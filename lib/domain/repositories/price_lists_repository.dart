import '../models/price_list_admin.dart';

/// إدارةُ قوائم الأسعار. الكتابةُ على الرئيسي وحدَه؛ كلُّ رفضٍ أو انقطاعٍ يُرمى
/// [PriceListFailure].
abstract class IPriceListsRepository {
  Future<List<PriceListSummary>> lists();
  Future<List<PriceListLine>> items(int listId);

  /// وحداتُ الصنف غيرُ الأساسية.
  Future<List<PriceListUnit>> unitsOf(int productId);

  /// [id] فارغٌ = قائمةٌ جديدة. يعيد معرّفَ القائمة.
  Future<int> saveList(PriceListDraft draft, {int? id});
  Future<void> deleteList(int id);

  /// [id] فارغٌ = يُضبط سعرُ (الصنف، الوحدة، الحدّ الأدنى) في القائمة.
  Future<void> saveItem({
    required int listId,
    required int productId,
    required double price,
    int? productUnitId,
    double minQuantity = 1,
    int? id,
  });
  Future<void> deleteItem(int id);
}
