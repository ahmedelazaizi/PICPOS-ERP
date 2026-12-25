// زرُّ المساعد العائم: قابلٌ للسحب، يتذكّر موضعَه، ويختفي من شاشات السلّة.
//
// بلاغُ المالك بعد التجربة: «الزرُّ العائم شغّال تمام بس بيغطّي على زرٍّ جوّه
// السلّة في شاشة نقطة البيع أو البيع السريع» (DEFECT-270). فصار:
//
// * **يُخفى** في الشاشات المسمّاة في [kAssistantFabHiddenScreens] (والاختصارُ
//   Ctrl+Shift+A يبقى يعمل لأنّه في `assistant_shell_host.dart`).
// * **يُسحَب** إلى أيّ موضعٍ في منطقة المحتوى، فيلتصق عند الإفلات بأقرب حافةٍ
//   أفقيّة، ولا يخرج من الحدود.
// * **يُحفَظ موضعُه** في `shared_preferences` بالمفتاح [kAssistantFabPrefsKey]
//   (ليس إعدادَ قاعدة بيانات): الحافةُ (بدايةٌ/نهاية — فتنعكس مع RTL) ونسبةُ
//   الارتفاع 0..1 داخل المدى المتاح.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/i18n/tr.dart';
import '../../core/navigation/screen_id.dart';
import 'assistant_answer_view.dart' show kAssistantMinTarget;
import 'assistant_state.dart';

/// الشاشاتُ التي **لا يظهر فيها** الزرُّ العائم — موضعٌ واحدٌ موثَّق.
///
/// `ScreenId.pos` هي **نفسُها** «نقطة البيع» و«البيع السريع»: فهرسُ التنقّل 1
/// (`AppScreen.pos` ← `PicPosPosScreen`، وعنصرُ القائمة «البيع السريع» بالفهرس 1
/// في `kAllNavItemDefs`). وفيها سلّةٌ بأزرارٍ في أسفلها يغطّيها الزرُّ الثابت.
///
/// لا معرّفَ مستقلّاً للبيع السريع: `ScreenId` و`AppScreen` يخلوان من `quickSale`،
/// وكتالوجُ الشاشات (`app_main_screen_catalog.dart`) يربط الفهرسَ 1 بـ`PicPosPosScreen`
/// وحدَها بوسم «البيع السريع». وسلّةُ الطاولات `TablePosScreen` تُدفَع كمسارٍ
/// (`Navigator.push`) فوق الهيكل ولا معرّفَ لها.
const Set<ScreenId> kAssistantFabHiddenScreens = <ScreenId>{ScreenId.pos};

/// هل يُخفى الزرُّ العائم في الشاشة ذات فهرس التنقّل [navigationIndex]؟
bool assistantFabHiddenFor(int navigationIndex) {
  final id = ScreenId.fromIndex(navigationIndex);
  return id != null && kAssistantFabHiddenScreens.contains(id);
}

/// مفتاحُ `shared_preferences` لموضع الزرّ: `end:0.85` أو `start:0.3`.
const String kAssistantFabPrefsKey = 'assistant_fab_position';

/// هامشُ الزرّ عن الحافّة.
const double kAssistantFabMargin = 12;

/// ما يحجزه شريطُ أفعالٍ سفليٌّ في **نهايته** كي لا يقع زرُّه تحت الزرّ العائم في
/// موضعه الافتراضيّ.
const double kAssistantFabClearance =
    kAssistantMinTarget + 2 * kAssistantFabMargin;

/// موضعُ الزرّ: حافةٌ أفقيّة ([atEnd]: النهاية؛ وإلّا البداية) ونسبةُ ارتفاعٍ
/// [y] في 0..1 (0 أعلى المدى، 1 أسفلُه).
class AssistantFabPos {
  const AssistantFabPos({required this.atEnd, required this.y});

  /// الافتراضيّ: النهاية في الأسفل (كما كان قبل السحب).
  static const AssistantFabPos initial = AssistantFabPos(atEnd: true, y: 1);

  final bool atEnd;
  final double y;

  String encode() => '${atEnd ? 'end' : 'start'}:${y.toStringAsFixed(4)}';

  /// قيمةٌ تالفةٌ أو غائبة ⇒ الافتراضيّ.
  static AssistantFabPos parse(String? raw) {
    if (raw == null) return initial;
    final parts = raw.split(':');
    if (parts.length != 2) return initial;
    final edge = parts[0];
    final y = double.tryParse(parts[1]);
    if ((edge != 'end' && edge != 'start') || y == null || !y.isFinite) {
      return initial;
    }
    return AssistantFabPos(atEnd: edge == 'end', y: y.clamp(0.0, 1.0));
  }
}

/// إزاحةُ الزرّ عن **بداية** المنطقة (px) لحافةٍ معيّنةٍ وعرضٍ فعليّ.
double assistantFabStartFor(bool atEnd, double maxWidth) {
  final room = math.max(0.0, maxWidth - kAssistantMinTarget);
  return atEnd
      ? math.max(0.0, room - kAssistantFabMargin)
      : math.min(kAssistantFabMargin, room);
}

/// المدى الرأسيُّ المتاح لحركة الزرّ.
double _verticalRange(double maxHeight) => math.max(
    0.0, maxHeight - kAssistantMinTarget - 2 * kAssistantFabMargin);

/// الإزاحةُ عن الأعلى (px) لنسبةٍ [y] وارتفاعٍ فعليّ.
double assistantFabTopFor(double y, double maxHeight) {
  final room = math.max(0.0, maxHeight - kAssistantMinTarget);
  return math.min(
      kAssistantFabMargin + y.clamp(0.0, 1.0) * _verticalRange(maxHeight),
      room);
}

class AssistantFabPosNotifier extends Notifier<AssistantFabPos> {
  bool _moved = false;

  @override
  AssistantFabPos build() {
    unawaited(_restore());
    return AssistantFabPos.initial;
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(kAssistantFabPrefsKey);
      if (!ref.mounted || _moved || saved == null) return;
      state = AssistantFabPos.parse(saved);
    } catch (_) {
      // تعذّرت القراءةُ ⇒ الموضعُ الافتراضيّ.
    }
  }

  /// يضبط الموضعَ ويحفظه (فشلُ الحفظ لا يتراجع عن الواجهة).
  Future<void> move(AssistantFabPos pos) async {
    _moved = true;
    state = pos;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(kAssistantFabPrefsKey, pos.encode());
    } catch (_) {}
  }
}

final assistantFabPosProvider =
    NotifierProvider<AssistantFabPosNotifier, AssistantFabPos>(
        AssistantFabPosNotifier.new);

/// الزرُّ العائم القابل للسحب. يُوضَع مباشرةً داخل `Stack` منطقة المحتوى؛ وما
/// حولَ الزرّ لا يلتقط اللمس.
class AssistantFloatingEntry extends ConsumerStatefulWidget {
  const AssistantFloatingEntry({super.key});

  @override
  ConsumerState<AssistantFloatingEntry> createState() =>
      _AssistantFloatingEntryState();
}

class _AssistantFloatingEntryState
    extends ConsumerState<AssistantFloatingEntry> {
  /// موضعُ السحب الحيّ: (إزاحةٌ عن البداية، إزاحةٌ عن الأعلى). `null` خارجَ السحب.
  Offset? _drag;

  void _update(DragUpdateDetails d, Size area, bool rtl) {
    final cur = _drag;
    if (cur == null) return;
    final dx = rtl ? -d.delta.dx : d.delta.dx;
    setState(() {
      _drag = Offset(
        (cur.dx + dx).clamp(0.0, math.max(0.0, area.width - kAssistantMinTarget)),
        (cur.dy + d.delta.dy)
            .clamp(0.0, math.max(0.0, area.height - kAssistantMinTarget)),
      );
    });
  }

  void _end(Size area) {
    final cur = _drag;
    if (cur == null) return;
    final center = cur.dx + kAssistantMinTarget / 2;
    final range = _verticalRange(area.height);
    final y = range <= 0
        ? 1.0
        : ((cur.dy - kAssistantFabMargin) / range).clamp(0.0, 1.0);
    setState(() => _drag = null);
    unawaited(ref
        .read(assistantFabPosProvider.notifier)
        .move(AssistantFabPos(atEnd: center > area.width / 2, y: y)));
  }

  @override
  Widget build(BuildContext context) {
    final pos = ref.watch(assistantFabPosProvider);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Positioned.fill(
      child: LayoutBuilder(builder: (context, c) {
        final area = Size(c.maxWidth, c.maxHeight);
        final drag = _drag;
        final start = drag?.dx ?? assistantFabStartFor(pos.atEnd, area.width);
        final top = drag?.dy ?? assistantFabTopFor(pos.y, area.height);
        return Stack(
          children: [
            PositionedDirectional(
              start: start,
              top: top,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => setState(() => _drag = Offset(start, top)),
                onPanUpdate: (d) => _update(d, area, rtl),
                onPanEnd: (_) => _end(area),
                onPanCancel: () => setState(() => _drag = null),
                child: AssistantEntryButton(dragging: drag != null),
              ),
            ),
          ],
        );
      }),
    );
  }
}

/// مدخلُ المساعد: زرٌّ دائريٌّ **48×48** (DEFECT-261/262). كان في شريط التابات
/// 34×34 لأنّ الشريطَ ثابتُ الارتفاع 38 ومنطقةُ اللمس لا تتجاوز حدَّ أبيها؛
/// فنُقل إلى منطقة المحتوى. [dragging]: مؤشّرٌ بصريٌّ خفيف أثناء السحب.
class AssistantEntryButton extends ConsumerWidget {
  const AssistantEntryButton({super.key, this.dragging = false});

  final bool dragging;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tr('المساعد الذكي (Ctrl+Shift+A)'),
      child: Material(
        key: const Key('assistant_entry_button'),
        type: MaterialType.circle,
        color: scheme.primary.withValues(alpha: dragging ? 0.8 : 1),
        elevation: dragging ? 12 : 4,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => ref.read(assistantPanelOpenProvider.notifier).open(),
          child: SizedBox(
            width: kAssistantMinTarget,
            height: kAssistantMinTarget,
            child: Icon(PhosphorIconsFill.sparkle,
                size: 22, color: scheme.onPrimary),
          ),
        ),
      ),
    );
  }
}
