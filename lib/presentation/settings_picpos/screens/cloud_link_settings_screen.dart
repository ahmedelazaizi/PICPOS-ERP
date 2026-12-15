import 'package:picpos_erp/core/i18n/tr.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/auth_providers.dart';
import '../../../services/cloud_sync/cloud_link_controller.dart';
import '../../../services/cloud_sync/cloud_link_validation.dart' show CloudLinkFormErrors;
import '../../widgets/technical_text_field.dart';
import '../widgets/cloud_link_settings_block.dart';
import 'cloud_sync_conflicts_screen.dart';
import 'field_expense_categories_screen.dart';

/// Company cloud link (I-3): credentials, test connection, sync now, status
/// and the cloud sync conflicts list with retry. Admin-only (the entry row
/// is hidden for non-admins).
class CloudLinkSettingsScreen extends ConsumerStatefulWidget {
  const CloudLinkSettingsScreen({super.key});

  @override
  ConsumerState<CloudLinkSettingsScreen> createState() =>
      _CloudLinkSettingsScreenState();
}

class _CloudLinkSettingsScreenState
    extends ConsumerState<CloudLinkSettingsScreen> {
  final _url = TextEditingController();
  final _linkId = TextEditingController();
  final _secret = TextEditingController();
  final _interval = TextEditingController(text: '5');
  bool _enabled = false;
  bool _busy = false;
  CloudLinkView? _view;
  CloudLinkFormErrors _errors = const CloudLinkFormErrors();

  CloudLinkController get _ctrl => ref.read(cloudLinkControllerProvider);

  @override
  void initState() {
    super.initState();
    _reload(fillForm: true);
  }

  @override
  void dispose() {
    _url.dispose();
    _linkId.dispose();
    _secret.dispose();
    _interval.dispose();
    super.dispose();
  }

  Future<void> _reload({bool fillForm = false}) async {
    final v = await _ctrl.load();
    if (!mounted) return;
    setState(() {
      _view = v;
      if (fillForm) {
        _enabled = v.enabled;
        _url.text = v.url;
        _linkId.text = v.linkId;
        _interval.text = '${v.intervalMinutes}';
      }
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('تعذّر تنفيذ العملية: {error}', {'error': '$e'}),
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      await _reload();
    }
  }

  void _clearError({bool url = false, bool linkId = false, bool secret = false}) {
    if (_errors.isEmpty) return;
    setState(() => _errors = CloudLinkFormErrors(
          url: url ? null : _errors.url,
          linkId: linkId ? null : _errors.linkId,
          secret: secret ? null : _errors.secret,
        ));
  }

  /// Judges the three technical fields; true when the form may go on.
  Future<bool> _formIsValid() async {
    final errors = await _ctrl.validate(
      enabled: _enabled,
      url: _url.text,
      linkId: _linkId.text,
      secret: _secret.text,
    );
    if (mounted) setState(() => _errors = errors);
    return errors.isEmpty;
  }

  Future<void> _save() => _run(() async {
        if (!await _formIsValid()) return;
        await _ctrl.save(
          enabled: _enabled,
          url: _url.text,
          linkId: _linkId.text,
          secret: _secret.text,
          intervalMinutes: int.tryParse(_interval.text.trim()) ?? 5,
          postingUserId: ref.read(authProvider).user?.id,
        );
        _secret.clear();
        if (mounted) AppToast.show(context, tr('تم الحفظ'));
      });

  Future<void> _test() => _run(() async {
        if (!await _formIsValid()) return;
        final r = await _ctrl.testConnection(
            url: _url.text, linkId: _linkId.text, secret: _secret.text);
        final company = r['company'];
        final name = company is Map ? '${company['name']}' : '';
        if (mounted) {
          AppToast.show(context, tr('متصل: {name}', {'name': name}));
        }
      });

  Future<void> _sync({bool full = false}) => _run(() async {
        final r = await _ctrl.syncNow(fullPush: full);
        if (!mounted) return;
        if (r == null) {
          AppToast.show(context, tr('إعدادات الربط غير مكتملة'),
              type: ToastType.warning);
        } else if (!r.ok) {
          AppToast.show(context, tr('فشلت المزامنة: {error}', {'error': r.error}),
              type: ToastType.error);
        } else {
          AppToast.show(
              context,
              tr('اكتملت المزامنة: رُحّل {posted}، تعارض {conflicts}',
                  {'posted': r.posted, 'conflicts': r.conflicts}));
        }
      });

  @override
  Widget build(BuildContext context) {
    final v = _view;
    return Scaffold(
      appBar: AppBar(title: Text(tr('ربط الشركة بالسحابة'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            value: _enabled,
            onChanged: (x) => setState(() => _enabled = x),
            title: Text(tr('تفعيل الربط')),
            subtitle: Text(tr('المستندات الميدانية تُرحَّل باسم المستخدم الحالي')),
          ),
          TechnicalTextField(
            key: const Key('cloud_link_url'),
            controller: _url,
            label: tr('عنوان السيرفر السحابي'),
            errorText: _errors.url,
            onChanged: (_) => _clearError(url: true),
          ),
          TechnicalTextField(
            key: const Key('cloud_link_id'),
            controller: _linkId,
            label: tr('معرّف الربط'),
            errorText: _errors.linkId,
            onChanged: (_) => _clearError(linkId: true),
          ),
          TechnicalTextField(
            key: const Key('cloud_link_secret'),
            controller: _secret,
            secret: true,
            label: tr('مفتاح الربط'),
            errorText: _errors.secret,
            helperText: v != null && v.hasSecret
                ? tr('اتركه فارغاً للإبقاء على المفتاح المحفوظ')
                : null,
            onChanged: (_) => _clearError(secret: true),
          ),
          TextField(
            controller: _interval,
            keyboardType: TextInputType.number,
            decoration:
                InputDecoration(labelText: tr('الفاصل الزمني للمزامنة (دقائق)')),
          ),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(onPressed: _busy ? null : _save, child: Text(tr('حفظ'))),
            OutlinedButton(
                onPressed: _busy ? null : _test, child: Text(tr('اختبار الاتصال'))),
            OutlinedButton(
                onPressed: _busy ? null : () => _sync(), child: Text(tr('مزامنة الآن'))),
            TextButton(
                onPressed: _busy ? null : () => _sync(full: true),
                child: Text(tr('دفع كامل للبيانات'))),
            OutlinedButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const FieldExpenseCategoriesScreen())),
                child: Text(tr('فئات مصروفات المندوب'))),
          ]),
          if (_busy) const Padding(
            padding: EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(),
          ),
          const Divider(height: 32),
          Text(tr('الحالة'), style: Theme.of(context).textTheme.titleMedium),
          if (v != null) ...[
            ListTile(dense: true, title: Text(cloudLinkStatusLine(v))),
            ListTile(
                dense: true,
                title: Text(tr('مستندات مرحّلة: {n}', {'n': v.posted}))),
            if (v.lastError != null)
              ListTile(
                dense: true,
                title: Text(tr('آخر خطأ: {error}', {'error': v.lastError})),
                textColor: AppColors.error,
              ),
          ],
          const Divider(height: 32),
          if (v == null || v.conflicts.isEmpty)
            ListTile(dense: true, title: Text(tr('لا توجد تعارضات')))
          else
            ListTile(
              title: Text(tr('تعارضات المزامنة: {n} — عرض',
                  {'n': v.conflicts.length})),
              trailing: const Icon(Icons.chevron_left),
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => CloudSyncConflictsScreen(conflicts: v.conflicts),
                ));
                if (mounted) await _reload();
              },
            ),
        ],
      ),
    );
  }
}
