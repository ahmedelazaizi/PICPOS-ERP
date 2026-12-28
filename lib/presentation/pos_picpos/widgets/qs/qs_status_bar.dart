import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/config/brand.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../core/i18n/tr.dart';
import '../../../../data/providers/auth_providers.dart'
    show serverConnectionLiveProvider;
import '../../../../services/cfd/cfd_transport.dart' show CfdConnectionType;
import '../../../../services/cfd_service.dart';
import '../../../../services/network_service.dart';
import '../../../../services/scale_service.dart';
import '../picpos_pos_text.dart';
import 'qs_tokens.dart';

/// حالةُ جهازٍ كما فُحصت فعلاً.
enum QsLinkState {
  /// فحصٌ حقيقيٌّ أثبت الاتصال.
  connected,

  /// فحصٌ حقيقيٌّ أثبت الانقطاع.
  disconnected,

  /// قاعدةُ البيانات على هذا الجهاز: لا اتصالَ يُفحص.
  local,

  /// لا فحصَ متاحاً — لا يُعرض «متصل» أبداً.
  unverified,
}

String qsLinkStateLabel(QsLinkState state) => switch (state) {
  QsLinkState.connected => tr('متصل'),
  QsLinkState.disconnected => tr('غير متصل'),
  QsLinkState.local => tr('على هذا الجهاز'),
  QsLinkState.unverified => tr('غير متحقق'),
};

QsLinkState qsServerState({required bool isClient, required bool live}) =>
    !isClient
    ? QsLinkState.local
    : live
    ? QsLinkState.connected
    : QsLinkState.disconnected;

/// الميزان: رايةُ منفذٍ مفتوحٍ يُسقطها فصلُ الكابل. غيابُها لا يثبت عطلاً —
/// قد لا يكون في المحلّ ميزان.
QsLinkState qsScaleState({required bool portOpen}) =>
    portOpen ? QsLinkState.connected : QsLinkState.unverified;

/// شاشةُ العميل: النقلُ الشبكيُّ يقول «متصل» دائماً فتُقاس بعدد الشاشات
/// المتّصلة فعلاً، وبقيّةُ الأنواع برايتها.
QsLinkState qsCustomerDisplayState({
  required CfdConnectionType type,
  required bool transportConnected,
  required int networkClients,
}) {
  final verified = type == CfdConnectionType.network
      ? networkClients > 0
      : transportConnected;
  return verified ? QsLinkState.connected : QsLinkState.unverified;
}

/// شريطُ حالة النظام والأجهزة أسفل البيع السريع (القسم ١٢).
class QsStatusBar extends ConsumerStatefulWidget {
  const QsStatusBar({super.key});

  @override
  ConsumerState<QsStatusBar> createState() => _QsStatusBarState();
}

class _QsStatusBarState extends ConsumerState<QsStatusBar> {
  /// خدمتا الميزان وشاشة العميل لا تبثّان تغيُّرَ الاتصال، فتُقرآن دوريّاً.
  static const Duration _poll = Duration(seconds: 5);

  Timer? _timer;
  late QsLinkState _scale = _readScale();
  late QsLinkState _display = _readDisplay();

  static QsLinkState _readScale() =>
      qsScaleState(portOpen: ScaleService.instance.isConnected);

  static QsLinkState _readDisplay() {
    final cfd = CfdService.instance;
    return qsCustomerDisplayState(
      type: cfd.connectionType,
      transportConnected: cfd.isConnected,
      networkClients: cfd.networkTransport.clientCount,
    );
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_poll, (_) {
      final scale = _readScale();
      final display = _readDisplay();
      if (scale == _scale && display == _display) return;
      setState(() {
        _scale = scale;
        _display = display;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = QsTokens.of(context);
    final server = qsServerState(
      isClient: NetworkService.instance.isClient,
      live: ref.watch(serverConnectionLiveProvider),
    );
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: t.card,
        border: Border(top: BorderSide(color: t.hairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                children: [
                  _LinkItem(
                    icon: PhosphorIconsBold.hardDrives,
                    label: tr('الخادم'),
                    state: server,
                  ),
                  _LinkItem(
                    icon: PhosphorIconsBold.printer,
                    label: tr('الطابعة'),
                    state: QsLinkState.unverified,
                  ),
                  _LinkItem(
                    icon: PhosphorIconsBold.scales,
                    label: tr('الميزان'),
                    state: _scale,
                  ),
                  _LinkItem(
                    icon: PhosphorIconsBold.monitor,
                    label: tr('شاشة العميل'),
                    state: _display,
                  ),
                  _LinkItem(
                    icon: PhosphorIconsBold.creditCard,
                    label: tr('جهاز الدفع'),
                    state: QsLinkState.unverified,
                  ),
                ],
              ),
            ),
          ),
          Text(
            Brand.name,
            textDirection: TextDirection.ltr,
            style: PicPosText.l(context, FontScale.micro),
          ),
        ],
      ),
    );
  }
}

class _LinkItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final QsLinkState state;

  const _LinkItem({
    required this.icon,
    required this.label,
    required this.state,
  });

  @override
  Widget build(BuildContext context) {
    final t = QsTokens.of(context);
    final ink = switch (state) {
      QsLinkState.connected => PicPosText.readableOn(context, t.green),
      QsLinkState.disconnected => PicPosText.readableOn(context, t.red),
      QsLinkState.local ||
      QsLinkState.unverified => PicPosText.labelOf(context),
    };
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 18),
      child: Row(
        children: [
          Icon(icon, size: IconScale.compact, color: ink),
          const SizedBox(width: 5),
          Text(
            '$label: ${qsLinkStateLabel(state)}',
            style: PicPosText.l(context, FontScale.micro, color: ink),
          ),
        ],
      ),
    );
  }
}
