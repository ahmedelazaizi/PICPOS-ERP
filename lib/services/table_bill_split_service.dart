import 'dart:math' as math;

import '../core/constants/app_constants.dart';
import '../domain/models/split_plan.dart';

/// بندُ طلبٍ مفصَّلُ المكوّنات للتقسيم بين الأشخاص — بلا Drift ولا واجهة.
///
/// المكوّنات الأربعة **للبند كلِّه** (لا للوحدة): [gross] = كميّة × سعر، و
/// [discount] نصيبُه من خصم الطلب، و[tax] ضريبتُه، و[service] نصيبُه من رسم
/// الخدمة (صفرٌ ما لم يُفعَّل). والمستحقُّ = gross − discount + tax + service.
class BillSplitLine {
  const BillSplitLine({
    required this.itemId,
    required this.name,
    required this.quantity,
    required this.gross,
    this.discount = 0,
    this.tax = 0,
    this.service = 0,
    this.includedTax = 0,
  });

  final int itemId;
  final String name;
  final double quantity;
  final double gross;
  final double discount;
  final double tax;
  final double service;

  /// الضريبةُ الداخلةُ في [gross] حين تكون الأسعارُ شاملةً. للعرض وحدَه: تُنقل
  /// من إجماليّ الشخص إلى ضريبته، ولا تدخل ما يدفعه.
  final double includedTax;
}

/// حصّةُ شخصٍ من بندٍ واحد، بالوحدات الصحيحة المقيسة.
class PersonLineShare {
  const PersonLineShare({
    required this.itemId,
    required this.name,
    required this.quantity,
    required this.grossUnits,
    required this.discountUnits,
    required this.taxUnits,
    required this.serviceUnits,
  });

  final int itemId;
  final String name;
  final double quantity;
  final int grossUnits;
  final int discountUnits;
  final int taxUnits;
  final int serviceUnits;

  int get totalUnits => grossUnits - discountUnits + taxUnits + serviceUnits;
}

/// حصّةُ شخصٍ كاملةً.
class PersonBillShare {
  const PersonBillShare({
    required this.index,
    required this.name,
    required this.lines,
  });

  /// فهرسُ الشخص (٠-based) — تسميتُه في السجلّ `splitPartLabel(index)`.
  final int index;

  /// الاسمُ المدخَل، أو «ضيف N» إن لم يُدخَل.
  final String name;
  final List<PersonLineShare> lines;

  String get label => splitPartLabel(index);
  bool get isEmpty => lines.isEmpty;

  int get subtotalUnits => lines.fold(0, (s, l) => s + l.grossUnits);
  int get discountUnits => lines.fold(0, (s, l) => s + l.discountUnits);
  int get taxUnits => lines.fold(0, (s, l) => s + l.taxUnits);
  int get serviceUnits => lines.fold(0, (s, l) => s + l.serviceUnits);
  int get totalUnits => lines.fold(0, (s, l) => s + l.totalUnits);

  double get subtotal => TableBillSplitService.fromUnits(subtotalUnits);
  double get discount => TableBillSplitService.fromUnits(discountUnits);
  double get tax => TableBillSplitService.fromUnits(taxUnits);
  double get service => TableBillSplitService.fromUnits(serviceUnits);
  double get total => TableBillSplitService.fromUnits(totalUnits);

  /// `itemId → quantity` لملء سلّة فاتورة هذا الشخص.
  Map<int, double> get itemQuantities => {
        for (final l in lines) l.itemId: l.quantity,
      };
}

/// نتيجةُ حساب التقسيم.
class BillSplitResult {
  const BillSplitResult({
    required this.persons,
    required this.unassigned,
    required this.tableTotalUnits,
  });

  final List<PersonBillShare> persons;

  /// `itemId → الكميّةُ غيرُ المُسنَدة` (موجبةٌ فقط).
  final Map<int, double> unassigned;
  final int tableTotalUnits;

  bool get hasUnassigned => unassigned.isNotEmpty;
  int get personsTotalUnits => persons.fold(0, (s, p) => s + p.totalUnits);

  /// هل يطابق مجموعُ حصص الأشخاص إجماليَّ الطاولة بالضبط؟ ثابتٌ يصحّ كلّما
  /// أُسندت كلُّ الكميّات.
  bool get reconciles => personsTotalUnits == tableTotalUnits;

  /// الأشخاصُ الذين لهم بنود.
  List<PersonBillShare> get activePersons =>
      persons.where((p) => !p.isEmpty).toList();

  /// جاهزةٌ للتنفيذ: كلُّ شيءٍ مُسنَد، شخصان فأكثر لهما بنود، والمجموعُ مطابق.
  bool get isReady =>
      !hasUnassigned && activePersons.length >= 2 && reconciles;
}

/// حسابُ تقسيم فاتورة طاولةٍ بين أشخاصٍ — **خالصٌ** بلا قاعدةٍ ولا واجهة.
///
/// القواعد:
/// - الحسابُ كلُّه بوحداتٍ صحيحةٍ (×10^decimalPlaces)؛ لا جمعَ `double`.
/// - كلُّ مكوّنٍ من كلّ بندٍ (إجماليّ/خصم/ضريبة/خدمة) يُوزَّع على من أُسند إليهم
///   البندُ بنسبة كمّيّاتهم، **والفرقُ الكسريُّ يُحمَّل على آخر شخصٍ** لهذا
///   البند — فمجموعُ الأشخاص = مجموعُ البند بالضبط، ومنه = إجماليُّ الطاولة.
/// - كلُّ وحدةٍ تُسنَد لشخصٍ واحدٍ فقط: لا يُحتسب مخزونٌ مرّتين.
class TableBillSplitService {
  const TableBillSplitService._();

  static int get _factor => math.pow(10, AppConstants.decimalPlaces).toInt();
  static const int _qtyFactor = 1000;

  static int toUnits(double v) => (v * _factor).round();
  static double fromUnits(int u) => u / _factor;
  static int _q(double q) => (q * _qtyFactor).round();

  /// تقسيمُ [totalUnits] على نسبة [part]/[whole] — تقريبٌ لأقرب وحدةٍ بحساب
  /// صحيحٍ (نصفٌ لأعلى للموجب).
  static int _prorate(int totalUnits, int part, int whole) {
    if (whole == 0) return 0;
    final prod = totalUnits * part;
    final sign = prod < 0 ? -1 : 1;
    return sign * ((prod.abs() * 2 + whole) ~/ (whole * 2));
  }

  /// يبني بنودَ التقسيم المفصَّلةَ من صفوف الطلب وإجمالياتِه:
  /// [lineTotals] المستحقُّ الفعليُّ لكلّ بندٍ (بعد الخصم ومعه الضريبة، من
  /// `TableSessionService.effectiveLineTotals`)، و[discountTotal] خصمُ الطلب.
  /// نصيبُ البند من الخصم بنسبة إجماليّه والفرقُ على آخر بند، والضريبةُ هي
  /// الباقي كي يصحّ `gross − discount + tax = lineTotal` لكلّ بندٍ بالضبط.
  ///
  /// [includedTaxes] ← [BillSplitLine.includedTax].
  static List<BillSplitLine> buildLines({
    required List<({int itemId, String name, double quantity, double unitPrice})>
        items,
    required Map<int, double> lineTotals,
    required double discountTotal,
    Map<int, double> includedTaxes = const {},
  }) {
    final gross = [for (final i in items) toUnits(i.quantity * i.unitPrice)];
    final grossSum = gross.fold<int>(0, (a, b) => a + b);
    final discTotal = toUnits(discountTotal);
    var givenDisc = 0;
    final out = <BillSplitLine>[];
    for (var k = 0; k < items.length; k++) {
      final isLast = k == items.length - 1;
      final disc = isLast
          ? discTotal - givenDisc
          : _prorate(discTotal, gross[k], grossSum);
      givenDisc += disc;
      final total = toUnits(lineTotals[items[k].itemId] ?? 0);
      final tax = total - (gross[k] - disc);
      out.add(BillSplitLine(
        itemId: items[k].itemId,
        name: items[k].name,
        quantity: items[k].quantity,
        gross: fromUnits(gross[k]),
        discount: fromUnits(disc),
        tax: fromUnits(tax),
        includedTax: includedTaxes[items[k].itemId] ?? 0,
      ));
    }
    return out;
  }

  /// [assignments]: `itemId → (personIndex → quantity)`.
  static BillSplitResult compute({
    required List<BillSplitLine> lines,
    required int personCount,
    required Map<int, Map<int, double>> assignments,
    List<String> names = const [],
  }) {
    if (personCount < 2 || personCount > 12) {
      throw const SplitPlanException('عددُ الأشخاص بين ٢ و١٢');
    }
    final perPerson = List.generate(personCount, (_) => <PersonLineShare>[]);
    final unassigned = <int, double>{};
    var tableTotal = 0;

    for (final line in lines) {
      final lineTotal = toUnits(line.gross) -
          toUnits(line.discount) +
          toUnits(line.tax) +
          toUnits(line.service);
      tableTotal += lineTotal;

      final qLine = _q(line.quantity);
      final assigned = <int, int>{}; // person → qty units
      for (final e in (assignments[line.itemId] ?? const <int, double>{}).entries) {
        if (e.key < 0 || e.key >= personCount) continue;
        final u = _q(e.value);
        if (u > 0) assigned[e.key] = u;
      }
      final order = assigned.keys.toList()..sort();
      final assignedSum = order.fold<int>(0, (s, p) => s + assigned[p]!);
      if (assignedSum > qLine) {
        throw SplitPlanException(
            'كميّةُ «${line.name}» المُسنَدة تتجاوز كميّةَ البند');
      }
      final remaining = qLine - assignedSum;
      if (remaining > 0) unassigned[line.itemId] = remaining / _qtyFactor;
      if (order.isEmpty) continue;

      final full = remaining == 0;
      final comps = [
        toUnits(line.gross),
        toUnits(line.discount),
        toUnits(line.tax),
        toUnits(line.service),
        toUnits(line.includedTax),
      ];
      final given = List<int>.filled(comps.length, 0);
      for (var k = 0; k < order.length; k++) {
        final p = order[k];
        final isLast = full && k == order.length - 1;
        final share = List<int>.generate(comps.length, (c) {
          final v = isLast ? comps[c] - given[c] : _prorate(comps[c], assigned[p]!, qLine);
          given[c] += v;
          return v;
        });
        perPerson[p].add(PersonLineShare(
          itemId: line.itemId,
          name: line.name,
          quantity: assigned[p]! / _qtyFactor,
          grossUnits: share[0] - share[4],
          discountUnits: share[1],
          taxUnits: share[2] + share[4],
          serviceUnits: share[3],
        ));
      }
    }

    return BillSplitResult(
      persons: [
        for (var i = 0; i < personCount; i++)
          PersonBillShare(
            index: i,
            name: (i < names.length && names[i].trim().isNotEmpty)
                ? names[i].trim()
                : splitPartLabel(i),
            lines: perPerson[i],
          ),
      ],
      unassigned: unassigned,
      tableTotalUnits: tableTotal,
    );
  }

  /// «توزيع بالتساوي»: كلُّ بندٍ يُقسَم على الأشخاص كمّيّاتٍ متساوية؛ والباقي من
  /// الكميّة (وحداتٌ لا تقبل القسمة) يذهب للأشخاص الأوائل وحدةً وحدة — فلا
  /// يبقى شيءٌ بلا صاحب.
  static Map<int, Map<int, double>> distributeEvenly({
    required List<BillSplitLine> lines,
    required int personCount,
  }) {
    final out = <int, Map<int, double>>{};
    for (final line in lines) {
      final qUnits = _q(line.quantity);
      final base = qUnits ~/ personCount;
      var extra = qUnits - base * personCount;
      final m = <int, double>{};
      for (var p = 0; p < personCount; p++) {
        var u = base;
        if (extra > 0) {
          u += 1;
          extra -= 1;
        }
        if (u > 0) m[p] = u / _qtyFactor;
      }
      out[line.itemId] = m;
    }
    return out;
  }

  /// يحوّل نتيجةً جاهزةً إلى [SplitPlan] بفاتورةٍ مستقلّةٍ لكلّ شخصٍ له بنود.
  static SplitPlan toPlan(BillSplitResult result) {
    if (!result.isReady) {
      throw const SplitPlanException(
          'التقسيمُ غيرُ جاهز: أسنِد كلَّ الكميّات لشخصين على الأقل');
    }
    return SplitPlan.perPerson([
      for (final p in result.activePersons)
        SplitPart(
          amount: p.total,
          label: p.label,
          displayName: p.name,
          itemQuantities: p.itemQuantities,
        ),
    ]);
  }
}
