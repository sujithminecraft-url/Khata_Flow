import 'dart:async';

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
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Customer Balances')),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    controller: _searchController,
                    onChanged: (_) => _scheduleSearch(),
                    decoration: const InputDecoration(
                      labelText: 'Search name, phone, or vehicle number',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<CustomerBalanceFilter>(
                    segments: const [
                      ButtonSegment(
                        value: CustomerBalanceFilter.all,
                        label: Text('All'),
                      ),
                      ButtonSegment(
                        value: CustomerBalanceFilter.unpaid,
                        label: Text('Unpaid'),
                      ),
                      ButtonSegment(
                        value: CustomerBalanceFilter.partial,
                        label: Text('Partial'),
                      ),
                    ],
                    selected: {_filter},
                    onSelectionChanged: (selection) {
                      setState(() => _filter = selection.single);
                      _load();
                    },
                  ),
                ],
              ),
            ),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(
              child: _accounts.isEmpty
                  ? Center(
                      child: Text(
                        _loading ? 'Loading customers…' : 'No customers found.',
                      ),
                    )
                  : ListView.builder(
                      itemCount: _accounts.length,
                      itemBuilder: (context, index) {
                        final account = _accounts[index];
                        return Card(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          child: ListTile(
                            title: Text(account.name),
                            subtitle: Text(
                              '${account.phone}\n${_balanceSummary(account)}',
                            ),
                            isThreeLine: true,
                            trailing: const Icon(Icons.chevron_right),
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
