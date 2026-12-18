import 'dart:ui' show FontFeature;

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
    if (!mounted) return;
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
    String? savedPath;
    String? failure;
    try {
      final file = await widget.exportService.saveSalesRegisterCsv(
        result: result,
        periodLabel: _periodLabel,
        paymentMode: _paymentFilter,
      );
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final canExport = _result != null &&
        _result!.entries.isNotEmpty &&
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
        title: const Text(
          'Sales Register',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: IconButton.filled(
              tooltip: 'Export CSV',
              onPressed: canExport ? _exportRegister : null,
              icon: _exporting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_outlined),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: _ClayPanel(
              child: Column(
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: false,
                        label: Text('Monthly'),
                        icon: Icon(Icons.calendar_view_month_outlined),
                      ),
                      ButtonSegment(
                        value: true,
                        label: Text('Yearly'),
                        icon: Icon(Icons.calendar_today_outlined),
                      ),
                    ],
                    selected: {_yearly},
                    onSelectionChanged: (selection) {
                      setState(() => _yearly = selection.single);
                      _load();
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Previous period',
                        onPressed: () => _shiftPeriod(-1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: Text(
                          _periodLabel,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next period',
                        onPressed: () => _shiftPeriod(1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                  DropdownButtonFormField<String?>(
                    value: _paymentFilter,
                    decoration: const InputDecoration(
                      labelText: 'Payment',
                      prefixIcon: Icon(Icons.payments_outlined),
                    ),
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
          ),
          if (_result != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: _SalesSummary(result: _result!),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: LinearProgressIndicator(),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: _LoadError(message: _error!),
            ),
          Expanded(
            child: _result == null || _result!.entries.isEmpty
                ? const Center(child: Text('No finalized invoices found.'))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                    itemCount: _result!.entries.length,
                    itemBuilder: (context, index) {
                      final entry = _result!.entries[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: _ClayPanel(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: ListTile(
                            title: Text(
                              '${entry.invoiceNumber} · ${entry.customerName}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 7),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(entry.invoiceDate),
                                  const SizedBox(height: 7),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 7,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      _FinalizedBadge(),
                                      _PaymentBadge(
                                        mode: entry.paymentMode,
                                        label: _paymentLabel(entry.paymentMode),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 4,
                                    children: [
                                      _RegisterAmount(
                                        label: 'Total',
                                        value: entry.grandTotal,
                                      ),
                                      _RegisterAmount(
                                        label: 'Paid',
                                        value: entry.amountPaid,
                                      ),
                                      _RegisterAmount(
                                        label: 'Due',
                                        value: entry.balanceDue,
                                        isDue: entry.balanceDue > 0,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            trailing: _isOwner
                                ? IconButton(
                                    tooltip: 'Edit finalized invoice',
                                    onPressed: () => _editInvoice(entry),
                                    icon: const Icon(Icons.edit_outlined),
                                  )
                                : null,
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

class _SalesSummary extends StatelessWidget {
  const _SalesSummary({required this.result});

  final SalesRegisterResult result;

  @override
  Widget build(BuildContext context) => _ClayPanel(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'PERIOD TOTAL',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              result.totalSales.toStringAsFixed(2),
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w900,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                _RegisterAmount(label: 'GST', value: result.totalGst),
                _RegisterAmount(
                  label: 'Discount saved',
                  value: result.totalDiscountSaved,
                ),
                Text(
                  '${result.entries.length} '
                  '${result.entries.length == 1 ? 'invoice' : 'invoices'}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ],
            ),
          ],
        ),
      );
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

class _RegisterAmount extends StatelessWidget {
  const _RegisterAmount({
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
