// حوارُ «يوجد عميلٌ مسجَّلٌ بهذا الاسم/الهاتف» (الدفعة ب2 من ربط النقدي).
//
// يُستدعى عند إتمام بيعٍ بلا عميلٍ مُحدَّد وللكاشير اسمٌ/هاتفٌ حرٌّ. لا يظهر إلا
// حين يكون الإعدادُ `walk_in_name_match_prompt` مشغَّلاً ويوجد **مطابقٌ واحد**
// بالضبط؛ وإلا يُرجِع `null` بلا أيّ حوار فيمضي البيعُ كما اليوم.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../data/providers/walk_in_name_match_provider.dart';
import '../../picpos_shell/picpos_dialog.dart';

/// معرّفُ العميل المسجَّل الذي اختاره الكاشير («نعم، سجّلها عليه») أو `null`
/// (لا مطابق، أو «لا، متابعة بلا عميل»، أو إغلاقُ الحوار).
///
/// [fullyPaid] `false` (آجلٌ أو دفعٌ جزئيّ) ⇒ لا تنبيه: ربطُ بيعٍ ناقصِ السداد
/// بعميلٍ يحوّل بيعاً مرفوضاً إلى دَينٍ، وذلك قرارٌ ليس لهذا الحوار.
Future<int?> promptWalkInNameMatch(
  BuildContext context,
  WidgetRef ref, {
  required int? customerId,
  required String? name,
  required String? phone,
  required bool fullyPaid,
}) async {
  if (!fullyPaid) return null;
  final match = await ref
      .read(walkInNameMatcherProvider)
      .find(customerId: customerId, name: name, phone: phone);
  if (match == null || !context.mounted) return null;
  final yes = await showPicPosConfirm(
    context,
    icon: PhosphorIconsBold.userCheck,
    title: tr('عميلٌ مسجَّل بنفس البيانات'),
    message: tr(
      'يوجد عميل مسجَّل بهذا الاسم/الهاتف: {p0}. هل تريد تسجيل الفاتورة عليه؟',
      {'p0': match.name},
    ),
    confirmLabel: tr('نعم، سجّلها عليه'),
    cancelLabel: tr('لا، متابعة بلا عميل'),
  );
  return yes ? match.partyId : null;
}
