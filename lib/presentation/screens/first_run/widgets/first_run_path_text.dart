// قيمةُ مسارٍ في سطرٍ واحدٍ LTR: لا يلتفّ ولا ينكسر اسمُ الملف؛ وإن ضاق العمودُ
// يُقصَّ من الوسط (بداية المسار + … + نهايته الحاملة لاسم الملف) والمسارُ الكاملُ
// في tooltip وفي دلالات القارئ.
import 'package:flutter/material.dart';

class FirstRunPathText extends StatelessWidget {
  const FirstRunPathText(this.path, {super.key, this.style});

  final String path;
  final TextStyle? style;

  /// أكبرُ ذيلٍ يتّسع مع البداية و«…»؛ يُرجع [text] كما هو إن اتّسع كلُّه.
  static String fit(
    String text,
    double maxWidth,
    TextStyle style,
    TextScaler scaler,
  ) {
    double width(String s) {
      final p = TextPainter(
        text: TextSpan(text: s, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = p.width;
      p.dispose();
      return w;
    }

    if (width(text) <= maxWidth) return text;
    final sep = text.indexOf(RegExp(r'[\\/]'), 1);
    final headLen = sep < 0 || sep + 1 >= text.length ? 1 : sep + 1;
    final head = text.substring(0, headLen);
    String tailOf(int n) {
      final tail = text.substring(text.length - n);
      // يبدأ الذيل عند فاصلٍ كي لا يُقصّ اسمُ مجلّدٍ في منتصفه (ما لم يكن اسمَ الملف).
      final cut = tail.indexOf(RegExp(r'[\\/]'));
      return cut > 0 && cut < tail.length - 1 ? tail.substring(cut) : tail;
    }

    var lo = 0;
    var hi = text.length - headLen;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      final candidate = '$head…${tailOf(mid)}';
      if (width(candidate) <= maxWidth) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return '$head…${tailOf(lo)}';
  }

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    final scaler = MediaQuery.textScalerOf(context);
    return Tooltip(
      message: path,
      child: Semantics(
        label: path,
        excludeSemantics: true,
        child: LayoutBuilder(
          builder: (context, c) {
            final shown = c.maxWidth.isFinite
                ? fit(path, c.maxWidth, base, scaler)
                : path;
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  shown,
                  key: const Key('first_run_path_value'),
                  style: style,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}