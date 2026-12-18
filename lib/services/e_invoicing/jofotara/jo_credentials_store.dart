// مخزن بيانات الربط الأردني (Client ID + Secret + تسلسل مصدر الدخل) (د6).
//
// فوق [SecureStorageService]. الدليل v1.5 (ص8) يعدّ المعرّف والسر زوجاً سرياً،
// والقاعدة تُنسخ احتياطياً كاملة (VACUUM INTO)، فلا يبقى أيٌّ منهما فيها:
//   السر      ⇒ `e_invoice_secret_jofotara`     (المفتاح القائم)
//   المعرّف   ⇒ `e_invoice_client_id_jofotara`  (جديد)
//   التسلسل   ⇒ `e_invoice_income_seq_jofotara` (ليس سراً، لكنه ملازم للزوج)
// وفي `e_invoice_configs` يبقى النائب `'********'` في العمودين (بلا تغيير مخطط).
//
// الرفض: التخزين الآمن البديل على سطح المكتب [FileSecureStoragePlatform] ملف
// **نص عادي** (data_dir_plugins.dart)؛ لا يُحفظ فوقه إلا في البناء المعملي،
// وهو ما يعرّفه الكود نفسه: `PICPOS_DATA_DIR` معيَّن ([DataDir.isOverridden]).
library;

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';

import '../../../core/config/data_dir.dart';
import '../../../core/config/data_dir_plugins.dart';
import '../../secure_storage_service.dart';

/// منصة JoFotara في مفاتيح التخزين وجدول الإعداد.
const String kJoPlatform = 'jofotara';

/// النائب المكتوب في أعمدة القاعدة بدل القيمة الحقيقية.
const String kJoDbPlaceholder = '********';

const String kJoClientIdKey = 'e_invoice_client_id_$kJoPlatform';
const String kJoIncomeSeqKey = 'e_invoice_income_seq_$kJoPlatform';

/// رموز أخطاء المخزن.
abstract final class JoCredentialsErrors {
  /// التخزين الآمن ملف نص عادي خارج البناء المعملي.
  static const String plaintextStorage = 'jo_credentials_plaintext_storage';

  /// المعرّف أو السر فارغ أو نائب.
  static const String incomplete = 'jo_credentials_incomplete';
}

class JoCredentialsException implements Exception {
  const JoCredentialsException(this.code, this.messageAr);

  final String code;
  final String messageAr;

  @override
  String toString() => 'JoCredentialsException($code)';
}

/// بيانات الربط. لا تظهر قيمها في `toString` ولا في `toJson`/`jsonEncode`.
final class JoCredentials {
  const JoCredentials({
    required this.clientId,
    required String clientSecret,
    this.incomeSourceSeq = '',
  }) : _secret = clientSecret;

  final String clientId;
  final String _secret;

  /// تسلسل مصدر الدخل (ص7-8): ليس سراً.
  final String incomeSourceSeq;

  /// يُقرأ عند بناء ترويسات الإرسال فقط.
  String get clientSecret => _secret;

  @override
  String toString() => 'JoCredentials(***)';

  /// `jsonEncode` يستدعيها: لا سر ولا معرّف.
  Map<String, Object?> toJson() => const {'redacted': true};
}

abstract interface class JoCredentialsStore {
  Future<JoCredentials?> read();
  Future<void> save(JoCredentials c);
  Future<void> clear();
}

/// حالة التخزين: افتراضيها يقرأ المنصة المثبّتة فعلاً وبيئة المعمل.
class JoStorageProbe {
  const JoStorageProbe({bool Function()? isPlaintext, bool Function()? isLab})
      : _isPlaintext = isPlaintext,
        _isLab = isLab;

  final bool Function()? _isPlaintext;
  final bool Function()? _isLab;

  bool get plaintext => (_isPlaintext ?? _platformIsPlaintext)();
  bool get lab => (_isLab ?? _envIsLab)();

  static bool _platformIsPlaintext() =>
      FlutterSecureStoragePlatform.instance is FileSecureStoragePlatform;

  static bool _envIsLab() {
    try {
      return DataDir.isOverridden;
    } on StateError {
      return false; // مسار غير مطلق: ليس معملاً سليماً.
    }
  }
}

class SecureJoCredentialsStore implements JoCredentialsStore {
  SecureJoCredentialsStore(this._storage,
      {this.probe = const JoStorageProbe()});

  final SecureStorageService _storage;
  final JoStorageProbe probe;

  @override
  Future<JoCredentials?> read() async {
    final secret = await _storage.getEInvoiceSecret(kJoPlatform);
    final id = await _storage.read(kJoClientIdKey);
    if (_blank(secret) || _blank(id)) return null;
    return JoCredentials(
      clientId: id!,
      clientSecret: secret!,
      incomeSourceSeq: await _storage.read(kJoIncomeSeqKey) ?? '',
    );
  }

  @override
  Future<void> save(JoCredentials c) async {
    if (probe.plaintext && !probe.lab) {
      throw const JoCredentialsException(JoCredentialsErrors.plaintextStorage,
          'التخزين الآمن على هذا الجهاز ملف نصّي؛ لا تُحفظ بيانات الربط فوقه.');
    }
    if (_blank(c.clientId) || _blank(c.clientSecret)) {
      throw const JoCredentialsException(JoCredentialsErrors.incomplete,
          'معرّف العميل والسر مطلوبان.');
    }
    await _storage.setEInvoiceSecret(kJoPlatform, c.clientSecret);
    await _storage.write(kJoClientIdKey, c.clientId);
    await _storage.write(kJoIncomeSeqKey, c.incomeSourceSeq);
  }

  @override
  Future<void> clear() async {
    await _storage.delete('e_invoice_secret_$kJoPlatform');
    await _storage.delete(kJoClientIdKey);
    await _storage.delete(kJoIncomeSeqKey);
  }

  static bool _blank(String? v) =>
      v == null || v.trim().isEmpty || v == kJoDbPlaceholder;
}
