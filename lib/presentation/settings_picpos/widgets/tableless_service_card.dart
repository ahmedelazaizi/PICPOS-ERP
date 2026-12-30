// «سفري وتوصيل بلا طاولات» لمطعم/كافيه — نفسُ خيار أول تشغيل، قابلٌ للتبديل:
// يبقى المطبخُ وتذكرتُه والتوصيل، وتختفي الطاولاتُ ومصمّمُ القاعة.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/business_profile_provider.dart';
import '../../../core/config/industry_tables_policy.dart';
import '../../../core/i18n/tr.dart';

class TablelessServiceCard extends ConsumerWidget {
  const TablelessServiceCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tableless = ref.watch(featureFlagsProvider).kitchenWithoutTables;
    return SwitchListTile(
      key: const Key('settings_tableless_service'),
      contentPadding: EdgeInsets.zero,
      title: Text(tr('سفري وتوصيل بلا طاولات')),
      subtitle: Text(tr('يبقى المطبخ وتذكرته والتوصيل، وتختفي الطاولات.')),
      value: tableless,
      onChanged: (v) async {
        await ref
            .read(settingsRepositoryCachedProvider)
            .save(tablelessServiceSettingKey, '$v');
        ref.invalidate(featureFlagsProvider);
      },
    );
  }
}
