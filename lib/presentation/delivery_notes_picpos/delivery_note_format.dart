// تنسيقاتُ وعناصرُ مشتركةٌ صغيرةٌ لشاشة سند التسليم — عرضٌ خالص.
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/delivery_note_draft.dart';
import '../picpos_shell/picpos_surface.dart';

/// كميةٌ كسريةٌ بلا أصفارٍ زائدة (حتى ٣ منازل): `20` و`1.75`.
String fmtDeliveryQty(double v) {
  if (v.isNaN || v.isInfinite) return '';
  var s = v.toStringAsFixed(3);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  return s == '-0' ? '0' : s;
}

/// لونُ المتبقي: صفرٌ أخضر، موجبٌ برتقالي، سالبٌ أحمر.
Color deliveryToneColor(DeliveryRemainingTone tone) {
  if (tone == DeliveryRemainingTone.done) return AppColors.success;
  if (tone == DeliveryRemainingTone.pending) return AppColors.warning;
  return AppColors.error;
}

/// تسميةُ حالة التجهيز — بلا `switch` (قاعدةُ المترجِم: لا `tr` تحت switch).
String deliveryPrepLabel(DeliveryPrepStatus s) {
  if (s == DeliveryPrepStatus.ready) return tr('جاهز للتسليم');
  if (s == DeliveryPrepStatus.delivered) return tr('سُلِّم');
  return tr('قيد التجهيز');
}

/// نصُّ خطأ «المسلَّم الآن».
String deliveredErrorText(DeliveredError e, double remaining) {
  if (e == DeliveredError.exceedsRemaining) {
    return tr('أكبر من المتبقي ({p0})', {'p0': fmtDeliveryQty(remaining)});
  }
  if (e == DeliveredError.negative) return tr('لا يقبل قيمةً سالبة');
  return tr('أدخل رقماً صحيحاً');
}

/// نصُّ سبب منع الحفظ/الاعتماد.
String deliveryIssueText(DeliveryDraftIssue i) {
  if (i == DeliveryDraftIssue.noInvoice) {
    return tr('اختر رقم الفاتورة أولاً — الإذن لا يُحفَظ بدونها');
  }
  if (i == DeliveryDraftIssue.invoiceVoided) {
    return tr('الفاتورة ملغاة — لا يُنشأ عليها إذن تسليم');
  }
  if (i == DeliveryDraftIssue.invoiceIsReturn) {
    return tr('هذه فاتورة مرتجع — لا يُنشأ عليها إذن تسليم');
  }
  if (i == DeliveryDraftIssue.invalidQuantity) {
    return tr('صحّح الكميات المسلَّمة: لا تتجاوز المتبقي');
  }
  if (i == DeliveryDraftIssue.notDraft) {
    return tr('الإذن ليس مسودة — لا يُعاد اعتماده أو تعديله');
  }
  return tr('أدخل كميةً مسلَّمةً موجبةً في سطرٍ واحدٍ على الأقل');
}

/// أسبابُ تعطيل «حفظ واعتماد» **نصّاً** (لا لوناً): الصلاحيةُ أوّلاً ثمّ أسبابُ
/// `approveIssues()` كلُّها لا أوّلُها فقط. فارغةٌ ⇒ الاعتمادُ ممكن.
List<String> deliveryApproveReasons(
  DeliveryNoteDraft draft, {
  required bool permitted,
}) => [
  if (!permitted) tr('لا تملك صلاحية اعتماد إذن التسليم'),
  for (final i in draft.approveIssues()) deliveryIssueText(i),
];

/// حالةُ المستند — بلا `switch` (قاعدةُ المترجِم).
String deliveryStatusLabel(DeliveryNoteStatus s) {
  if (s == DeliveryNoteStatus.approved) return tr('معتمد');
  if (s == DeliveryNoteStatus.cancelled) return tr('ملغى');
  return tr('مسودة');
}

Color deliveryStatusColor(DeliveryNoteStatus s) {
  if (s == DeliveryNoteStatus.approved) return AppColors.success;
  if (s == DeliveryNoteStatus.cancelled) return AppColors.error;
  return AppColors.warning;
}

IconData deliveryStatusIcon(DeliveryNoteStatus s) {
  if (s == DeliveryNoteStatus.approved) return PhosphorIconsBold.checkCircle;
  if (s == DeliveryNoteStatus.cancelled) return PhosphorIconsBold.prohibit;
  return PhosphorIconsBold.notePencil;
}

/// نصُّ حالة المتبقي بجانب لونه فلا يُعتمد على اللون وحدَه:
/// صفرٌ ⇒ «تم»، موجبٌ ⇒ «متبقٍ»، سالبٌ ⇒ «تنبيه».
String deliveryToneText(DeliveryRemainingTone tone) {
  if (tone == DeliveryRemainingTone.done) return tr('تم');
  if (tone == DeliveryRemainingTone.pending) return tr('متبقٍ');
  return tr('تنبيه');
}

IconData deliveryToneIcon(DeliveryRemainingTone tone) {
  if (tone == DeliveryRemainingTone.done) return PhosphorIconsBold.checkCircle;
  if (tone == DeliveryRemainingTone.pending) return PhosphorIconsBold.clock;
  return PhosphorIconsBold.warning;
}

/// تاريخٌ بصيغة `yyyy-MM-dd` أو شرطة.
String fmtDeliveryDate(DateTime? d) =>
    d == null ? '—' : d.toString().substring(0, 10);

Color deliveryMuted(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF94A3B8)
    : context.picposMuted;

Color deliveryFieldFill(BuildContext context) =>
    Theme.of(context).inputDecorationTheme.fillColor ??
    (Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF18243A)
        : const Color(0xFFF4F7FC));

/// إطارُ خانةٍ بالارتفاع المضغوط — أحمرُ حين [invalid].
class DeliveryFieldBox extends StatelessWidget {
  const DeliveryFieldBox({
    super.key,
    required this.height,
    required this.child,
    this.invalid = false,
    this.onTap,
  });

  final double height;
  final Widget child;
  final bool invalid;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      height: height,
      alignment: AlignmentDirectional.centerStart,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: deliveryFieldFill(context),
        border: Border.all(
          color: invalid ? AppColors.error : Theme.of(context).dividerColor,
          width: invalid ? 1.5 : 1,
        ),
        borderRadius: BorderRadius.circular(9),
      ),
      child: child,
    );
    if (onTap == null) return box;
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: box,
    );
  }
}
