import 'package:drift/drift.dart' show OrderingTerm;

import '../../core/config/country_profile.dart';
import '../../core/config/einvoice_gate.dart';
import '../../data/database/database.dart';
import 'einvoice_gate_reader.dart';

/// رفضُ تفعيلٍ/إيقاف. [code] ثابتٌ للاختبار والواجهة، [message] للمستخدم.
class EInvoiceSwitchDenied implements Exception {
  const EInvoiceSwitchDenied(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => 'EInvoiceSwitchDenied($code): $message';
}

/// آخرُ تفعيلٍ/إيقافٍ مدوَّن في `activity_logs` (للعرض في شاشة الإعداد).
class EInvoiceChangeLog {
  const EInvoiceChangeLog({
    required this.action,
    required this.userName,
    required this.at,
    required this.description,
  });

  /// `einvoice_master_on` أو `einvoice_master_off`.
  final String action;
  final String userName;
  final DateTime at;
  final String description;
}

/// ما تعرضه شاشةُ تفعيل الفوترة لمدير النظام في قراءةٍ واحدة.
class EInvoiceAdminSnapshot {
  const EInvoiceAdminSnapshot({
    required this.gate,
    required this.approvalRef,
    required this.lastChange,
  });

  final EInvoiceGate gate;

  /// مرجعُ موافقة إدارة العميل في آخر تفعيل/إيقاف.
  final String? approvalRef;
  final EInvoiceChangeLog? lastChange;
}

/// تفعيلُ/إيقافُ المفتاح الرئيسيّ `einvoice_master` — **الطريقُ الوحيد المشروع**
/// لكتابته.
///
/// قرارُ المحاسب الثاني (ف-10 وف-5 وف-9):
///   * التفعيلُ والإيقافُ **لمدير النظام فقط** (لا كودَ صلاحيةٍ جديد في هذه
///     الدفعة؛ الكودُ المطلوب مستقبلاً `einvoice_master_toggle` مسجَّلٌ في
///     ملفّ التسليم).
///   * **سببٌ مُسجَّل** + **مرجعُ موافقة إدارة العميل** في `activity_logs`.
///   * التفعيلُ يشترط **نوعَ المكلَّف** لهذه الشركة حيث يشترطه ملفُّ الدولة.
///   * التفعيلُ يضع `einvoice_start_at`: الإرسالُ التلقائيُّ منه **فقط** ولا
///     يُرسَل ما قبله.
///
/// ⚠️ الإيقافُ التقنيّ لا يعفي العميلَ من التزاماته الضريبيّة (ردّ المحاسب)،
/// والبيعُ والطباعةُ والشراءُ يستمرّون — فالمفتاحُ لا يلمس غير الفوترة.
///
/// الواجهة: `presentation/settings_picpos/widgets/einvoice_activation_block.dart`
/// (قسمٌ لمدير النظام في الإعدادات، يستدعي هذه الدوالَّ ولا يكتب المفاتيحَ بنفسه).
class EInvoiceMasterSwitch {
  EInvoiceMasterSwitch(this._db);
  final AppDatabase _db;

  /// مرآةُ `_isAdminRole` في `permissions_dao.dart`: دورُ «مدير النظام» النظاميّ.
  Future<bool> _isSystemAdmin(int userId) async {
    final user = await (_db.select(_db.users)..where((x) => x.id.equals(userId)))
        .getSingleOrNull();
    final roleId = user?.roleId;
    if (roleId == null || roleId == 0) return false;
    final role = await _db.getRoleById(roleId);
    return role != null && role.isSystemRole && role.name == 'مدير النظام';
  }

  Future<String> _userName(int userId) async {
    final u = await (_db.select(_db.users)..where((x) => x.id.equals(userId)))
        .getSingleOrNull();
    return u?.displayName ?? 'user#$userId';
  }

  Future<void> _guard(int actorUserId, String reason, String approvalRef) async {
    if (!await _isSystemAdmin(actorUserId)) {
      throw const EInvoiceSwitchDenied('not_system_admin',
          'تفعيل/إيقاف الفوترة الإلكترونية لمدير النظام وحده');
    }
    if (reason.trim().isEmpty) {
      throw const EInvoiceSwitchDenied(
          'reason_required', 'سبب التغيير إلزامي ويُسجَّل في التدقيق');
    }
    if (approvalRef.trim().isEmpty) {
      throw const EInvoiceSwitchDenied('approval_required',
          'يلزم توثيق موافقة إدارة العميل (مرجع الموافقة)');
    }
  }

  /// يكتب **دولةَ الشركة** ونوعَ المكلَّف — الطريقُ الوحيد لواجهة الإعداد.
  ///
  /// مديرُ النظام وحدَه، **والمفتاحُ مطفأ** (تغييرُ الدولة والفوترةُ سارية يقلب
  /// الحكمَ بلا سببٍ ولا موافقةٍ مدوَّنَين؛ فيُوقَف أولاً بالطريق المشروع).
  /// [countryCode]: `JO` · `EG` · أيُّ رمزٍ آخر = «غير ذلك» (محايد).
  Future<void> setProfile({
    required int actorUserId,
    required String countryCode,
    TaxpayerKind? taxpayerKind,
  }) async {
    if (!await _isSystemAdmin(actorUserId)) {
      throw const EInvoiceSwitchDenied('not_system_admin',
          'تفعيل/إيقاف الفوترة الإلكترونية لمدير النظام وحده');
    }
    final code = countryCode.trim().toUpperCase();
    if (code.isEmpty) {
      throw const EInvoiceSwitchDenied(
          'invalid_country', 'اختر دولة الشركة');
    }
    final gate = await readEInvoiceGate(_db.getSettingValue);
    if (gate.masterOn) {
      throw const EInvoiceSwitchDenied('master_on',
          'أوقف الفوترة الإلكترونية أولاً (بسببٍ وموافقة) قبل تغيير الدولة أو نوع المكلَّف');
    }
    final oldCode = await _db.getSettingValue(kCountryCodeSettingKey);
    final oldKind = await _db.getSettingValue(kEInvoiceTaxpayerKindSettingKey);
    final name = await _userName(actorUserId);
    await _db.transaction(() async {
      await _db.setSetting(kCountryCodeSettingKey, code);
      await _db.setSetting(kEInvoiceTaxpayerKindSettingKey,
          taxpayerKind?.storageValue ?? '');
      await _db.logActivity(
        userId: actorUserId,
        userName: name,
        action: 'einvoice_profile_set',
        entityType: 'settings',
        description: 'ضبط ملف الفوترة: الدولة $code — نوع المكلَّف '
            '${taxpayerKind?.storageValue ?? '-'}',
        oldValue: '${oldCode ?? '-'}/${oldKind ?? '-'}',
        newValue: '$code/${taxpayerKind?.storageValue ?? '-'}',
      );
    });
  }

  /// لقطةُ الشاشة: الحكمُ ومرجعُ الموافقة وآخرُ تفعيل/إيقاف (قراءةٌ فقط).
  Future<EInvoiceAdminSnapshot> snapshot() async {
    final gate = await readEInvoiceGate(_db.getSettingValue);
    final ref = (await _db.getSettingValue(kEInvoiceApprovalRefSettingKey))
        ?.trim();
    final rows = await (_db.select(_db.activityLogs)
          ..where((a) => a.action.isIn(
              const ['einvoice_master_on', 'einvoice_master_off']))
          ..orderBy([(a) => OrderingTerm.desc(a.id)])
          ..limit(1))
        .get();
    return EInvoiceAdminSnapshot(
      gate: gate,
      approvalRef: ref == null || ref.isEmpty ? null : ref,
      lastChange: rows.isEmpty
          ? null
          : EInvoiceChangeLog(
              action: rows.first.action,
              userName: rows.first.userName,
              at: rows.first.createdAt,
              description: rows.first.description,
            ),
    );
  }

  /// يفعّل. يرجع حكمَ الفوترة بعد التفعيل (قد يبقى `canTransmit = false`
  /// لأنّ خدمةَ الدولة لا تطابق الدليل: [EInvoiceGateReason.serviceNotConformant]).
  Future<EInvoiceGate> enable({
    required int actorUserId,
    required String reason,
    required String approvalRef,
    DateTime? startAt,
    DateTime? now,
  }) async {
    await _guard(actorUserId, reason, approvalRef);
    final at = now ?? DateTime.now();

    final profile = resolveCountryProfile(
      countryCode: await _db.getSettingValue(kCountryCodeSettingKey),
      currency: await _db.getSettingValue('system_currency'),
    );
    if (!profile.hasProvider) {
      throw const EInvoiceSwitchDenied('no_provider',
          'ملف دولة هذه الشركة لا يعرّف فوترة إلكترونية');
    }
    if (profile.requiresTaxpayerKind &&
        TaxpayerKind.parse(
                await _db.getSettingValue(kEInvoiceTaxpayerKindSettingKey)) ==
            null) {
      throw const EInvoiceSwitchDenied('taxpayer_kind_required',
          'حدّد نوع المكلَّف لهذه الشركة قبل التفعيل');
    }
    final start = startAt ?? at;
    if (start.isBefore(at.subtract(const Duration(minutes: 1)))) {
      // ف-9: لا يُرسَل ما قبل التفعيل؛ ومعالجةُ السابق مسارٌ آخر بصلاحيةٍ خاصّة.
      throw const EInvoiceSwitchDenied('start_before_activation',
          'تاريخ بدء الإرسال لا يسبق لحظة التفعيل');
    }

    final oldMaster = await _db.getSettingValue(kEInvoiceMasterSettingKey);
    final name = await _userName(actorUserId);
    await _db.transaction(() async {
      await _db.setSetting(kEInvoiceMasterSettingKey, 'on');
      await _db.setSetting(
          kEInvoiceStartAtSettingKey, start.toIso8601String());
      await _db.setSetting(kEInvoiceApprovalRefSettingKey, approvalRef.trim());
      await _db.logActivity(
        userId: actorUserId,
        userName: name,
        action: 'einvoice_master_on',
        entityType: 'settings',
        description: 'تفعيل الفوترة الإلكترونية (${profile.code}) — '
            'السبب: ${reason.trim()} — موافقة الإدارة: ${approvalRef.trim()} '
            '— بدء الإرسال: ${start.toIso8601String()}',
        oldValue: oldMaster ?? 'off',
        newValue: 'on',
      );
    });
    return readEInvoiceGate(_db.getSettingValue);
  }

  /// يوقف. الفواتيرُ المرسَلةُ سابقاً تبقى بحالها، ولا يتوقّف بيعٌ ولا طباعة.
  Future<EInvoiceGate> disable({
    required int actorUserId,
    required String reason,
    required String approvalRef,
  }) async {
    await _guard(actorUserId, reason, approvalRef);
    final oldMaster = await _db.getSettingValue(kEInvoiceMasterSettingKey);
    final name = await _userName(actorUserId);
    await _db.transaction(() async {
      await _db.setSetting(kEInvoiceMasterSettingKey, 'off');
      await _db.setSetting(kEInvoiceApprovalRefSettingKey, approvalRef.trim());
      await _db.logActivity(
        userId: actorUserId,
        userName: name,
        action: 'einvoice_master_off',
        entityType: 'settings',
        description: 'إيقاف الفوترة الإلكترونية — السبب: ${reason.trim()} — '
            'موافقة الإدارة: ${approvalRef.trim()}',
        oldValue: oldMaster ?? 'off',
        newValue: 'off',
      );
    });
    return readEInvoiceGate(_db.getSettingValue);
  }
}
