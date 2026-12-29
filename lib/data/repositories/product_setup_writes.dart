import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../../services/api/api_handler_base.dart';
import '../database/database.dart';

/// رفضُ كتابةٍ من تبويبات «الوجبة» و«الإتاحة والمحطات»، برسالةٍ تُعرض.
class ProductSetupFailure implements Exception {
  const ProductSetupFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// تعريفُ الوجبة والإتاحة والمحطّة يُكتب على الرئيسي أو المستقلّ وحدَهما، بصلاحية
/// `products_edit`: كلُّ الأجهزة تسحبه، ولا صندوقَ صادراً له.
mixin ProductSetupWrites {
  AppDatabase get db;
  int get actorId;

  /// `true` على الفرعي.
  bool get viaHost;

  Future<T> write<T>(Set<String> tables, Future<T> Function() run) async {
    if (viaHost) {
      throw ProductSetupFailure(
          tr('يُعدَّل هذا من الجهاز الرئيسي، ثم يصل الفروع بالمزامنة.'));
    }
    if (!await db.userHasPermission(actorId, PermissionCodes.productsEdit)) {
      throw ProductSetupFailure(tr('ليس لديك صلاحية تعديل الأصناف'));
    }
    try {
      return await ApiHandlerBase.withBroadcast(
          endpointLabel: 'local.productSetup', tables: tables, body: run);
    } on ComboException catch (e) {
      throw ProductSetupFailure(e.message);
    }
  }
}
