import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../services/admin/data_wipe_service.dart';
import '../../services/maintenance/maintenance_access.dart';
import 'maintenance_screen.dart';

/// The maintenance tool: a separate Windows program that opens the database of
/// the PicPos installed on this device. It is not part of PicPos and is not in
/// its installer.
class MaintenanceApp extends StatelessWidget {
  const MaintenanceApp({super.key, required this.home});

  /// The tool, ready for a sign-in.
  MaintenanceApp.signIn(MaintenanceAccess access, {super.key})
      : home = _MaintenanceLogin(access: access);

  /// The tool could not start; [message] says why and what to do.
  MaintenanceApp.blocked(String message, {super.key})
      : home = _MaintenanceBlocked(message: message);

  final Widget home;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: tr('PicPos — أداة صيانة قاعدة البيانات'),
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Directionality(textDirection: TextDirection.rtl, child: home),
      );
}

class _MaintenanceBlocked extends StatelessWidget {
  const _MaintenanceBlocked({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(PhosphorIconsBold.prohibit,
                    size: IconScale.illustration, color: AppColors.error),
                const SizedBox(height: 16),
                Text(tr('لا يمكن تشغيل أداة الصيانة'),
                    style: const TextStyle(
                        fontSize: FontScale.metric,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: FontScale.body, height: 1.6)),
              ],
            ),
          ),
        ),
      );
}

/// Only a system administrator of this database may enter.
class _MaintenanceLogin extends StatefulWidget {
  const _MaintenanceLogin({required this.access});
  final MaintenanceAccess access;

  @override
  State<_MaintenanceLogin> createState() => _MaintenanceLoginState();
}

class _MaintenanceLoginState extends State<_MaintenanceLogin> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _enter() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    DataWipeService? service;
    String? refusal;
    try {
      (service, refusal) =
          await widget.access.signIn(_username.text, _password.text);
    } catch (e) {
      refusal = tr('تعذّر التحقق من المستخدم: {e}', {'e': e});
    }
    if (!mounted) return;
    final entered = service;
    if (entered == null) {
      setState(() {
        _busy = false;
        _error = refusal;
      });
      return;
    }
    await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
        builder: (_) => Directionality(
            textDirection: TextDirection.rtl,
            child: MaintenanceScreen(service: entered))));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('أداة صيانة قاعدة البيانات'),
                    style: const TextStyle(
                        fontSize: FontScale.metric,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(tr('سجّل الدخول بحساب مدير النظام في PicPos.'),
                    style: const TextStyle(fontSize: FontScale.body)),
                const SizedBox(height: 20),
                TextField(
                  key: const Key('maintenance_username'),
                  controller: _username,
                  autofocus: true,
                  decoration: InputDecoration(labelText: tr('اسم المستخدم')),
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('maintenance_password'),
                  controller: _password,
                  obscureText: true,
                  decoration: InputDecoration(
                      labelText: tr('كلمة المرور'), errorText: _error),
                  onSubmitted: (_) => _enter(),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  key: const Key('maintenance_enter'),
                  onPressed: _busy ? null : _enter,
                  child: Text(_busy ? tr('جارٍ التحقق...') : tr('دخول')),
                ),
              ],
            ),
          ),
        ),
      );
}
