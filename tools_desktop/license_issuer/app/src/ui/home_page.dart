import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../app_state.dart';
import 'issue_page.dart';
import 'ledger_page.dart';
import 'settings_page.dart';
import 'theme.dart';

class IssuerApp extends StatelessWidget {
  const IssuerApp({super.key, required this.controller});
  final IssuerController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مُصدِر تراخيص PicPos',
      debugShowCheckedModeBanner: false,
      theme: buildIssuerTheme(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: HomePage(controller: controller),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.controller});
  final IssuerController controller;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _index = 0;

  static const _tabs = [
    (Icons.add_moderator_rounded, 'إصدار ترخيص جديد', ValueKey('tab-issue')),
    (Icons.receipt_long_rounded, 'السجل', ValueKey('tab-ledger')),
    (Icons.settings_rounded, 'الإعدادات', ValueKey('tab-settings')),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          _header(),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: IndexedStack(
                    index: _index,
                    children: [
                      IssuePage(controller: widget.controller),
                      LedgerPage(
                          controller: widget.controller, active: _index == 1),
                      SettingsPage(controller: widget.controller),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Brand.border)),
        boxShadow: [
          BoxShadow(
              color: Color(0x0F012258), blurRadius: 12, offset: Offset(0, 3)),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
      child: Row(
        children: [
          Image.asset('assets/brand/logo.png', height: 40),
          const SizedBox(width: 14),
          const Text('مُصدِر تراخيص PicPos',
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w800, color: Brand.navy)),
          const Spacer(),
          for (var i = 0; i < _tabs.length; i++) ...[
            _tab(i),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _tab(int i) {
    final (icon, label, key) = _tabs[i];
    final selected = _index == i;
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _index = i),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? Brand.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: selected ? Colors.white : Brand.navy),
            const SizedBox(width: 8),
            Text(label,
                style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : Brand.navy)),
          ],
        ),
      ),
    );
  }
}
