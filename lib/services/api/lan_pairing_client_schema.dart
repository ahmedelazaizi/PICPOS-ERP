part of 'lan_pairing_service.dart';

/// مخطط 201 §7-ب (الشرط 3): تسجيل مخطط Drift الذي أعلنه الجهاز المقترن.
///
/// العمود الخام `lan_paired_devices.last_client_schema INTEGER` يُكتب من
/// ترويسة `X-Client-Schema` عند كل طلب موثَّق. الهواتف لا ترسل الترويسة (لا
/// تحمل مخطط Drift) فلا يُلمس عمودها: يبقى فارغاً وهي مستثناة من الشرط أصلاً.
extension LanPairingClientSchema on LanPairingService {
  /// يكتب [schema] للجهاز [deviceId] إن اختلف عن المسجَّل. لا يرمي أبداً:
  /// فشل الختم لا يجوز أن يُسقط مصادقة الطلب.
  ///
  /// يعيد `true` إن تغيّر الصف. بلا قاعدة (وضع الذاكرة) لا شيء يُكتب.
  Future<bool> recordClientSchema({
    required String deviceId,
    required int schema,
  }) async {
    final db = _db;
    final id = deviceId.trim();
    if (db == null || id.isEmpty) return false;
    try {
      final before = await db
          .customSelect(
            'SELECT last_client_schema AS s FROM lan_paired_devices '
            'WHERE device_id = ? LIMIT 1',
            variables: [Variable.withString(id)],
          )
          .getSingleOrNull();
      if (before == null) return false;
      final current = before.data['s'];
      if (current is int && current == schema) return false;
      await db.customStatement(
        'UPDATE lan_paired_devices SET last_client_schema = ? '
        'WHERE device_id = ?',
        [schema, id],
      );
      return true;
    } catch (error) {
      debugPrint('[LanPairing] recordClientSchema($id) failed: $error');
      return false;
    }
  }
}
