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
import 'security/pin_service.dart';
import 'state/session_controller.dart';

class KhataFlowApp extends StatefulWidget {
  const KhataFlowApp({super.key, required this.database});

  final AppDatabase database;

  @override
  State<KhataFlowApp> createState() => _KhataFlowAppState();
}

class _KhataFlowAppState extends State<KhataFlowApp> {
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
    _session.addListener(_onSessionChanged);
    _loadProfile();
  }

  void _onSessionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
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
        title: 'KhataFlow',
        debugShowCheckedModeBanner: false,
        themeMode: _themeMode,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF176B58)),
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
    required this.onProfileChanged,
    required this.onLock,
  });

  final ShopProfile profile;
  final SessionController session;
  final InventoryRepository inventory;
  final CustomerRepository customers;
  final InvoiceRepository invoices;
  final ExportService exportService;
  final Future<void> Function(ShopProfile) onProfileChanged;
  final VoidCallback onLock;

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final role = session.role == UserRole.owner ? 'Owner' : 'Staff';
    return Scaffold(
      appBar: AppBar(
        title: Text(profile.shopName),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Center(child: Chip(label: Text('$role PIN'))),
          ),
          IconButton(
            tooltip: 'Lock / switch role',
            onPressed: onLock,
            icon: const Icon(Icons.lock_outline),
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            children: [
              DrawerHeader(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    const Icon(Icons.storefront_outlined, size: 36),
                    const SizedBox(height: 8),
                    Text(profile.shopName,
                        style: Theme.of(context).textTheme.titleLarge),
                    Text('$role access'),
                  ],
                ),
              ),
              ListTile(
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
              ListTile(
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
              ListTile(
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
              ListTile(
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
              ListTile(
                leading: const Icon(Icons.play_circle_outline),
                title: const Text('Quick-Start Guide'),
                onTap: () => _open(context, const QuickStartScreen()),
              ),
              ListTile(
                leading: const Icon(Icons.help_outline),
                title: const Text('Help & Troubleshooting'),
                onTap: () => _open(context, const HelpScreen()),
              ),
              ListTile(
                leading: const Icon(Icons.support_agent_outlined),
                title: const Text('Customer Care'),
                onTap: () =>
                    _open(context, CustomerCareScreen(profile: profile)),
              ),
              ListTile(
                leading: const Icon(Icons.settings_outlined),
                title: const Text('Settings'),
                onTap: () => _open(
                  context,
                  SettingsScreen(
                    profile: profile,
                    onProfileChanged: onProfileChanged,
                    onQuickStart: () =>
                        _open(context, const QuickStartScreen()),
                    onHelp: () => _open(context, const HelpScreen()),
                    onCustomerCare: () =>
                        _open(context, CustomerCareScreen(profile: profile)),
                  ),
                ),
              ),
              const Divider(),
              ListTile(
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
          Text('Welcome, ${profile.ownerNames}',
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 6),
          Text('You are signed in with the $role PIN.'),
          const SizedBox(height: 20),
          Card(
            child: ListTile(
              leading: Icon(
                session.canViewSensitiveFinancials
                    ? Icons.verified_user_outlined
                    : Icons.visibility_off_outlined,
              ),
              title: Text(
                session.canViewSensitiveFinancials
                    ? 'Owner access is active'
                    : 'Staff financial restrictions are active',
              ),
              subtitle: Text(
                session.canViewSensitiveFinancials
                    ? 'Owner-only financial fields are available to owner workflows.'
                    : 'Purchase prices and profit margins are hidden under Staff PIN.',
              ),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.offline_bolt_outlined),
              title: Text('Local-first setup'),
              subtitle: Text(
                'Shop profile and preferences are stored on this device. '
                'Inventory and billing are stored locally. Cloud sync is '
                'planned for a later phase.',
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
              'Open the menu for Settings, Quick-Start, Help, and Customer Care.'),
        ],
      ),
    );
  }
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
