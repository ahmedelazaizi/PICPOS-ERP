// الثوابت المالية على القاعدة الناتجة (قراءة فقط عبر package:sqlite3). تُستعمل من المشغّل ومن اختبار small.
// كل فحص يعيد InvResult: مرّ/فشل + قيم رقمية + أمثلة مخالفة (حتى 10).
// ignore_for_file: depend_on_referenced_packages
import 'package:sqlite3/sqlite3.dart';

class InvResult {
  InvResult(this.id, this.title, this.ok, this.detail, [this.samples = const []]);
  final String id;
  final String title;
  final bool ok;
  final String detail;
  final List<String> samples;
  Map<String, Object?> toJson() => {'id': id, 'title': title, 'ok': ok, 'detail': detail, if (samples.isNotEmpty) 'samples': samples};
}

const _eps = 0.01; // سماحية مجمّعة (قيم عشرية ثلاثية)

double _d(Object? v) => v == null ? 0 : (v as num).toDouble();

Database openEncrypted(String path, String rawKeyHex) {
  final db = sqlite3.open(path);
  db.execute('PRAGMA key = "x\'$rawKeyHex\'";');
  final cv = db.select('PRAGMA cipher_version;');
  if (cv.isEmpty) throw StateError('المحرّك المحمَّل ليس SQLCipher');
  db.select('SELECT count(*) FROM sqlite_master;');
  return db;
}

/// تعريف فرق الرصيد المخزَّن عن المحسوب — **الدالة الوحيدة** التي يقرأ منها INV-07 وINV-07s
/// (يثبّت ذلك test/structural/ledger_balance_single_definition_test): القيد المحتسَب هو
/// `is_posted=1 AND is_deleted=0` (بلا deleted_at)، والمقارنة عند 3 خانات **وبالإشارة نفسها**
/// (لا `b+g` ولا سماحية 0.01)، وتطابق `ledgerBalancesDiffer` في lib/services/balance_reconciliation_service.dart.
({List<Row> bad, double maxDiff, int accounts}) ledgerBalanceMismatches(Database db) {
  final rows = db.select('''
    SELECT a.id, a.code, a.balance bal, a.normal_balance nb,
      COALESCE((SELECT SUM(l.debit) - SUM(l.credit) FROM journal_entry_lines l JOIN journal_entries e ON e.id=l.entry_id
        WHERE l.account_id=a.id AND e.is_posted=1 AND e.is_deleted=0),0.0) gl FROM accounts a''');
  var maxDiff = 0.0;
  final bad = <Row>[];
  for (final r in rows) {
    final diff = (_d(r['bal']) - _d(r['gl'])).abs();
    if (diff > maxDiff) maxDiff = diff;
    if ((_d(r['bal']) * 1000).round() != (_d(r['gl']) * 1000).round()) bad.add(r);
  }
  return (bad: bad, maxDiff: maxDiff, accounts: rows.length);
}

/// تعريف انحراف رصيد الطرف (INV-03) — **بالإشارة** وبسماحية 0.001 (DEFECT-105: كان يقبل `b+g` فيمرّ رصيد معكوس).
/// اصطلاح التطبيق: حساب الطرف الفرعي يُقيَّد مديناً للعميل ودائناً للمورد، وgl = Σ(مدين−دائن) فيه:
///   • عميل (أو لا هذا ولا ذاك): parties.balance = +gl  (ذمة مدينة موجبة؛ SalesTransactionOrchestrator يضيف total−paid).
///   • مورد فقط: parties.balance = −gl (ما نَدينه له موجب؛ createPurchaseInvoice يضيف total−paid، DEFECT-099).
///   • عميل ومورد معاً: حساب واحد يجمع الاتجاهين ولا يمكن تحديد الإشارة من الصف وحده ⇒ تُقبل أي من الإشارتين
///     (استثناء مقصود ومعدود في النتيجة `ambiguous`)، أما القيمة فتُفحص بالسماحية نفسها.
/// يقرأ منها INV-03 وحده؛ وهي قابلة للاختبار على قاعدة مصغَّرة (test/tool/party_invariant_sign_test).
({List<Row> bad, int parties, int ambiguous}) partyBalanceMismatches(Database db) {
  final rows = db.select('''
    SELECT p.id, p.name, p.is_customer, p.is_supplier, ROUND(p.balance,3) bal, p.account_id,
      ROUND(COALESCE((SELECT SUM(l.debit-l.credit) FROM journal_entry_lines l JOIN journal_entries e ON e.id=l.entry_id
         WHERE l.account_id=p.account_id AND e.is_deleted=0 AND e.deleted_at IS NULL),0),3) gl
    FROM parties p WHERE p.deleted_at IS NULL AND p.account_id IS NOT NULL''');
  const tol = 0.001 + 1e-9; // سماحية 0.001 (والذيل العائم بعد ROUND(…,3) لا يُسقط فرق 0.001 الصحيح)
  final bad = <Row>[];
  var ambiguous = 0;
  for (final r in rows) {
    final b = _d(r['bal']);
    final g = _d(r['gl']);
    final isSup = r['is_supplier'] == 1;
    final isCus = r['is_customer'] == 1;
    final bool ok;
    if (isSup && isCus) {
      ambiguous++;
      ok = (b - g).abs() <= tol || (b + g).abs() <= tol;
    } else if (isSup) {
      ok = (b + g).abs() <= tol;
    } else {
      ok = (b - g).abs() <= tol;
    }
    if (b.isNaN || g.isNaN || !ok) bad.add(r);
  }
  return (bad: bad, parties: rows.length, ambiguous: ambiguous);
}

/// INV-07s وINV-07o (أ٢): تُستدعى من checkInvariants ومن مسبار الأداء وحدهما (استعلامات خفيفة).
List<InvResult> checkLedgerBalanceInvariants(Database db) {
  final out = <InvResult>[];
  // 7s) INV-07s (صارم): من [ledgerBalanceMismatches] نفسها، ويشترط أيضاً أكبر فرق < 0.0005.
  final m = ledgerBalanceMismatches(db);
  out.add(InvResult('INV-07s', 'رصيد الحساب المخزَّن = Σ(مدين−دائن) للقيود المحتسَبة (is_posted=1 وis_deleted=0) بالإشارة نفسها عند 3 خانات',
      m.bad.isEmpty && m.maxDiff < 0.0005, 'accounts=${m.accounts} mismatched=${m.bad.length} maxAbsDiff=${m.maxDiff.toStringAsExponential(3)}',
      [for (final r in m.bad.take(10)) 'acct ${r['code']} stored=${r['bal']} gl(d-c)=${r['gl']}']));  // 7o) INV-07o: سطور بلا قيد (شرط صيغة الجمع المغطّاة أ٢). يجب أن يكون 0.
  final orphans = db.select('SELECT count(*) c FROM journal_entry_lines l LEFT JOIN journal_entries e ON e.id=l.entry_id WHERE e.id IS NULL').first['c'] as int;
  out.add(InvResult('INV-07o', 'لا سطور قيد بلا قيد (يتامى)', orphans == 0, 'orphanLines=$orphans'));
  return out;
}

/// [expected] = أعداد متوقَّعة من تقرير التوليد: {'sales_invoices': n, 'purchase_invoices': n}.
List<InvResult> checkInvariants(Database db, {Map<String, int> expected = const {}}) {
  final out = <InvResult>[];
  String f(double v) => v.toStringAsFixed(3);

  // 1) توازن القيود: مجموع المدين = مجموع الدائن، وكل قيد على حدة.
  final tot = db.select('SELECT ROUND(COALESCE(SUM(l.debit),0),3) dr, ROUND(COALESCE(SUM(l.credit),0),3) cr, count(*) n '
      'FROM journal_entry_lines l JOIN journal_entries e ON e.id=l.entry_id WHERE e.is_deleted=0 AND e.deleted_at IS NULL').first;
  final unb = db.select('SELECT e.id, e.entry_number, e.reference_type, ROUND(SUM(l.debit)-SUM(l.credit),3) d FROM journal_entries e '
      'JOIN journal_entry_lines l ON l.entry_id=e.id WHERE e.is_deleted=0 AND e.deleted_at IS NULL '
      'GROUP BY e.id HAVING ABS(SUM(l.debit)-SUM(l.credit))>0.005 ORDER BY e.id LIMIT 10');
  final unbCount = db.select('SELECT count(*) c FROM (SELECT e.id FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id '
      'WHERE e.is_deleted=0 AND e.deleted_at IS NULL GROUP BY e.id HAVING ABS(SUM(l.debit)-SUM(l.credit))>0.005)').first['c'] as int;
  final gap = (_d(tot['dr']) - _d(tot['cr'])).abs();
  out.add(InvResult('INV-01', 'مجموع المدين = مجموع الدائن (كل القيود الحيّة)', gap <= _eps && unbCount == 0,
      'debit=${f(_d(tot['dr']))} credit=${f(_d(tot['cr']))} gap=${f(gap)} lines=${tot['n']} unbalancedEntries=$unbCount',
      [for (final r in unb) 'entry#${r['id']} ${r['entry_number']} ref=${r['reference_type']} diff=${r['d']}']));

  // 2) رصيد كل خزنة = مجموع حركاتها (receipt − payment) وآخر balance_after.
  final safes = db.select('''
    SELECT s.id, s.name, ROUND(s.balance,3) bal,
      ROUND(COALESCE((SELECT SUM(CASE WHEN t.transaction_type='receipt' THEN t.amount WHEN t.transaction_type IN ('payment','withdrawal') THEN -t.amount ELSE 0 END)
        FROM safe_transactions t WHERE t.safe_id=s.id AND t.deleted_at IS NULL),0),3) mv,
      (SELECT ROUND(t2.balance_after,3) FROM safe_transactions t2 WHERE t2.safe_id=s.id ORDER BY t2.id DESC LIMIT 1) last_after,
      (SELECT group_concat(DISTINCT transaction_type) FROM safe_transactions t3 WHERE t3.safe_id=s.id) types
    FROM safes s WHERE s.deleted_at IS NULL ORDER BY s.id''');
  final badSafes = [for (final r in safes) if ((_d(r['bal']) - _d(r['mv'])).abs() > _eps) r];
  final badAfter = [for (final r in safes) if (r['last_after'] != null && (_d(r['bal']) - _d(r['last_after'])).abs() > _eps) r];
  out.add(InvResult('INV-02', 'رصيد كل خزنة = مجموع حركاتها', badSafes.isEmpty,
      'safes=${safes.length} mismatched=${badSafes.length}',
      [for (final r in badSafes.take(10)) 'safe#${r['id']} ${r['name']} balance=${r['bal']} movements=${r['mv']} types=${r['types']}']));
  out.add(InvResult('INV-02b', 'رصيد الخزنة = balance_after لآخر حركة', badAfter.isEmpty, 'mismatched=${badAfter.length}',
      [for (final r in badAfter.take(10)) 'safe#${r['id']} ${r['name']} balance=${r['bal']} last_after=${r['last_after']}']));

  // 2c) الخزنة مقابل حسابها في الأستاذ (حين يكون لها linked_account_id).
  final safeGl = db.select('''
    SELECT s.id, s.name, ROUND(s.balance,3) bal, a.code,
      ROUND(COALESCE((SELECT SUM(l.debit-l.credit) FROM journal_entry_lines l JOIN journal_entries e ON e.id=l.entry_id
         WHERE l.account_id=s.linked_account_id AND e.is_deleted=0 AND e.deleted_at IS NULL),0),3) gl
    FROM safes s JOIN accounts a ON a.id=s.linked_account_id WHERE s.deleted_at IS NULL''');
  final badGl = [for (final r in safeGl) if ((_d(r['bal']) - _d(r['gl'])).abs() > _eps) r];
  out.add(InvResult('INV-02c', 'رصيد الخزنة = رصيد حسابها في الأستاذ (للمربوطة بحساب)', badGl.isEmpty,
      'linkedSafes=${safeGl.length} mismatched=${badGl.length}',
      [for (final r in badGl.take(10)) 'safe#${r['id']} ${r['name']} acct=${r['code']} balance=${r['bal']} gl=${r['gl']}']));

  // 3) رصيد كل طرف = مجموع قيوده على حسابه الفرعي (عميل: مدين−دائن؛ مورد: −(دائن−مدين)).
  // DEFECT-105: بالإشارة (عميل +gl، مورد −gl) وبسماحية 0.001 — من [partyBalanceMismatches] الواحدة.
  final pm = partyBalanceMismatches(db);
  final badParties = pm.bad;
  out.add(InvResult('INV-03', 'رصيد كل طرف = مجموع قيوده بإشارته (عميل +، مورد −) عند 0.001', badParties.isEmpty,
      'parties=${pm.parties} mismatched=${badParties.length} signAmbiguousDual=${pm.ambiguous}',
      [for (final r in badParties.take(10)) 'party#${r['id']} ${r['name']} balance=${r['bal']} gl=${r['gl']} cust=${r['is_customer']} sup=${r['is_supplier']}']));

  // 4) المخزون: current_stock = مجموع أرصدة المستودعات = مجموع حركات المخزون.
  final stock = db.select('''
    SELECT p.id, p.code, ROUND(p.current_stock,3) cs,
      ROUND(COALESCE((SELECT SUM(b.quantity) FROM inventory_balances b WHERE b.product_id=p.id),0),3) bal,
      ROUND(COALESCE((SELECT SUM(m.quantity) FROM stock_movements m WHERE m.product_id=p.id AND m.deleted_at IS NULL),0),3) mv
    FROM products p WHERE p.deleted_at IS NULL''');
  final badStock = [for (final r in stock) if ((_d(r['cs']) - _d(r['bal'])).abs() > _eps || (_d(r['cs']) - _d(r['mv'])).abs() > _eps) r];
  out.add(InvResult('INV-04', 'مخزون كل صنف = مجموع أرصدة المستودعات = مجموع حركاته', badStock.isEmpty,
      'products=${stock.length} mismatched=${badStock.length}',
      [for (final r in badStock.take(10)) '${r['code']} current=${r['cs']} balances=${r['bal']} movements=${r['mv']}']));

  // 5) قيمة المخزون: Σ(مجموع الحركات × المتوسط المرجّح) مقابل Σ current_stock×cost_price ومقابل حساب المخزون في الأستاذ.
  final val = db.select('SELECT ROUND(COALESCE(SUM(current_stock*cost_price),0),3) v FROM products WHERE deleted_at IS NULL').first['v'];
  final mvVal = db.select('''SELECT ROUND(COALESCE(SUM(t.q*p.cost_price),0),3) v FROM
      (SELECT product_id, SUM(quantity) q FROM stock_movements WHERE deleted_at IS NULL GROUP BY product_id) t JOIN products p ON p.id=t.product_id''').first['v'];
  final invAcct = db.select("SELECT ROUND(COALESCE(SUM(l.debit-l.credit),0),3) v FROM journal_entry_lines l JOIN journal_entries e ON e.id=l.entry_id "
      "JOIN accounts a ON a.id=l.account_id WHERE e.is_deleted=0 AND e.deleted_at IS NULL AND a.code LIKE '113%'").first['v'];
  final dv = (_d(val) - _d(mvVal)).abs();
  out.add(InvResult('INV-05', 'قيمة المخزون = مجموع الحركات × المتوسط المرجّح', dv <= _eps * 10,
      'Σstock×wac=${f(_d(val))} Σmovements×wac=${f(_d(mvVal))} gap=${f(dv)}; GL inventory(113*)=${f(_d(invAcct))} (مرجعي)'));
  final glGap = (_d(val) - _d(invAcct)).abs();
  out.add(InvResult('INV-05b', 'قيمة المخزون (Σ الكمية×التكلفة) ≈ حساب المخزون 113* في الأستاذ', glGap <= 1.0 + _d(val).abs() * 0.0005,
      'stockValue=${f(_d(val))} glInventory=${f(_d(invAcct))} gap=${f(glGap)}'));

  // 5c) R11 (DEFECT-096 / DEFECT-028 المرحلة B): رصيد كل حساب مخزون = Σ(الكمية×التكلفة) لأصناف نوعه.
  // قبل المرحلة B كان COGS يدائن 1136 لكل الأنواع فينزاح 1131/1134 ويصير 1136 سالباً رغم صحة المجموع (INV-05b).
  const typeAccounts = {
    'raw_material': '1131',
    'packaging': '1132',
    'semi_finished': '1139',
    'finished_goods': '1134',
  };
  final r11Bad = <String>[];
  for (final code in [...typeAccounts.values, '1136']) {
    final types = typeAccounts.entries.where((e) => e.value == code).map((e) => "'${e.key}'").toList();
    final cond = code == '1136' ? "product_type NOT IN (${typeAccounts.keys.map((k) => "'$k'").join(',')})" : 'product_type IN (${types.join(',')})';
    final v = _d(db.select("SELECT ROUND(COALESCE(SUM(current_stock*cost_price),0),3) v FROM products WHERE deleted_at IS NULL AND track_inventory=1 AND $cond").first['v']);
    final g = _d(db.select("SELECT ROUND(COALESCE(SUM(l.debit-l.credit),0),3) v FROM journal_entry_lines l JOIN journal_entries e ON e.id=l.entry_id "
        "JOIN accounts a ON a.id=l.account_id WHERE e.is_deleted=0 AND e.deleted_at IS NULL AND a.code='$code'").first['v']);
    if ((v - g).abs() > 1.0 + v.abs() * 0.0005) r11Bad.add('$code value=${f(v)} gl=${f(g)} gap=${f(v - g)}');
  }
  out.add(InvResult('INV-11', 'R11: رصيد كل حساب مخزون = قيمة أصناف نوعه (1131/1132/1139/1134/1136)', r11Bad.isEmpty,
      'mismatchedAccounts=${r11Bad.length}', r11Bad));
  // 5d) INV-12 (DEFECT-028 المرحلة C): ناتج تشفية أو زيادة جرد دخل بتكلفة وحدة موجبة
  // لا يبقى بـcost_price = 0 وله رصيد (كان cost_price لا يُحدَّث فيُضطر البيع لإنقاذ بمتوسط المستودع).
  final zeroWac = db.select('''SELECT p.code, p.current_stock cs FROM products p
      WHERE p.deleted_at IS NULL AND p.track_inventory=1 AND p.cost_price=0 AND p.current_stock>0
        AND EXISTS (SELECT 1 FROM stock_movements m WHERE m.product_id=p.id AND m.deleted_at IS NULL
          AND m.movement_type IN ('butchery_in','cycle_count','adjustment') AND m.quantity>0 AND m.unit_cost>0)
      LIMIT 10''');
  out.add(InvResult('INV-12', 'نواتج التشفية/زيادات الجرد بتكلفة موجبة تُحدّث cost_price (لا صنف برصيد وتكلفة صفر)', zeroWac.isEmpty,
      'zeroWacWithPositiveInflowCost=${zeroWac.length}', [for (final r in zeroWac) '${r['code']} stock=${r['cs']}']));
  // 6) أعداد الفواتير = المتوقع من المولّد (+ لا تكرار أرقام).
  for (final t in ['sales_invoices', 'purchase_invoices']) {
    final n = db.select('SELECT count(*) c FROM $t').first['c'] as int;
    final dup = db.select('SELECT count(*) c FROM (SELECT invoice_number FROM $t GROUP BY invoice_number HAVING count(*)>1)').first['c'] as int;
    final exp = expected[t];
    out.add(InvResult('INV-06-$t', 'عدد $t = المتوقع ولا أرقام مكررة', (exp == null || exp == n) && dup == 0, 'count=$n expected=${exp ?? '—'} duplicateNumbers=$dup'));
  }
  // 6b) فواتير البيع: مجموع المدفوع ≤ الإجمالي، ولا فاتورة بإجمالي سالب.
  final badInv = db.select('SELECT id, invoice_number, total, paid FROM sales_invoices WHERE total < -0.001 OR paid < -0.001 OR paid > total + 0.011 LIMIT 10');
  out.add(InvResult('INV-06b', 'لا فاتورة بيع بإجمالي/مدفوع شاذ (سالب أو مدفوع > إجمالي)', badInv.isEmpty, 'bad=${badInv.length}',
      [for (final r in badInv) '#${r['id']} ${r['invoice_number']} total=${r['total']} paid=${r['paid']}']));

  // 13) CASH-1 (قرار المالك): لا باقٍ على بيعٍ بلا عميل أو على «عميل نقدي»، ولا رصيدَ عليه — بفلسٍ واحد.
  final cashDue = db.select('''SELECT i.id, i.invoice_number, i.total, i.paid FROM sales_invoices i
      LEFT JOIN parties p ON p.id=i.customer_id
      WHERE i.is_deleted=0 AND COALESCE(i.sale_type,'default')<>'return'
        AND (i.customer_id IS NULL OR p.system_role='cash_customer')
        AND i.total-i.paid-COALESCE(i.rounding_adjustment,0) > 0.0005 ORDER BY i.id''');
  final cashBal = db.select("SELECT id, balance FROM parties WHERE system_role='cash_customer' AND ABS(balance)>0.0005");
  out.add(InvResult('INV-13', 'لا باقٍ على العميل النقدي (فواتير بلا عميل أو عليه، ورصيده صفر)', cashDue.isEmpty && cashBal.isEmpty,
      'underpaid=${cashDue.length} nonZeroCashParty=${cashBal.length}', [
    for (final r in cashDue.take(10)) '#${r['id']} ${r['invoice_number']} total=${r['total']} paid=${r['paid']}',
    for (final r in cashBal) 'party#${r['id']} balance=${r['balance']}',
  ]));

  // 7) رصيد الحساب المخزَّن = مجموع قيوده. كان يستثني is_deleted/deleted_at ولا يفحص is_posted، بسماحية 0.01،
  // ويقبل أي إشارة (b+g) فيمرّ رصيد معكوس. صار بالتعريف الصارم نفسه (ledgerBalanceMismatches)، ويبقى INV-07s بجواره.
  final m7 = ledgerBalanceMismatches(db);
  out.add(InvResult('INV-07', 'رصيد الحساب المخزَّن = مجموع قيوده (بالتعريف الصارم: محتسَب، 3 خانات، بالإشارة)', m7.bad.isEmpty,
      'accounts=${m7.accounts} mismatched=${m7.bad.length}',
      [for (final r in m7.bad.take(10)) 'acct ${r['code']} stored=${r['bal']} gl(d-c)=${r['gl']} normal=${r['nb']}']));
  out.addAll(checkLedgerBalanceInvariants(db));

  // 8) سلامة: integrity_check + foreign_key_check.
  final ic = db.select('PRAGMA integrity_check').map((r) => r.values.first.toString()).toList();
  out.add(InvResult('INV-08', 'integrity_check نظيف', ic.length == 1 && ic.first == 'ok', ic.take(5).join(' | ')));
  final fk = db.select('PRAGMA foreign_key_check');
  final byTable = <String, int>{};
  for (final r in fk) {
    final k = '${r['table']}->${r['parent']}';
    byTable[k] = (byTable[k] ?? 0) + 1;
  }
  out.add(InvResult('INV-09', 'foreign_key_check نظيف', fk.isEmpty, 'violations=${fk.length}', [for (final e in byTable.entries.take(10)) '${e.key}: ${e.value}']));
  // 10) سلامة إعادة التأريخ: لا صفوف عمل مؤرَّخة بزمن التوليد الحقيقي (اليوم فأحدث) في الجداول الأساسية.
  final dn = DateTime.now();
  final todayStart = DateTime(dn.year, dn.month, dn.day).millisecondsSinceEpoch ~/ 1000;
  const dateCols = {
    'sales_invoices': ['invoice_date', 'created_at'],
    'purchase_invoices': ['invoice_date', 'created_at'],
    'journal_entries': ['entry_date'], // created_at لقيد إقفال السنة يُنشأ بعد الحلقة بزمن حقيقي (سلوك التطبيق)
    'safe_transactions': ['created_at'],
    'stock_movements': ['created_at'],
    'shifts': ['start_time', 'end_time'],
  };
  final leftovers = <String>[];
  dateCols.forEach((tbl, cols) {
    for (final c in cols) {
      final n = db.select('SELECT count(*) c FROM "$tbl" WHERE "$c" >= ?', [todayStart]).first['c'] as int;
      if (n > 0) leftovers.add('$tbl.$c: $n');
    }
  });
  out.add(InvResult('INV-10', 'لا تواريخ عمل بزمن التوليد الحقيقي (إعادة التأريخ كاملة)', leftovers.isEmpty, 'leftovers=${leftovers.length}', leftovers));
  return out;
}
