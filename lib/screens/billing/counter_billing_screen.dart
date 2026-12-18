import 'dart:async';
import 'dart:convert';
import 'dart:ui' show FontFeature;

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
      if (!mounted) return;
      final recent = await widget.invoices.recentItems();
      if (!mounted) return;
      InvoiceRecord? record;
      if (widget.invoiceId != null) {
        record = await widget.invoices.loadInvoice(widget.invoiceId!);
      } else {
        record = await widget.invoices.loadLatestDraft();
      }
      if (!mounted) return;
      if (record == null && widget.invoiceId == null) {
        final id = await widget.invoices.createDraft();
        if (!mounted) return;
        record = await widget.invoices.loadInvoice(id);
        if (!mounted) return;
      }
      if (record == null) throw StateError('Invoice was not found.');
      _suspendAutoSave = true;
      _brands = brands;
      _recentItems = recent;
      _applyRecord(record);
      _initializing = false;
      _suspendAutoSave = false;
      await _refreshCatalog();
      if (!mounted) return;
      if (_customerId != null || _customerPhone.text.isNotEmpty) {
        await _lookupCustomer();
      }
      if (!mounted) return;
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
      if (mounted)
        setState(() => _error = 'Could not search inventory: $error');
    }
  }

  Future<void> _selectBrand(String? value) async {
    setState(() {
      _brandId = value;
      _tagId = null;
      _tags = [];
    });
    if (value != null) {
      final tags = await widget.invoices.tags(brandId: value);
      if (!mounted) return;
      _tags = tags;
    }
    if (!mounted) return;
    setState(() {});
    await _refreshCatalog();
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
    if (!mounted) return;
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
                onPressed: () {
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop(false);
                  }
                },
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop(true);
                  }
                },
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
    var routePopped = false;
    try {
      await _flushDraftSave();
      if (!mounted) return;
      final currentBalance = _matchedCustomer?.totalUnpaidBalance ?? 0;
      final creditLimit =
          _matchedCustomer?.creditLimit ?? widget.profile.defaultCreditLimit;
      final creditWarning = currentBalance + _balanceDue > creditLimit;
      final confirmed = await _confirmFinalize(creditWarning: creditWarning);
      if (!mounted || !confirmed) return;

      String invoiceNumber;
      try {
        invoiceNumber = await widget.invoices.finalizeDraft(
          id,
          profile: widget.profile,
          confirmCreditLimitExceeded: creditWarning,
        );
      } on CreditLimitExceededException {
        if (!mounted) return;
        final confirmedCreditOverride =
            await _confirmFinalize(creditWarning: true);
        if (!mounted || !confirmedCreditOverride) return;
        invoiceNumber = await widget.invoices.finalizeDraft(
          id,
          profile: widget.profile,
          confirmCreditLimitExceeded: true,
        );
      }
      if (!mounted) return;
      setState(() => _saving = false);
      final messenger = ScaffoldMessenger.of(context);
      final navigator = Navigator.of(context);
      messenger.showSnackBar(
        SnackBar(content: Text('Invoice $invoiceNumber finalized.')),
      );
      navigator.pop(true);
      routePopped = true;
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not finalize invoice: $error');
      }
    } finally {
      if (mounted && !routePopped) setState(() => _saving = false);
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
    if (creditWarning) {
      final confirmed = await _confirmEditCreditLimit(
          projectedBalance: existingBalance + _balanceDue,
          creditLimit: creditLimit,
        );
      if (!mounted || !confirmed) return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    var routePopped = false;
    try {
      await widget.invoices.editFinalizedInvoice(
        id,
        _draftData(),
        ownerPin: authorization.pin,
        reason: authorization.reason,
        profile: widget.profile,
        confirmCreditLimitExceeded: creditWarning,
      );
      if (!mounted) return;
      setState(() => _saving = false);
      Navigator.of(context).pop(true);
      routePopped = true;
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not save final edit: $error');
    } finally {
      if (mounted && !routePopped) setState(() => _saving = false);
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
              onPressed: () {
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop(false);
                }
              },
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop(true);
                }
              },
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
                onPressed: () {
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                },
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: pin.text.trim().isEmpty || reason.text.trim().isEmpty
                    ? null
                    : () {
                        if (!dialogContext.mounted) return;
                        Navigator.of(dialogContext).pop(
                          _FinalEditAuthorization(
                            pin: pin.text.trim(),
                            reason: reason.text.trim(),
                          ),
                        );
                      },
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
      return _CreditNotice(
        icon: Icons.account_balance_wallet_outlined,
        title: 'Customer credit',
        message: 'Existing unpaid: ${balance.toStringAsFixed(2)} · '
            'Credit limit: ${limit.toStringAsFixed(2)}',
      );
    }
    return _CreditNotice(
      isWarning: true,
      icon: Icons.warning_amber_outlined,
      title: 'Credit limit warning',
      message: 'Credit limit warning: existing unpaid '
          '${balance.toStringAsFixed(2)} + this balance '
          '${_balanceDue.toStringAsFixed(2)} = '
          '${projected.toStringAsFixed(2)}; limit ${limit.toStringAsFixed(2)}.',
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
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
    );
    return Theme(
      data: theme.copyWith(
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: isDark ? const Color(0xFF1B2822) : const Color(0xFFF8FBF9),
          border: inputBorder,
          enabledBorder: inputBorder,
          focusedBorder: inputBorder.copyWith(
            borderSide:
                BorderSide(color: theme.colorScheme.primary, width: 1.8),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 50),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
          ),
        ),
      ),
      child: Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF141D19) : const Color(0xFFEEF3F0),
        appBar: AppBar(
          backgroundColor:
              isDark ? const Color(0xFF18231E) : const Color(0xFFF5F8F6),
          surfaceTintColor: Colors.transparent,
          title: Row(
            children: [
              Expanded(
                child: Text(
                  _isFinalEdit ? 'Edit Finalized Invoice' : 'Counter Billing',
                ),
              ),
              if (_isFinalEdit) const _FinalizedBadge(),
            ],
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            _ClayPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PanelHeading(
                    icon: Icons.person_outline,
                    title: 'Customer & invoice',
                  ),
                  const SizedBox(height: 14),
                  FilledButton.tonalIcon(
                    onPressed: _useSavedShopDetails,
                    icon: const Icon(Icons.storefront_outlined),
                    label: const Text('Use Saved Shop Details'),
                  ),
                  if (_shopSnapshotJson != '{}')
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: _InlineStatus(
                        icon: Icons.check_circle_outline,
                        message: 'Saved shop details applied to this invoice.',
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _customerName,
                    decoration: const InputDecoration(
                      labelText: 'Customer Name',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _customerPhone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Phone',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _vehicleNumber,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Vehicle Number (optional)',
                      prefixIcon: Icon(Icons.directions_car_outlined),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _buildCreditBanner(),
            const SizedBox(height: 14),
            _ClayPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PanelHeading(
                    icon: Icons.search_rounded,
                    title: 'Find parts',
                    trailing: Text(
                      '${_catalog.length} available',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _search,
                    decoration: const InputDecoration(
                      labelText: 'Search part number first, then name',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                  const SizedBox(height: 10),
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
                      const SizedBox(width: 10),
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
                    const SizedBox(height: 14),
                    Text(
                      'Recent items',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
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
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (final item in _catalog)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _ClayPanel(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                    title: Text(
                      '${item.partNumber} · ${item.partName}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Selling: ${item.sellingPrice.toStringAsFixed(2)} · '
                      'Stock: ${item.stock} ${item.unit}'
                      '${item.brandName == null ? '' : ' · ${item.brandName}'}',
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    trailing: IconButton.filledTonal(
                      tooltip: 'Add item',
                      onPressed: () => _addCatalogItem(item),
                      icon: const Icon(Icons.add),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            _ClayPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PanelHeading(
                    icon: Icons.shopping_cart_outlined,
                    title: 'Invoice Lines',
                    trailing: _CountBadge(count: _lines.length),
                  ),
                  const SizedBox(height: 12),
                  if (_lines.isEmpty)
                    const _InlineStatus(
                      icon: Icons.add_shopping_cart_outlined,
                      message: 'No items added yet.',
                    ),
                  for (var index = 0; index < _lines.length; index++)
                    _buildLine(index, _lines[index]),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _buildTotals(),
            const SizedBox(height: 14),
            _ClayPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PanelHeading(
                    icon: Icons.payments_outlined,
                    title: 'Payment',
                    trailing: _PaymentBadge(mode: _paymentMode),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    value: _paymentMode,
                    decoration:
                        const InputDecoration(labelText: 'Payment Mode'),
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
                    const SizedBox(height: 10),
                    TextField(
                      controller: _amountPaidController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Amount Paid',
                        prefixIcon: Icon(Icons.currency_rupee),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _BalanceDuePanel(
                    amount: _balanceDue,
                    dueDate: _commitmentDueDate,
                  ),
                  if (_balanceDue > 0) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _pickDueDate,
                        icon: const Icon(Icons.calendar_today_outlined),
                        label: Text(
                          _commitmentDueDate == null
                              ? 'Set commitment due date'
                              : 'Due date: $_commitmentDueDate',
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              _CreditNotice(
                isWarning: true,
                icon: Icons.error_outline,
                title: 'Could not save invoice',
                message: _error!,
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving
                  ? null
                  : _isFinalEdit
                      ? _editFinalized
                      : _finalize,
              icon: Icon(
                _isFinalEdit ? Icons.verified_user_outlined : Icons.lock,
              ),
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
      ),
    );
  }

  Widget _buildLine(int index, InvoiceLineDraft line) {
    final marginText = line.discountPercent == 0
        ? 'No bill discount'
        : '${line.discountPercent.toStringAsFixed(2)}% discount';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _ClayPanel(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${line.partNumber} · ${line.partName}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                _LineStatusBadge(status: line.status),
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
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTotals() {
    return _ClayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PanelHeading(
            icon: Icons.receipt_long_outlined,
            title: 'Bill totals',
          ),
          const SizedBox(height: 12),
          _TotalRow(label: 'MRP Subtotal', amount: _subtotalMrp),
          _TotalRow(label: 'Discount Saved', amount: _discountSaved),
          _TotalRow(label: 'CGST', amount: _totalCgst),
          _TotalRow(label: 'SGST', amount: _totalSgst),
          const Divider(height: 20),
          _TotalRow(
            label: 'Grand Total',
            amount: _grandTotal,
            prominent: true,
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

class _PanelHeading extends StatelessWidget {
  const _PanelHeading({
    required this.icon,
    required this.title,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      );
}

class _FinalizedBadge extends StatelessWidget {
  const _FinalizedBadge({this.label = 'FINALIZED'});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: scheme.primary.withOpacity(0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline, size: 14, color: scheme.onPrimaryContainer),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: scheme.onPrimaryContainer,
              fontSize: 10,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentBadge extends StatelessWidget {
  const _PaymentBadge({required this.mode});

  final String mode;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final (label, color, icon) = switch (mode) {
      InvoiceRepository.unpaidMode => (
          'Unpaid',
          Theme.of(context).colorScheme.error,
          Icons.schedule_outlined,
        ),
      InvoiceRepository.offlineMode => (
          'Paid Offline',
          isDark ? const Color(0xFF80CBC4) : const Color(0xFF00695C),
          Icons.payments_outlined,
        ),
      InvoiceRepository.onlineMode => (
          'Paid Online',
          isDark ? const Color(0xFF90CAF9) : const Color(0xFF0D47A1),
          Icons.credit_card_outlined,
        ),
      _ => (
          mode,
          Theme.of(context).colorScheme.secondary,
          Icons.info_outline,
        ),
    };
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
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _LineStatusBadge extends StatelessWidget {
  const _LineStatusBadge({required this.status});

  final InvoiceLineStatus status;

  @override
  Widget build(BuildContext context) {
    final label = switch (status) {
      InvoiceLineStatus.sold => 'SOLD',
      InvoiceLineStatus.returned => 'RETURNED',
      InvoiceLineStatus.exchanged => 'EXCHANGED',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSecondaryContainer,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Text(
            '$count ${count == 1 ? 'item' : 'items'}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onPrimaryContainer,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
}

class _CreditNotice extends StatelessWidget {
  const _CreditNotice({
    required this.icon,
    required this.title,
    required this.message,
    this.isWarning = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background =
        isWarning ? scheme.errorContainer : scheme.secondaryContainer;
    final foreground =
        isWarning ? scheme.onErrorContainer : scheme.onSecondaryContainer;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: foreground.withOpacity(0.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(
              Theme.of(context).brightness == Brightness.dark ? 0.18 : 0.06,
            ),
            blurRadius: 14,
            offset: const Offset(4, 5),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: foreground),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: foreground,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  message,
                  style: TextStyle(
                    color: foreground,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineStatus extends StatelessWidget {
  const _InlineStatus({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(
            icon,
            size: 17,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      );
}

class _BalanceDuePanel extends StatelessWidget {
  const _BalanceDuePanel({required this.amount, required this.dueDate});

  final double amount;
  final String? dueDate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDue = amount > 0;
    final foreground = isDue ? scheme.error : scheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: foreground.withOpacity(
          Theme.of(context).brightness == Brightness.dark ? 0.2 : 0.09,
        ),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: foreground.withOpacity(0.35)),
      ),
      child: Row(
        children: [
          Icon(
            isDue ? Icons.schedule_outlined : Icons.check_circle_outline,
            color: foreground,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Balance Due',
                  style: TextStyle(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (dueDate != null)
                  Text(
                    'Commitment date: $dueDate',
                    style: TextStyle(color: foreground, fontSize: 12),
                  ),
              ],
            ),
          ),
          Text(
            amount.toStringAsFixed(2),
            style: TextStyle(
              color: foreground,
              fontSize: 18,
              fontWeight: FontWeight.w900,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.label,
    required this.amount,
    this.prominent = false,
  });

  final String label;
  final double amount;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: prominent
                  ? style.titleMedium?.copyWith(fontWeight: FontWeight.w800)
                  : style.bodyMedium,
            ),
          ),
          Text(
            amount.toStringAsFixed(2),
            style: (prominent ? style.titleLarge : style.bodyMedium)?.copyWith(
              fontWeight: prominent ? FontWeight.w900 : FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _FinalEditAuthorization {
  const _FinalEditAuthorization({required this.pin, required this.reason});

  final String pin;
  final String reason;
}
