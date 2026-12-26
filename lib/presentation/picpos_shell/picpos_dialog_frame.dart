import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// أين يُعرض الحوار (`_shared/dialogs.css`): في الوسط، أو ورقةً جانبيّةً بكامل
/// الارتفاع (`.side`)، أو ملاصقاً للزرّ الذي فتحه (`.anch`).
enum PicPosDialogPlacement { center, side, anchored }

/// يقول لـ`PicPosDialog` تحته أيُّ إطارٍ يرسم. الحوارُ نفسُه واحد: ينتقل بين
/// العائلات الثلاث بتبديل دالّة الفتح وحدَها.
///
/// `InheritedWidget` لا `InheritedTheme` عن قصد: حوارٌ يُفتح من داخل ورقةٍ
/// جانبيّةٍ يعود إلى الوسط ولا يرثها.
class PicPosDialogFrame extends InheritedWidget {
  const PicPosDialogFrame({
    super.key,
    required this.placement,
    required this.width,
    required super.child,
  });

  final PicPosDialogPlacement placement;
  final double width;

  static PicPosDialogFrame? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PicPosDialogFrame>();

  @override
  bool updateShouldNotify(PicPosDialogFrame old) =>
      placement != old.placement || width != old.width;
}

/// **ورقةٌ جانبيّة** — نموذجُ B: لا يغطّي المستندَ خلفه.
///
/// [width]: ‏٤٢٠ لستّة حقولٍ فأقلّ، و٥٦٠ للأطول. [builder] يبني `PicPosDialog`.
/// والإغلاقُ بالنقر خارجَها كما في `showDialog` ما لم يُمرَّر
/// [barrierDismissible].
Future<T?> showPicPosSideSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double width = 420,
  bool barrierDismissible = true,
}) => _showFramed<T>(
  context,
  placement: PicPosDialogPlacement.side,
  width: width,
  barrierDismissible: barrierDismissible,
  barrierAlpha: .20,
  builder: builder,
  position: (_, child) =>
      Align(alignment: AlignmentDirectional.centerEnd, child: child),
  slide: true,
);

/// **حوارٌ ملاصقٌ لزرّه** — تأكيدٌ أو منتقٍ. [anchor] سياقُ الزرّ نفسِه (لفّه
/// بـ`Builder`)، ويُفتح تحته أو فوقه حيث يتّسع.
Future<T?> showPicPosAnchoredDialog<T>(
  BuildContext anchor, {
  required WidgetBuilder builder,
  double width = 380,
  bool barrierDismissible = true,
}) {
  final box = anchor.findRenderObject()! as RenderBox;
  final overlay =
      Navigator.of(anchor, rootNavigator: true).overlay!.context
              .findRenderObject()!
          as RenderBox;
  final rect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  final rtl = Directionality.of(anchor) == TextDirection.rtl;
  return _showFramed<T>(
    anchor,
    placement: PicPosDialogPlacement.anchored,
    width: width,
    barrierDismissible: barrierDismissible,
    barrierAlpha: .12,
    builder: builder,
    position: (_, child) => CustomSingleChildLayout(
      delegate: _AnchorLayout(rect, alignRight: rtl),
      child: child,
    ),
    slide: false,
  );
}

Future<T?> _showFramed<T>(
  BuildContext context, {
  required PicPosDialogPlacement placement,
  required double width,
  required bool barrierDismissible,
  required double barrierAlpha,
  required WidgetBuilder builder,
  required Widget Function(BuildContext context, Widget child) position,
  required bool slide,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  // `showGeneralDialog` لا يلتقط ثيمَ السياق كما يفعل `showDialog`.
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final direction = Directionality.of(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: AppColors.primaryDark.withValues(alpha: barrierAlpha),
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (context, _, _) => themes.wrap(
      Directionality(
        textDirection: direction,
        child: Builder(
          builder: (context) => position(
            context,
            PicPosDialogFrame(
              placement: placement,
              width: width,
              child: Builder(builder: builder),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOut);
      if (!slide) return FadeTransition(opacity: curved, child: child);
      // نهايةُ السطر: اليسارُ في العربيّة.
      final from = direction == TextDirection.rtl ? -1.0 : 1.0;
      return ClipRect(
        child: AnimatedBuilder(
          animation: curved,
          builder: (_, child) => FractionalTranslation(
            translation: Offset(from * (1 - curved.value) * .3, 0),
            child: Opacity(opacity: curved.value, child: child),
          ),
          child: child,
        ),
      );
    },
  );
}

class _AnchorLayout extends SingleChildLayoutDelegate {
  const _AnchorLayout(this.anchor, {required this.alignRight});

  final Rect anchor;
  final bool alignRight;

  static const _margin = 8.0;
  static const _gap = 6.0;

  double _below(Size size) => size.height - anchor.bottom - _gap - _margin;
  double get _above => anchor.top - _gap - _margin;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    return BoxConstraints(
      maxWidth: size.width - _margin * 2,
      // زرٌّ في منتصف نافذةٍ قصيرة: يكفي أن يتّسع أحدُ الجانبين لـ٣٢٠، وإلّا
      // غطّى الحوارُ زرَّه بدل أن يُقَصّ.
      maxHeight: math.max(
        math.max(_below(size), _above),
        math.min(320, size.height - _margin * 2),
      ),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final x = alignRight ? anchor.right - child.width : anchor.left;
    final fitsBelow = child.height <= _below(size);
    final y = fitsBelow || _below(size) >= _above
        ? anchor.bottom + _gap
        : anchor.top - _gap - child.height;
    return Offset(
      x.clamp(_margin, math.max(_margin, size.width - child.width - _margin)),
      y.clamp(_margin, math.max(_margin, size.height - child.height - _margin)),
    );
  }

  @override
  bool shouldRelayout(_AnchorLayout old) =>
      anchor != old.anchor || alignRight != old.alignRight;
}