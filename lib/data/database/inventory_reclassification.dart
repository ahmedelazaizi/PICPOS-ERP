// DEFECT-096 / DEFECT-028 — أداة «إعادة تصنيف أرصدة المخزون بين الحسابات»
// (قرار المحاسب: قيدُ نقل رصيد بالتكلفة المتوسطة الحالية بتاريخ اليوم، دون
// مساس بالفترات المغلقة ودون إعادة ترحيل أي قيد تاريخي).
//
// اختيارية وبخطوتين ولا تعمل تلقائياً أبداً:
//   1) [previewInventoryReclassification] — للقراءة فقط: لكل حساب مخزون الفرقُ
//      بين رصيده في الأستاذ وقيمة أصناف نوعه (Σ الكمية × التكلفة الحالية).
//   2) [postInventoryReclassification] — بعد تأكيد صريح يقبل «رمز المعاينة»
//      (بصمة أرقامها): قيدٌ واحد متزن بتاريخ **اليوم** (لا تاريخ سابق)، يُرفض إن
//      وقع اليوم في فترة مقفلة، وبصلاحية مستقلة وسجل نشاط.
//
// المجموع الكلي لا يتغير: ساقُ الحساب العام (1136) هي الطرف المقابل لمجموع
// تسويات الأنواع، فيمتصّ أيَّ انجراف لا علاقة له بالنوع (يظهر في
// [InventoryReclassPreview.residualDrift] ولا يُخفى).
//
// ملف مكتبة عادي (لا جزء من database.dart) كي لا يكبر ملفٌ خاضع لحدّ الحجم.
import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:drift/drift.dart';

import '../../core/permissions/permission_codes.dart';
import '../../core/utils/financial_utils.dart' show FinancialUtils;
import '../../domain/entities/accounting_entities.dart' show JournalLine;
import 'database.dart';

/// نوعُ رفض الأداة — يُترجَم لرمز HTTP في المسار.
enum InventoryReclassFailure {
  notConfirmed,
  permissionDenied,
  periodClosed,
  stalePreview,
  noGeneralAccount,
}

class InventoryReclassException implements Exception {
  final InventoryReclassFailure kind;
  final String message;
  const InventoryReclassException(this.kind, this.message);
  @override
  String toString() => 'InventoryReclassException(${kind.name}): $message';
}

/// سطرُ معاينة لحساب مخزون واحد.
class InventoryReclassRow {
  final int accountId;
  final String code;
  final String name;

  /// أغراض المخزون التي تقع على هذا الحساب (قد يجمع حسابٌ واحد أكثر من غرض).
  final List<String> purposes;

  /// رصيدُ الأستاذ الحالي (مدين − دائن، قيود مرحَّلة غير محذوفة).
  final double glBalance;

  /// Σ(الكمية × التكلفة المتوسطة الحالية) لأصناف النوع/الأنواع.
  final double expectedValue;

  /// الحركةُ المقترحة: موجبٌ = مدين، سالبٌ = دائن.
  final double movement;
  final bool isGeneral;

  const InventoryReclassRow({
    required this.accountId,
    required this.code,
    required this.name,
    required this.purposes,
    required this.glBalance,
    required this.expectedValue,
    required this.movement,
    required this.isGeneral,
  });

  double get balanceAfter => FinancialUtils.round(glBalance + movement);
  double get remainingGap => FinancialUtils.round(expectedValue - balanceAfter);
}

class InventoryReclassPreview {
  /// تاريخ القيد المقترح = اليوم دائماً.
  final DateTime date;
  final List<InventoryReclassRow> rows;

  /// الفرقُ الإجمالي الذي **لا** تعالجه الأداة (Σ القيمة − Σ الأستاذ): انجرافٌ
  /// لا علاقة له بتوزيع الأنواع، يبقى ظاهراً في الحساب العام بعد القيد.
  final double residualDrift;

  /// بصمةُ أرقام المعاينة — يقبلها التأكيد ليضمن أن ما يُرحَّل هو ما عُرض.
  final String token;
  final bool periodClosed;

  const InventoryReclassPreview({
    required this.date,
    required this.rows,
    required this.residualDrift,
    required this.token,
    required this.periodClosed,
  });

  /// لا حاجة لقيد إن كانت كل الحركات أصغر من نصف وحدة الدقة.
  bool get hasWork => rows.any((r) => r.movement.abs() >= 0.0005);
  double get totalMovement =>
      FinancialUtils.round(rows.fold(0.0, (s, r) => s + r.movement));
}

extension InventoryReclassification on AppDatabase {
  /// معاينة للقراءة فقط (لا كتابة).
  Future<InventoryReclassPreview> previewInventoryReclassification({
    DateTime? now,
  }) async {
    final today = now ?? DateTime.now();

    // الحساب ← الأغراض (الحساب الواحد قد يخدم أكثر من غرض لو أُعيد الربط).
    final purposesByAccount = <int, List<String>>{};
    final accountById = <int, Account>{};
    for (final purpose in kInventoryPurposeKeys) {
      final acc = await inventoryAccountForPurpose(purpose);
      if (acc == null) continue;
      accountById[acc.id] = acc;
      (purposesByAccount[acc.id] ??= []).add(purpose);
    }
    final general = await getAccountByPurpose('inventory');
    if (general == null) {
      throw const InventoryReclassException(
        InventoryReclassFailure.noGeneralAccount,
        'حساب المخزون العام غير مربوط في دليل الحسابات.',
      );
    }
    accountById[general.id] = general;
    (purposesByAccount[general.id] ??= []).add('inventory');

    // قيمة الأصناف المتعقَّبة حسب النوع (التكلفة المتوسطة الحالية، SoT).
    final valueRows = await customSelect(
      'SELECT product_type AS pt, SUM(current_stock * cost_price) AS v '
      'FROM products WHERE track_inventory = 1 GROUP BY product_type',
      readsFrom: {products},
    ).get();
    final expectedByAccount = <int, double>{};
    for (final r in valueRows) {
      final purpose = inventoryPurposeForPosting(r.data['pt'] as String?);
      final acc = await inventoryAccountForPurpose(purpose) ?? general;
      expectedByAccount[acc.id] = (expectedByAccount[acc.id] ?? 0) +
          ((r.data['v'] as num?)?.toDouble() ?? 0.0);
    }

    final glByAccount = <int, double>{};
    for (final id in accountById.keys) {
      final r = await customSelect(
        'SELECT COALESCE(SUM(jel.debit), 0.0) AS d, '
        'COALESCE(SUM(jel.credit), 0.0) AS c '
        'FROM journal_entry_lines jel '
        'INNER JOIN journal_entries je ON je.id = jel.entry_id '
        'AND je.is_posted = 1 AND je.is_deleted = 0 '
        'WHERE jel.account_id = ?',
        variables: [Variable<int>(id)],
        readsFrom: {journalEntryLines, journalEntries},
      ).getSingle();
      glByAccount[id] = FinancialUtils.round(
        ((r.data['d'] as num?)?.toDouble() ?? 0.0) -
            ((r.data['c'] as num?)?.toDouble() ?? 0.0),
      );
    }

    // حركةُ كل حساب نوعٍ = قيمةُ نوعه − رصيده؛ والعامّ هو الطرف المقابل.
    final movement = <int, double>{};
    var typeSum = 0.0;
    for (final id in accountById.keys) {
      if (id == general.id) continue;
      final delta = FinancialUtils.round(
          (expectedByAccount[id] ?? 0.0) - (glByAccount[id] ?? 0.0));
      final m = delta.abs() < 0.0005 ? 0.0 : delta;
      movement[id] = m;
      typeSum += m;
    }
    movement[general.id] = FinancialUtils.round(-typeSum);

    var totalExpected = 0.0;
    var totalGl = 0.0;
    for (final id in accountById.keys) {
      totalExpected += expectedByAccount[id] ?? 0.0;
      totalGl += glByAccount[id] ?? 0.0;
    }

    final ids = accountById.keys.toList()
      ..sort((a, b) {
        if (a == general.id) return 1;
        if (b == general.id) return -1;
        return accountById[a]!.code.compareTo(accountById[b]!.code);
      });
    final rows = [
      for (final id in ids)
        InventoryReclassRow(
          accountId: id,
          code: accountById[id]!.code,
          name: accountById[id]!.name,
          purposes: purposesByAccount[id] ?? const [],
          glBalance: glByAccount[id] ?? 0.0,
          expectedValue: FinancialUtils.round(expectedByAccount[id] ?? 0.0),
          movement: movement[id] ?? 0.0,
          isGeneral: id == general.id,
        ),
    ];

    final dayKey = '${today.year}-${today.month}-${today.day}';
    final token = crypto.sha256
        .convert(utf8.encode(
          '$dayKey|${rows.map((r) => '${r.accountId}:${r.movement.toStringAsFixed(3)}').join(';')}',
        ))
        .toString();

    return InventoryReclassPreview(
      date: today,
      rows: rows,
      residualDrift: FinancialUtils.round(totalExpected - totalGl),
      token: token,
      periodClosed: await isDateInClosedPeriod(today),
    );
  }

  /// الخطوة الثانية: يرحّل قيداً واحداً بتاريخ اليوم. يرجع معرّف القيد، أو
  /// `null` إن لم يكن هناك ما يُنقل. لا يعمل بلا [confirmed] صريح ورمزِ معاينةٍ
  /// مطابقٍ للأرقام الحالية.
  Future<int?> postInventoryReclassification({
    required int userId,
    required String userName,
    required bool confirmed,
    required String previewToken,
    DateTime? now,

    /// سببُ التنفيذ (من أدوات المطوّر) — يُضاف لوصف سجل النشاط إن وُجد.
    String? reason,
  }) async {
    if (!confirmed) {
      throw const InventoryReclassException(
        InventoryReclassFailure.notConfirmed,
        'تأكيدٌ صريح مطلوب قبل ترحيل قيد إعادة التصنيف.',
      );
    }
    if (!await userHasPermission(
        userId, PermissionCodes.inventoryReclassify)) {
      throw const InventoryReclassException(
        InventoryReclassFailure.permissionDenied,
        'لا تملك صلاحية إعادة تصنيف أرصدة المخزون.',
      );
    }
    return transaction(() async {
      final preview = await previewInventoryReclassification(now: now);
      if (preview.periodClosed) {
        throw const InventoryReclassException(
          InventoryReclassFailure.periodClosed,
          'تاريخ اليوم داخل فترة محاسبية مقفلة — لا يُرحَّل قيد إعادة التصنيف.',
        );
      }
      if (preview.token != previewToken) {
        throw const InventoryReclassException(
          InventoryReclassFailure.stalePreview,
          'تغيّرت الأرقام منذ المعاينة — أعد المعاينة ثم أكّد.',
        );
      }
      if (!preview.hasWork) return null;

      final lines = <JournalLine>[
        for (final r in preview.rows)
          if (r.movement.abs() >= 0.0005)
            JournalLine(
              accountId: r.accountId,
              debit: r.movement > 0 ? r.movement : 0,
              credit: r.movement < 0 ? -r.movement : 0,
              description: 'إعادة تصنيف مخزون (${r.code})',
            ),
      ];
      final jeId = await createJournalEntry(
        description: 'إعادة تصنيف أرصدة المخزون إلى حساب نوع الصنف '
            '(تكلفة متوسطة حالية بتاريخ اليوم)',
        date: preview.date,
        lines: lines,
        referenceType: 'inventory_reclassification',
        isAutoPosted: false,
        createdBy: userId,
      );
      await logActivity(
        userId: userId,
        userName: userName,
        action: 'inventory_reclassification',
        entityType: 'journal_entry',
        entityId: jeId,
        description: 'قيد إعادة تصنيف أرصدة المخزون بين حسابات الأنواع (صافيه صفر)'
            '${(reason ?? '').trim().isEmpty ? '' : ' — السبب: ${reason!.trim()}'}',
        amount: FinancialUtils.round(
          preview.rows
              .where((r) => r.movement > 0)
              .fold(0.0, (s, r) => s + r.movement),
        ),
      );
      return jeId;
    });
  }
}
