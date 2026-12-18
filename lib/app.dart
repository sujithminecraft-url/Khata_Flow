import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';

import 'data/app_database.dart';
import 'data/customer_repository.dart';
import 'data/invoice_repository.dart';
import 'data/inventory_repository.dart';
import 'data/shop_profile_repository.dart';
import 'screens/billing/counter_billing_screen.dart';
import 'screens/billing/sales_register_screen.dart';
import 'screens/help/customer_care_screen.dart';
import 'screens/help/help_screen.dart';
import 'screens/help/quick_start_screen.dart';
import 'screens/inventory/inventory_screen.dart';
import 'screens/ledger/customer_ledger_screen.dart';
import 'screens/lock/pin_lock_screen.dart';
import 'screens/onboarding/shop_profile_screen.dart';
import 'screens/settings/settings_screen.dart';
import 'services/export_service.dart';
import 'services/ota_update_service.dart';
import 'services/update_notification_service.dart';
import 'security/pin_service.dart';
import 'state/session_controller.dart';
import 'widgets/update_banner_or_dialog.dart';

class KhataFlowApp extends StatefulWidget {
  const KhataFlowApp({super.key, required this.database});

  final AppDatabase database;

  @override
  State<KhataFlowApp> createState() => _KhataFlowAppState();
}

class _KhataFlowAppState extends State<KhataFlowApp>
    with WidgetsBindingObserver {
  static const _releaseFeedUrl =
      String.fromEnvironment('KHATAFLOW_RELEASE_FEED_URL');

  late final ShopProfileRepository _profiles =
      ShopProfileRepository(widget.database.database);
  late final InventoryRepository _inventory = InventoryRepository(
    widget.database.database,
    isOwner: () => _session.canViewSensitiveFinancials,
  );
  late final PinService _pinService = PinService();
  late final SessionController _session = SessionController(_pinService);
  late final CustomerRepository _customers =
      CustomerRepository(widget.database.database);
  late final ExportService _exportService = ExportService();
  late final OtaUpdateService _otaUpdateService =
      OtaUpdateService(feedUrl: _releaseFeedUrl);
  late final UpdateNotificationService _updateNotificationService =
      UpdateNotificationService();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<String>? _notificationTapSubscription;
  DateTime? _lastAutomaticUpdateCheck;
  bool _pendingNotificationTap = false;
  late final InvoiceRepository _invoices = InvoiceRepository(
    widget.database.database,
    isOwner: () => _session.canViewSensitiveFinancials,
    pinService: _pinService,
  );
  ShopProfile? _profile;
  ThemeMode _themeMode = ThemeMode.system;
  String? _startupError;
  String _page = 'loading';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session.addListener(_onSessionChanged);
    _notificationTapSubscription =
        _updateNotificationService.updateTapped.listen((_) {
      unawaited(_openUpdateFromNotification());
    });
    unawaited(_initializeUpdateNotifications());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pendingNotificationTap) {
        _pendingNotificationTap = false;
        unawaited(_openUpdateFromNotification());
      }
    });
    _loadProfile();
  }

  Future<void> _initializeUpdateNotifications() async {
    try {
      await _updateNotificationService.initialize();
    } catch (error, stackTrace) {
      developer.log(
        'Could not initialize update notifications.',
        name: 'khataflow.updates',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_checkForUpdatesOnResume());
    }
  }

  Future<void> _checkForUpdatesOnResume() async {
    if (!_otaUpdateService.isSupported || !_otaUpdateService.hasReleaseFeed) {
      return;
    }
    final now = DateTime.now();
    final lastCheck = _lastAutomaticUpdateCheck;
    if (lastCheck != null &&
        now.difference(lastCheck) < const Duration(hours: 6)) {
      return;
    }
    try {
      final release = await _otaUpdateService.checkForUpdate();
      _lastAutomaticUpdateCheck = now;
      if (release != null) {
        await _updateNotificationService.showUpdateAvailable(
          versionName: release.versionName,
          versionCode: release.versionCode,
        );
      }
    } catch (error, stackTrace) {
      developer.log(
        'Automatic update check failed.',
        name: 'khataflow.updates',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _openUpdateFromNotification() async {
    if (!_otaUpdateService.isSupported || !_otaUpdateService.hasReleaseFeed) {
      return;
    }
    try {
      final release = await _otaUpdateService.checkForUpdate();
      if (release == null) return;
      if (!mounted) return;
      final context = _navigatorKey.currentContext;
      if (context == null) {
        _pendingNotificationTap = true;
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (_) => UpdateBannerOrDialog(
          release: release,
          updateService: _otaUpdateService,
        ),
      );
    } catch (error, stackTrace) {
      developer.log(
        'Could not open the update dialog from a notification.',
        name: 'khataflow.updates',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void _onSessionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationTapSubscription?.cancel();
    unawaited(_updateNotificationService.dispose());
    _session.removeListener(_onSessionChanged);
    _session.dispose();
    widget.database.close();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await _profiles.load();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _themeMode = _themeFromName(profile?.themeMode);
        _page = profile == null ? 'setup' : 'lock';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _startupError = 'Could not load the local database: $error';
          _page = 'error';
        });
      }
    }
  }

  ThemeMode _themeFromName(String? value) => switch (value) {
        'LIGHT' => ThemeMode.light,
        'DARK' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> _saveProfile(ShopProfile profile) async {
    await _profiles.save(profile);
    if (!mounted) return;
    setState(() {
      _profile = profile;
      _page = 'quick_start';
    });
  }

  Future<void> _updateProfile(ShopProfile profile) async {
    await _profiles.save(profile);
    if (mounted) {
      setState(() {
        _profile = profile;
        _themeMode = _themeFromName(profile.themeMode);
      });
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        navigatorKey: _navigatorKey,
        title: 'KhataFlow',
        debugShowCheckedModeBanner: false,
        themeMode: _themeMode,
        theme: ThemeData(
          colorScheme:
              ColorScheme.fromSeed(seedColor: const Color(0xFF176B58)),
          useMaterial3: true,
        ),
        darkTheme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF72D7B5),
            brightness: Brightness.dark,
          ),
          useMaterial3: true,
        ),
        home: _buildPage(),
      );

  Widget _buildPage() {
    switch (_page) {
      case 'setup':
        return ShopProfileScreen(
          pinService: _pinService,
          onSaved: (profile) =>
              _saveProfile(profile).catchError((Object error) {
            if (mounted) {
              setState(() {
                _startupError = 'Could not save shop profile: $error';
                _page = 'error';
              });
            }
          }),
        );
      case 'quick_start':
        return QuickStartScreen(
            onContinue: () => setState(() => _page = 'lock'));
      case 'lock':
        final profile = _profile;
        if (profile == null) return const _LoadingScreen();
        return PinLockScreen(
          profile: profile,
          session: _session,
          onAuthenticated: () => setState(() => _page = 'home'),
        );
      case 'home':
        final profile = _profile;
        if (profile == null) return const _LoadingScreen();
        return _HomeScreen(
          profile: profile,
          session: _session,
          inventory: _inventory,
          customers: _customers,
          invoices: _invoices,
          exportService: _exportService,
          otaUpdateService: _otaUpdateService,
          updateNotificationService: _updateNotificationService,
          onProfileChanged: _updateProfile,
          onLock: () {
            _session.lock();
            setState(() => _page = 'lock');
          },
        );
      case 'error':
        return _StartupErrorScreen(
            message: _startupError ?? 'An unexpected startup error occurred.');
      default:
        return const _LoadingScreen();
    }
  }
}

class _HomeScreen extends StatelessWidget {
  const _HomeScreen({
    required this.profile,
    required this.session,
    required this.inventory,
    required this.customers,
    required this.invoices,
    required this.exportService,
    required this.otaUpdateService,
    required this.updateNotificationService,
    required this.onProfileChanged,
    required this.onLock,
  });

  final ShopProfile profile;
  final SessionController session;
  final InventoryRepository inventory;
  final CustomerRepository customers;
  final InvoiceRepository invoices;
  final ExportService exportService;
  final OtaUpdateService otaUpdateService;
  final UpdateNotificationService updateNotificationService;
  final Future<void> Function(ShopProfile) onProfileChanged;
  final VoidCallback onLock;

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = session.role == UserRole.owner;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final role = isOwner ? 'Owner' : 'Staff';
    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF141D19) : const Color(0xFFEEF3F0),
      appBar: AppBar(
        backgroundColor:
            isDark ? const Color(0xFF18231E) : const Color(0xFFF5F8F6),
        surfaceTintColor: Colors.transparent,
        title: Text(
          profile.shopName,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Center(child: _RoleBadge(isOwner: isOwner)),
          ),
          IconButton(
            tooltip: 'Lock / switch role',
            onPressed: onLock,
            icon: const Icon(Icons.lock_outline),
          ),
        ],
      ),
      drawer: Drawer(
        backgroundColor:
            isDark ? const Color(0xFF18231E) : const Color(0xFFF2F6F3),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(24)),
        ),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            children: [
              _ClaySurface(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.storefront_rounded,
                      size: 30,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 14),
                    Text(profile.shopName,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            )),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _RoleBadge(isOwner: isOwner),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$role access is active',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _DrawerSectionLabel(label: 'WORKSPACE'),
              _DrawerItem(
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('Inventory & Stock'),
                onTap: () => _open(
                  context,
                  InventoryScreen(
                    repository: inventory,
                    session: session,
                    profile: profile,
                  ),
                ),
              ),
              _DrawerItem(
                leading: const Icon(Icons.point_of_sale_outlined),
                title: const Text('Counter Billing'),
                onTap: () => _open(
                  context,
                  CounterBillingScreen(
                    invoices: invoices,
                    customers: customers,
                    profile: profile,
                    session: session,
                  ),
                ),
              ),
              _DrawerItem(
                leading: const Icon(Icons.assessment_outlined),
                title: const Text('Sales Register'),
                onTap: () => _open(
                  context,
                  SalesRegisterScreen(
                    invoices: invoices,
                    customers: customers,
                    exportService: exportService,
                    profile: profile,
                    session: session,
                  ),
                ),
              ),
              _DrawerItem(
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: const Text('Customer Balances & Statements'),
                onTap: () => _open(
                  context,
                  CustomerLedgerScreen(
                    customers: customers,
                    invoices: invoices,
                    exportService: exportService,
                    profile: profile,
                    session: session,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _DrawerSectionLabel(label: 'SUPPORT & SETTINGS'),
              _DrawerItem(
                leading: const Icon(Icons.play_circle_outline),
                title: const Text('Quick-Start Guide'),
                onTap: () => _open(context, const QuickStartScreen()),
              ),
              _DrawerItem(
                leading: const Icon(Icons.help_outline),
                title: const Text('Help & Troubleshooting'),
                onTap: () => _open(context, const HelpScreen()),
              ),
              _DrawerItem(
                leading: const Icon(Icons.support_agent_outlined),
                title: const Text('Customer Care'),
                onTap: () =>
                    _open(context, CustomerCareScreen(profile: profile)),
              ),
              _DrawerItem(
                leading: const Icon(Icons.settings_outlined),
                title: const Text('Settings'),
                onTap: () => _open(
                  context,
                  SettingsScreen(
                    profile: profile,
                    otaUpdateService: otaUpdateService,
                    updateNotificationService: updateNotificationService,
                    onProfileChanged: onProfileChanged,
                    onQuickStart: () =>
                        _open(context, const QuickStartScreen()),
                    onHelp: () => _open(context, const HelpScreen()),
                    onCustomerCare: () =>
                        _open(context, CustomerCareScreen(profile: profile)),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1),
              ),
              _DrawerItem(
                leading: const Icon(Icons.lock_outline),
                title: const Text('Lock / switch role'),
                onTap: onLock,
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _ClaySurface(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'YOUR COUNTER',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Welcome, ${profile.ownerNames}',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Signed in with the $role PIN. Your shop data stays on this device.',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ],
              ),
          ),
          const SizedBox(height: 16),
          _ClaySurface(
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                leading: _StatusIcon(
                  icon: session.canViewSensitiveFinancials
                      ? Icons.verified_user_outlined
                      : Icons.visibility_off_outlined,
              ),
                title: Text(
                session.canViewSensitiveFinancials
                      ? 'Owner access is active'
                      : 'Staff restrictions are active',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    session.canViewSensitiveFinancials
                        ? 'Owner-only financial fields are available to owner workflows.'
                        : 'Purchase prices and profit margins are hidden under Staff PIN.',
                  ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _ClaySurface(
            child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                leading: const _StatusIcon(icon: Icons.offline_bolt_outlined),
                title: const Text(
                  'Local-first setup',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                'Shop profile and preferences are stored on this device. '
                'Inventory and billing are stored locally. Cloud sync is '
                'planned for a later phase.',
                  ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
              'Open the menu for Settings, Quick-Start, Help, and Customer Care.',
              style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}

class _RoleBadge extends StatelessWidget {
  const _RoleBadge({required this.isOwner});

  final bool isOwner;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = isOwner
        ? Theme.of(context).colorScheme.primary
        : (isDark ? const Color(0xFFFFB74D) : const Color(0xFF8A4B08));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(isDark ? 0.24 : 0.12),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: color.withOpacity(0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
              isOwner ? Icons.verified_user_outlined : Icons.badge_outlined,
              size: 15,
              color: color,
          ),
          const SizedBox(width: 5),
          Text(
              isOwner ? 'OWNER PIN' : 'STAFF PIN',
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.5,
              ),
          ),
        ],
      ),
    );
  }
}

class _DrawerSectionLabel extends StatelessWidget {
  const _DrawerSectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
        ),
      );
}

class _DrawerItem extends StatelessWidget {
  const _DrawerItem({
    required this.leading,
    required this.title,
    required this.onTap,
  });

  final Widget leading;
  final Widget title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: ListTile(
          leading: leading,
          title: title,
          onTap: onTap,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        ),
      );
}

class _ClaySurface extends StatelessWidget {
  const _ClaySurface({
    required this.child,
    this.padding = const EdgeInsets.all(8),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF202C27) : const Color(0xFFF7FAF8),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark ? Colors.white.withOpacity(0.07) : Colors.white,
        ),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.22 : 0.08),
              blurRadius: 18,
              offset: const Offset(7, 8),
          ),
          BoxShadow(
              color: Colors.white.withOpacity(isDark ? 0.035 : 0.8),
              blurRadius: 12,
              offset: const Offset(-4, -4),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _StatusIcon extends StatelessWidget {
  const _StatusIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary.withOpacity(0.12),
          borderRadius: BorderRadius.circular(15),
        ),
        child: Icon(icon, color: Theme.of(context).colorScheme.primary),
      );
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
}

class _StartupErrorScreen extends StatelessWidget {
  const _StartupErrorScreen({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 48),
                  const SizedBox(height: 16),
                  const Text('KhataFlow could not start'),
                  const SizedBox(height: 8),
                  SelectableText(message),
                ],
              ),
            ),
          ),
        ),
      );
}
