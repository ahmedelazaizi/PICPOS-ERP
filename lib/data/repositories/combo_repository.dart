import '../../domain/entities/cart_item_entity.dart';
import '../../domain/models/combo_menu.dart';
import '../../domain/models/combo_setup.dart';
import '../database/database.dart';
import 'combo_cart_lines.dart';
import 'product_setup_writes.dart';

export 'product_setup_writes.dart' show ProductSetupFailure;

/// الكومبو كما تراه الشاشات: قائمتُه للاختيار، وسطورُه في السلّة، وتعريفُه في
/// بطاقة الصنف.
class ComboRepository with ProductSetupWrites {
  const ComboRepository(this.db, {this.actorId = 0, this.viaHost = false});

  @override
  final AppDatabase db;
  @override
  final int actorId;
  @override
  final bool viaHost;

  static const _tables = {'combo_groups', 'combo_items'};

  /// `null` لصنفٍ ليس كومبو.
  Future<ComboMenu?> menuOf(int productId) => db.comboMenuOf(productId);

  /// [meal] بسعر الوجبة ← سطرُها ومكوّناتُها. يرمي [ComboException].
  Future<List<CartItemEntity>> cartLines(
          CartItemEntity meal, List<String> choices) =>
      db.comboCartLines(meal, choices, newChoice: true);

  Future<List<ComboSetupGroup>> setupOf(int productId) =>
      db.comboSetupOf(productId);

  Future<void> addGroup(int productId,
          {required String name,
          required int minSelect,
          required int maxSelect,
          int sortOrder = 0}) =>
      write(_tables, () => db.saveComboGroup(
          productId: productId,
          name: name.trim(),
          minSelect: minSelect,
          maxSelect: maxSelect,
          sortOrder: sortOrder));

  Future<void> updateGroup(int id,
          {required String name,
          required int minSelect,
          required int maxSelect}) =>
      write(_tables, () => db.updateComboGroup(id,
          name: name, minSelect: minSelect, maxSelect: maxSelect));

  Future<void> deleteGroup(int id) =>
      write(_tables, () => db.deleteComboGroup(id));

  Future<void> addItem(int groupId,
          {required int productId,
          double quantity = 1,
          double extraPrice = 0,
          int sortOrder = 0}) =>
      write(_tables, () => db.addComboItem(
          groupId: groupId,
          componentProductId: productId,
          quantity: quantity,
          extraPrice: extraPrice,
          sortOrder: sortOrder));

  Future<void> updateItem(int id,
          {double? quantity, double? extraPrice, bool? isDefault}) =>
      write(_tables, () => db.updateComboItem(id,
          quantity: quantity, extraPrice: extraPrice, isDefault: isDefault));

  Future<void> deleteItem(int id) =>
      write(_tables, () => db.deleteComboItem(id));
}
