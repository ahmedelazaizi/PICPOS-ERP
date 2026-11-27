// نصّا كشف الحساب عن الشيك يقولان ما يفعله النظام (P4-أ، العيب 10).
//
// السلوكُ الفعليّ (commercial_papers_dao `_cpApplyBalanceSideEffects`): استلامُ
// الشيك `pending` ⇒ `adjustPartyBalance(−amount)` (يُخفض الرصيدَ عند الاستلام)،
// والارتدادُ `bounced` ⇒ `+amount` (يُعيده)، والتحصيلُ يحرّك الخزنةَ فقط. وقرارُ
// الشركة و-5: الشيكُ يؤثّر على الرصيد والسقف عند الاستلام.
//
// النصُّ القديمُ «الشيك لا يُنقص الذمة إلا عند التحصيل» عكسُ ذلك فيضلّل المحاسب.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _dir = 'lib/presentation/party_statement_picpos/screens';
const _tabs = '$_dir/party_statement_tabs_picpos.dart';
const _profile = '$_dir/party_statement_profile_picpos.dart';

const _truth = 'الشيك يُخفض الرصيد عند الاستلام ويُعاد عند الارتداد؛ والتحصيل يحرّك الخزنة فقط';

void main() {
  test('🔴 لا نصَّ يقول إنّ الشيك لا يُنقص الذمة قبل التحصيل (كشف الحساب)', () {
    final stale = RegExp(r'لا\s+يُنقص\s+الذمة');
    for (final f in [_tabs, _profile]) {
      expect(
        stale.hasMatch(File(f).readAsStringSync()),
        isFalse,
        reason: '$f ما زال يقول عكسَ سلوك النظام',
      );
    }
  });

  test('🔴 النصّان يقولان الصحيح', () {
    expect(File(_tabs).readAsStringSync(), contains(_truth));
    expect(File(_profile).readAsStringSync(), contains(_truth));
  });

  test('والنصُّ الجديد له ترجمةٌ في en.json', () {
    expect(File('assets/i18n/en.json').readAsStringSync(), contains('"$_truth"'));
  });

  test('السلوكُ الذي يصفه النصّ ما زال في الـDAO (إن تغيّر فحدّث النصّ)', () {
    final dao = File(
      'lib/data/database/daos/commercial_papers_dao.dart',
    ).readAsStringSync();
    final fn = dao.indexOf('Future<void> _cpApplyBalanceSideEffects(');
    expect(fn, greaterThan(-1), reason: '_cpApplyBalanceSideEffects غائب');
    final received = dao.indexOf("if (paper.direction == 'received')", fn);
    expect(received, greaterThan(-1));
    final pending = dao.indexOf("case 'pending':", received);
    expect(
      dao.substring(pending, pending + 300),
      contains('adjustPartyBalance(paper.partyId, -paper.amount)'),
      reason: 'استلامُ الشيك لم يعد يُخفض الرصيد: النصّان لم يعودا صادقَين',
    );
  });
}
