// المُخصِّص المعتمد الوحيد لأرقام المستندات التسلسلية غير الفواتير (NUM-*).
//
// لماذا ملفٌّ مستقلّ: `database.dart` بلا هامش نموّ (سقف حجم الملفات)، وهذا
// المنطق يلزم أن يشاركه كلُّ مُولِّدٍ جديد (قيود اليومية، أوامر البيع/الشراء،
// أوامر التصنيع، تحويلات المخزون، سندات المخزون) بدل أن يعيد كلٌّ منها اختراع
// `count(*)+1` أو «أكبر لاحقة + 1» بلا قفل.
//
// ═══ العقد ═══
// • العدّاد صفٌّ في `document_sequences(prefix, next_value)` — لا تغيير مخطط.
// • التخصيص داخل معاملة (تصير نقطة حفظ SAVEPOINT إن استُدعي داخل معاملة
//   المُستدعي، فيُتراجَع عنه معها ولا تنشأ فجوة عند فشل الإدخال التالي).
// • أول استعمال للمفتاح: البذرة = أكبر لاحقة رقمية قائمة + 1 (لا COUNT) —
//   فمستندات قديمة ذات أرقامٍ قائمة لا تتكرّر أبداً.
// • الرقم المخصَّص لا يُعاد استعماله بعد حذف/إلغاء المستند (العدّاد لا يتراجع).
// • `isTaken`: حارسٌ دفاعيٌّ — لو وُجد مستندٌ بالرقم نفسه (صفوف جاءت بالمزامنة
//   أو أُدخلت يدوياً) يُتخطّى إلى التالي بدل إصدار مكرَّر.
//
// ═══ PostgreSQL (لم يُختبر هنا — راجع numbering_audit.md §PG) ═══
// • `INSERT … ON CONFLICT (prefix) DO NOTHING` يعمل على SQLite ≥ 3.24 وPG
//   معاً؛ فخسارةُ سباق «أول استعمال» ليست خطأً.
// • على PG يُؤخذ `FOR UPDATE` على صفّ العدّاد قبل قراءته (READ COMMITTED
//   لا يسلسل القراءة-ثم-الكتابة وحده — قِيس تصادمٌ 100% في مُولِّد الفواتير
//   قبل هذا القفل، `database_numbering.dart:75-96`).
// • كل الاستعلامات بعلامات `?` الخام نفسها التي يستعملها مُولِّد الفواتير.
import 'package:drift/drift.dart' show Variable;

import '../../core/utils/document_number_utils.dart';
import 'database.dart';

/// أقصى عدد خانات للاحقة تُعدّ «رقماً تسلسلياً». لاحقةٌ أطول (طابع زمني
/// `TRF-1738000000000` القديم) تُهمَل في البذرة وإلا قفز العدّاد إلى 13 خانة.
const int kMaxSerialDigits = 9;

/// يخصّص الرقم التالي لـ[sequenceKey] ويُعيده عدداً صحيحاً.
///
/// [seedMax]: أكبر لاحقة قائمة (0 إن لا شيء) — تُستدعى **فقط** عند غياب صفّ
/// العدّاد. [isTaken]: هل الرقم `n` محجوز لمستندٍ قائم؟ (اختياري).
Future<int> allocateDocumentSequence(
  AppDatabase db,
  String sequenceKey, {
  required Future<int> Function() seedMax,
  Future<bool> Function(int n)? isTaken,
}) {
  return db.transaction(() async {
    Future<int?> readNext() async {
      final rows = await db.customSelect(
        'SELECT next_value AS v FROM document_sequences WHERE prefix = ?',
        variables: [Variable.withString(sequenceKey)],
      ).get();
      if (rows.isEmpty) return null;
      return (rows.first.data['v'] as num).toInt();
    }

    if (await readNext() == null) {
      final seed = (await seedMax()) + 1;
      await db.customStatement(
        'INSERT INTO document_sequences (prefix, next_value) VALUES (?, ?) '
        'ON CONFLICT (prefix) DO NOTHING',
        [sequenceKey, seed],
      );
    }
    if (db.isPostgres) {
      await db.customStatement(
        'SELECT 1 FROM document_sequences WHERE prefix = ? FOR UPDATE',
        [sequenceKey],
      );
    }
    var n = (await readNext()) ?? 1;
    if (isTaken != null) {
      for (var i = 0; i < 1000 && await isTaken(n); i++) {
        n++;
      }
    }
    await db.customStatement(
      'UPDATE document_sequences SET next_value = ? WHERE prefix = ?',
      [n + 1, sequenceKey],
    );
    return n;
  });
}

/// أكبر لاحقة رقمية تسلسلية بين قيم [column] في [table] التي تبدأ بـ[prefix].
/// [table]/[column] ثوابتُ المُستدعي (لا مدخلات مستخدم).
Future<int> maxSerialTail(
  AppDatabase db,
  String table,
  String column,
  String prefix,
) async {
  final rows = await db.customSelect(
    'SELECT $column AS n FROM $table WHERE $column LIKE ?',
    variables: [Variable.withString('$prefix%')],
  ).get();
  final numbers = <String>[
    for (final r in rows)
      if (r.data['n'] is String &&
          (r.data['n'] as String).length - prefix.length <= kMaxSerialDigits)
        r.data['n'] as String,
  ];
  return maxNumericSuffix(numbers, prefix);
}

/// هل [number] موجودٌ في [column] من [table]؟
Future<bool> documentNumberExists(
  AppDatabase db,
  String table,
  String column,
  String number,
) async {
  final rows = await db.customSelect(
    'SELECT 1 AS x FROM $table WHERE $column = ? LIMIT 1',
    variables: [Variable.withString(number)],
  ).get();
  return rows.isNotEmpty;
}

/// يخصّص ويُنسّق رقم مستند: `<prefix><n مبطَّناً بالأصفار حتى width>`.
///
/// [sequenceKey] افتراضياً = [prefix]. يجب استدعاؤه داخل معاملة الإدخال
/// ليُتراجَع عن العدّاد مع المستند.
Future<String> allocateDocumentNumber(
  AppDatabase db, {
  required String prefix,
  required String table,
  required String column,
  int width = 0,
  String? sequenceKey,
  // عدّادٌ يبدأ من هذا الحدّ بدل مسح الجدول (مثلاً عدّاد يوميّ يبدأ من 1 مع
  // بقاء حارس `isTaken` ضدّ أرقام شهرٍ سابق بالبادئة نفسها).
  int? seedMaxOverride,
}) async {
  String fmt(int n) => '$prefix${n.toString().padLeft(width, '0')}';
  final n = await allocateDocumentSequence(
    db,
    sequenceKey ?? prefix,
    seedMax: () async =>
        seedMaxOverride ?? await maxSerialTail(db, table, column, prefix),
    isTaken: (n) => documentNumberExists(db, table, column, fmt(n)),
  );
  return fmt(n);
}

/// رقمُ جلسة الطاولة التالي (`table_orders.session_no`): لا يعود ولو أُلغيت
/// الجلسة. يُنادى داخل معاملة فتح الطلب، على الرئيسي أو المستقلّ. مرجعٌ يُقال
/// للضيف وليس سرّاً.
Future<String> nextTableSessionNo(AppDatabase db) => allocateDocumentNumber(
      db,
      prefix: '',
      sequenceKey: 'TABLE-SESSION',
      table: 'table_orders',
      column: 'session_no',
    );

/// معاينةٌ **لا تخصّص**: الرقم الذي كان سيُمنح الآن (بلا تقدّم عدّاد). تُستعمل
/// كتلميحٍ على جهاز عميل لا يُدخل المستند محلياً (الخادم هو من يخصّص).
Future<String> peekDocumentNumber(
  AppDatabase db, {
  required String prefix,
  required String table,
  required String column,
  int width = 0,
  String? sequenceKey,
}) async {
  final rows = await db.customSelect(
    'SELECT next_value AS v FROM document_sequences WHERE prefix = ?',
    variables: [Variable.withString(sequenceKey ?? prefix)],
  ).get();
  var n = rows.isEmpty
      ? (await maxSerialTail(db, table, column, prefix)) + 1
      : (rows.first.data['v'] as num).toInt();
  String fmt(int v) => '$prefix${v.toString().padLeft(width, '0')}';
  for (var i = 0; i < 1000 && await documentNumberExists(db, table, column, fmt(n)); i++) {
    n++;
  }
  return fmt(n);
}
