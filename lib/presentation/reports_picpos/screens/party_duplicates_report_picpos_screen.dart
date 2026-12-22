import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'package:picpos_erp/core/i18n/tr.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/party_duplicates_report_provider.dart';
import '../../../domain/models/party_name_match.dart';
import '../../picpos_shell/picpos_report_tabs.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../picpos_shell/picpos_surface.dart';

/// Read-only report: parties whose names collide after normalization, plus the
/// existing customer-and-supplier parties. It never merges or deletes anything.
class PartyDuplicatesReportPicposScreen extends ConsumerStatefulWidget {
  const PartyDuplicatesReportPicposScreen({super.key});

  @override
  ConsumerState<PartyDuplicatesReportPicposScreen> createState() =>
      _PartyDuplicatesReportPicposScreenState();
}

class _PartyDuplicatesReportPicposScreenState
    extends ConsumerState<PartyDuplicatesReportPicposScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(partyDuplicatesReportProvider);
    return PicPosScreenScaffold(
      title: tr('تقرير الأسماء المكررة'),
      subtitle: tr('عرض فقط: لا دمج ولا حذف'),
      icon: PhosphorIconsBold.usersThree,
      subHeader: PicPosReportTabs(
        controller: _tabs,
        tabs: [
          (
            label: tr('أسماء متطابقة'),
            icon: PhosphorIconsBold.copy,
            badge: async.value?.groups.length.toString()
          ),
          (
            label: tr('أطراف عميل ومورد'),
            icon: PhosphorIconsBold.arrowsLeftRight,
            badge: async.value?.dualParties.length.toString()
          ),
        ],
      ),
      bodyPadding: EdgeInsets.zero,
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text(tr('خطأ في تحميل التقرير: {e}', {'e': e}),
              style: const TextStyle(color: AppColors.error)),
        ),
        data: (report) => _tabs.index == 0
            ? _groups(report.groups)
            : _rows(report.dualParties, tr('لا توجد أطراف بصفتين')),
      ),
    );
  }

  Widget _groups(List<List<PartyNameMatch>> groups) {
    if (groups.isEmpty) return _empty(tr('لا توجد أسماء متطابقة'));
    return ListView(
      children: [
        for (final group in groups) ...[
          Container(
            color: context.picposField,
            padding: const EdgeInsetsDirectional.fromSTEB(26, 8, 26, 8),
            child: Text(group.first.name,
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: context.picposText)),
          ),
          for (final p in group) _row(p),
        ],
      ],
    );
  }

  Widget _rows(List<PartyNameMatch> parties, String emptyText) {
    if (parties.isEmpty) return _empty(emptyText);
    return ListView(children: [for (final p in parties) _row(p)]);
  }

  Widget _row(PartyNameMatch p) {
    final role = p.isCustomer && p.isSupplier
        ? tr('عميل ومورد')
        : p.isCustomer
            ? tr('عميل')
            : tr('مورد');
    final style = TextStyle(fontSize: FontScale.caption, color: context.picposText);
    return Container(
      decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.picposHairline))),
      padding: const EdgeInsetsDirectional.fromSTEB(26, 9, 26, 9),
      child: Row(children: [
        Expanded(flex: 3, child: Text(p.name, style: style)),
        Expanded(flex: 1, child: Text(role, style: style)),
        Expanded(flex: 1, child: Text(p.accountCode ?? '—', style: style)),
        Expanded(
            flex: 1, child: Text(p.balance.toStringAsFixed(2), style: style)),
      ]),
    );
  }

  Widget _empty(String text) => Center(
      child: Text(text, style: TextStyle(color: context.picposMuted)));
}
