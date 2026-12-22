part of 'linked_devices_section.dart';

// ═══════════════════════════════════════════════════════════════════════════
// 2. تطبيق المندوب (السحابة)
// ═══════════════════════════════════════════════════════════════════════════

class _CloudDevicesBody extends ConsumerStatefulWidget {
  const _CloudDevicesBody({super.key});

  @override
  ConsumerState<_CloudDevicesBody> createState() => _CloudDevicesBodyState();
}

class _CloudDevicesBodyState extends ConsumerState<_CloudDevicesBody> {
  late Future<CloudLinkView> _status = _loadStatus();
  late Future<List<CloudRepDeviceView>?> _devices = _loadDevices();

  CloudLinkController get _controller => ref.read(cloudLinkControllerProvider);

  Future<CloudLinkView> _loadStatus() => _controller.load(includeSecret: false);
  Future<List<CloudRepDeviceView>?> _loadDevices() =>
      _controller.listRepDevices();

  void _reload() => setState(() {
    _status = _loadStatus();
    _devices = _loadDevices();
  });

  Future<void> _revoke(CloudRepDeviceView device) async {
    final ok = await showPicPosConfirm(
      context,
      icon: PhosphorIconsBold.linkBreak,
      title: tr('إلغاء الربط'),
      message: tr(
        'سيُسجَّل خروج تطبيق المندوب على هذا الهاتف وتُمسح بياناته المحلية، ولن يعمل حتى يُقرن برمز جديد.',
      ),
      confirmLabel: tr('إلغاء الربط'),
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      await _controller.revokeRepDevice(device.deviceId);
      if (!mounted) return;
      AppToast.show(context, tr('تم إلغاء ربط الجهاز'));
      _reload();
    } catch (e, st) {
      if (mounted) AppErrorHandler.handle(context, e, st);
    }
  }

  Future<void> _issueForRep() async {
    final gid = await showDialog<String>(
      context: context,
      builder: (_) => const _RepPickerDialog(),
    );
    if (gid == null || !mounted) return;
    await showRepPairingCodeFlow(context, _controller, gid);
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<CloudLinkView>(
      future: _status,
      builder: (context, snap) {
        final v = snap.data;
        final enabled = v?.enabled ?? false;
        return SettingsRowsBody(
          children: [
            if (v != null && enabled) ...[
              const SizedBox(height: 4),
              _cloudDevices(),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('ld_rep_issue'),
                  onPressed: enabled ? _issueForRep : null,
                  icon: const Icon(PhosphorIconsBold.deviceMobile, size: IconScale.small),
                  label: Text(tr('إصدار رمز اقتران لمندوب')),
                ),
              ],
            ),
            const SizedBox(height: 14),
          ],
        );
      },
    );
  }

  Widget _cloudDevices() => FutureBuilder<List<CloudRepDeviceView>?>(
    future: _devices,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const _Loading();
      }
      if (snap.hasError) {
        final e = snap.error;
        final reason = e is CloudLinkException ? e.code : '$e';
        return _Muted(
          key: const Key('ld_cloud_error'),
          text: tr('تعذّر جلب هواتف المناديب من السحابة: {e}', {'e': reason}),
        );
      }
      final devices = snap.data ?? const <CloudRepDeviceView>[];
      final sorted = _sortedRepDevices(devices);
      return _CollapsibleDevices(
        title: tr('هواتف المناديب المقترنة'),
        tileKey: const Key('ld_rep_devices'),
        revokedCount: devices.where((d) => d.revoked).length,
        count: devices.length,
        children: [
          if (devices.isEmpty) _Muted(text: tr('لا هواتف مناديب مقترنة بعد')),
          for (final d in sorted.take(8)) _repRow(d),
          if (sorted.length > 8)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const Key('ld_rep_show_all'),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => _AllRepDevicesScreen(onRevoke: _revoke),
                  ),
                ),
                child: Text(tr('عرض الكل')),
              ),
            ),
        ],
      );
    },
  );

  Widget _repRow(CloudRepDeviceView d) => _DeviceRow(
    key: Key('ld_cloud_${d.deviceId}'),
    icon: PhosphorIconsBold.deviceMobile,
    title: [
      d.employeeName ?? tr('مندوب'),
      if ((d.deviceName ?? '').isNotEmpty) d.deviceName!,
    ].join(' · '),
    sub: [
      tr('آخر ظهور: {t}', {'t': _fmt(d.lastSeenAt)}),
      tr('اقترن: {t}', {'t': _fmt(d.pairedAt)}),
    ].join(' · '),
    revoked: d.revoked,
    revokeKey: Key('ld_cloud_revoke_${d.deviceId}'),
    onRevoke: () => _revoke(d),
  );
}

class _AllRepDevicesScreen extends ConsumerStatefulWidget {
  const _AllRepDevicesScreen({required this.onRevoke});
  final Future<void> Function(CloudRepDeviceView) onRevoke;

  @override
  ConsumerState<_AllRepDevicesScreen> createState() =>
      _AllRepDevicesScreenState();
}

class _AllRepDevicesScreenState extends ConsumerState<_AllRepDevicesScreen> {
  late Future<List<CloudRepDeviceView>?> _devices = ref
      .read(cloudLinkControllerProvider)
      .listRepDevices();
  String _query = '';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('هواتف المناديب المقترنة'))),
    body: FutureBuilder<List<CloudRepDeviceView>?>(
      future: _devices,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done)
          return const _Loading();
        if (snapshot.hasError) {
          return _Muted(text: tr('تعذّر تحميل هواتف المناديب'));
        }
        final devices = _sortedRepDevices(snapshot.data ?? []);
        final filtered = devices
            .where(
              (d) => '${d.employeeName ?? ''} ${d.deviceName ?? ''}'
                  .toLowerCase()
                  .contains(_query.toLowerCase()),
            )
            .toList();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              onChanged: (query) => setState(() => _query = query),
              decoration: InputDecoration(
                labelText: tr('بحث باسم المندوب أو الجهاز'),
              ),
            ),
            const SizedBox(height: 12),
            for (final d in filtered)
              _DeviceRow(
                icon: PhosphorIconsBold.deviceMobile,
                title: [
                  d.employeeName ?? tr('مندوب'),
                  if ((d.deviceName ?? '').isNotEmpty) d.deviceName!,
                ].join(' · '),
                sub: tr('آخر ظهور: {t}', {'t': _fmt(d.lastSeenAt)}),
                revoked: d.revoked,
                revokeKey: Key('ld_all_revoke_${d.deviceId}'),
                onRevoke: () async {
                  await widget.onRevoke(d);
                  if (mounted)
                    setState(
                      () => _devices = ref
                          .read(cloudLinkControllerProvider)
                          .listRepDevices(),
                    );
                },
              ),
          ],
        );
      },
    ),
  );
}

/// اختيارُ مندوبٍ (‏موظّفٌ نشطٌ بوسم «مندوب» وله معرّفٌ عام) لإصدار رمزه.
class _RepPickerDialog extends ConsumerStatefulWidget {
  const _RepPickerDialog();

  @override
  ConsumerState<_RepPickerDialog> createState() => _RepPickerDialogState();
}

class _RepPickerDialogState extends ConsumerState<_RepPickerDialog> {
  String? _gid;

  @override
  Widget build(BuildContext context) {
    final profiles = ref.watch(hrProfilesProvider);
    final reps = [
      for (final p in profiles.value ?? const <EmployeeProfile>[])
        if (p.isRep && p.isActive && (p.globalId ?? '').isNotEmpty) p,
    ];
    return PicPosDialog(
      icon: PhosphorIconsBold.deviceMobile,
      title: tr('إصدار رمز اقتران لمندوب'),
      width: 520,
      onCancel: () => Navigator.pop(context),
      primaryAction: PicPosDialogAction(
        label: tr('متابعة'),
        onPressed: _gid == null ? null : () => Navigator.pop(context, _gid),
      ),
      body: [
        if (profiles.isLoading)
          const _Loading()
        else if (reps.isEmpty)
          _Muted(
            key: const Key('ld_rep_none'),
            text: tr(
              'لا مناديب نشطون — حدّد وسم «مندوب» في ملف الموظف من شؤون الموظفين.',
            ),
          )
        else
          DropdownButtonFormField<String>(
            key: const Key('ld_rep_picker'),
            initialValue: _gid,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('المندوب')),
            items: [
              for (final r in reps)
                DropdownMenuItem(
                  value: r.globalId,
                  child: Text(trData(r.name), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _gid = v),
          ),
      ],
    );
  }
}
