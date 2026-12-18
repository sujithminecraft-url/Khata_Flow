import 'package:flutter/material.dart';

import '../../data/customer_repository.dart';
import '../../data/invoice_repository.dart';
import '../../data/shop_profile_repository.dart';
import '../../services/export_service.dart';
import '../../state/session_controller.dart';

class CustomerStatementScreen extends StatefulWidget {
  const CustomerStatementScreen({
    super.key,
    required this.customer,
    required this.invoices,
    required this.exportService,
    required this.profile,
    required this.session,
  });

  final CustomerAccount customer;
  final InvoiceRepository invoices;
  final ExportService exportService;
  final ShopProfile profile;
  final SessionController session;

  @override
  State<CustomerStatementScreen> createState() =>
      _CustomerStatementScreenState();
}

class _CustomerStatementScreenState extends State<CustomerStatementScreen> {
  CustomerStatement? _statement;
  String? _error;
  bool _loading = true;
  bool _exporting = false;

  bool get _isOwner => widget.session.canViewSensitiveFinancials;

  @override
  void initState() {
    super.initState();
    _loadStatement();
  }

  Future<void> _loadStatement() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final statement =
          await widget.invoices.customerStatement(widget.customer.id);
      if (mounted) {
        setState(() {
          _statement = statement;
          _loading = false;
          if (statement == null) _error = 'Customer was not found.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not load customer statement: $error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _recordPayment(CustomerStatementEntry entry) async {
    final request = await _requestPayment(entry);
    if (request == null || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.invoices.recordCustomerSettlement(
        customerId: widget.customer.id,
        invoiceId: entry.invoiceId,
        amount: request.amount,
        paymentMode: request.paymentMode,
        ownerPin: request.ownerPin,
        profile: widget.profile,
      );
      await _loadStatement();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Payment recorded. Remaining customer balance: '
              '${result.customerUnpaidBalance.toStringAsFixed(2)}',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not record payment: $error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _exportStatement() async {
    final statement = _statement;
    if (statement == null ||
        statement.entries.isEmpty ||
        _loading ||
        _exporting ||
        _error != null) {
      return;
    }
    setState(() => _exporting = true);
    try {
      final file =
          await widget.exportService.saveCustomerStatementCsv(statement);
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

  Future<_PaymentRequest?> _requestPayment(
    CustomerStatementEntry entry,
  ) async {
    final amount = TextEditingController();
    final ownerPin = TextEditingController();
    final fixedPaymentMode =
        entry.paymentMode == InvoiceRepository.offlineMode ||
            entry.paymentMode == InvoiceRepository.onlineMode;
    var paymentMode = entry.paymentMode == InvoiceRepository.onlineMode
        ? InvoiceRepository.onlineMode
        : InvoiceRepository.offlineMode;
    try {
      return await showDialog<_PaymentRequest>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Record customer payment'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: amount,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Amount received',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: paymentMode,
                    decoration: const InputDecoration(
                      labelText: 'Payment method',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: InvoiceRepository.offlineMode,
                        child: Text('Paid Offline'),
                      ),
                      DropdownMenuItem(
                        value: InvoiceRepository.onlineMode,
                        child: Text('Paid Online'),
                      ),
                    ],
                    onChanged: fixedPaymentMode
                        ? null
                        : (value) {
                            if (value != null) {
                              setDialogState(() => paymentMode = value);
                            }
                          },
                  ),
                  if (entry.paymentMode == InvoiceRepository.legacyPartialMode)
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Legacy PARTIAL mode is retained; this tender choice '
                        'is not stored separately.',
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: ownerPin,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Owner PIN',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: amount.text.trim().isEmpty ||
                        ownerPin.text.trim().isEmpty
                    ? null
                    : () => Navigator.of(dialogContext).pop(
                          _PaymentRequest(
                            amount: double.tryParse(amount.text.trim()) ?? 0,
                            paymentMode: paymentMode,
                            ownerPin: ownerPin.text.trim(),
                          ),
                        ),
                child: const Text('Authorize & record'),
              ),
            ],
          ),
        ),
      );
    } finally {
      amount.dispose();
      ownerPin.dispose();
    }
  }

  String _paymentLabel(String mode) => switch (mode) {
        InvoiceRepository.unpaidMode => 'Unpaid',
        InvoiceRepository.offlineMode => 'Paid Offline',
        InvoiceRepository.onlineMode => 'Paid Online',
        InvoiceRepository.legacyPartialMode => 'Partial (legacy)',
        _ => mode,
      };

  String _statusLabel(InvoiceLineStatus status) => switch (status) {
        InvoiceLineStatus.sold => 'Sold',
        InvoiceLineStatus.returned => 'Returned',
        InvoiceLineStatus.exchanged => 'Exchanged',
      };

  @override
  Widget build(BuildContext context) {
    final statement = _statement;
    final utilization = statement == null || statement.creditLimit <= 0
        ? null
        : statement.totalUnpaidBalance / statement.creditLimit * 100;
    return Scaffold(
      appBar: AppBar(
        title: Text(statement?.customerName ?? widget.customer.name),
        actions: [
          IconButton(
            tooltip: 'Export CSV',
            onPressed:
                statement == null ||
                        statement.entries.isEmpty ||
                        _loading ||
                        _exporting ||
                        _error != null
                    ? null
                    : _exportStatement,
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
          if (statement != null)
            Card(
              margin: const EdgeInsets.all(12),
              child: ListTile(
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: Text(
                  'Outstanding: '
                  '${statement.totalUnpaidBalance.toStringAsFixed(2)}',
                ),
                subtitle: Text(
                  utilization == null
                      ? 'No limit set'
                      : 'Credit limit ${statement.creditLimit.toStringAsFixed(2)}'
                          ' · ${utilization.toStringAsFixed(1)}% utilized',
                ),
              ),
            ),
          if (!_isOwner)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child:
                    Text('Staff access is read-only for customer statements.'),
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
            child: statement == null || statement.entries.isEmpty
                ? Center(
                    child: Text(
                      _loading
                          ? 'Loading statement…'
                          : 'No finalized invoices.',
                    ),
                  )
                : ListView.builder(
                    itemCount: statement.entries.length,
                    itemBuilder: (context, index) {
                      final entry = statement.entries[index];
                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(entry.invoiceNumber),
                                subtitle: Text(
                                  '${entry.invoiceDate} · '
                                  '${_paymentLabel(entry.paymentMode)}\n'
                                  'Total ${entry.grandTotal.toStringAsFixed(2)} · '
                                  'Paid ${entry.amountPaid.toStringAsFixed(2)} · '
                                  'Due ${entry.balanceDue.toStringAsFixed(2)}\n'
                                  'Running balance '
                                  '${entry.runningBalance.toStringAsFixed(2)}',
                                ),
                                isThreeLine: true,
                              ),
                              for (final line in entry.lines)
                                ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    '${line.partNumber} · ${line.partName}',
                                  ),
                                  subtitle: Text(
                                    '${_statusLabel(line.status)} · '
                                    'Qty ${line.quantity}',
                                  ),
                                  trailing: Text(
                                    line.lineTotal.toStringAsFixed(2),
                                  ),
                                ),
                              if (_isOwner && entry.balanceDue > 0)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: _loading
                                        ? null
                                        : () => _recordPayment(entry),
                                    icon: const Icon(Icons.payments_outlined),
                                    label: const Text('Record payment'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _PaymentRequest {
  const _PaymentRequest({
    required this.amount,
    required this.paymentMode,
    required this.ownerPin,
  });

  final double amount;
  final String paymentMode;
  final String ownerPin;
}
