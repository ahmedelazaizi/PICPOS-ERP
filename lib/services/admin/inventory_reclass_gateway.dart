// ═══════════════════════════════════════════════════════════════════════════
// بوّابة أداة «نقل أرصدة المخزون بين الحسابات» لواجهة أدوات المطوّر (DEFECT-096)
// ═══════════════════════════════════════════════════════════════════════════
//
// الواجهة لا تستورد `data/database`، فهذه الطبقة تُغلّف خدمة
// `inventory_reclassification.dart` بنماذج عرض بسيطة وأخطاء مصنّفة.
//
// نمط التشغيل (اتباعٌ لا اختراع): كلُّ لوحات أدوات المطوّر تعمل على القاعدة
// المحلية مباشرة (`DataWipeService` وغيرها)، ولا لوحة منها تستدعي مساراً
// عبر الشبكة. فالتنفيذ هنا محلّيٌّ على الجهاز الرئيسي/المستقل، وعلى جهاز عميل
// شبكة يُرفض برسالة واضحة (قيدٌ محلّيّ هناك لا يُرحَّل للسيرفر بالمزامنة
// بنفس سلامة السيرفر) — والمساران HTTP تبقيان لعملاء خارجيين.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import '../../data/database/inventory_reclassification.dart';
import '../../data/database/sync_interceptor.dart';
import '../../data/providers/providers.dart' show databaseProvider;

/// سببُ رفض الأداة — تُترجمه الواجهة إلى رسالة عربية.
enum ReclassGatewayFailure {
  clientMode,
  permissionDenied,
  notConfirmed,
  periodClosed,
  stalePreview,
  noGeneralAccount,
  unknown,
}

class ReclassGatewayException implements Exception {
  final ReclassGatewayFailure kind;
  final String message;
  const ReclassGatewayException(this.kind, [this.message = '']);
  @override
  String toString() => 'ReclassGatewayException(${kind.name}): $message';
}

/// سطر معاينة: حسابٌ ورصيدُه وقيمةُ أصناف نوعه والحركة المقترحة.
class ReclassRowView {
  final String code;
  final String name;
  final double glBalance;
  final double expectedValue;

  /// موجبٌ = مدين، سالبٌ = دائن.
  final double movement;
  final bool isGeneral;

  const ReclassRowView({
    required this.code,
    required this.name,
    required this.glBalance,
    required this.expectedValue,
    required this.movement,
    this.isGeneral = false,
  });
}

class ReclassPreviewView {
  final DateTime date;
  final String token;
  final bool hasWork;
  final bool periodClosed;
  final double residualDrift;
  final List<ReclassRowView> rows;

  const ReclassPreviewView({
    required this.date,
    required this.token,
    required this.hasWork,
    required this.periodClosed,
    required this.residualDrift,
    required this.rows,
  });

  double get totalDebit => rows
      .where((r) => r.movement >= 0.0005)
      .fold(0.0, (s, r) => s + r.movement);
  double get totalCredit => rows
      .where((r) => r.movement <= -0.0005)
      .fold(0.0, (s, r) => s - r.movement);
}

abstract class InventoryReclassGateway {
  Future<ReclassPreviewView> preview({required int userId});

  /// يرجع رقم القيد، أو `null` إن لم يكن هناك ما يُنقل.
  Future<int?> confirm({
    required int userId,
    required String userName,
    required String previewToken,
    required String reason,
  });
}

class LocalInventoryReclassGateway implements InventoryReclassGateway {
  final AppDatabase db;
  const LocalInventoryReclassGateway(this.db);

  void _rejectIfClient() {
    if (SyncInterceptor.isClientMode) {
      throw const ReclassGatewayException(ReclassGatewayFailure.clientMode);
    }
  }

  @override
  Future<ReclassPreviewView> preview({required int userId}) async {
    _rejectIfClient();
    if (!await db.userHasPermission(
        userId, PermissionCodes.inventoryReclassify)) {
      throw const ReclassGatewayException(
          ReclassGatewayFailure.permissionDenied);
    }
    try {
      final p = await db.previewInventoryReclassification();
      return ReclassPreviewView(
        date: p.date,
        token: p.token,
        hasWork: p.hasWork,
        periodClosed: p.periodClosed,
        residualDrift: p.residualDrift,
        rows: [
          for (final r in p.rows)
            ReclassRowView(
              code: r.code,
              name: r.name,
              glBalance: r.glBalance,
              expectedValue: r.expectedValue,
              movement: r.movement,
              isGeneral: r.isGeneral,
            ),
        ],
      );
    } on InventoryReclassException catch (e) {
      throw _map(e);
    }
  }

  @override
  Future<int?> confirm({
    required int userId,
    required String userName,
    required String previewToken,
    required String reason,
  }) async {
    _rejectIfClient();
    try {
      return await db.postInventoryReclassification(
        userId: userId,
        userName: userName,
        confirmed: true,
        previewToken: previewToken,
        reason: reason,
      );
    } on InventoryReclassException catch (e) {
      throw _map(e);
    }
  }

  ReclassGatewayException _map(InventoryReclassException e) =>
      ReclassGatewayException(
        switch (e.kind) {
          InventoryReclassFailure.notConfirmed =>
            ReclassGatewayFailure.notConfirmed,
          InventoryReclassFailure.permissionDenied =>
            ReclassGatewayFailure.permissionDenied,
          InventoryReclassFailure.periodClosed =>
            ReclassGatewayFailure.periodClosed,
          InventoryReclassFailure.stalePreview =>
            ReclassGatewayFailure.stalePreview,
          InventoryReclassFailure.noGeneralAccount =>
            ReclassGatewayFailure.noGeneralAccount,
        },
        e.message,
      );
}

final inventoryReclassGatewayProvider = Provider<InventoryReclassGateway>(
  (ref) => LocalInventoryReclassGateway(ref.watch(databaseProvider)),
);
