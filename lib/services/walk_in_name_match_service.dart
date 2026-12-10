// تنبيه الكاشير: بيعٌ بلا عميلٍ مُحدَّد لكن باسمٍ/هاتفٍ حرٍّ يطابق عميلاً
// مسجَّلاً واحداً بالضبط (الدفعة ب2 من ربط النقدي). منطقٌ خالصٌ بلا واجهة:
// يُرجع المطابقَ الوحيدَ أو `null`، وشاشةُ البيع تسأل الكاشير.
//
// الترتيبُ يُبقي البيعَ سريعاً: لا شيءَ يُقرأ ما لم يكن هناك اسمٌ/هاتفٌ حرٌّ
// غيرُ فارغ، ثمّ قراءةُ الإعداد المطفأ افتراضياً، وبعدها فقط استعلامٌ واحد.
// وأيُّ خطأ ⇒ `null` فلا يتعطّل البيع أبداً.
import 'package:flutter/foundation.dart';

import '../core/utils/arabic_utils.dart';
import '../core/utils/phone_normalizer.dart';
import '../data/database/daos/walk_in_name_match_dao.dart';
import '../data/database/database.dart';

/// الإعدادُ المستقلّ. غيابُه أو أيُّ قيمةٍ غيرُ `1`/`true` = مطفأ.
const String kWalkInNameMatchPromptKey = 'walk_in_name_match_prompt';

/// المطابقُ الوحيد.
class WalkInMatch {
  const WalkInMatch({required this.partyId, required this.name});
  final int partyId;
  final String name;
}

bool walkInSettingOn(String? v) {
  final t = v?.trim().toLowerCase();
  return t == '1' || t == 'true';
}

class WalkInNameMatcher {
  WalkInNameMatcher({
    required this.readSetting,
    required this.isCashParty,
    required this.candidates,
  });

  /// مطابِقٌ موصولٌ بقاعدة البيانات؛ [branchIds] نطاقُ فروع المستخدم.
  factory WalkInNameMatcher.forDatabase(
    AppDatabase db,
    Future<Set<int>?> Function() branchIds,
  ) => WalkInNameMatcher(
    readSetting: db.getSettingValue,
    isCashParty: db.isCashCustomer,
    candidates: (name, phone) async => db.findWalkInMatchCandidates(
      name: name,
      phone: phone,
      allowedBranchIds: await branchIds(),
    ),
  );

  final Future<String?> Function(String key) readSetting;
  final Future<bool> Function(int partyId) isCashParty;
  final Future<List<WalkInCandidate>> Function(String? name, String? phone)
  candidates;

  /// [customerId] المختارُ على البيع: `null` أو «عميل نقدي» النظاميّ يُعدّان
  /// «بلا عميل». أيُّ عميلٍ حقيقيٍّ مختار ⇒ `null` (لا تنبيه).
  Future<WalkInMatch?> find({
    required int? customerId,
    String? name,
    String? phone,
  }) async {
    final n = ArabicUtils.normalize(name ?? '');
    final p = normalizePhone(phone);
    if (n.isEmpty && p.isEmpty) return null;
    try {
      if (!walkInSettingOn(await readSetting(kWalkInNameMatchPromptKey))) {
        return null;
      }
      if (customerId != null && !await isCashParty(customerId)) return null;
      final found = await candidates(name, phone);
      final hits = <int, WalkInCandidate>{
        for (final c in found)
          if ((n.isNotEmpty && ArabicUtils.normalize(c.name) == n) ||
              (p.isNotEmpty && samePhone(c.phone, phone)))
            c.id: c,
      };
      if (hits.length != 1) return null;
      final hit = hits.values.first;
      return WalkInMatch(partyId: hit.id, name: hit.name);
    } catch (e) {
      debugPrint('[WALK-IN-MATCH] skipped: $e');
      return null;
    }
  }
}
