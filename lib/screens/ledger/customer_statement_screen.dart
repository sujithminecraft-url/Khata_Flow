import 'dart:ui' show FontFeature;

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
    if (!mounted) return;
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
      if (!mounted) return;
      await _loadStatement();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Payment recorded. Remaining customer balance: '
            '${result.customerUnpaidBalance.toStringAsFixed(2)}',
          ),
        ),
      );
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
    String? savedPath;
    String? failure;
    try {
      final file =
          await widget.exportService.saveCustomerStatementCsv(statement);
      savedPath = file.path;
    } catch (error) {
      failure = error.toString();
    }
    if (!mounted) return;
    await _showExportFeedback(
      title: failure == null ? 'Export saved' : 'Export failed',
      message: failure == null
          ? 'Saved locally to:\n$savedPath'
          : 'Could not save CSV:\n$failure',
    );
  }

  Future<void> _showExportFeedback({
    required String title,
    required String message,
  }) async {
    if (!mounted) return;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: SelectableText(message),
          actions: [
            TextButton(
              onPressed: () {
                if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              },
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _exporting = false);
        });
      }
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
                onPressed: () {
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                },
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: amount.text.trim().isEmpty ||
                        ownerPin.text.trim().isEmpty
                    ? null
                    : () {
                        if (!dialogContext.mounted) return;
                        Navigator.of(dialogContext).pop(
                          _PaymentRequest(
                            amount: double.tryParse(amount.text.trim()) ?? 0,
                            paymentMode: paymentMode,
                            ownerPin: ownerPin.text.trim(),
                          ),
                        );
                      },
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
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final canExport = statement != null &&
        statement.entries.isNotEmpty &&
        !_loading &&
        !_exporting &&
        _error == null;
    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF141D19) : const Color(0xFFEEF3F0),
      appBar: AppBar(
        backgroundColor:
            isDark ? const Color(0xFF18231E) : const Color(0xFFF5F8F6),
        surfaceTintColor: Colors.transparent,
        title: Text(statement?.customerName ?? widget.customer.name),
        actions: [
          IconButton.filled(
            tooltip: 'Export CSV',
            onPressed: canExport ? _exportStatement : null,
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
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: _ClayPanel(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'CUSTOMER CREDIT',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ),
                        if (!_isOwner) const _ReadOnlyBadge(),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Text(
                            statement.totalUnpaidBalance.toStringAsFixed(2),
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w900,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        Text(
                          'Outstanding',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (utilization == null)
                      Text(
                        'No limit set',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    else ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Credit limit '
                              '${statement.creditLimit.toStringAsFixed(2)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          Text(
                            '${utilization.toStringAsFixed(1)}% utilized',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: utilization >= 100
                                  ? theme.colorScheme.error
                                  : theme.colorScheme.primary,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _CreditUtilizationBar(percent: utilization),
                    ],
                    if (statement.customerPhone.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        statement.customerPhone,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (!_isOwner)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: _ClayPanel(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: const Row(
                  children: [
                    Icon(Icons.visibility_outlined),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Staff access is read-only for customer statements.',
                      ),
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
            child: statement == null || statement.entries.isEmpty
                ? Center(
                    child: Text(
                      _loading
                          ? 'Loading statement…'
                          : 'No finalized invoices.',
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                    itemCount: statement.entries.length,
                    itemBuilder: (context, index) {
                      final entry = statement.entries[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: _ClayPanel(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      entry.invoiceNumber,
                                      style:
                                          theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const _FinalizedBadge(),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    entry.invoiceDate,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                  _PaymentBadge(
                                    mode: entry.paymentMode,
                                    label: _paymentLabel(entry.paymentMode),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 14,
                                runSpacing: 5,
                                children: [
                                  _StatementAmount(
                                    label: 'Total',
                                    value: entry.grandTotal,
                                  ),
                                  _StatementAmount(
                                    label: 'Paid',
                                    value: entry.amountPaid,
                                  ),
                                  _StatementAmount(
                                    label: 'Due',
                                    value: entry.balanceDue,
                                    isDue: entry.balanceDue > 0,
                                  ),
                                  _StatementAmount(
                                    label: 'Running balance',
                                    value: entry.runningBalance,
                                  ),
                                ],
                              ),
                              if (entry.lines.isNotEmpty) ...[
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 10),
                                  child: Divider(height: 1),
                                ),
                                for (final line in entry.lines)
                                  _StatementLine(
                                    line: line,
                                    status: _statusLabel(line.status),
                                  ),
                              ],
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

class _ReadOnlyBadge extends StatelessWidget {
  const _ReadOnlyBadge();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.secondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withOpacity(0.5)),
      ),
      child: Text(
        'STAFF · READ ONLY',
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.35,
        ),
      ),
    );
  }
}

class _FinalizedBadge extends StatelessWidget {
  const _FinalizedBadge();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: scheme.primary.withOpacity(0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline, size: 13, color: scheme.onPrimaryContainer),
          const SizedBox(width: 4),
          Text(
            'FINALIZED',
            style: TextStyle(
              color: scheme.onPrimaryContainer,
              fontSize: 10,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentBadge extends StatelessWidget {
  const _PaymentBadge({required this.mode, required this.label});

  final String mode;
  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = switch (mode) {
      InvoiceRepository.unpaidMode => Theme.of(context).colorScheme.error,
      InvoiceRepository.offlineMode =>
        isDark ? const Color(0xFF80CBC4) : const Color(0xFF00695C),
      InvoiceRepository.onlineMode =>
        isDark ? const Color(0xFF90CAF9) : const Color(0xFF0D47A1),
      _ => Theme.of(context).colorScheme.secondary,
    };
    final icon = switch (mode) {
      InvoiceRepository.unpaidMode => Icons.schedule_outlined,
      InvoiceRepository.offlineMode => Icons.payments_outlined,
      InvoiceRepository.onlineMode => Icons.credit_card_outlined,
      _ => Icons.info_outline,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(isDark ? 0.24 : 0.12),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withOpacity(0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatementAmount extends StatelessWidget {
  const _StatementAmount({
    required this.label,
    required this.value,
    this.isDue = false,
  });

  final String label;
  final double value;
  final bool isDue;

  @override
  Widget build(BuildContext context) {
    final color = isDue ? Theme.of(context).colorScheme.error : null;
    return Text(
      '$label ${value.toStringAsFixed(2)}',
      style: TextStyle(
        color: color,
        fontWeight: isDue ? FontWeight.w800 : FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _StatementLine extends StatelessWidget {
  const _StatementLine({required this.line, required this.status});

  final CustomerStatementLine line;
  final String status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${line.partNumber} · ${line.partName}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  '${status.toUpperCase()} · Qty ${line.quantity}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.secondary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            line.lineTotal.toStringAsFixed(2),
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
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
        height: 8,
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
