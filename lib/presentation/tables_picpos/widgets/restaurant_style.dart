// هويّةُ شاشتَي المطعم كما في وثيقة الشركة §08: كحليّ وأزرق وأخضر للدفع وأحمر
// للإلغاء وكهرمانيّ للتنبيه. الأسطحُ والنصوصُ من `PicPosSurface` فتتبع الوضعَ.
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/utils/number_utils.dart';
import '../../../domain/models/order_cart_rows.dart';
import '../../picpos_shell/picpos_surface.dart';

abstract final class RestaurantColors {
  static const navy = Color(0xFF102B50);
  static const blue = Color(0xFF0B65D8);
  static const green = Color(0xFF147741);
  static const red = Color(0xFFAE293B);

  /// نصٌّ وأيقونةٌ فوق الكحليّ والأزرق والأخضر، في الوضعين.
  static const onFill = Color(0xFFFDFEFF);
  static const onNavyMuted = Color(0xFFB9C9E0);
}

extension RestaurantTones on BuildContext {
  /// أرضيّةُ الصفحة خلف البطاقات.
  Color get restaurantPage => picposIsDark
      ? Theme.of(this).scaffoldBackgroundColor
      : const Color(0xFFF1F5FA);

  Color get restaurantBlueInk =>
      picposIsDark ? const Color(0xFF8DB8FF) : RestaurantColors.blue;
  Color get restaurantBlueFill =>
      picposIsDark ? const Color(0x333B82F6) : const Color(0xFFE8F1FD);
  Color get restaurantRedInk =>
      picposIsDark ? const Color(0xFFFCA5B0) : RestaurantColors.red;
  Color get restaurantRedFill =>
      picposIsDark ? const Color(0x33F43F5E) : const Color(0xFFFDF1F2);
  Color get restaurantGreenInk =>
      picposIsDark ? const Color(0xFF6EE7A8) : RestaurantColors.green;
  Color get restaurantAmberInk =>
      picposIsDark ? const Color(0xFFFBBF24) : const Color(0xFF854D0E);
  Color get restaurantAmberFill =>
      picposIsDark ? const Color(0x33F59E0B) : const Color(0xFFFFF4E0);

  /// صندوقُ «المتبقي للتحصيل»: كحليٌّ في الوضعين.
  Color get restaurantDueFill =>
      picposIsDark ? const Color(0xFF1D3F70) : RestaurantColors.navy;
}

/// أزرارُ الشاشتين: ارتفاعُ لمسٍ ثابت وحوافُّ 8.
abstract final class RestaurantButtons {
  static TextStyle _text(double size) =>
      GoogleFonts.cairo(fontSize: size, fontWeight: FontWeight.w700);

  static const _shape =
      RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(8)));

  static ButtonStyle outlined(
    BuildContext context, {
    double height = 36,
    Color? ink,
    Color? fill,
  }) =>
      OutlinedButton.styleFrom(
        foregroundColor: ink ?? context.picposText,
        disabledForegroundColor: context.picposMuted.withValues(alpha: 0.55),
        backgroundColor: fill ?? context.picposCard,
        side: BorderSide(color: context.picposHairline),
        minimumSize: Size(0, height),
        maximumSize: Size(double.infinity, height),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: _shape,
        textStyle: _text(FontScale.bodySmall),
      );

  static ButtonStyle danger(BuildContext context, {double height = 36}) =>
      outlined(
        context,
        height: height,
        ink: context.restaurantRedInk,
        fill: context.restaurantRedFill,
      );

  static ButtonStyle filled(
    BuildContext context,
    Color fill, {
    double height = 42,
  }) =>
      FilledButton.styleFrom(
        backgroundColor: fill,
        foregroundColor: RestaurantColors.onFill,
        disabledBackgroundColor: context.picposField,
        disabledForegroundColor: context.picposMuted.withValues(alpha: 0.7),
        minimumSize: Size(0, height),
        maximumSize: Size(double.infinity, height),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: _shape,
        textStyle: _text(FontScale.body),
      );
}

/// نصُّ زرٍّ يصغر ولا يُقصّ حين يضيق عرضُه.
class FitLabel extends StatelessWidget {
  const FitLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1));
}

String money(double value) => value.toStringAsFixed(AppConstants.decimalPlaces);

/// كمّيّةٌ بلا أصفارٍ زائدة: `3` و`0.35`.
String quantityText(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : NumberUtils.round(value, 3).toString();

/// مبلغٌ بأرقامٍ ثابتة العرض، ورمزُ العملة بجانبه أصغر.
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.value, {
    super.key,
    this.size = FontScale.bodySmall,
    this.color,
    this.weight = FontWeight.w800,
  });

  final double value;
  final double size;
  final Color? color;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? context.picposText;
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: money(value)),
        TextSpan(
          text: ' ${AppConstants.currencySymbolEn}',
          style: const TextStyle(
              fontSize: FontScale.micro, fontWeight: FontWeight.w600),
        ),
      ]),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      style: TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: ink,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// بطاقةُ قسمٍ من الشاشة: حدٌّ وزاويةُ 12 بلا ظلّ.
class RestaurantCard extends StatelessWidget {
  const RestaurantCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        color: context.picposCard,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: context.picposHairline),
        ),
        child: child,
      );
}

/// حالُ السطر في المطبخ كما يقرؤها الموظّف.
String kitchenStateLabel(KitchenLineState state) => switch (state) {
      KitchenLineState.fresh => tr('جديد لم يُرسل'),
      KitchenLineState.sent => tr('مرسل للمطبخ'),
      KitchenLineState.preparing => tr('قيد التحضير'),
      KitchenLineState.ready => tr('جاهز'),
      KitchenLineState.served => tr('سُلِّم'),
    };

Color kitchenStateInk(BuildContext context, KitchenLineState state) =>
    switch (state) {
      KitchenLineState.fresh => context.restaurantAmberInk,
      KitchenLineState.sent => context.picposMuted,
      KitchenLineState.preparing => context.restaurantBlueInk,
      KitchenLineState.ready ||
      KitchenLineState.served =>
        context.restaurantGreenInk,
    };

/// `1س 25د` كما في التصميم.
String elapsedText(DateTime since, {DateTime? now}) {
  final minutes = (now ?? DateTime.now()).difference(since).inMinutes;
  final safe = minutes < 0 ? 0 : minutes;
  return tr('{h}س {m}د', {'h': safe ~/ 60, 'm': safe % 60});
}
