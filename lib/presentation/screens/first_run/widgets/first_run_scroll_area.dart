// منطقةُ التمرير في جسم الخطوة + تدرّجٌ خفيفٌ (fade) أسفلها يظهر فقط حين يبقى
// محتوىً تحت الحافة، فلا يُقصّ الحقلُ أو البطاقة عند التذييل بلا إشارة تمرير.
// التدرّجُ طبقةٌ فوق المحتوى ولا يستقبل اللمس. وللمحتوى حاشيةٌ ثابتةٌ على جهة
// شريط التمرير (نهايةَ الاتجاه) فلا يتراكب معه ولا يقفز عرضُه حين يظهر.
import 'package:flutter/material.dart';

/// أعرضُ من شريط التمرير عند التحويم (‏10 في ثيم التطبيق).
const double _scrollbarGutter = 14;

class FirstRunScrollArea extends StatefulWidget {
  const FirstRunScrollArea({super.key, required this.child});

  final Widget child;

  @override
  State<FirstRunScrollArea> createState() => _FirstRunScrollAreaState();
}

class _FirstRunScrollAreaState extends State<FirstRunScrollArea> {
  bool _more = false;

  void _update(ScrollMetrics m, int depth) {
    if (depth != 0 || m.axis != Axis.vertical) return;
    final more = m.extentAfter > 1;
    if (more != _more) setState(() => _more = more);
  }

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) {
            _update(n.metrics, n.depth);
            return false;
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              _update(n.metrics, n.depth);
              return false;
            },
            child: SingleChildScrollView(
              padding: const EdgeInsetsDirectional.only(end: _scrollbarGutter),
              child: widget.child,
            ),
          ),
        ),
        if (_more)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 24,
            child: IgnorePointer(
              child: DecoratedBox(
                key: const Key('first_run_scroll_fade'),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [bg.withValues(alpha: 0), bg],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
