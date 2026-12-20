import 'package:flutter/material.dart';

import '../app_state.dart';
import 'theme.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});
  final IssuerController controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _key;
  late final TextEditingController _ledger;
  late bool _confirm;
  String? _ledgerError;
  String? _status;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    final s = widget.controller.settings;
    _key = TextEditingController(text: s.privateKeyPath);
    _ledger = TextEditingController(text: s.ledgerPath);
    _confirm = s.confirmBeforeIssue;
    widget.controller.addListener(_sync);
  }

  /// Settings arrive asynchronously at start-up.
  void _sync() {
    final s = widget.controller.settings;
    if (_key.text.isEmpty && _ledger.text.isEmpty && !_touched) {
      _key.text = s.privateKeyPath;
      _ledger.text = s.ledgerPath;
      _confirm = s.confirmBeforeIssue;
      if (mounted) setState(() {});
    }
  }

  bool _touched = false;

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    _key.dispose();
    _ledger.dispose();
    super.dispose();
  }

  /// Offered only while no key path is saved or typed and the file exists.
  bool get _showSuggestion =>
      widget.controller.settings.privateKeyPath.trim().isEmpty &&
      _key.text.trim().isEmpty &&
      widget.controller.suggestedKeyExists;

  /// Fills the field only; nothing is saved until the user presses save.
  void _useSuggestion() {
    setState(() {
      _touched = true;
      _key.text = IssuerController.suggestedKeyPath;
    });
  }

  Future<void> _pickKey() async {
    final path = await widget.controller.dialogs.pickPrivateKeyFile();
    if (path == null || !mounted) return;
    setState(() {
      _touched = true;
      _key.text = path;
    });
  }

  Future<void> _pickLedger() async {
    final path = await widget.controller.dialogs.pickLedgerFile();
    if (path == null || !mounted) return;
    setState(() {
      _touched = true;
      _ledger.text = path;
      _ledgerError = widget.controller.validateLedgerPath(path);
    });
  }

  Future<void> _save() async {
    final error = await widget.controller.saveSettings(IssuerSettings(
      privateKeyPath: _key.text,
      ledgerPath: _ledger.text,
      confirmBeforeIssue: _confirm,
    ));
    if (!mounted) return;
    setState(() {
      _ledgerError = error;
      _statusIsError = error != null;
      _status = error ?? 'تم حفظ الإعدادات.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 24),
      children: [
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle(Icons.settings_rounded, 'الإعدادات'),
              const SizedBox(height: 20),
              const Text('ملف المفتاح الخاص',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('key-path-field'),
                      controller: _key,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.left,
                      onChanged: (_) => setState(() => _touched = true),
                      decoration: const InputDecoration(
                        hintText: r'D:\...\private_key.txt',
                        prefixIcon: Icon(Icons.key_rounded),
                        helperText:
                            'يُحفظ المسار فقط. لا يُقرأ الملف إلا لحظة الإصدار.',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      key: const ValueKey('key-browse'),
                      onPressed: _pickKey,
                      icon: const Icon(Icons.folder_open_rounded),
                      label: const Text('استعراض'),
                    ),
                  ),
                ],
              ),
              if (_showSuggestion)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    key: const ValueKey('key-suggestion'),
                    children: [
                      const Icon(Icons.lightbulb_outline_rounded, size: 18),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          IssuerController.suggestedKeyPath,
                          textDirection: TextDirection.ltr,
                        ),
                      ),
                      const SizedBox(width: 12),
                      TextButton(
                        key: const ValueKey('key-suggestion-use'),
                        onPressed: _useSuggestion,
                        child: const Text('استعمال المسار المقترح'),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 20),
              const Text('ملف سجل التراخيص',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('ledger-path-field'),
                      controller: _ledger,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.left,
                      onChanged: (v) => setState(() {
                        _touched = true;
                        _ledgerError = widget.controller.validateLedgerPath(v);
                      }),
                      decoration: InputDecoration(
                        hintText: 'الافتراضي: issued_licenses.csv بجوار المفتاح',
                        prefixIcon: const Icon(Icons.receipt_long_rounded),
                        helperText:
                            'يُرفض أي مسار داخل مستودع git.',
                        errorText: _ledgerError,
                        errorMaxLines: 3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      key: const ValueKey('ledger-browse'),
                      onPressed: _pickLedger,
                      icon: const Icon(Icons.folder_open_rounded),
                      label: const Text('استعراض'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                key: const ValueKey('confirm-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('تأكيد قبل كل إصدار'),
                subtitle: const Text('يعرض نافذة تأكيد برقم الجهاز والإصدار والمرجع.'),
                value: _confirm,
                onChanged: (v) => setState(() {
                  _touched = true;
                  _confirm = v;
                }),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton.icon(
                    key: const ValueKey('settings-save'),
                    onPressed: _ledgerError == null ? _save : null,
                    icon: const Icon(Icons.save_rounded),
                    label: const Text('حفظ الإعدادات'),
                  ),
                  const SizedBox(width: 16),
                  if (_status != null)
                    Expanded(
                      child: Text(
                        _status!,
                        key: const ValueKey('settings-status'),
                        style: TextStyle(
                            color:
                                _statusIsError ? Brand.danger : Brand.success),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Brand.navy.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.shield_outlined, color: Brand.navy),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'أداة داخلية: لا تتصل بالشبكة ولا تُسجّل المفتاح ولا تحفظه. '
                  'لا تُنقل إلى المثبّت ولا تُسلَّم للعميل.',
                  style: TextStyle(height: 1.6),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
