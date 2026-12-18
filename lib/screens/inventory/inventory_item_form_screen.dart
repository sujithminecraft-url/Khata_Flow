import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../data/inventory_repository.dart';
import '../../data/part_number_normalizer.dart';
import '../../data/shop_profile_repository.dart';
import '../../state/session_controller.dart';

class InventoryItemFormScreen extends StatefulWidget {
  const InventoryItemFormScreen({
    super.key,
    required this.repository,
    required this.session,
    required this.profile,
    this.item,
    this.reviewPendingCost = false,
  });

  final InventoryRepository repository;
  final SessionController session;
  final ShopProfile profile;
  final InventoryItem? item;
  final bool reviewPendingCost;

  @override
  State<InventoryItemFormScreen> createState() =>
      _InventoryItemFormScreenState();
}

class _InventoryItemFormScreenState extends State<InventoryItemFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _partNumber = TextEditingController(
    text: widget.item?.partNumberDisplay ?? '',
  );
  late final _partName =
      TextEditingController(text: widget.item?.partName ?? '');
  late final _unit = TextEditingController(text: widget.item?.unit ?? 'NOS');
  late final _mrp = TextEditingController(text: _number(widget.item?.mrp));
  late final _purchasePrice = TextEditingController(
    text: widget.item?.purchasePrice?.toStringAsFixed(2) ?? '',
  );
  late final _discount = TextEditingController(
    text: _number(widget.item?.discountPercent ?? 0),
  );
  late final _sellingPrice = TextEditingController(
    text: _number(widget.item?.sellingPrice),
  );
  late final _stock = TextEditingController(
    text: _number(widget.item?.currentStock ?? 0),
  );
  late final _lowStockThreshold = TextEditingController(
    text: _number(widget.item?.lowStockThreshold ?? 0),
  );
  late final _hsn =
      TextEditingController(text: widget.item?.hsnGstSacCode ?? '');
  bool _saving = false;
  String? _error;

  bool get _isOwner => widget.session.canViewSensitiveFinancials;
  bool get _isEditing => widget.item != null;
  bool get _isPendingCostReview => widget.reviewPendingCost;

  static String _number(double? value) => value?.toString() ?? '';

  @override
  void initState() {
    super.initState();
    _mrp.addListener(_recalculateSellingPrice);
    _discount.addListener(_recalculateSellingPrice);
    _purchasePrice.addListener(_refreshMarginPreview);
    if (widget.item == null || _isPendingCostReview) {
      _recalculateSellingPrice();
    }
  }

  void _refreshMarginPreview() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _mrp.removeListener(_recalculateSellingPrice);
    _discount.removeListener(_recalculateSellingPrice);
    _purchasePrice.removeListener(_refreshMarginPreview);
    _partNumber.dispose();
    _partName.dispose();
    _unit.dispose();
    _mrp.dispose();
    _purchasePrice.dispose();
    _discount.dispose();
    _sellingPrice.dispose();
    _stock.dispose();
    _lowStockThreshold.dispose();
    _hsn.dispose();
    super.dispose();
  }

  void _recalculateSellingPrice() {
    final mrp = double.tryParse(_mrp.text);
    final discount = double.tryParse(_discount.text);
    if (mrp == null || discount == null || discount < 0 || discount > 100) {
      return;
    }
    final value = (mrp * (1 - discount / 100)).toStringAsFixed(2);
    if (_sellingPrice.text != value) {
      _sellingPrice.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    }
    if (mounted) setState(() {});
  }

  String? _required(String? value, String label) =>
      value == null || value.trim().isEmpty ? '$label is required.' : null;

  String? _partNumberValidator(String? value) {
    final required = _required(value, 'Part number');
    if (required != null) return required;
    try {
      normalizePartNumber(value!);
      return null;
    } on FormatException catch (error) {
      return error.message.toString();
    }
  }

  String? _nonNegativeNumber(String? value, String label) {
    final parsed = double.tryParse(value?.trim() ?? '');
    if (parsed == null || !parsed.isFinite || parsed < 0) {
      return 'Enter a valid non-negative $label.';
    }
    return null;
  }

  String? _discountValidator(String? value) {
    final error = _nonNegativeNumber(value, 'discount');
    if (error != null) return error;
    final parsed = double.parse(value!.trim());
    return parsed > 100 ? 'Discount cannot exceed 100%.' : null;
  }

  String? _purchasePriceValidator(String? value) {
    if (value == null || value.trim().isEmpty) {
      return _isPendingCostReview ? 'Purchase cost is required for review.' : null;
    }
    final parsed = double.tryParse(value.trim());
    if (parsed == null || !parsed.isFinite || parsed <= 0) {
      if (_isPendingCostReview) {
        return 'Enter a purchase cost greater than zero.';
      }
      return 'Enter a purchase price greater than zero, or leave it blank for Owner review.';
    }
    return null;
  }

  InventoryItemDraft _draft() => InventoryItemDraft(
        partNumber: _partNumber.text,
        partName: _partName.text,
        unit: _unit.text,
        mrp: double.parse(_mrp.text.trim()),
        purchasePrice: !_isOwner || _purchasePrice.text.trim().isEmpty
            ? null
            : double.parse(_purchasePrice.text.trim()),
        discountPercent: double.parse(_discount.text.trim()),
        sellingPrice: double.parse(_sellingPrice.text.trim()),
        currentStock: double.parse(_stock.text.trim()),
        lowStockThreshold: double.parse(_lowStockThreshold.text.trim()),
        asOfDate: widget.item?.asOfDate ??
            DateTime.now().toIso8601String().substring(0, 10),
        hsnGstSacCode: _hsn.text.trim().isEmpty ? null : _hsn.text.trim(),
      );

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    var retryAsOwner = false;
    try {
      if (_isPendingCostReview) {
        final completed = await _completePendingCostReview();
        if (completed && mounted) Navigator.of(context).pop(true);
        return;
      }

      final draft = _draft();
      if (_isEditing) {
        await widget.repository.update(widget.item!.id, draft);
      } else {
        await widget.repository.create(draft);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on DuplicatePartNumberException catch (error) {
      await _handleDuplicate(error);
    } on OwnerAuthorizationRequiredException {
      if (_isPendingCostReview) {
        if (mounted) {
          setState(() => _error = 'Owner access is required for cost review.');
        }
      } else {
        retryAsOwner = await _requestOwnerPin();
        if (!retryAsOwner && mounted) {
          setState(() => _error = 'Owner PIN is required for this action.');
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not save item: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }

    if (retryAsOwner && mounted) await _save();
  }

  Future<bool> _completePendingCostReview() async {
    final item = widget.item;
    if (!_isOwner || item == null || !item.purchasePricePending) {
      throw const OwnerAuthorizationRequiredException(
        'Only the Owner can complete a pending cost review.',
      );
    }

    final purchasePrice = double.parse(_purchasePrice.text.trim());
    final sellingPrice = double.parse(_sellingPrice.text.trim());
    final margin = sellingPrice - purchasePrice;
    var reviewReason = '';
    if (margin <= 0) {
      final confirmedReason = await _confirmNonPositiveMargin(
        purchasePrice: purchasePrice,
        sellingPrice: sellingPrice,
        margin: margin,
      );
      if (confirmedReason == null) return false;
      reviewReason = confirmedReason;
    }

    await widget.repository.completePendingCostReview(
      item.id,
      purchasePrice: purchasePrice,
      reviewReason: reviewReason,
    );
    return true;
  }

  Future<String?> _confirmNonPositiveMargin({
    required double purchasePrice,
    required double sellingPrice,
    required double margin,
  }) async {
    final reason = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Confirm zero or negative margin'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Purchase cost: ${purchasePrice.toStringAsFixed(2)}'),
                Text(
                  'Recalculated selling price: '
                  '${sellingPrice.toStringAsFixed(2)}',
                ),
                Text('Margin / loss per unit: ${margin.toStringAsFixed(2)}'),
                const SizedBox(height: 12),
                TextField(
                  controller: reason,
                  autofocus: true,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Reason for confirming this price',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setDialogState(() {}),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: reason.text.trim().isEmpty
                    ? null
                    : () => Navigator.of(dialogContext).pop(reason.text.trim()),
                child: const Text('Confirm and save'),
              ),
            ],
          ),
        ),
      );
    } finally {
      reason.dispose();
    }
  }

  Future<bool> _requestOwnerPin() async {
    final pin = TextEditingController();
    var checking = false;
    String? error;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Owner PIN required'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  'Enter the Owner PIN to continue with a purchase price.'),
              const SizedBox(height: 12),
              TextField(
                controller: pin,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Owner PIN',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) async {
                  setDialogState(() => checking = true);
                  final authenticated = await widget.session
                      .authenticate(pin.text, widget.profile);
                  if (!dialogContext.mounted) return;
                  setDialogState(() => checking = false);
                  if (authenticated &&
                      widget.session.canViewSensitiveFinancials &&
                      dialogContext.mounted) {
                    Navigator.of(dialogContext).pop(true);
                  } else {
                    setDialogState(
                        () => error = 'Owner PIN was not recognized.');
                  }
                },
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: checking
                  ? null
                  : () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: checking
                  ? null
                  : () async {
                      setDialogState(() => checking = true);
                      final authenticated = await widget.session
                          .authenticate(pin.text, widget.profile);
                      if (!dialogContext.mounted) return;
                      setDialogState(() => checking = false);
                      if (authenticated &&
                          widget.session.canViewSensitiveFinancials &&
                          dialogContext.mounted) {
                        Navigator.of(dialogContext).pop(true);
                      } else {
                        setDialogState(
                          () => error = 'Owner PIN was not recognized.',
                        );
                      }
                    },
              child: Text(checking ? 'Checking…' : 'Verify'),
            ),
          ],
        ),
      ),
    );
    pin.dispose();
    return accepted ?? false;
  }

  Future<void> _handleDuplicate(
    DuplicatePartNumberException duplicate,
  ) async {
    final restock = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Part number already exists'),
        content: Text(
          '${duplicate.enteredPartNumber} matches '
          '${duplicate.existingDisplayPartNumber}. Add stock to the existing item instead?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Restock existing'),
          ),
        ],
      ),
    );
    if (restock != true || !mounted) return;

    final quantity = TextEditingController();
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Restock ${duplicate.existingDisplayPartNumber}'),
          content: TextField(
            controller: quantity,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Quantity to add',
              border: const OutlineInputBorder(),
              errorText: error,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final amount = double.tryParse(quantity.text.trim());
                if (amount == null || !amount.isFinite || amount <= 0) {
                  setDialogState(
                      () => error = 'Enter a quantity greater than zero.');
                  return;
                }
                try {
                  await widget.repository.restock(
                    duplicate.existingItemId,
                    amount,
                  );
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop(true);
                  }
                } catch (restockError) {
                  if (dialogContext.mounted) {
                    setDialogState(
                      () => error = 'Could not restock item: $restockError',
                    );
                  }
                }
              },
              child: const Text('Add stock'),
            ),
          ],
        ),
      ),
    );
    quantity.dispose();
    if (saved == true && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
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
          fillColor: isDark
              ? const Color(0xFF1B2822)
              : const Color(0xFFF8FBF9),
          border: inputBorder,
          enabledBorder: inputBorder,
          focusedBorder: inputBorder.copyWith(
            borderSide:
                BorderSide(color: theme.colorScheme.primary, width: 1.8),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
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
          title: Text(
            _isPendingCostReview
                ? 'Review Pending Cost'
                : _isEditing
                    ? 'Edit Inventory Item'
                    : 'Add Inventory Item',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              _ClayPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FormSectionHeading(
                      icon: Icons.inventory_2_outlined,
                      title: 'Part & pricing',
                    ),
                    const SizedBox(height: 14),
                    _field(
                      _partNumber,
                      'Part Number',
                      validator: _partNumberValidator,
                      textCapitalization: TextCapitalization.characters,
                      readOnly: _isPendingCostReview,
                    ),
                    _field(
                      _partName,
                      'Part Name',
                      validator: (value) => _required(value, 'Part name'),
                      readOnly: _isPendingCostReview,
                    ),
                    _field(
                      _unit,
                      'Unit',
                      validator: (value) => _required(value, 'Unit'),
                      readOnly: _isPendingCostReview,
                    ),
                    _field(
                      _mrp,
                      'MRP',
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      validator: (value) => _nonNegativeNumber(value, 'MRP'),
                      readOnly: _isPendingCostReview,
                    ),
                    if (_isOwner)
                      _field(
                        _purchasePrice,
                        _isPendingCostReview
                            ? 'Purchase Cost'
                            : 'Purchase Price (leave blank for Owner review)',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: _purchasePriceValidator,
                      ),
                    _field(
                      _discount,
                      'Discount %',
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      validator: _discountValidator,
                      readOnly: _isPendingCostReview,
                    ),
                    _field(
                      _sellingPrice,
                      'Selling Price',
                      readOnly: true,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      validator: (value) =>
                          _nonNegativeNumber(value, 'selling price'),
                    ),
                    if (_isOwner && _purchasePrice.text.trim().isNotEmpty)
                      _ownerMarginPreview(),
                    if (_isOwner && widget.item?.purchasePricePending == true)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: _PendingCostBadge(),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _ClayPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FormSectionHeading(
                      icon: Icons.warehouse_outlined,
                      title: 'Stock & tax details',
                    ),
                    const SizedBox(height: 14),
                    _field(
                      _stock,
                      'Current Stock',
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      validator: (value) => _nonNegativeNumber(value, 'stock'),
                      readOnly: _isPendingCostReview,
                    ),
                    _field(
                      _lowStockThreshold,
                      'Low Stock Threshold',
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      validator: (value) =>
                          _nonNegativeNumber(value, 'threshold'),
                      readOnly: _isPendingCostReview,
                    ),
                    _field(
                      _hsn,
                      'HSN / GST / SAC Code (optional)',
                      readOnly: _isPendingCostReview,
                    ),
                    if (!_isOwner)
                      const _StaffCostNotice(
                        message:
                            'Purchase cost will be marked pending for Owner review.',
                      ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                _FormError(message: _error!),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: Icon(
                  _saving ? Icons.hourglass_top : Icons.save_outlined,
                ),
                label: Text(
                  _saving
                      ? 'Saving…'
                      : _isPendingCostReview
                          ? 'Complete Cost Review'
                          : 'Save Item',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ownerMarginPreview() {
    final price = double.tryParse(_purchasePrice.text);
    final selling = double.tryParse(_sellingPrice.text);
    if (price == null || price <= 0 || selling == null) {
      return const SizedBox.shrink();
    }
    final margin = selling - price;
    if (_isPendingCostReview && margin <= 0) {
      return _OwnerMarginWarning(
        message:
            'Owner confirmation required. Purchase cost: '
            '${price.toStringAsFixed(2)}; selling price: '
            '${selling.toStringAsFixed(2)}; margin / loss per unit: '
            '${margin.toStringAsFixed(2)}.',
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: _MarginBadge(
          label: 'Unit margin: ${margin.toStringAsFixed(2)}',
          isLoss: margin <= 0,
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    TextCapitalization textCapitalization = TextCapitalization.none,
    bool readOnly = false,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: controller,
          readOnly: readOnly,
          keyboardType: keyboardType,
          textCapitalization: textCapitalization,
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: _fieldIcon(label),
          ),
          style: const TextStyle(
            fontFeatures: [FontFeature.tabularFigures()],
          ),
          validator: validator,
        ),
      );

  Icon? _fieldIcon(String label) {
    if (label.startsWith('Purchase')) return const Icon(Icons.lock_outline);
    if (label == 'Part Number') return const Icon(Icons.qr_code_2_outlined);
    if (label == 'Part Name') return const Icon(Icons.label_outline);
    if (label == 'Unit') return const Icon(Icons.straighten_outlined);
    if (label == 'MRP') return const Icon(Icons.sell_outlined);
    if (label == 'Discount %') return const Icon(Icons.percent_outlined);
    if (label == 'Selling Price') return const Icon(Icons.price_check_outlined);
    if (label == 'Current Stock') return const Icon(Icons.inventory_2_outlined);
    if (label == 'Low Stock Threshold') {
      return const Icon(Icons.warning_amber_outlined);
    }
    if (label.startsWith('HSN')) return const Icon(Icons.receipt_long_outlined);
    return null;
  }
}

class _ClayPanel extends StatelessWidget {
  const _ClayPanel({
    required this.child,
    this.padding = const EdgeInsets.all(18),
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

class _FormSectionHeading extends StatelessWidget {
  const _FormSectionHeading({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
        ],
      );
}

class _PendingCostBadge extends StatelessWidget {
  const _PendingCostBadge();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Text(
          'Pending cost review',
          style: TextStyle(
            color: scheme.onTertiaryContainer,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _StaffCostNotice extends StatelessWidget {
  const _StaffCostNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            Icon(
              Icons.info_outline,
              color: Theme.of(context).colorScheme.secondary,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(message)),
          ],
        ),
      );
}

class _OwnerMarginWarning extends StatelessWidget {
  const _OwnerMarginWarning({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(Icons.warning_amber_outlined, color: scheme.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: scheme.onErrorContainer,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MarginBadge extends StatelessWidget {
  const _MarginBadge({required this.label, required this.isLoss});

  final String label;
  final bool isLoss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = isLoss ? scheme.error : scheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withOpacity(0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _FormError extends StatelessWidget {
  const _FormError({required this.message});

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
