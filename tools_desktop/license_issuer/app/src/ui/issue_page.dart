import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../issuer_service.dart';
import 'theme.dart';

class IssuePage extends StatefulWidget {
  const IssuePage({super.key, required this.controller});
  final IssuerController controller;

  @override
  State<IssuePage> createState() => _IssuePageState();
}

/// Upper-cases and removes spaces and dashes while typing.
class _MachineIdFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final text = normalizeMachineId(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class _IssuePageState extends State<IssuePage> {
  final _machine = TextEditingController();
  final _reference = TextEditingController();
  final _moduleInput = TextEditingController();
  final List<String> _modules = [];
  IssueEdition? _edition;
  String? _moduleError;

  bool _busy = false;
  String? _license;
  bool _revealed = true;
  String? _error;
  String? _notice;
  final GlobalKey _resultKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onController);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    _machine.dispose();
    _reference.dispose();
    _moduleInput.dispose();
    super.dispose();
  }

  void _onController() => setState(() {});

  bool get _machineOk => isValidMachineId(_machine.text);
  bool get _referenceOk => isValidReference(_reference.text);
  bool get _canIssue =>
      !_busy &&
      _machineOk &&
      _edition != null &&
      _referenceOk &&
      _moduleInput.text.trim().isEmpty;

  void _addModule() {
    final tag = _moduleInput.text.trim();
    if (tag.isEmpty) return;
    String? error;
    if (!isValidModuleTag(tag)) {
      error = 'وحدة غير صالحة: تبدأ بحرف إنجليزي صغير ثم حروف صغيرة أو أرقام '
          'أو «_» (حتى 32 خانة).';
    } else if (_modules.contains(tag)) {
      error = 'هذه الوحدة مضافة مسبقاً.';
    } else if (_modules.length >= kMaxModules) {
      error = 'تجاوزت الحد الأقصى للوحدات ($kMaxModules).';
    }
    setState(() {
      _moduleError = error;
      if (error == null) {
        _modules.add(tag);
        _moduleInput.clear();
      }
    });
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = normalizeMachineId(data?.text ?? '');
    if (!mounted) return;
    if (text.isEmpty) {
      _snack('الحافظة فارغة.');
      return;
    }
    setState(() => _machine.text = text);
  }

  Future<bool> _confirm() async {
    final edition = _edition!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('confirm-dialog'),
        title: const Text('تأكيد الإصدار'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('هل أنت متأكد؟ هذا الترخيص مرتبط بهذا الجهاز وحده.'),
            const SizedBox(height: 16),
            _kv('رقم الجهاز', normalizeMachineId(_machine.text), ltr: true),
            _kv('الإصدار', edition.arabic),
            _kv('المرجع', _reference.text.trim()),
            if (_modules.isNotEmpty) _kv('الوحدات', _modules.join('، ')),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            key: const ValueKey('confirm-yes'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('نعم، أصدِر الترخيص'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Widget _kv(String k, String v, {bool ltr = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 90,
              child: Text(k, style: const TextStyle(color: Brand.muted)),
            ),
            Expanded(
              child: Text(
                v,
                textDirection: ltr ? TextDirection.ltr : null,
                textAlign: TextAlign.start,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      );

  Future<void> _issue() async {
    if (!_canIssue) return;
    if (widget.controller.settings.confirmBeforeIssue && !await _confirm()) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
      _license = null;
    });
    final outcome = await widget.controller.issue(
      machineId: _machine.text,
      edition: _edition,
      reference: _reference.text,
      modules: List.of(_modules),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (outcome.ok) {
        _license = outcome.license;
        _revealed = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = _resultKey.currentContext;
          if (ctx != null) {
            Scrollable.ensureVisible(ctx,
                duration: const Duration(milliseconds: 250));
          }
        });
      } else {
        _error = outcome.message;
      }
    });
  }

  Future<void> _copy() async {
    final license = _license;
    if (license == null) return;
    await Clipboard.setData(ClipboardData(text: license));
    if (!mounted) return;
    setState(() => _notice = 'تم نسخ المفتاح إلى الحافظة بنجاح.');
    _snack('تم نسخ المفتاح إلى الحافظة.');
  }

  Future<void> _save() async {
    final license = _license;
    if (license == null) return;
    try {
      final path = await widget.controller.saveLicenseFile(license);
      if (!mounted || path == null) return;
      setState(() => _notice = 'تم حفظ الملف: $path');
    } on Object {
      if (!mounted) return;
      setState(() => _error = 'تعذّر حفظ الملف في المسار المختار.');
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final keyMissing = widget.controller.loaded &&
        widget.controller.settings.privateKeyPath.trim().isEmpty;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 24),
      children: [
        if (keyMissing) ...[
          _banner(Icons.key_off_rounded,
              'لم يُحدَّد ملف المفتاح الخاص بعد. افتح تبويب «الإعدادات» أولاً.'),
          const SizedBox(height: 16),
        ],
        SoftCard(child: _form()),
        if (_error != null) ...[
          const SizedBox(height: 16),
          _banner(Icons.error_outline_rounded, _error!, error: true),
        ],
        if (_license != null) ...[
          const SizedBox(height: 16),
          KeyedSubtree(key: _resultKey, child: _resultCard()),
        ],
      ],
    );
  }

  Widget _banner(IconData icon, String text, {bool error = false}) {
    final color = error ? Brand.danger : Brand.primary;
    return Container(
      key: error ? const ValueKey('error-banner') : null,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: TextStyle(color: color))),
        ],
      ),
    );
  }

  Widget _form() {
    final machineText = _machine.text;
    final machineInvalid = machineText.isNotEmpty && !_machineOk;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle(Icons.add_moderator_rounded, 'إصدار ترخيص جديد'),
        const SizedBox(height: 20),
        const Text('رقم الجهاز', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('machine-field'),
                controller: _machine,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.left,
                inputFormatters: [_MachineIdFormatter()],
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                    letterSpacing: 2, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  hintText: '16 خانة سداسية عشرية',
                  counterText: '${machineText.length}/16',
                  errorText: machineInvalid
                      ? 'الصيغة غير صحيحة: يلزم 16 خانة سداسية عشرية.'
                      : null,
                  suffixIcon: _machineOk
                      ? const Icon(Icons.check_circle_rounded,
                          color: Brand.success)
                      : null,
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                key: const ValueKey('paste-button'),
                onPressed: _paste,
                icon: const Icon(Icons.content_paste_rounded),
                label: const Text('لصق من الحافظة'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Text('الإصدار', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _EditionTile(
                tileKey: const ValueKey('edition-lite'),
                icon: Icons.bolt_rounded,
                title: 'لايت',
                subtitle: 'الإصدار الخفيف',
                selected: _edition == IssueEdition.lite,
                onTap: () => setState(() => _edition = IssueEdition.lite),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _EditionTile(
                tileKey: const ValueKey('edition-full'),
                icon: Icons.workspace_premium_rounded,
                title: 'كامل',
                subtitle: 'الإصدار الكامل',
                selected: _edition == IssueEdition.full,
                onTap: () => setState(() => _edition = IssueEdition.full),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Text('اسم العميل أو مرجع العقد',
            style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('reference-field'),
          controller: _reference,
          maxLength: kMaxReferenceLength,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'مثال: شركة النور — عقد 2026/14',
            prefixIcon: Icon(Icons.badge_outlined),
          ),
        ),
        const SizedBox(height: 12),
        const Text('الوحدات الإضافية (اختياري)',
            style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('module-field'),
                controller: _moduleInput,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.left,
                onChanged: (_) => setState(() => _moduleError = null),
                onSubmitted: (_) => _addModule(),
                decoration: InputDecoration(
                  hintText: 'e.g. restaurant_tables',
                  helperText: _moduleInput.text.trim().isNotEmpty &&
                          _moduleError == null
                      ? 'اضغط Enter أو «إضافة» لإضافة الوحدة.'
                      : null,
                  errorText: _moduleError,
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                key: const ValueKey('module-add'),
                onPressed: _addModule,
                icon: const Icon(Icons.add_rounded),
                label: const Text('إضافة'),
              ),
            ),
          ],
        ),
        if (_modules.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in _modules)
                InputChip(
                  label: Text(m, textDirection: TextDirection.ltr),
                  onDeleted: () => setState(() => _modules.remove(m)),
                ),
            ],
          ),
        ],
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          height: 56,
          child: FilledButton.icon(
            key: const ValueKey('issue-button'),
            onPressed: _canIssue ? _issue : null,
            icon: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.verified_rounded),
            label: const Text('إصدار الترخيص',
                style: TextStyle(fontSize: 17)),
          ),
        ),
      ],
    );
  }

  Widget _resultCard() {
    final license = _license!;
    final shown = _revealed ? license : '•' * 40;
    return SoftCard(
      key: const ValueKey('result-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.check_circle_rounded, color: Brand.success),
              SizedBox(width: 10),
              Text('تم إصدار الترخيص وتسجيله في السجل',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: Brand.success)),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            key: const ValueKey('license-box'),
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Brand.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Brand.border),
            ),
            child: SelectableText(
              shown,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                  fontFamily: 'Consolas', fontSize: 12.5, height: 1.5),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                key: const ValueKey('copy-button'),
                onPressed: _copy,
                icon: const Icon(Icons.copy_rounded),
                label: const Text('نسخ المفتاح'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('save-button'),
                onPressed: _save,
                icon: const Icon(Icons.save_alt_rounded),
                label: const Text('حفظ كملف license.txt'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('reveal-button'),
                onPressed: () => setState(() => _revealed = !_revealed),
                icon: Icon(_revealed
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded),
                label: Text(_revealed ? 'إخفاء' : 'إظهار'),
              ),
            ],
          ),
          if (_notice != null) ...[
            const SizedBox(height: 14),
            Row(
              key: const ValueKey('notice'),
              children: [
                const Icon(Icons.task_alt_rounded,
                    color: Brand.success, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(_notice!,
                      style: const TextStyle(color: Brand.success)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _EditionTile extends StatelessWidget {
  const _EditionTile({
    required this.tileKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final Key tileKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: tileKey,
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: selected
                ? Brand.primary.withValues(alpha: 0.08)
                : Brand.background,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? Brand.primary : Brand.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon,
                  size: 30, color: selected ? Brand.primary : Brand.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    Text(subtitle,
                        style: const TextStyle(
                            fontSize: 12, color: Brand.muted)),
                  ],
                ),
              ),
              if (selected)
                const Icon(Icons.check_circle_rounded, color: Brand.primary),
            ],
          ),
        ),
      ),
    );
  }
}
