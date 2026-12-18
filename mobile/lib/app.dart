import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'l10n/strings.dart';
import 'screens/common.dart';
import 'printing/print_service.dart';
import 'screens/expense_screen.dart';
import 'screens/location_permission.dart';
import 'screens/pairing_screen.dart';
import 'screens/print_screen.dart';
import 'screens/route_screen.dart';
import 'screens/sync_screen.dart';
import 'state/app_controller.dart';
import 'package:picpos_ui/picpos_ui.dart' show PicPosHeaderAction, PicPosHeroBar, PicPosIcons, buildPicPosTheme;

class PicposVanApp extends StatefulWidget {
  const PicposVanApp({super.key, required this.controller, this.printService, this.initialLocale = const Locale('ar')});
  final AppController controller;

  /// Receipt printing (I-4); null hides the printing entry (tests).
  final PrintService? printService;
  final Locale initialLocale;
  @override
  State<PicposVanApp> createState() => _PicposVanAppState();
}

class _PicposVanAppState extends State<PicposVanApp> {
  late Locale _locale = widget.initialLocale;
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    // Print results arrive after the sale screen has closed: show them on
    // the app-level messenger. A failed print never undoes the sale.
    widget.printService?.onOutcome = (o) {
      final ctx = _messenger.currentContext;
      if (ctx == null) return;
      _messenger.currentState?.showSnackBar(SnackBar(content: Text(printOutcomeText(S.of(ctx), o))));
    };
  }

  @override
  Widget build(BuildContext context) {
    final ps = widget.printService;
    ps?.locale = _locale.languageCode;
    final app = AppScope(
      controller: widget.controller,
      child: MaterialApp(
        scaffoldMessengerKey: _messenger,
        onGenerateTitle: (context) => S.of(context).t('appTitle'),
        debugShowCheckedModeBanner: false,
        locale: _locale,
        supportedLocales: S.supported,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildPicPosTheme(Brightness.light),
        darkTheme: buildPicPosTheme(Brightness.dark),
        home: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final c = widget.controller;
            if (!c.isPaired) return const PairingScreen();
            if (!c.loggedIn) return const LoginScreen();
            return HomeShell(
              onToggleLocale: () => setState(
                  () => _locale = _locale.languageCode == 'ar' ? const Locale('en') : const Locale('ar')),
            );
          },
        ),
      ),
    );
    return ps == null ? app : PrintScope(service: ps, child: app);
  }
}

/// Phone layout: top app bar + Material navigation bar (3 destinations).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.onToggleLocale});
  final VoidCallback onToggleLocale;
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    // K-3: the route is open — the moment to ask for location (rationale first).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) askLocationIfNeeded(context, AppScope.of(context));
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = AppScope.of(context);
    final titles = [s.t('todayRoute'), s.t('vanStock'), s.t('sync')];
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(56 + MediaQuery.paddingOf(context).top),
        child: SafeArea(
          bottom: false,
          child: PicPosHeroBar(
          title: titles[_index],
          actions: [
            PicPosHeaderAction(icon: Icons.translate, label: s.t('language'), onPressed: widget.onToggleLocale),
            PicPosHeaderAction(
              key: const Key('openExpense'),
              icon: PicPosIcons.payment,
              label: s.t('expense'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ExpenseScreen())),
            ),
            if (PrintScope.maybeOf(context) case final ps?)
              PicPosHeaderAction(
                key: const Key('openPrinting'),
                icon: PicPosIcons.print,
                label: s.t('printing'),
                badge: ps.queue.isEmpty ? null : '${ps.queue.length}',
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PrintCenterScreen())),
              ),
            // The sync tab (index 2) carries its own «sync now» button: one per screen.
            if (_index != 2)
              PicPosHeaderAction(
                key: const Key('headerSyncNow'),
                icon: PicPosIcons.sync,
                label: s.t('syncNow'),
                onPressed: c.syncing ? null : c.syncNow,
              ),
          ],
          ),
        ),
      ),
      body: SafeArea(
        child: IndexedStack(
          index: _index,
          children: const [RouteScreen(), VanStockScreen(), SyncScreen()],
        ),
      ),
      bottomNavigationBar: Visibility(
        visible: MediaQuery.viewInsetsOf(context).bottom == 0,
        maintainState: true,
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            height: 64,
            indicatorColor: Theme.of(context).colorScheme.primary.withValues(alpha: .14),
            labelTextStyle: WidgetStatePropertyAll(Theme.of(context).textTheme.labelSmall),
          ),
          child: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              NavigationDestination(icon: const Icon(PicPosIcons.route), selectedIcon: const Icon(Icons.route), label: titles[0]),
              NavigationDestination(icon: const Icon(PicPosIcons.inventory), selectedIcon: const Icon(Icons.inventory_2), label: titles[1]),
              NavigationDestination(icon: const Icon(PicPosIcons.sync), selectedIcon: const Icon(Icons.sync), label: titles[2]),
            ],
          ),
        ),
      ),
    );
  }
}
