import 'package:flutter/material.dart';

import '../../data/customer_repository.dart';
import '../../data/invoice_repository.dart';
import '../../data/shop_profile_repository.dart';
import '../../services/export_service.dart';
import '../../state/session_controller.dart';
import 'counter_billing_screen.dart';

class SalesRegisterScreen extends StatefulWidget {
  const SalesRegisterScreen({
    super.key,
    required this.invoices,
    required this.customers,
    required this.exportService,
    required this.profile,
    required this.session,
  });

  final InvoiceRepository invoices;
  final CustomerRepository customers;
  final ExportService exportService;
  final ShopProfile profile;
  final SessionController session;

  @override
  State<SalesRegisterScreen> createState() => _SalesRegisterScreenState();
}

class _SalesRegisterScreenState extends State<SalesRegisterScreen> {
  DateTime _period = DateTime.now();
  bool _yearly = false;
  String? _paymentFilter;
  SalesRegisterResult? _result;
  String? _error;
  bool _loading = true;
  bool _exporting = false;

  bool get _isOwner => widget.session.canViewSensitiveFinancials;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final start = _yearly
        ? DateTime(_period.year)
        : DateTime(_period.year, _period.month);
    final end = _yearly
        ? DateTime(_period.year + 1)
        : DateTime(_period.year, _period.month + 1);
    try {
      final result = await widget.invoices.salesForRange(
        start: start,
        endExclusive: end,
        paymentMode: _paymentFilter,
      );
      if (mounted) {
        setState(() {
          _result = result;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not load sales: $error';
          _loading = false;
        });
      }
    }
  }

  void _shiftPeriod(int delta) {
    setState(() {
      _period = _yearly
          ? DateTime(_period.year + delta)
          : DateTime(_period.year, _period.month + delta);
    });
    _load();
  }

  Future<void> _editInvoice(SalesRegisterEntry entry) async {
    if (!_isOwner) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CounterBillingScreen(
          invoices: widget.invoices,
          customers: widget.customers,
          profile: widget.profile,
          session: widget.session,
          invoiceId: entry.id,
          editFinalized: true,
        ),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _exportRegister() async {
    final result = _result;
    if (result == null ||
        result.entries.isEmpty ||
        _loading ||
        _exporting ||
        _error != null) {
      return;
    }
    setState(() => _exporting = true);
    try {
      final file = await widget.exportService.saveSalesRegisterCsv(
        result: result,
        periodLabel: _periodLabel,
        paymentMode: _paymentFilter,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Export saved'),
          content: SelectableText('Saved locally to:\n${file.path}'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Export failed'),
          content: SelectableText('Could not save CSV:\n$error'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String get _periodLabel => _yearly
      ? '${_period.year}'
      : '${_monthName(_period.month)} ${_period.year}';

  String _monthName(int month) => const [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ][month - 1];

  String _paymentLabel(String mode) => switch (mode) {
        InvoiceRepository.unpaidMode => 'Unpaid',
        InvoiceRepository.offlineMode => 'Paid Offline',
        InvoiceRepository.onlineMode => 'Paid Online',
        InvoiceRepository.legacyPartialMode => 'Partial (legacy)',
        _ => mode,
      };

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Sales Register'),
          actions: [
            IconButton(
              tooltip: 'Export CSV',
              onPressed: _result == null ||
                      _result!.entries.isEmpty ||
                      _loading ||
                      _exporting ||
                      _error != null
                  ? null
                  : _exportRegister,
              icon: _exporting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_outlined),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Monthly')),
                      ButtonSegment(value: true, label: Text('Yearly')),
                    ],
                    selected: {_yearly},
                    onSelectionChanged: (selection) {
                      setState(() => _yearly = selection.single);
                      _load();
                    },
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        onPressed: () => _shiftPeriod(-1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text(
                        _periodLabel,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      IconButton(
                        onPressed: () => _shiftPeriod(1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                  DropdownButtonFormField<String?>(
                    value: _paymentFilter,
                    decoration: const InputDecoration(labelText: 'Payment'),
                    items: const [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text('All payment modes'),
                      ),
                      DropdownMenuItem<String?>(
                        value: InvoiceRepository.unpaidMode,
                        child: Text('Unpaid'),
                      ),
                      DropdownMenuItem<String?>(
                        value: InvoiceRepository.offlineMode,
                        child: Text('Paid Offline'),
                      ),
                      DropdownMenuItem<String?>(
                        value: InvoiceRepository.onlineMode,
                        child: Text('Paid Online'),
                      ),
                      DropdownMenuItem<String?>(
                        value: InvoiceRepository.legacyPartialMode,
                        child: Text('Partial (legacy)'),
                      ),
                    ],
                    onChanged: (value) {
                      setState(() => _paymentFilter = value);
                      _load();
                    },
                  ),
                ],
              ),
            ),
            if (_result != null)
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                child: ListTile(
                  title: Text(
                    'Sales: ${_result!.totalSales.toStringAsFixed(2)}',
                  ),
                  subtitle: Text(
                    'GST: ${_result!.totalGst.toStringAsFixed(2)} · '
                    'Discount saved: '
                    '${_result!.totalDiscountSaved.toStringAsFixed(2)}',
                  ),
                ),
              ),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(
              child: _result == null || _result!.entries.isEmpty
                  ? const Center(child: Text('No finalized invoices found.'))
                  : ListView.builder(
                      itemCount: _result!.entries.length,
                      itemBuilder: (context, index) {
                        final entry = _result!.entries[index];
                        return Card(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          child: ListTile(
                            title: Text(
                              '${entry.invoiceNumber} · ${entry.customerName}',
                            ),
                            subtitle: Text(
                              '${entry.invoiceDate} · '
                              '${_paymentLabel(entry.paymentMode)} · '
                              'Total ${entry.grandTotal.toStringAsFixed(2)} · '
                              'Paid ${entry.amountPaid.toStringAsFixed(2)} · '
                              'Due ${entry.balanceDue.toStringAsFixed(2)}',
                            ),
                            trailing: _isOwner
                                ? IconButton(
                                    tooltip: 'Edit finalized invoice',
                                    onPressed: () => _editInvoice(entry),
                                    icon: const Icon(Icons.edit_outlined),
                                  )
                                : null,
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      );
}
