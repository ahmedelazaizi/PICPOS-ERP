import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_error_handler.dart';
import '../../../core/utils/time_display.dart';
import '../../../data/providers/providers.dart';
import '../../../services/maintenance/production_start.dart';
import '../../../services/network_service.dart';
import '../../picpos_shell/picpos_danger_confirm.dart';
import 'settings_blocks.dart';

/// «بدء التشغيل الفعلي»: the system administrator declares, once, that the data
/// is real. The maintenance tool then refuses to erase it. There is no undo.
/// Shown to the system administrator on the main device only.
class ProductionStartBlock extends ConsumerStatefulWidget {
  const ProductionStartBlock({super.key});

  @override
  ConsumerState<ProductionStartBlock> createState() =>
      _ProductionStartBlockState();
}

class _ProductionStartBlockState extends ConsumerState<ProductionStartBlock> {
  bool _loaded = false;
  bool _busy = false;
  DateTime? _startedAt;

  bool get _here => !kIsWeb && !NetworkService.instance.isBranchScopedDevice;

  @override
  void initState() {
    super.initState();
    if (_here && ref.read(authProvider).hasSystemAdminBypass) _load();
  }

  Future<void> _load() async {
    final DateTime? at;
    try {
      at = await productionStartedAt(ref.read(databaseProvider));
    } catch (e) {
      // Unknown is not «not declared»: the block stays hidden.
      debugPrint('[ProductionStart] could not read the declaration: $e');
      return;
    }
    if (!mounted) return;
    setState(() {
      _startedAt = at;
      _loaded = true;
    });
  }

  Future<void> _declare() async {
    final auth = ref.read(authProvider);
    final userId = auth.effectiveUser?.id;
    if (!auth.hasSystemAdminBypass || userId == null) return;
    final confirmed = await showPicPosDangerConfirm(
      context,
      icon: PhosphorIconsBold.sealCheck,
      title: tr('بدء التشغيل الفعلي'),
      message: tr('يُعلن مرة واحدة ولا يمكن الرجوع عنه من التطبيق ولا من أداة الصيانة.'),
      actionLabel: tr('إعلان بدء التشغيل'),
      typedWord: tr('تشغيل فعلي'),
      warnTone: true,
      willDeleteLabel: tr('ما الذي يتغير'),
      willDelete: [
        tr('ترفض أداة الصيانة حذف فواتير البيع والمشتريات'),
        tr('ترفض أداة الصيانة «زيرو داتا»'),
      ],
      willRemain: [
        tr('عمل التطبيق اليومي وكل البيانات كما هي'),
      ],
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final at = await declareProductionStarted(ref.read(databaseProvider),
          userId: userId);
      if (mounted) setState(() => _startedAt = at);
    } catch (error, stack) {
      if (mounted) AppErrorHandler.handle(context, error, stack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_here || !_loaded || !ref.watch(authProvider).hasSystemAdminBypass) {
      return const SizedBox.shrink();
    }
    final startedAt = _startedAt;
    return SettingsBlockGrid(
      blocks: [
        SettingsBlockSpan(
          span: 12,
          child: SettingsBlock(
            title: tr('بدء التشغيل الفعلي'),
            subtitle: tr('يحمي البيانات الحقيقية من أداة الصيانة'),
            tint: AppColors.warning,
            child: startedAt == null
                ? SettingsDangerRow(
                    key: const Key('production_start_row'),
                    icon: PhosphorIconsBold.sealCheck,
                    title: tr('أعلن أن البيانات صارت حقيقية'),
                    sub: tr('اضغطه بعد انتهاء التجربة وإدخال الأرصدة الافتتاحية. لا يمكن الرجوع عنه.'),
                    actionLabel: tr('إعلان بدء التشغيل'),
                    onPressed: _busy ? () {} : _declare,
                  )
                : Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(18, 4, 18, 18),
                    child: Text(
                      tr('التشغيل الفعلي معلن منذ {at}',
                          {'at': formatDateClock(startedAt)}),
                      key: const Key('production_started_text'),
                      style: const TextStyle(fontSize: FontScale.body),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
