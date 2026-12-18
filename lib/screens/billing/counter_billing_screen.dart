import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../data/customer_repository.dart';
import '../../data/invoice_repository.dart';
import '../../data/inventory_repository.dart';
import '../../data/shop_profile_repository.dart';
import '../../state/session_controller.dart';

class CounterBillingScreen extends StatefulWidget {
  const CounterBillingScreen({
    super.key,
    required this.invoices,
    required this.customers,
    required this.profile,
    required this.session,
    this.invoiceId,
    this.editFinalized = false,
  });

  final InvoiceRepository invoices;
  final CustomerRepository customers;
  final ShopProfile profile;
  final SessionController session;
  final String? invoiceId;
  final bool editFinalized;

  @override
  State<CounterBillingScreen> createState() => _CounterBillingScreenState();
}

class _CounterBillingScreenState extends State<CounterBillingScreen> {
  final _customerName = TextEditingController();
  final _customerPhone = TextEditingController();
  final _vehicleNumber = TextEditingController();
  final _amountPaidController = TextEditingController(text: '0');
  final _search = TextEditingController();
  List<InvoiceLineDraft> _lines = [];
  List<BillingCatalogItem> _catalog = [];
  List<BillingCatalogItem> _recentItems = [];
  List<BillingBrand> _brands = [];
  List<BillingTag> _tags = [];
  CustomerAccount? _matchedCustomer;
  double _originalBalanceDue = 0;
  String? _customerId;
  String? _brandId;
  String? _tagId;
  String? _draftId;
  String _shopSnapshotJson = '{}';
  String _paymentMode = InvoiceRepository.unpaidMode;
  String? _commitmentDueDate;
  String? _error;
  Timer? _autoSaveTimer;
  Timer? _customerLookupTimer;
  Timer? _catalogSearchTimer;
  Future<void> _saveTail = Future<void>.value();
  bool _initializing = true;
  bool _saving = false;
  bool _suspendAutoSave = false;

  bool get _isOwner => widget.session.canViewSensitiveFinancials;
  bool get _isFinalEdit => widget.editFinalized;
  double get _amountPaid =>
      double.tryParse(_amountPaidController.text.trim()) ?? 0;
  double get _subtotalMrp =>
      _lines.fold<double>(0, (total, line) => total + line.subtotalMrp);
  double get _discountSaved =>
      _lines.fold<double>(0, (total, line) => total + line.discountSaved);
  double get _totalCgst =>
      _lines.fold<double>(0, (total, line) => total + line.cgstAmount);
  double get _totalSgst =>
      _lines.fold<double>(0, (total, line) => total + line.sgstAmount);
  double get _grandTotal =>
      _lines.fold<double>(0, (total, line) => total + line.lineTotal);
  double get _balanceDue =>
      (_grandTotal - _amountPaid).clamp(0, double.infinity).toDouble();

  @override
  void initState() {
    super.initState();
    _customerName.addListener(_scheduleAutoSave);
    _customerPhone.addListener(_onCustomerIdentityChanged);
    _vehicleNumber.addListener(_onCustomerIdentityChanged);
    _amountPaidController.addListener(_onPaymentChanged);
    _search.addListener(_scheduleCatalogSearch);
    _initialize();
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    _customerLookupTimer?.cancel();
    _catalogSearchTimer?.cancel();
    _customerName
      ..removeListener(_scheduleAutoSave)
      ..dispose();
    _customerPhone
      ..removeListener(_onCustomerIdentityChanged)
      ..dispose();
    _vehicleNumber
      ..removeListener(_onCustomerIdentityChanged)
      ..dispose();
    _amountPaidController
      ..removeListener(_onPaymentChanged)
      ..dispose();
    _search
      ..removeListener(_scheduleCatalogSearch)
      ..dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    try {
      if (_isFinalEdit && !_isOwner) {
        throw const OwnerAuthorizationRequiredException(
          'Only the Owner can edit a finalized invoice.',
        );
      }
      final brands = await widget.invoices.brands();
      final recent = await widget.invoices.recentItems();
      InvoiceRecord? record;
      if (widget.invoiceId != null) {
        record = await widget.invoices.loadInvoice(widget.invoiceId!);
      } else {
        record = await widget.invoices.loadLatestDraft();
      }
      if (record == null && widget.invoiceId == null) {
        final id = await widget.invoices.createDraft();
        record = await widget.invoices.loadInvoice(id);
      }
      if (record == null) throw StateError('Invoice was not found.');
      if (!mounted) return;
      _suspendAutoSave = true;
      _brands = brands;
      _recentItems = recent;
      _applyRecord(record);
      _initializing = false;
      _suspendAutoSave = false;
      await _refreshCatalog();
      if (_customerId != null || _customerPhone.text.isNotEmpty) {
        await _lookupCustomer();
      }
      setState(() {});
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not open invoice: $error';
          _initializing = false;
          _suspendAutoSave = false;
        });
      }
    }
  }

  void _applyRecord(InvoiceRecord record) {
    _draftId = record.id;
    _customerId = record.customerId;
    _customerName.text = record.customerName;
    _customerPhone.text = record.customerPhone;
    _vehicleNumber.text = record.vehicleNumber ?? '';
    _shopSnapshotJson = record.shopSnapshotJson;
    _paymentMode = record.paymentMode;
    _amountPaidController.text = record.amountPaid.toStringAsFixed(2);
    _commitmentDueDate = record.commitmentDueDate;
    _lines = List.of(record.lines);
    _originalBalanceDue = record.balanceDue;
  }

  void _onCustomerIdentityChanged() {
    _scheduleAutoSave();
    _customerLookupTimer?.cancel();
    _customerLookupTimer = Timer(
      const Duration(milliseconds: 350),
      _lookupCustomer,
    );
  }

  void _onPaymentChanged() {
    if (mounted) setState(() {});
    _scheduleAutoSave();
  }

  void _scheduleCatalogSearch() {
    _catalogSearchTimer?.cancel();
    _catalogSearchTimer = Timer(
      const Duration(milliseconds: 250),
      _refreshCatalog,
    );
  }

  Future<void> _refreshCatalog() async {
    try {
      final catalog = await widget.invoices.searchCatalog(
        searchTerm: _search.text,
        brandId: _brandId,
        tagId: _tagId,
      );
      if (mounted) setState(() => _catalog = catalog);
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not search inventory: $error');
    }
  }

  Future<void> _selectBrand(String? value) async {
    setState(() {
      _brandId = value;
      _tagId = null;
      _tags = [];
    });
    if (value != null) _tags = await widget.invoices.tags(brandId: value);
    if (mounted) {
      setState(() {});
      await _refreshCatalog();
    }
  }

  Future<void> _selectTag(String? value) async {
    setState(() => _tagId = value);
    await _refreshCatalog();
  }

  Future<void> _lookupCustomer() async {
    final phone = _customerPhone.text.trim();
    final vehicle = _vehicleNumber.text.trim();
    if (phone.isEmpty && vehicle.isEmpty) {
      if (mounted) {
        setState(() {
          _matchedCustomer = null;
          _customerId = null;
        });
      }
      return;
    }
    CustomerAccount? customer;
    try {
      customer = await widget.customers.findByPhoneOrVehicle(
        phone: phone,
        vehicleNumber: vehicle,
      );
    } catch (error) {
      if (mounted) setState(() => _error = 'Customer lookup failed: $error');
      return;
    }
    if (!mounted ||
        phone != _customerPhone.text.trim() ||
        vehicle != _vehicleNumber.text.trim()) {
      return;
    }
    setState(() {
      _matchedCustomer = customer;
      _customerId = customer?.id;
    });
  }

  void _scheduleAutoSave() {
    if (_initializing || _suspendAutoSave || _isFinalEdit || _draftId == null) {
      return;
    }
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(
      const Duration(milliseconds: 350),
      _enqueueDraftSave,
    );
  }

  void _enqueueDraftSave() {
    final id = _draftId;
    if (id == null || !mounted || _isFinalEdit) return;
    final draft = _draftData();
    _saveTail = _saveTail.then((_) async {
      try {
        await widget.invoices.saveDraft(id, draft);
        if (mounted) setState(() => _error = null);
      } catch (error) {
        if (mounted) setState(() => _error = 'Draft save failed: $error');
      }
    });
  }

  Future<void> _flushDraftSave() async {
    _autoSaveTimer?.cancel();
    await _saveTail;
    final id = _draftId;
    if (id != null && !_isFinalEdit) {
      await widget.invoices.saveDraft(id, _draftData());
    }
  }

  InvoiceDraftData _draftData() => InvoiceDraftData(
        customerId: _customerId,
        customerName: _customerName.text,
        customerPhone: _customerPhone.text,
        vehicleNumber: _vehicleNumber.text,
        shopSnapshotJson: _shopSnapshotJson,
        paymentMode: _paymentMode,
        amountPaid:
            _paymentMode == InvoiceRepository.unpaidMode ? 0 : _amountPaid,
        commitmentDueDate: _commitmentDueDate,
        lines: List.unmodifiable(_lines),
      );

  void _useSavedShopDetails() {
    setState(() {
      _shopSnapshotJson = jsonEncode({
        'shopName': widget.profile.shopName,
        'ownerNames': widget.profile.ownerNames,
        'phonePrimary': widget.profile.phonePrimary,
        'phoneAlternate': widget.profile.phoneAlternate,
        'gmail': widget.profile.gmail,
        'address': widget.profile.address,
        'gstin': widget.profile.gstin,
      });
    });
    _scheduleAutoSave();
  }

  void _addCatalogItem(BillingCatalogItem item) {
    setState(() {
      _lines = [
        ..._lines,
        InvoiceLineDraft(
          itemId: item.id,
          partNumber: item.partNumber,
          partName: item.partName,
          hsnCode: item.hsnCode,
          unit: item.unit,
          quantity: 1,
          mrp: item.mrp,
          discountPercent: item.discountPercent,
          gstRatePercent: item.gstRatePercent,
        ),
      ];
    });
    _scheduleAutoSave();
  }

  void _updateLine(int index, InvoiceLineDraft line) {
    setState(() => _lines[index] = line);
    _scheduleAutoSave();
  }

  void _removeLine(int index) {
    setState(() => _lines.removeAt(index));
    _scheduleAutoSave();
  }

  Future<void> _pickDueDate() async {
    final today = DateTime.now();
    final initial = _commitmentDueDate == null
        ? today
        : DateTime.tryParse(_commitmentDueDate!) ?? today;
    final selected = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 10),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _commitmentDueDate = '${selected.year.toString().padLeft(4, '0')}-'
          '${selected.month.toString().padLeft(2, '0')}-'
          '${selected.day.toString().padLeft(2, '0')}';
    });
    _scheduleAutoSave();
  }

  Future<bool> _confirmFinalize({required bool creditWarning}) async {
    final message = creditWarning
        ? 'This invoice exceeds the customer credit limit. Finalizing will '
            'lock the invoice and update stock and the unpaid balance.'
        : 'Finalizing locks this invoice and updates stock and the customer '
            'balance. Continue?';
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(
              creditWarning ? 'Credit limit exceeded' : 'Finalize invoice?',
            ),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Final Bill'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _finalize() async {
    final id = _draftId;
    if (id == null || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _flushDraftSave();
      final currentBalance = _matchedCustomer?.totalUnpaidBalance ?? 0;
      final creditLimit =
          _matchedCustomer?.creditLimit ?? widget.profile.defaultCreditLimit;
      final creditWarning = currentBalance + _balanceDue > creditLimit;
      if (!await _confirmFinalize(creditWarning: creditWarning)) return;

      String invoiceNumber;
      try {
        invoiceNumber = await widget.invoices.finalizeDraft(
          id,
          profile: widget.profile,
          confirmCreditLimitExceeded: creditWarning,
        );
      } on CreditLimitExceededException {
        if (!await _confirmFinalize(creditWarning: true)) return;
        invoiceNumber = await widget.invoices.finalizeDraft(
          id,
          profile: widget.profile,
          confirmCreditLimitExceeded: true,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Invoice $invoiceNumber finalized.')),
        );
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not finalize invoice: $error');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editFinalized() async {
    final id = _draftId;
    if (id == null || _saving || !_isOwner) return;
    final authorization = await _requestFinalEditAuthorization();
    if (authorization == null || !mounted) return;
    final existingBalance = (_matchedCustomer?.totalUnpaidBalance ?? 0) -
        (_matchedCustomer?.id == _customerId ? _originalBalanceDue : 0);
    final creditLimit =
        _matchedCustomer?.creditLimit ?? widget.profile.defaultCreditLimit;
    final creditWarning = existingBalance + _balanceDue > creditLimit;
    if (creditWarning &&
        !await _confirmEditCreditLimit(
          projectedBalance: existingBalance + _balanceDue,
          creditLimit: creditLimit,
        )) {
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.invoices.editFinalizedInvoice(
        id,
        _draftData(),
        ownerPin: authorization.pin,
        reason: authorization.reason,
        profile: widget.profile,
        confirmCreditLimitExceeded: creditWarning,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not save final edit: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _confirmEditCreditLimit({
    required double projectedBalance,
    required double creditLimit,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Credit limit exceeded'),
          content: Text(
            'This finalized edit will raise unpaid balances to '
            '${projectedBalance.toStringAsFixed(2)}, above the '
            '${creditLimit.toStringAsFixed(2)} credit limit. Continue?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Confirm edit'),
            ),
          ],
        ),
      ) ??
      false;

  Future<_FinalEditAuthorization?> _requestFinalEditAuthorization() async {
    final pin = TextEditingController();
    final reason = TextEditingController();
    try {
      return await showDialog<_FinalEditAuthorization>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Edit finalized invoice?'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'This edit will reconcile stock and customer balances. '
                    'Enter the Owner PIN and a reason to continue.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pin,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Owner PIN',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reason,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Reason (required)',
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
                onPressed: pin.text.trim().isEmpty || reason.text.trim().isEmpty
                    ? null
                    : () => Navigator.of(dialogContext).pop(
                          _FinalEditAuthorization(
                            pin: pin.text.trim(),
                            reason: reason.text.trim(),
                          ),
                        ),
                child: const Text('Authorize edit'),
              ),
            ],
          ),
        ),
      );
    } finally {
      pin.dispose();
      reason.dispose();
    }
  }

  Future<void> _setPaymentMode(String? value) async {
    if (value == null) return;
    setState(() {
      _paymentMode = value;
      if (value == InvoiceRepository.unpaidMode) {
        _amountPaidController.text = '0';
      }
    });
    _scheduleAutoSave();
  }

  Widget _buildCreditBanner() {
    final balance = (_matchedCustomer?.totalUnpaidBalance ?? 0) -
        (_isFinalEdit && _matchedCustomer?.id == _customerId
            ? _originalBalanceDue
            : 0);
    final limit =
        _matchedCustomer?.creditLimit ?? widget.profile.defaultCreditLimit;
    final projected = balance + _balanceDue;
    if (projected <= limit) {
      if (_matchedCustomer == null) return const SizedBox.shrink();
      return MaterialBanner(
        content: Text(
          'Existing unpaid: ${balance.toStringAsFixed(2)} · '
          'Credit limit: ${limit.toStringAsFixed(2)}',
        ),
        leading: const Icon(Icons.account_balance_wallet_outlined),
        actions: const [SizedBox.shrink()],
      );
    }
    return MaterialBanner(
      content: Text(
        'Credit limit warning: existing unpaid '
        '${balance.toStringAsFixed(2)} + this balance '
        '${_balanceDue.toStringAsFixed(2)} = '
        '${projected.toStringAsFixed(2)}; limit ${limit.toStringAsFixed(2)}.',
      ),
      leading: const Icon(Icons.warning_amber_outlined),
      backgroundColor: Theme.of(context).colorScheme.errorContainer,
      actions: const [SizedBox.shrink()],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_initializing) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null && _draftId == null) {
      return Scaffold(body: Center(child: Text(_error!)));
    }
    return Scaffold(
      appBar: AppBar(
        title:
            Text(_isFinalEdit ? 'Edit Finalized Invoice' : 'Counter Billing'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.tonalIcon(
            onPressed: _useSavedShopDetails,
            icon: const Icon(Icons.storefront_outlined),
            label: const Text('Use Saved Shop Details'),
          ),
          if (_shopSnapshotJson != '{}')
            const ListTile(
              dense: true,
              leading: Icon(Icons.check_circle_outline),
              title: Text('Saved shop details applied to this invoice.'),
            ),
          TextField(
            controller: _customerName,
            decoration: const InputDecoration(
              labelText: 'Customer Name',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _customerPhone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Phone',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _vehicleNumber,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Vehicle Number (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          _buildCreditBanner(),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            decoration: const InputDecoration(
              labelText: 'Search part number first, then name',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String?>(
                  value: _brandId,
                  decoration: const InputDecoration(labelText: 'Brand'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All brands'),
                    ),
                    for (final brand in _brands)
                      DropdownMenuItem<String?>(
                        value: brand.id,
                        child: Text(brand.name),
                      ),
                  ],
                  onChanged: _selectBrand,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String?>(
                  value: _tagId,
                  decoration: const InputDecoration(labelText: 'Tag'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All tags'),
                    ),
                    for (final tag in _tags)
                      DropdownMenuItem<String?>(
                        value: tag.id,
                        child: Text(tag.name),
                      ),
                  ],
                  onChanged: _selectTag,
                ),
              ),
            ],
          ),
          if (_recentItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Recent Items',
                style: Theme.of(context).textTheme.titleMedium),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final item in _recentItems)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        label: Text(item.partNumber),
                        onPressed: () => _addCatalogItem(item),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          for (final item in _catalog)
            ListTile(
              dense: true,
              title: Text('${item.partNumber} · ${item.partName}'),
              subtitle: Text(
                'Selling: ${item.sellingPrice.toStringAsFixed(2)} · '
                'Stock: ${item.stock} ${item.unit}'
                '${item.brandName == null ? '' : ' · ${item.brandName}'}',
              ),
              trailing: IconButton(
                tooltip: 'Add item',
                onPressed: () => _addCatalogItem(item),
                icon: const Icon(Icons.add_circle_outline),
              ),
            ),
          const Divider(),
          Text('Invoice Lines', style: Theme.of(context).textTheme.titleLarge),
          if (_lines.isEmpty) const Text('No items added.'),
          for (var index = 0; index < _lines.length; index++)
            _buildLine(index, _lines[index]),
          const SizedBox(height: 8),
          _buildTotals(),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _paymentMode,
            decoration: const InputDecoration(labelText: 'Payment Mode'),
            items: const [
              DropdownMenuItem(
                value: InvoiceRepository.unpaidMode,
                child: Text('Unpaid'),
              ),
              DropdownMenuItem(
                value: InvoiceRepository.offlineMode,
                child: Text('Paid Offline'),
              ),
              DropdownMenuItem(
                value: InvoiceRepository.onlineMode,
                child: Text('Paid Online'),
              ),
            ],
            onChanged: _setPaymentMode,
          ),
          if (_paymentMode != InvoiceRepository.unpaidMode) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _amountPaidController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Amount Paid',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          Text('Balance Due: ${_balanceDue.toStringAsFixed(2)}'),
          if (_balanceDue > 0)
            TextButton.icon(
              onPressed: _pickDueDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(
                _commitmentDueDate == null
                    ? 'Set commitment due date'
                    : 'Due date: $_commitmentDueDate',
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _saving
                ? null
                : _isFinalEdit
                    ? _editFinalized
                    : _finalize,
            icon:
                Icon(_isFinalEdit ? Icons.verified_user_outlined : Icons.lock),
            label: Text(
              _saving
                  ? 'Saving…'
                  : _isFinalEdit
                      ? 'Save Owner-Authorized Edit'
                      : 'Final Bill',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLine(int index, InvoiceLineDraft line) {
    final marginText = line.discountPercent == 0
        ? 'No bill discount'
        : '${line.discountPercent.toStringAsFixed(2)}% discount';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${line.partNumber} · ${line.partName}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Remove line',
                  onPressed: () => _removeLine(index),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('quantity-$index-${line.itemId}'),
                    initialValue: line.quantity.toString(),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Quantity'),
                    onChanged: (value) {
                      final quantity = double.tryParse(value);
                      if (quantity != null && quantity > 0) {
                        _updateLine(index, line.copyWith(quantity: quantity));
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    key: ValueKey('discount-$index-${line.itemId}'),
                    initialValue: line.discountPercent.toString(),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Discount %'),
                    onChanged: (value) {
                      final discount = double.tryParse(value);
                      if (discount != null &&
                          discount >= 0 &&
                          discount <= 100) {
                        _updateLine(
                          index,
                          line.copyWith(discountPercent: discount),
                        );
                      }
                    },
                  ),
                ),
              ],
            ),
            DropdownButton<InvoiceLineStatus>(
              value: line.status,
              isExpanded: true,
              items: const [
                DropdownMenuItem(
                  value: InvoiceLineStatus.sold,
                  child: Text('Sold'),
                ),
                DropdownMenuItem(
                  value: InvoiceLineStatus.returned,
                  child: Text('Returned'),
                ),
                DropdownMenuItem(
                  value: InvoiceLineStatus.exchanged,
                  child: Text('Exchanged (add replacement as Sold)'),
                ),
              ],
              onChanged: (status) {
                if (status != null) {
                  _updateLine(index, line.copyWith(status: status));
                }
              },
            ),
            Text(
              '$marginText · Unit price ${line.sellingPrice.toStringAsFixed(2)} · '
              'GST ${line.gstRatePercent.toStringAsFixed(2)}% · '
              'Line total ${line.lineTotal.toStringAsFixed(2)}',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTotals() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('MRP Subtotal: ${_subtotalMrp.toStringAsFixed(2)}'),
        Text('Discount Saved: ${_discountSaved.toStringAsFixed(2)}'),
        Text('CGST: ${_totalCgst.toStringAsFixed(2)}'),
        Text('SGST: ${_totalSgst.toStringAsFixed(2)}'),
        Text('Grand Total: ${_grandTotal.toStringAsFixed(2)}'),
      ],
    );
  }
}

class _FinalEditAuthorization {
  const _FinalEditAuthorization({required this.pin, required this.reason});

  final String pin;
  final String reason;
}
