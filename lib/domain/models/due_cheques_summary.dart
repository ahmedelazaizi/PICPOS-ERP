/// «شيكات مستحقة خلال N يوماً»: العدد والمجموع (قراءة فقط).
class DueChequesSummary {
  const DueChequesSummary({required this.count, required this.total});

  final int count;
  final double total;

  static const empty = DueChequesSummary(count: 0, total: 0);
}