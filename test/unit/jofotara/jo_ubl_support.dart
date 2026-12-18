// أدوات مشتركة لاختبارات د3: رموز XML منسَّقة، مقارنة مقطع الدليل كمتتالية
// مرتَّبة، شجرة XML صغيرة، ونماذج الفواتير المبنية من أمثلة الدليل F1-F8.
import 'dart:convert';
import 'dart:io';

import 'package:picpos_erp/services/e_invoicing/jofotara/jo_amount.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_invoice_model.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_type_code.dart';

const fragmentsPath = 'test/fixtures/jofotara/guide_ubl_fragments.json';

JoAmount a(String s) => JoAmount.parse(s);

Map<String, dynamic> loadJson(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

/// أسطر مقطع الدليل `id` كما هي.
List<String> fragmentLines(String id) {
  final f = (loadJson(fragmentsPath)['fragments'] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .firstWhere((e) => e['id'] == id);
  return (f['lines'] as List<dynamic>).cast<String>();
}

final _tok = RegExp(r'<[^<>]+>|[^<>]+');
final _num = RegExp(r'^-?\d+(\.\d+)?$');

/// رموز منسَّقة: الوسوم بمسافات مطوية، والنصوص مقصوصة، والأرقام بصيغة
/// واحدة (الدليل يكتب 33.00 وغيره 33.000)، وتُحذف الفراغات وزخرف `==➔`.
List<String> xmlTokens(String s) {
  final out = <String>[];
  for (final m in _tok.allMatches(s)) {
    var t = m.group(0)!;
    if (t.startsWith('<')) {
      t = t.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'\s+>$'), '>');
    } else {
      t = t.trim();
      if (t.isEmpty || RegExp(r'^[=➔\s]+$').hasMatch(t)) continue;
      if (_num.hasMatch(t)) t = JoAmount.parse(t).toString();
    }
    out.add(t);
  }
  return out;
}

/// رموز مقطع الدليل: يُحذف النص قبل أول وسم وبعد آخر وسم (عناوين الدليل).
List<String> fragmentTokens(String id) {
  final t = xmlTokens(fragmentLines(id).join('\n'));
  while (t.isNotEmpty && !t.first.startsWith('<')) {
    t.removeAt(0);
  }
  while (t.isNotEmpty && !t.last.startsWith('<')) {
    t.removeLast();
  }
  return t;
}

/// أول رمز من [needle] غير موجود بترتيبه في [hay]، أو `null` إن وردت كلها.
String? firstMissing(List<String> needle, List<String> hay) {
  var i = 0;
  for (final n in needle) {
    while (i < hay.length && hay[i] != n) {
      i++;
    }
    if (i == hay.length) return n;
    i++;
  }
  return null;
}

/// عنصر في شجرة XML الصغيرة.
final class X {
  X(this.name, this.attrs);
  final String name;
  final Map<String, String> attrs;
  final List<X> kids = [];
  String text = '';

  Iterable<X> all(String n) sync* {
    for (final k in kids) {
      if (k.name == n) yield k;
      yield* k.all(n);
    }
  }

  X? first(String n) => all(n).isEmpty ? null : all(n).first;
  X child(String n) => kids.firstWhere((k) => k.name == n);
}

String unescapeXml(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

/// يحلّل الخرج؛ يرفع [FormatException] إن لم تتوازن الوسوم.
X parseXml(String xml) {
  final root = X('#', {});
  final st = <X>[root];
  for (final m in _tok.allMatches(xml)) {
    final t = m.group(0)!;
    if (t.startsWith('</')) {
      final n = t.substring(2, t.length - 1).trim();
      if (st.length < 2 || st.last.name != n) throw FormatException('close $n');
      st.removeLast();
    } else if (t.startsWith('<')) {
      final inner = t.substring(1, t.length - 1);
      final name = inner.split(RegExp(r'\s'))[0];
      final at = <String, String>{};
      for (final am in RegExp(r'([\w:]+)="([^"]*)"').allMatches(inner)) {
        at[am.group(1)!] = unescapeXml(am.group(2)!);
      }
      final e = X(name, at);
      st.last.kids.add(e);
      st.add(e);
    } else if (t.trim().isNotEmpty) {
      st.last.text += unescapeXml(t);
    }
  }
  if (st.length != 1) throw const FormatException('unbalanced');
  return root.kids.single;
}

final instantAmman = DateTime.utc(2023, 10, 30, 9); // 12:00 بتوقيت عمّان

const seller = JoSeller(
    tin: '12345678', registeredName: 'ال رشكة الفنية لبيع المستلزمات', incomeSourceSeq: '9932895');
const buyer = JoBuyer(
    name: 'أحمد محمد', idScheme: 'TN', idValue: '555555', postalCode: '1234', phone: '777888999');
const uuid1 = '0043e15e-740b-4e1b-889d-504afdb1d1d';
const uuid2 = '8055b137-a128-46d6-9421-8c2a6de57465';
const reason = 'تم الارجاع بسبب خلل في المنتج';

JoLine _l(int id, String n, String q, String p, String d, JoTaxCategory c, String r) => JoLine(
    lineId: id, name: n, qty: a(q), unitPriceExTax: a(p), discount: a(d), category: c, ratePct: a(r));

/// أسطر F3 (الدخل): 116 − 7.
List<JoLine> incomeLines() => [
      _l(1, 'Biscuit', '33', '2', '2', JoTaxCategory.s, '0'),
      _l(2, 'Choclate', '10', '5', '5', JoTaxCategory.s, '0'),
    ];

/// أسطر F7 (العامة): S 7% وZ 0%.
List<JoLine> generalLines({String secondRate = '0', JoTaxCategory second = JoTaxCategory.z}) => [
      _l(1, 'Biscuit', '33', '2', '2', JoTaxCategory.s, '7'),
      _l(2, 'Choclate', '10', '5', '0', second, secondRate),
    ];

JoInvoiceModel model({
  String id = 'EIN00001',
  String uuid = uuid1,
  int icv = 1,
  DateTime? at,
  JoTaxpayerKind tp = JoTaxpayerKind.income,
  JoInvoiceKind kind = JoInvoiceKind.local,
  JoPayment pay = JoPayment.cash,
  List<JoLine>? lines,
  JoBuyer b = buyer,
  JoSeller s = seller,
  String? note = 'ملاحظات',
  String currency = 'JOD',
  JoReturnRef? ref,
}) =>
    JoInvoiceModel(
      id: id,
      uuid: uuid,
      icv: icv,
      issuedAt: at ?? instantAmman,
      taxpayer: tp,
      kind: kind,
      payment: pay,
      seller: s,
      buyer: b,
      lines: lines ?? (tp == JoTaxpayerKind.income ? incomeLines() : generalLines()),
      note: note,
      currency: currency,
      returnRef: ref,
    );
