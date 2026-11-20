// إعادة تأريخ الصفوف: كثير من خدمات التطبيق تؤرّخ بـDateTime.now() (ورديات، سندات، مرتجعات، تحويلات...).
// المولّد يشغّل كل «يوم محاكى» داخل نافذة ساعة حقيقية [w0, w1]، ثم يحوّل كل قيمة تاريخ-ثوانٍ
// وقعت في هذه النافذة (الصفوف الجديدة فقط عبر rowid) إلى زمن اليوم المحاكى خطياً (يحفظ الترتيب).
// هذا UPDATE على أعمدة تاريخ فقط — لا يمسّ مبلغاً ولا مرجعاً. تُسجَّل أعداده في تقرير التوليد.
import 'package:picpos_erp/data/database/database.dart';

final _dateCol = RegExp(r'(_at|_date|_time)$|^(date|time)$');

/// جداول تُحدَّث صفوفٌ قديمة فيها (updated_at/last_modified_at) فتُمسح بالقيمة لا بالـrowid.
const _fullScan = {
  'products', 'parties', 'safes', 'accounts', 'sales_invoices', 'purchase_invoices', 'employees',
  'fixed_assets', 'shifts', 'customer_loyalty_points', 'manufacturing_orders', 'accounting_periods',
};

class Restamper {
  final _targets = <String, List<String>>{};
  var _updates = 0;
  int get updates => _updates;

  Future<void> init(AppDatabase db) async {
    final tabs = await db.customSelect("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'").get();
    for (final t in tabs) {
      final n = t.data['name'] as String;
      final cols = await db.customSelect('PRAGMA table_info("$n")').get();
      final dc = [
        for (final c in cols)
          if (_dateCol.hasMatch(c.data['name'] as String) && (c.data['type'] as String).toUpperCase().contains('INT')) c.data['name'] as String,
      ];
      if (dc.isNotEmpty) _targets[n] = dc;
    }
  }

  /// أعلى rowid لكل جدول مستهدف (يُؤخذ قبل بدء اليوم).
  Future<Map<String, int>> marks(AppDatabase db) async {
    final out = <String, int>{};
    for (final t in _targets.keys) {
      final r = await db.customSelect('SELECT COALESCE(MAX(rowid),0) AS m FROM "$t"').getSingle();
      out[t] = (r.data['m'] as num).toInt();
    }
    return out;
  }

  /// يحوّل نافذة الساعة الحقيقية [w0,w1] (ثوانٍ) إلى [s0, s0+span] في اليوم المحاكى.
  Future<void> apply(AppDatabase db, Map<String, int> marks, int w0, int w1, DateTime simStart, {int spanSeconds = 14 * 3600}) async {
    final s0 = simStart.millisecondsSinceEpoch ~/ 1000;
    final wall = (w1 - w0).clamp(1, 1 << 40);
    final scale = spanSeconds / wall;
    for (final e in _targets.entries) {
      final cols = e.value;
      final sets = [for (final c in cols) '"$c" = CASE WHEN "$c" BETWEEN $w0 AND $w1 THEN $s0 + CAST(("$c" - $w0) * $scale AS INTEGER) ELSE "$c" END'];
      final cond = [for (final c in cols) '"$c" BETWEEN $w0 AND $w1'].join(' OR ');
      final scan = _fullScan.contains(e.key);
      final where = scan ? '($cond)' : 'rowid > ${marks[e.key] ?? 0} AND ($cond)';
      final n = await db.customUpdate('UPDATE "${e.key}" SET ${sets.join(', ')} WHERE $where');
      _updates += n;
    }
    // فواتير البيع/الشراء: وقت الإنشاء = تاريخ الفاتورة (كما يحدث عملياً حين لا تأخير).
    for (final t in ['sales_invoices', 'purchase_invoices']) {
      if (_targets[t] == null) continue;
      await db.customUpdate('UPDATE "$t" SET created_at = invoice_date WHERE rowid > ${marks[t] ?? 0} AND invoice_date IS NOT NULL');
    }
  }
}
