part of '../client_write_interceptor.dart';

/// LAN-3 — سندُ قبضٍ أو صرفٍ في الصندوق الصادر لم يصل المضيفَ بعد.
///
/// **لماذا يخصّ الورديّة:** المضيفُ وحدَه يقيّد فرقَ الإقفال، ومتوقَّعُه من حركات
/// خزائنه هو. سندٌ في الصندوق ليس بينها، ومالُه في الدرج (أو خرج منه): يُقفَل
/// اليومُ بفائضٍ بقدره، ثم يصل غداً فيُقيَّد المالُ ثانيةً وتعجز ورديّةُ غد.
class UnsentVoucher {
  UnsentVoucher._(this.item)
      : payload = jsonDecode(item.payload) as Map<String, dynamic>;

  final SyncOutboxItem item;
  final Map<String, dynamic> payload;

  /// السندُ في صفّ الصندوق الصادر [item]، أو `null` لغير السندات.
  static UnsentVoucher? of(SyncOutboxItem item) =>
      item.targetTable == kVoucherOutboxTable ? UnsentVoucher._(item) : null;

  bool get _refused => item.status == 'dead_letter';

  /// «سند قبض 1000.000 — اسم العميل»؛ وبلا طرفٍ فالبيان.
  String get title {
    final kind =
        payload['kind'] == 'receipt' ? tr('سند قبض') : tr('سند صرف');
    final amount = (payload['amount'] as num? ?? 0)
        .toStringAsFixed(AppConstants.decimalPlaces);
    final who = '${payload['partyName'] ?? payload['description'] ?? ''}'.trim();
    return who.isEmpty ? '$kind $amount' : '$kind $amount — $who';
  }

  Future<bool> _awaitsInvoice(AppDatabase db) async =>
      await ClientAllocationWire.awaitsInvoice(
          db, payload['allocations'] as List? ?? const []);

  /// السنداتُ النقديّة غيرُ المرسَلة في درج [shift]: صاحبُها صاحبُ الورديّة، أو
  /// خزنتُها من أدراجها. البنكُ والشيكُ لا يدخلان عدَّ الدرج.
  static Future<List<UnsentVoucher>> _inDrawer(
      AppDatabase db, Shift shift) async {
    final rows = await (db.select(db.syncOutbox)
          ..where((o) =>
              o.targetTable.equals(kVoucherOutboxTable) &
              o.status.equals('synced').not()))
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
      final safe = v.payload['safeId'];
      return v.payload['paperType'] != 'cheque' &&
          (scope.drawerSafeIds.contains(safe) ||
              (v.payload['userId'] == shift.userId &&
                  (safe == null || cash.contains(safe))));
    }

    return rows.map(UnsentVoucher._).where(moves).toList();
  }

  /// قبل إقفال الورديّة [shiftId] من هذا الجهاز. يرمي [ShiftCloseAwaitsVouchers] حين لا
  /// سبيل لوصول سندٍ قبل الإقفال: ينتظر فاتورتَه، أو رفضه المضيفُ في هذه الورديّة.
  /// `true` = سندٌ ينتظر دورَه وحسب، فيُصَفّ الإقفالُ خلفه. و[direct] لإقفالٍ لا
  /// يُصَفّ: كلُّ سندٍ لم يُرسَل يمنعه.
  static Future<bool> beforeClose(int shiftId, {bool direct = false}) async {
    final db = _CwiCoreSupport.database;
    if (db == null ||
        !SyncInterceptor.isClientMode ||
        WriteRouter.isMirrorActive ||
        WriteRouter.isWebClient) {
      return false;
    }
    final shift = await (db.select(db.shifts)
          ..where((s) => s.id.equals(shiftId)))
        .getSingleOrNull();
    if (shift == null) return false;
    final stuck = <String>[];
    var behind = false;
    for (final v in await _inDrawer(db, shift)) {
      if (v._refused) {
        if (v.item.createdAt.isBefore(shift.startTime)) continue;
        stuck.add('${v.title}: ${tr('رفضه الجهاز الرئيسي.')}');
      } else if (await v._awaitsInvoice(db)) {
        stuck.add('${v.title}: ${ClientAllocationWire.waitingReason}');
      } else if (direct) {
        stuck.add('${v.title}: ${tr('لم يُرسَل بعد.')}');
      } else {
        behind = true;
      }
    }
    if (stuck.isNotEmpty) throw ShiftCloseAwaitsVouchers(stuck);
    return behind;
  }

  /// هل قبل الإقفال [close] في الصندوق سندٌ من درج ورديّته ما زال يُرسَل؟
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
    return (await _inDrawer(db, shift))
        .any((v) => !v._refused && v.item.id < close.id);
  }
}

/// الورديّةُ لا تُقفَل قبل سنداتِ درجها؛ [vouchers] سطرٌ لكلّ سندٍ وسببِه.
class ShiftCloseAwaitsVouchers implements Exception {
  const ShiftCloseAwaitsVouchers(this.vouchers);

  final List<String> vouchers;

  @override
  String toString() => tr(
      'لا تُقفل الوردية الآن: سندات من درجها لم تصل إلى الجهاز الرئيسي، والإقفال قبلها يسجّل فرقاً وهمياً.\n{p0}\nأرسل الفاتورة أو السند من شاشة المزامنة، أو احذف السند منها، ثم أعد الإقفال.',
      {'p0': vouchers.map((v) => '• $v').join('\n')});
}
