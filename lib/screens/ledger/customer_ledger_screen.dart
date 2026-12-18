import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../data/customer_repository.dart';
import '../../data/invoice_repository.dart';
import '../../data/shop_profile_repository.dart';
import '../../services/export_service.dart';
import '../../state/session_controller.dart';
import 'customer_statement_screen.dart';

class CustomerLedgerScreen extends StatefulWidget {
  const CustomerLedgerScreen({
    super.key,
    required this.customers,
    required this.invoices,
    required this.exportService,
    required this.profile,
    required this.session,
  });

  final CustomerRepository customers;
  final InvoiceRepository invoices;
  final ExportService exportService;
  final ShopProfile profile;
  final SessionController session;

  @override
  State<CustomerLedgerScreen> createState() => _CustomerLedgerScreenState();
}

class _CustomerLedgerScreenState extends State<CustomerLedgerScreen> {
  final _searchController = TextEditingController();
  Timer? _searchTimer;
  CustomerBalanceFilter _filter = CustomerBalanceFilter.all;
  List<CustomerAccount> _accounts = const [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final accounts = await widget.customers.listBalances(
        filter: _filter,
        searchTerm: _searchController.text,
      );
      if (mounted) {
        setState(() {
          _accounts = accounts;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not load customer balances: $error';
          _loading = false;
        });
      }
    }
  }

  void _scheduleSearch() {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 250), _load);
  }

  Future<void> _openStatement(CustomerAccount account) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CustomerStatementScreen(
          customer: account,
          invoices: widget.invoices,
          exportService: widget.exportService,
          profile: widget.profile,
          session: widget.session,
        ),
      ),
    );
    if (mounted) _load();
  }

  String _balanceSummary(CustomerAccount account) {
    final utilization = account.creditLimitUtilizationPercent;
    final balance = account.totalUnpaidBalance.toStringAsFixed(2);
    if (utilization == null) return 'Outstanding $balance · No limit set';
    return 'Outstanding $balance · '
        '${utilization.toStringAsFixed(1)}% of '
        '${account.creditLimit.toStringAsFixed(2)} credit limit';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF141D19) : const Color(0xFFEEF3F0),
      appBar: AppBar(
        backgroundColor:
            isDark ? const Color(0xFF18231E) : const Color(0xFFF5F8F6),
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Customer Balances',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: _ClayPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _searchController,
                    onChanged: (_) => _scheduleSearch(),
                    decoration: InputDecoration(
                      labelText: 'Search name, phone, or vehicle number',
                      hintText: 'Try a vehicle number or phone',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () {
                                _searchController.clear();
                                _load();
                              },
                              icon: const Icon(Icons.close),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'FILTER CUSTOMERS',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ChoiceChip(
                        label: const Text('All'),
                        selected: _filter == CustomerBalanceFilter.all,
                        onSelected: (_) =>
                            _setFilter(CustomerBalanceFilter.all),
                      ),
                      ChoiceChip(
                        label: const Text('Unpaid'),
                        selected: _filter == CustomerBalanceFilter.unpaid,
                        onSelected: (_) =>
                            _setFilter(CustomerBalanceFilter.unpaid),
                      ),
                      ChoiceChip(
                        label: const Text('Partial'),
                        selected: _filter == CustomerBalanceFilter.partial,
                        onSelected: (_) =>
                            _setFilter(CustomerBalanceFilter.partial),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: _LoadError(message: _error!),
            ),
          Expanded(
            child: _accounts.isEmpty
                ? Center(
                    child: Text(
                      _loading ? 'Loading customers…' : 'No customers found.',
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                    itemCount: _accounts.length,
                    itemBuilder: (context, index) {
                      final account = _accounts[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _CustomerBalanceCard(
                          account: account,
                          balanceSummary: _balanceSummary(account),
                          onTap: () => _openStatement(account),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  void _setFilter(CustomerBalanceFilter filter) {
    if (_filter == filter) return;
    setState(() => _filter = filter);
    _load();
  }
}

class _ClayPanel extends StatelessWidget {
  const _ClayPanel({
    required this.child,
    this.padding = const EdgeInsets.all(16),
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

class _CustomerBalanceCard extends StatelessWidget {
  const _CustomerBalanceCard({
    required this.account,
    required this.balanceSummary,
    required this.onTap,
  });

  final CustomerAccount account;
  final String balanceSummary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final utilization = account.creditLimitUtilizationPercent;
    return _ClayPanel(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: ListTile(
        onTap: onTap,
        title: Text(
          account.name,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(account.phone),
              const SizedBox(height: 5),
              Text(
                balanceSummary,
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (utilization != null) ...[
                const SizedBox(height: 8),
                _CreditUtilizationBar(percent: utilization),
              ],
            ],
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        isThreeLine: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    );
  }
}

class _CreditUtilizationBar extends StatelessWidget {
  const _CreditUtilizationBar({required this.percent});

  final double percent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ratio = (percent / 100).clamp(0.0, 1.0).toDouble();
    final color =
        percent >= 100 ? theme.colorScheme.error : theme.colorScheme.primary;
    return Semantics(
      label: 'Credit utilization ${percent.toStringAsFixed(1)} percent',
      child: SizedBox(
        width: double.infinity,
        height: 7,
        child: LayoutBuilder(
          builder: (context, constraints) => ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: theme.colorScheme.surfaceContainerHighest,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: constraints.maxWidth * ratio,
                    child: ColoredBox(color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: scheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}
