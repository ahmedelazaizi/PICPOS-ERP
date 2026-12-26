part of '../client_write_interceptor.dart';

/// LAN-3 — نقدٌ في الصندوق الصادر لم يصل المضيفَ بعد: سندُ قبضٍ أو صرف، و(BLK-1، م-5)
/// بيعٌ نقديّ ومرتجعُه وتحصيلُ فاتورةٍ ومصروفٌ وشراءٌ نقديّ.
///
/// **لماذا يخصّ الورديّة:** المضيفُ وحدَه يقيّد فرقَ الإقفال، ومتوقَّعُه من حركات
/// خزائنه هو. ما في الصندوق ليس بينها، ومالُه في الدرج (أو خرج منه): يُقفَل
/// اليومُ بفائضٍ بقدره، ثم يصل غداً فيُقيَّد المالُ ثانيةً وتعجز ورديّةُ غد.
class UnsentVoucher {
  UnsentVoucher._(this.item)
      : payload = jsonDecode(item.payload) as Map<String, dynamic>;

  final SyncOutboxItem item;
  final Map<String, dynamic> payload;

  /// الحركةُ النقديّة في صفّ الصندوق الصادر [item]، أو `null` لما لا يمسّ نقداً.
  static UnsentVoucher? of(SyncOutboxItem item) {
    if (!_tables.contains(item.targetTable)) return null;
    final v = UnsentVoucher._(item);
    return v._isVoucher || v.amount > 0 ? v : null;
  }

  static const _tables = [
    kVoucherOutboxTable,
    'sales',
    'sales_returns',
    'sales_exchanges',
    'purchases',
    'expenses',
    'receipts',
  ];

  bool get _isVoucher => item.targetTable == kVoucherOutboxTable;
  bool get _refused => item.status == 'dead_letter';

  static double _num(Object? v) => (v as num? ?? 0).toDouble();

  /// ما مسّ الدرجَ من مستندٍ مدفوع: جزؤه النقديّ، بلا بنكٍ ولا كليك.
  static double _cashOf(Object? doc) {
    if (doc is! Map) return 0;
    final paid = _num(doc['paid']).abs();
    final cash = _num(doc['cashAmount']).abs();
    // المقبوضُ قد يزيد على الفاتورة، والباقي رُدّ.
    if (cash > 0) return cash > paid && paid > 0 ? paid : cash;
    final method = doc['paymentMethod'] as String?;
    if (method == 'click' || isBankPaymentMethod(method)) return 0;
    final rest =
        paid - _num(doc['bankAmount']).abs() - _num(doc['clickAmount']).abs();
    return rest > 0 ? rest : 0;
  }

  double get amount {
    if (_isVoucher) return _num(payload['amount']);
    if (item.targetTable == 'sales' && item.operation == 'payment') {
      return _num(payload['amount']);
    }
    // إلغاءُ مستندٍ أو تعديلُه لا يحمل مبلغَه.
    if (item.operation != 'insert') return 0;
    switch (item.targetTable) {
      case 'expenses' || 'receipts':
        return _num(payload['amount']);
      case 'sales_exchanges':
        final back = (payload['returnLegs'] as List? ?? const [])
            .fold<double>(0, (sum, leg) => sum + _cashOf(leg));
        return (_cashOf(payload['sale']) - back).abs();
      default:
        return _cashOf(payload);
    }
  }

  /// «بيع نقدي 6.960 — INV-7»، «سند قبض 1000.000 — اسم العميل»؛ وبلا طرفٍ فالبيان.
  String get title {
    final kind = switch (item.targetTable) {
      'sales' when item.operation == 'payment' => tr('تحصيل فاتورة'),
      'sales' when payload['saleType'] == 'return' => tr('مرتجع نقدي'),
      'sales' => tr('بيع نقدي'),
      'sales_returns' => tr('مرتجع نقدي'),
      'sales_exchanges' => tr('استبدال'),
      'purchases' => tr('شراء نقدي'),
      'expenses' => tr('مصروف'),
      'receipts' => tr('سند قبض'),
      _ => payload['kind'] == 'receipt' ? tr('سند قبض') : tr('سند صرف'),
    };
    final shown = amount.toStringAsFixed(AppConstants.decimalPlaces);
    final who = '${payload['invoiceNumber'] ?? payload['partyName'] ?? payload['description'] ?? ''}'
        .trim();
    return who.isEmpty ? '$kind $shown' : '$kind $shown — $who';
  }

  String get _refusal {
    final why = outboxReasonText(item.lastError ?? '');
    final said = tr('رفضه الجهاز الرئيسي.');
    return why.isEmpty ? '$title: $said' : '$title: $said $why';
  }

  Future<bool> _awaitsInvoice(AppDatabase db) async =>
      await ClientAllocationWire.awaitsInvoice(
          db, payload['allocations'] as List? ?? const []);

  /// النقدُ غيرُ المرسَل في درج [shift]: صاحبُه صاحبُ الورديّة، أو خزنتُه من
  /// أدراجها. البنكُ والشيكُ لا يدخلان عدَّ الدرج، ولا ما رُفض قبل فتحها.
  static Future<List<UnsentVoucher>> _inDrawer(
      AppDatabase db, Shift shift) async {
    final rows = await (db.select(db.syncOutbox)
          ..where((o) =>
              o.targetTable.isIn(_tables) & o.status.equals('synced').not())
          ..orderBy([(o) => OrderingTerm.asc(o.id)]))
        .get();
    if (rows.isEmpty) return const [];
    final scope = await db.computeShiftDrawerScope(
        shift, shift.endTime ?? DateTime.now());
    final cash = {
      for (final s in await (db.select(db.safes)
            ..where((s) => s.safeType.equals('cash')))
          .get())
        s.id,
    };
    bool moves(UnsentVoucher v) {
      if (v._refused && v.item.createdAt.isBefore(shift.startTime)) return false;
      final safe = v.payload['safeId'] ?? v.payload['cashSafeId'];
      return v.payload['paperType'] != 'cheque' &&
          (scope.drawerSafeIds.contains(safe) ||
              (v.payload['userId'] == shift.userId &&
                  (safe == null || cash.contains(safe))));
    }

    return rows.map(of).nonNulls.where(moves).toList();
  }

  /// بيعٌ خرج إلى المضيف ولم يأتِ ردُّه: ليس في الصندوق بعد، ومالُه في الدرج.
  static bool get _onTheWire =>
      ClientAllocationWire._sending.any((p) => _cashOf(p) > 0);

  static Future<(AppDatabase, Shift)?> _clientShift(int shiftId) async {
    final db = _CwiCoreSupport.database;
    if (db == null ||
        !SyncInterceptor.isClientMode ||
        WriteRouter.isMirrorActive ||
        WriteRouter.isWebClient) {
      return null;
    }
    final shift = await (db.select(db.shifts)
          ..where((s) => s.id.equals(shiftId)))
        .getSingleOrNull();
    return shift == null ? null : (db, shift);
  }

  /// قبل إقفال الورديّة [shiftId] من هذا الجهاز. يرمي [ShiftCloseAwaitsVouchers] حين لا
  /// سبيل لوصول النقد قبل الإقفال: سندٌ ينتظر فاتورتَه، أو رفضه المضيفُ في هذه الورديّة.
  /// `true` = ينتظر دورَه وحسب، فيُصَفّ الإقفالُ خلفه. و[direct] لإقفالٍ لا
  /// يُصَفّ: كلُّ ما لم يُرسَل يمنعه.
  static Future<bool> beforeClose(int shiftId, {bool direct = false}) async {
    final at = await _clientShift(shiftId);
    if (at == null) return false;
    final (db, shift) = at;
    final stuck = <String>[];
    var behind = _onTheWire;
    for (final v in await _inDrawer(db, shift)) {
      if (v._refused) {
        stuck.add(v._refusal);
      } else if (await v._awaitsInvoice(db)) {
        stuck.add('${v.title}: ${ClientAllocationWire.waitingReason}');
      } else if (direct) {
        stuck.add('${v.title}: ${tr('لم يُرسَل بعد.')}');
      } else {
        behind = true;
      }
    }
    if (stuck.isEmpty && direct && behind) {
      stuck.add(tr('بيع نقدي قيد الإرسال الآن.'));
    }
    if (stuck.isNotEmpty) throw ShiftCloseAwaitsVouchers(stuck);
    return behind;
  }

  /// ما ينتظر دورَه من نقد درج [shiftId]، سطراً لكلٍّ: يُعرض قبل الإقفال خلفه.
  static Future<List<String>> waitingTitles(int shiftId) async {
    final at = await _clientShift(shiftId);
    if (at == null) return const [];
    return [
      for (final v in await _inDrawer(at.$1, at.$2))
        if (!v._refused) v.title,
    ];
  }

  /// هل قبل الإقفال [close] في الصندوق نقدٌ من درج ورديّته لم يصل؟ والمرفوضُ
  /// يحبسه أيضاً (م-5): الإقفالُ قبل حلّه يقيّد فائضاً بقدره.
  static Future<bool> precede(AppDatabase db, SyncOutboxItem close) async {
    final payload = jsonDecode(close.payload) as Map<String, dynamic>;
    final gid = payload['shiftGlobalId'] as String? ?? '';
    final shift = await (db.select(db.shifts)
          ..where((s) => gid.isEmpty
              ? s.id.equals(payload['shiftId'] as int? ?? 0)
              : s.globalId.equals(gid))
          ..limit(1))
        .getSingleOrNull();
    if (shift == null) return false;
    // بيعٌ كان في الطريق لحظةَ الإقفال قد يدخل الصندوقَ بعده: تاريخُه يسبقه.
    bool earlier(UnsentVoucher v) =>
        v.item.id < close.id ||
        (DateTime.tryParse('${v.payload['invoiceDate']}')
                ?.isBefore(close.createdAt) ??
            false);
    return _onTheWire || (await _inDrawer(db, shift)).any(earlier);
  }
}

/// الورديّةُ لا تُقفَل قبل نقد درجها؛ [vouchers] سطرٌ لكلّ حركةٍ وسببِها.
class ShiftCloseAwaitsVouchers implements Exception {
  const ShiftCloseAwaitsVouchers(this.vouchers);

  final List<String> vouchers;

  @override
  String toString() => tr(
      'لا تُقفل الوردية الآن: حركات نقدية من درجها لم تصل إلى الجهاز الرئيسي، والإقفال قبلها يسجّل فرقاً وهمياً.\n{p0}\nمن شاشة المزامنة: عالج السبب وأعد المحاولة، أو احذف الحركة، ثم أعد الإقفال.',
      {'p0': vouchers.map((v) => '• $v').join('\n')});
}
