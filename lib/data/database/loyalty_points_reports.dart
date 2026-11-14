// تقارير نقاط الولاء (المرحلة 3، البند 5): كشفُ نقاط عميل، وملخّصٌ بالمصدَر/
// المستبدَل/المنتهي/القائم وقيمةُ الالتزام مقابل رصيد حساب 2136.
// قراءةٌ فقط من الدفتر (`loyalty_transactions`) ودفتر الأستاذ.
import 'package:drift/drift.dart';

import '../../core/utils/financial_utils.dart';
import '../../domain/models/loyalty_points_rules.dart';
import 'database.dart';

/// سطرُ كشفٍ: حركةٌ بإشارتها ورصيدُها المتاح بعدها.
class LoyaltyStatementRow {
  const LoyaltyStatementRow({
    required this.at,
    required this.type,
    required this.points,
    required this.balanceAfter,
    required this.saleId,
    required this.notes,
  });
  final DateTime at;
  final String type;
  final int points;
  final int balanceAfter;
  final int? saleId;
  final String? notes;
}

/// كشفُ نقاط عميل: افتتاحيٌّ + مكتسبٌ − مستبدَل − منتهٍ − معكوس ± معدَّل = ختاميّ
/// (متاح)، و«معلّق» عند نهاية الفترة منفصلاً (لا يدخل الختاميّ).
class LoyaltyStatement {
  const LoyaltyStatement({
    required this.customerId,
    required this.opening,
    required this.earned,
    required this.redeemed,
    required this.expired,
    required this.reversed,
    required this.adjusted,
    required this.pendingEarned,
    required this.pendingAtEnd,
    required this.closing,
    required this.rows,
  });
  final int customerId;
  final int opening;

  /// earn + pending_release (ما صار متاحاً بالكسب في الفترة).
  final int earned;

  /// صافي الاستبدال: −(redeem + reverse_redeem).
  final int redeemed;
  final int expired;
  final int reversed;
  final int adjusted;

  /// ما كُسب معلّقاً في الفترة (earn_pending).
  final int pendingEarned;
  final int pendingAtEnd;
  final int closing;
  final List<LoyaltyStatementRow> rows;

  /// `(opening + earned − redeemed − expired − reversed + adjusted)`.
  bool get balances => opening + earned - redeemed - expired - reversed + adjusted == closing;

  String toCsv() {
    final b = StringBuffer('date,type,points,balance_after,sale_id,notes\n');
    for (final r in rows) {
      b.writeln('${r.at.toIso8601String()},${r.type},${r.points},${r.balanceAfter},'
          '${r.saleId ?? ''},"${(r.notes ?? '').replaceAll('"', "'")}"');
    }
    b
      ..writeln('opening,,$opening,,,')
      ..writeln('earned,,$earned,,,')
      ..writeln('redeemed,,$redeemed,,,')
      ..writeln('expired,,$expired,,,')
      ..writeln('reversed,,$reversed,,,')
      ..writeln('adjusted,,$adjusted,,,')
      ..writeln('pending,,$pendingAtEnd,,,')
      ..writeln('closing,,$closing,,,');
    return b.toString();
  }
}

/// ملخّصُ الولاء: حركةُ الفترة + الأرصدةُ القائمةُ الآن + قيمةُ الالتزام مقابل
/// رصيد 2136 في الأستاذ.
///
/// **مواضعُ الفرق المشروعة** بين [liabilityValue] و[ledgerBalance]:
///   • التعديلُ اليدويّ (adjust) نقاطٌ بلا قيدٍ مقابل في 2136 (قرارٌ قائم).
///   • تغيّرُ قيمة النقطة بعد الكسب (القيدُ بقيمتها وقتَ الكسب).
///   • كسورُ التقريب (قيمةُ كلّ حركةٍ تُقرَّب لمنازل العملة).
///   • نقاطٌ تسبق تفعيلَ القيود (بياناتٌ قديمة).
///   • استبدالٌ يقع على نقاطٍ مصدرُها adjust (يخصم 2136 بلا ما يقابله).
class LoyaltySummaryReport {
  const LoyaltySummaryReport({
    required this.issued,
    required this.redeemed,
    required this.expired,
    required this.reversed,
    required this.adjusted,
    required this.availableOutstanding,
    required this.pendingOutstanding,
    required this.valuePerPoint,
    required this.ledgerBalance,
    required this.adjustPointsNet,
  });

  /// المصدَرُ في الفترة: earn + earn_pending.
  final int issued;
  final int redeemed;
  final int expired;
  final int reversed;
  final int adjusted;

  /// القائمُ الآن (كلُّ الزمن): متاحٌ ومعلّق.
  final int availableOutstanding;
  final int pendingOutstanding;
  final double valuePerPoint;

  /// رصيدُ حساب 2136 (دائن − مدين) في الأستاذ.
  final double ledgerBalance;

  /// صافي النقاط المعدَّلة يدوياً كلَّ الزمن (مصدرٌ معروفٌ للفرق).
  final int adjustPointsNet;

  int get outstanding => availableOutstanding + pendingOutstanding;
  double get liabilityValue =>
      FinancialUtils.round(outstanding * valuePerPoint);
  double get difference => FinancialUtils.round(liabilityValue - ledgerBalance);

  String toCsv() => 'metric,value\n'
      'issued_points,$issued\n'
      'redeemed_points,$redeemed\n'
      'expired_points,$expired\n'
      'reversed_points,$reversed\n'
      'adjusted_points,$adjusted\n'
      'available_outstanding,$availableOutstanding\n'
      'pending_outstanding,$pendingOutstanding\n'
      'value_per_point,$valuePerPoint\n'
      'liability_value,$liabilityValue\n'
      'ledger_2136_balance,$ledgerBalance\n'
      'difference,$difference\n'
      'adjust_points_net,$adjustPointsNet\n';
}

extension LoyaltyPointsReports on AppDatabase {
  int _signed(LoyaltyTransaction t) => loyaltySignedPoints(t.type, t.points, t.saleId);

  /// كشفُ عميل في [from, to] (افتراضيّاً كلُّ الزمن) لكلّ برامجه.
  Future<LoyaltyStatement> loyaltyCustomerStatement(
    int customerId, {
    DateTime? from,
    DateTime? to,
  }) async {
    final all = await (select(loyaltyTransactions)
          ..where((t) => t.customerId.equals(customerId))
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    var running = 0, opening = 0;
    var earned = 0, redeemed = 0, expired = 0, reversed = 0, adjusted = 0;
    var pendingEarned = 0, pending = 0;
    final rows = <LoyaltyStatementRow>[];
    for (final t in all) {
      if (to != null && t.createdAt.isAfter(to)) continue;
      final p = _signed(t);
      final isBalance = !kLoyaltyNonBalanceTypes.contains(t.type);
      if (isBalance) running += p;
      // المعلّقُ تراكميٌّ حتى [to].
      if (t.type == 'earn_pending' || t.type == 'pending_cancel') pending += p;
      if (t.type == 'pending_release') pending -= p;
      final before = from != null && t.createdAt.isBefore(from);
      if (before) {
        if (isBalance) opening += p;
        continue;
      }
      switch (t.type) {
        case 'earn':
        case 'pending_release':
          earned += p;
        case 'earn_pending':
          pendingEarned += p;
        case 'redeem':
        case 'reverse_redeem':
          redeemed -= p;
        case 'expire':
          expired -= p;
        case 'reverse':
          reversed -= p;
        case 'adjust':
          adjusted += p;
      }
      rows.add(LoyaltyStatementRow(
        at: t.createdAt,
        type: t.type,
        points: p,
        balanceAfter: running,
        saleId: t.saleId,
        notes: t.notes,
      ));
    }
    return LoyaltyStatement(
      customerId: customerId,
      opening: opening,
      earned: earned,
      redeemed: redeemed,
      expired: expired,
      reversed: reversed,
      adjusted: adjusted,
      pendingEarned: pendingEarned,
      pendingAtEnd: pending < 0 ? 0 : pending,
      closing: running,
      rows: rows,
    );
  }

  /// رصيدُ حساب بالرمز (دائن − مدين) من قيودٍ مرحَّلةٍ غيرِ محذوفة.
  Future<double> loyaltyLedgerAccountBalance(String code) async {
    final r = await customSelect(
      'SELECT COALESCE(SUM(l.credit - l.debit), 0) AS v FROM journal_entry_lines l '
      'JOIN journal_entries e ON e.id = l.entry_id '
      'JOIN accounts a ON a.id = l.account_id '
      'WHERE a.code = ? AND e.is_posted = 1 AND e.is_deleted = 0',
      variables: [Variable<String>(code)],
      readsFrom: {journalEntries, journalEntryLines, accounts},
    ).getSingle();
    return FinancialUtils.round((r.data['v'] as num).toDouble());
  }

  /// ملخّصُ الولاء في [from, to] (الأرصدةُ القائمةُ دائماً كلُّ الزمن حتى الآن).
  Future<LoyaltySummaryReport> loyaltySummaryReport({DateTime? from, DateTime? to}) async {
    final all = await select(loyaltyTransactions).get();
    var issued = 0, redeemed = 0, expired = 0, reversed = 0, adjusted = 0;
    var available = 0, pending = 0, adjustNet = 0;
    for (final t in all) {
      final p = _signed(t);
      if (!kLoyaltyNonBalanceTypes.contains(t.type)) available += p;
      if (t.type == 'earn_pending' || t.type == 'pending_cancel') pending += p;
      if (t.type == 'pending_release') pending -= p;
      if (t.type == 'adjust') adjustNet += p;
      if (from != null && t.createdAt.isBefore(from)) continue;
      if (to != null && t.createdAt.isAfter(to)) continue;
      switch (t.type) {
        case 'earn':
        case 'earn_pending':
          issued += p;
        case 'redeem':
        case 'reverse_redeem':
          redeemed -= p;
        case 'expire':
          expired -= p;
        case 'reverse':
        case 'pending_cancel':
          reversed -= p;
        case 'adjust':
          adjusted += p;
      }
    }
    final program = await activeLoyaltyProgramOrdered();
    return LoyaltySummaryReport(
      issued: issued,
      redeemed: redeemed,
      expired: expired,
      reversed: reversed,
      adjusted: adjusted,
      availableOutstanding: available,
      pendingOutstanding: pending < 0 ? 0 : pending,
      valuePerPoint: program?.redemptionRate ?? 0,
      ledgerBalance: await loyaltyLedgerAccountBalance('2136'),
      adjustPointsNet: adjustNet,
    );
  }
}
