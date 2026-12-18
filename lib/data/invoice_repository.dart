import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../security/pin_service.dart';
import 'inventory_repository.dart';
import 'part_number_normalizer.dart';
import 'shop_profile_repository.dart';

enum InvoiceLineStatus { sold, returned, exchanged }

class BillingCatalogItem {
  const BillingCatalogItem({
    required this.id,
    required this.partNumber,
    required this.partName,
    required this.unit,
    required this.mrp,
    required this.discountPercent,
    required this.gstRatePercent,
    required this.stock,
    required this.hsnCode,
    required this.brandName,
    required this.tags,
  });

  final String id;
  final String partNumber;
  final String partName;
  final String unit;
  final double mrp;
  final double discountPercent;
  final double gstRatePercent;
  final double stock;
  final String? hsnCode;
  final String? brandName;
  final List<String> tags;

  double get sellingPrice =>
      _roundCurrency(mrp * (1 - discountPercent / 100));
}

class BillingBrand {
  const BillingBrand({required this.id, required this.name});

  final String id;
  final String name;
}

class BillingTag {
  const BillingTag({
    required this.id,
    required this.brandId,
    required this.name,
  });

  final String id;
  final String brandId;
  final String name;
}

class InvoiceLineDraft {
  const InvoiceLineDraft({
    required this.itemId,
    required this.partNumber,
    required this.partName,
    required this.hsnCode,
    required this.unit,
    required this.quantity,
    required this.mrp,
    required this.discountPercent,
    required this.gstRatePercent,
    this.status = InvoiceLineStatus.sold,
  });

  final String? itemId;
  final String partNumber;
  final String partName;
  final String? hsnCode;
  final String unit;
  final double quantity;
  final double mrp;
  final double discountPercent;
  final double gstRatePercent;
  final InvoiceLineStatus status;

  double get sellingPrice =>
      _roundCurrency(mrp * (1 - discountPercent / 100));

  double get subtotal => _roundCurrency(quantity * sellingPrice);

  double get gstAmount =>
      _roundCurrency(subtotal * gstRatePercent / 100) *
      (status == InvoiceLineStatus.sold ? 1 : -1);

  double get cgstAmount {
    final half = _roundCurrency(gstAmount.abs() / 2);
    return gstAmount < 0 ? -half : half;
  }

  double get sgstAmount => gstAmount - cgstAmount;

  double get lineTotal =>
      _roundCurrency(subtotal + gstAmount.abs()) *
      (status == InvoiceLineStatus.sold ? 1 : -1);

  double get subtotalMrp =>
      _roundCurrency(quantity * mrp) *
      (status == InvoiceLineStatus.sold ? 1 : -1);

  double get discountSaved =>
      _roundCurrency(quantity * (mrp - sellingPrice)) *
      (status == InvoiceLineStatus.sold ? 1 : -1);

  InvoiceLineDraft copyWith({
    double? quantity,
    double? discountPercent,
    InvoiceLineStatus? status,
  }) =>
      InvoiceLineDraft(
        itemId: itemId,
        partNumber: partNumber,
        partName: partName,
        hsnCode: hsnCode,
        unit: unit,
        quantity: quantity ?? this.quantity,
        mrp: mrp,
        discountPercent: discountPercent ?? this.discountPercent,
        gstRatePercent: gstRatePercent,
        status: status ?? this.status,
      );
}

class InvoiceDraftData {
  const InvoiceDraftData({
    required this.customerName,
    required this.customerPhone,
    required this.vehicleNumber,
    required this.shopSnapshotJson,
    required this.paymentMode,
    required this.amountPaid,
    required this.commitmentDueDate,
    required this.lines,
    this.customerId,
  });

  final String? customerId;
  final String customerName;
  final String customerPhone;
  final String? vehicleNumber;
  final String shopSnapshotJson;
  final String paymentMode;
  final double amountPaid;
  final String? commitmentDueDate;
  final List<InvoiceLineDraft> lines;
}

class InvoiceRecord {
  const InvoiceRecord({
    required this.id,
    required this.invoiceNumber,
    required this.invoiceDate,
    required this.status,
    required this.customerId,
    required this.customerName,
    required this.customerPhone,
    required this.vehicleNumber,
    required this.shopSnapshotJson,
    required this.paymentMode,
    required this.subtotalMrp,
    required this.totalDiscountSaved,
    required this.totalGst,
    required this.grandTotal,
    required this.amountPaid,
    required this.balanceDue,
    required this.commitmentDueDate,
    required this.lines,
    required this.latestEditReason,
  });

  final String id;
  final String invoiceNumber;
  final String invoiceDate;
  final String status;
  final String? customerId;
  final String customerName;
  final String customerPhone;
  final String? vehicleNumber;
  final String shopSnapshotJson;
  final String paymentMode;
  final double subtotalMrp;
  final double totalDiscountSaved;
  final double totalGst;
  final double grandTotal;
  final double amountPaid;
  final double balanceDue;
  final String? commitmentDueDate;
  final List<InvoiceLineDraft> lines;
  final String? latestEditReason;
}

class CustomerStatementLine {
  const CustomerStatementLine({
    required this.partNumber,
    required this.partName,
    required this.quantity,
    required this.lineTotal,
    required this.status,
  });

  final String partNumber;
  final String partName;
  final double quantity;
  final double lineTotal;
  final InvoiceLineStatus status;
}

class CustomerStatementEntry {
  const CustomerStatementEntry({
    required this.invoiceId,
    required this.invoiceNumber,
    required this.invoiceDate,
    required this.paymentMode,
    required this.grandTotal,
    required this.amountPaid,
    required this.balanceDue,
    required this.runningBalance,
    required this.lines,
  });

  final String invoiceId;
  final String invoiceNumber;
  final String invoiceDate;
  final String paymentMode;
  final double grandTotal;
  final double amountPaid;
  final double balanceDue;
  final double runningBalance;
  final List<CustomerStatementLine> lines;
}

class CustomerStatement {
  const CustomerStatement({
    required this.customerId,
    required this.customerName,
    required this.customerPhone,
    required this.creditLimit,
    required this.totalUnpaidBalance,
    required this.entries,
  });

  final String customerId;
  final String customerName;
  final String customerPhone;
  final double creditLimit;
  final double totalUnpaidBalance;
  final List<CustomerStatementEntry> entries;
}

class CustomerSettlementResult {
  const CustomerSettlementResult({
    required this.paymentMode,
    required this.amountPaid,
    required this.balanceDue,
    required this.customerUnpaidBalance,
  });

  final String paymentMode;
  final double amountPaid;
  final double balanceDue;
  final double customerUnpaidBalance;
}

class SalesRegisterEntry {
  const SalesRegisterEntry({
    required this.id,
    required this.invoiceNumber,
    required this.invoiceDate,
    required this.customerName,
    required this.paymentMode,
    required this.subtotalMrp,
    required this.totalGst,
    required this.grandTotal,
    required this.amountPaid,
    required this.balanceDue,
  });

  final String id;
  final String invoiceNumber;
  final String invoiceDate;
  final String customerName;
  final String paymentMode;
  final double subtotalMrp;
  final double totalGst;
  final double grandTotal;
  final double amountPaid;
  final double balanceDue;
}

class SalesRegisterResult {
  const SalesRegisterResult({
    required this.entries,
    required this.totalSales,
    required this.totalGst,
    required this.totalDiscountSaved,
  });

  final List<SalesRegisterEntry> entries;
  final double totalSales;
  final double totalGst;
  final double totalDiscountSaved;
}

class CreditLimitExceededException implements Exception {
  const CreditLimitExceededException({
    required this.currentBalance,
    required this.projectedBalance,
    required this.creditLimit,
  });

  final double currentBalance;
  final double projectedBalance;
  final double creditLimit;

  @override
  String toString() =>
      'Projected unpaid balance ${projectedBalance.toStringAsFixed(2)} '
      'exceeds the credit limit ${creditLimit.toStringAsFixed(2)}.';
}

class InvoiceRepository {
  static const String unpaidMode = 'UNPAID';
  static const String offlineMode = 'PAID_OFFLINE';
  static const String onlineMode = 'PAID_ONLINE';
  static const String legacyPartialMode = 'PARTIAL';
  static const String _auditKey = '_khataflow_invoice_edits';
  static const int _auditVersion = 1;

  InvoiceRepository(
    this.database, {
    required bool Function() isOwner,
    required PinService pinService,
    Uuid uuid = const Uuid(),
  })  : _isOwner = isOwner,
        _pinService = pinService,
        _uuid = uuid;

  final Database database;
  final bool Function() _isOwner;
  final PinService _pinService;
  final Uuid _uuid;

  bool get _ownerAccess => _isOwner();

  Future<String> createDraft() async {
    final id = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    await database.insert('invoices', {
      'id': id,
      'invoice_number': 'DRAFT-$id',
      'invoice_date': _today(),
      'customer_name': '',
      'customer_phone': '',
      'shop_snapshot_json': '{}',
      'status': 'DRAFT',
      'payment_mode': unpaidMode,
      'subtotal_mrp': 0,
      'total_discount_saved': 0,
      'total_gst': 0,
      'grand_total': 0,
      'amount_paid': 0,
      'balance_due': 0,
      'sync_status': 'PENDING',
      'updated_at': now,
    });
    return id;
  }

  Future<InvoiceRecord?> loadLatestDraft() async {
    final rows = await database.query(
      'invoices',
      columns: ['id'],
      where: 'status = ?',
      whereArgs: ['DRAFT'],
      orderBy: 'updated_at DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : loadInvoice(rows.single['id']! as String);
  }

  Future<InvoiceRecord?> loadInvoice(
    String id, {
    bool includeOwnerAudit = true,
  }) async {
    final canReadAudit = includeOwnerAudit && _ownerAccess;
    final invoiceRows = await database.query(
      'invoices',
      columns: [
        'id',
        'invoice_number',
        'invoice_date',
        'status',
        'customer_id',
        'customer_name',
        'customer_phone',
        'vehicle_number',
        'shop_snapshot_json',
        'payment_mode',
        'subtotal_mrp',
        'total_discount_saved',
        'total_gst',
        'grand_total',
        'amount_paid',
        'balance_due',
        'commitment_due_date',
        if (canReadAudit) 'edit_audit_log_json',
      ],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (invoiceRows.isEmpty) return null;

    final lineRows = await database.query(
      'invoice_items',
      where: 'invoice_id = ?',
      whereArgs: [id],
      orderBy: 'rowid',
    );
    final row = invoiceRows.single;
    return InvoiceRecord(
      id: row['id']! as String,
      invoiceNumber: row['invoice_number']! as String,
      invoiceDate: row['invoice_date']! as String,
      status: row['status']! as String,
      customerId: row['customer_id'] as String?,
      customerName: row['customer_name']! as String,
      customerPhone: row['customer_phone']! as String,
      vehicleNumber: row['vehicle_number'] as String?,
      shopSnapshotJson: row['shop_snapshot_json']! as String,
      paymentMode: row['payment_mode']! as String,
      subtotalMrp: _number(row['subtotal_mrp']),
      totalDiscountSaved: _number(row['total_discount_saved']),
      totalGst: _number(row['total_gst']),
      grandTotal: _number(row['grand_total']),
      amountPaid: _number(row['amount_paid']),
      balanceDue: _number(row['balance_due']),
      commitmentDueDate: row['commitment_due_date'] as String?,
      lines: lineRows.map(_lineFromRow).toList(),
      latestEditReason: canReadAudit
          ? _latestAuditReason(row['edit_audit_log_json'] as String?)
          : null,
    );
  }

  Future<CustomerStatement?> customerStatement(String customerId) async {
    return database.transaction((transaction) async {
      final customers = await transaction.query(
        'customers',
        columns: ['id', 'name', 'phone', 'credit_limit'],
        where: 'id = ?',
        whereArgs: [customerId],
        limit: 1,
      );
      if (customers.isEmpty) return null;
      final customer = customers.single;
      final invoiceRows = await transaction.query(
        'invoices',
        columns: [
          'id',
          'invoice_number',
          'invoice_date',
          'payment_mode',
          'grand_total',
          'amount_paid',
          'balance_due',
        ],
        where: 'customer_id = ? AND status = ?',
        whereArgs: [customerId, 'FINALIZED'],
        orderBy: 'invoice_date ASC, invoice_number ASC',
      );
      final lineRows = await transaction.rawQuery(
        '''
        SELECT line.*
        FROM invoice_items line
        JOIN invoices i ON i.id = line.invoice_id
        WHERE i.customer_id = ? AND i.status = 'FINALIZED'
        ORDER BY i.invoice_date ASC, i.invoice_number ASC, line.rowid ASC
        ''',
        [customerId],
      );
      final linesByInvoice = <String, List<CustomerStatementLine>>{};
      for (final row in lineRows) {
        final invoiceId = row['invoice_id']! as String;
        linesByInvoice.putIfAbsent(invoiceId, () => []).add(
              CustomerStatementLine(
                partNumber: row['part_number_display'] as String? ?? '',
                partName: row['part_name'] as String? ?? '',
                quantity: _number(row['qty']),
                lineTotal: _number(row['line_total']),
                status: _parseStatus(row['line_status']! as String),
              ),
            );
      }

      var runningBalance = 0.0;
      final entries = <CustomerStatementEntry>[];
      for (final row in invoiceRows) {
        final balanceDue = _number(row['balance_due']);
        runningBalance = _roundCurrency(runningBalance + balanceDue);
        final invoiceId = row['id']! as String;
        entries.add(
          CustomerStatementEntry(
            invoiceId: invoiceId,
            invoiceNumber: row['invoice_number']! as String,
            invoiceDate: row['invoice_date']! as String,
            paymentMode: row['payment_mode']! as String,
            grandTotal: _number(row['grand_total']),
            amountPaid: _number(row['amount_paid']),
            balanceDue: balanceDue,
            runningBalance: runningBalance,
            lines: List.unmodifiable(linesByInvoice[invoiceId] ?? const []),
          ),
        );
      }
      return CustomerStatement(
        customerId: customerId,
        customerName: customer['name']! as String,
        customerPhone: customer['phone']! as String,
        creditLimit: _number(customer['credit_limit']),
        totalUnpaidBalance: runningBalance,
        entries: List.unmodifiable(entries),
      );
    });
  }

  Future<CustomerSettlementResult> recordCustomerSettlement({
    required String customerId,
    required String invoiceId,
    required double amount,
    required String paymentMode,
    required String ownerPin,
    required ShopProfile profile,
  }) async {
    _requireOwner('Only the Owner can record customer settlements.');
    if (!await _pinService.verifyPin(ownerPin, profile.ownerPinHash)) {
      throw const OwnerAuthorizationRequiredException(
        'The Owner PIN was not recognized.',
      );
    }
    if (!amount.isFinite || amount <= 0) {
      throw const FormatException('Payment amount must be greater than zero.');
    }
    final settlement = _roundCurrency(amount);
    if (settlement <= 0) {
      throw const FormatException('Payment amount must be at least 0.01.');
    }
    if (paymentMode != offlineMode && paymentMode != onlineMode) {
      throw const FormatException(
        'Choose Paid Offline or Paid Online for the settlement.',
      );
    }

    return database.transaction((transaction) async {
      _requireOwner('Only the Owner can record customer settlements.');
      final rows = await transaction.query(
        'invoices',
        columns: [
          'id',
          'customer_id',
          'status',
          'payment_mode',
          'grand_total',
          'amount_paid',
          'balance_due',
        ],
        where: 'id = ?',
        whereArgs: [invoiceId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Invoice was not found.');
      final invoice = rows.single;
      if (invoice['customer_id'] != customerId) {
        throw ArgumentError('Invoice does not belong to this customer.');
      }
      if (invoice['status'] != 'FINALIZED') {
        throw StateError('Only finalized invoices can receive payments.');
      }

      final balanceDue = _number(invoice['balance_due']);
      if (balanceDue <= 0) {
        throw StateError('This invoice has no outstanding balance.');
      }
      final currentPaid = _number(invoice['amount_paid']);
      final grandTotal = _number(invoice['grand_total']);
      if (!currentPaid.isFinite ||
          !grandTotal.isFinite ||
          currentPaid < 0 ||
          currentPaid > grandTotal ||
          _roundCurrency(grandTotal - currentPaid) != balanceDue) {
        throw StateError('Invoice payment balance is inconsistent.');
      }
      if (settlement > balanceDue) {
        throw FormatException(
          'Payment cannot exceed the outstanding balance '
          '(${balanceDue.toStringAsFixed(2)}).',
        );
      }

      final currentMode = invoice['payment_mode']! as String;
      final updatedMode = switch (currentMode) {
        unpaidMode => paymentMode,
        offlineMode when paymentMode == offlineMode => offlineMode,
        onlineMode when paymentMode == onlineMode => onlineMode,
        legacyPartialMode => legacyPartialMode,
        offlineMode || onlineMode => throw FormatException(
            'This invoice must continue using its original payment method.',
          ),
        _ => throw StateError('Invoice has an unsupported payment mode.'),
      };
      final amountPaid = _roundCurrency(currentPaid + settlement);
      final updatedBalanceDue = _roundCurrency(balanceDue - settlement);
      final now = DateTime.now().toUtc().toIso8601String();
      final updated = await transaction.update(
        'invoices',
        {
          'payment_mode': updatedMode,
          'amount_paid': amountPaid,
          'balance_due': updatedBalanceDue,
          'sync_status': 'PENDING',
          'updated_at': now,
        },
        where: 'id = ? AND customer_id = ? AND status = ? AND balance_due = ?',
        whereArgs: [invoiceId, customerId, 'FINALIZED', balanceDue],
      );
      if (updated != 1) {
        throw StateError('Invoice changed before the settlement was applied.');
      }

      final customerRows = await transaction.query(
        'customers',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [customerId],
        limit: 1,
      );
      if (customerRows.isEmpty) throw StateError('Customer was not found.');
      await _reconcileCustomerBalance(transaction, customerId, now);
      final reconciledRows = await transaction.query(
        'customers',
        columns: ['total_unpaid_balance'],
        where: 'id = ?',
        whereArgs: [customerId],
        limit: 1,
      );
      return CustomerSettlementResult(
        paymentMode: updatedMode,
        amountPaid: amountPaid,
        balanceDue: updatedBalanceDue,
        customerUnpaidBalance:
            _number(reconciledRows.single['total_unpaid_balance']),
      );
    });
  }

  Future<void> saveDraft(String id, InvoiceDraftData draft) async {
    final totals = _totals(draft.lines);
    _validateDraftPayment(
      mode: draft.paymentMode,
      amountPaid: draft.amountPaid,
      grandTotal: totals.grandTotal,
    );
    final now = DateTime.now().toUtc().toIso8601String();
    await database.transaction((transaction) async {
      final current = await transaction.query(
        'invoices',
        columns: ['status'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (current.isEmpty) throw StateError('Invoice draft was not found.');
      if (current.single['status'] != 'DRAFT') {
        throw StateError('Only draft invoices can be changed here.');
      }

      await transaction.update(
        'invoices',
        {
          'customer_id': draft.customerId,
          'customer_name': draft.customerName.trim(),
          'customer_phone': draft.customerPhone.trim(),
          'vehicle_number': _nullable(draft.vehicleNumber),
          'shop_snapshot_json': draft.shopSnapshotJson,
          'payment_mode': draft.paymentMode,
          'subtotal_mrp': totals.subtotalMrp,
          'total_discount_saved': totals.discountSaved,
          'total_gst': totals.totalGst,
          'grand_total': totals.grandTotal,
          'amount_paid': draft.amountPaid,
          'balance_due': _maxZero(totals.grandTotal - draft.amountPaid),
          'commitment_due_date': _nullable(draft.commitmentDueDate),
          'sync_status': 'PENDING',
          'updated_at': now,
        },
        where: 'id = ? AND status = ?',
        whereArgs: [id, 'DRAFT'],
      );
      await transaction.delete(
        'invoice_items',
        where: 'invoice_id = ?',
        whereArgs: [id],
      );
      for (final line in draft.lines) {
        _validateLine(line);
        await transaction.insert(
          'invoice_items',
          _lineToRow(id, line),
        );
      }
    });
  }

  Future<String> finalizeDraft(
    String id, {
    required ShopProfile profile,
    bool confirmCreditLimitExceeded = false,
  }) async {
    return database.transaction((transaction) async {
      final rows = await transaction.query(
        'invoices',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Invoice draft was not found.');
      final invoice = rows.single;
      if (invoice['status'] != 'DRAFT') {
        throw StateError('Only draft invoices can be finalized.');
      }
      final lines = await _readLines(transaction, id);
      final totals = _totals(lines);
      final customerName = (invoice['customer_name'] as String).trim();
      final customerPhone = (invoice['customer_phone'] as String).trim();
      if (customerName.isEmpty || customerPhone.isEmpty) {
        throw const FormatException(
          'Customer name and phone are required before finalization.',
        );
      }
      if (lines.isEmpty) {
        throw const FormatException('Add at least one invoice line.');
      }
      final amountPaid = _number(invoice['amount_paid']);
      final paymentMode = invoice['payment_mode']! as String;
      final balanceDue = _validateFinalPayment(
        mode: paymentMode,
        amountPaid: amountPaid,
        grandTotal: totals.grandTotal,
        commitmentDueDate: invoice['commitment_due_date'] as String?,
      );

      final customerId = await _ensureCustomer(
        transaction,
        invoice,
        profile,
        customerName: customerName,
        customerPhone: customerPhone,
      );
      final customer = await _readCustomer(transaction, customerId);
      final currentBalance = _number(customer['total_unpaid_balance']);
      final creditLimit = _number(customer['credit_limit']);
      final projectedBalance = currentBalance + balanceDue;
      if (projectedBalance > creditLimit && !confirmCreditLimitExceeded) {
        throw CreditLimitExceededException(
          currentBalance: currentBalance,
          projectedBalance: projectedBalance,
          creditLimit: creditLimit,
        );
      }

      final now = DateTime.now().toUtc().toIso8601String();
      final invoiceNumber = await _nextInvoiceNumber(
        transaction,
        invoice['invoice_date']! as String,
      );
      await _applyStockEffects(
        transaction,
        lines,
        multiplier: 1,
      );
      await transaction.update(
        'invoices',
        {
          'invoice_number': invoiceNumber,
          'customer_id': customerId,
          'subtotal_mrp': totals.subtotalMrp,
          'total_discount_saved': totals.discountSaved,
          'total_gst': totals.totalGst,
          'grand_total': totals.grandTotal,
          'balance_due': balanceDue,
          'status': 'FINALIZED',
          'sync_status': 'PENDING',
          'updated_at': now,
        },
        where: 'id = ? AND status = ?',
        whereArgs: [id, 'DRAFT'],
      );
      await _adjustCustomerBalance(transaction, customerId, balanceDue, now);
      await _reconcileCustomerBalance(transaction, customerId, now);
      await _recomputeLastSoldDates(
        transaction,
        _itemIds(lines),
        now,
      );
      return invoiceNumber;
    });
  }

  Future<void> editFinalizedInvoice(
    String id,
    InvoiceDraftData updated, {
    required String ownerPin,
    required String reason,
    required ShopProfile profile,
    bool confirmCreditLimitExceeded = false,
  }) async {
    _requireOwner('Only the Owner can edit finalized invoices.');
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) {
      throw const FormatException(
        'A reason is required to edit a finalized invoice.',
      );
    }
    if (!await _pinService.verifyPin(ownerPin, profile.ownerPinHash)) {
      throw const OwnerAuthorizationRequiredException(
        'The Owner PIN was not recognized.',
      );
    }

    final totals = _totals(updated.lines);
    final amountPaid = updated.amountPaid;
    final balanceDue = _validateFinalPayment(
      mode: updated.paymentMode,
      amountPaid: amountPaid,
      grandTotal: totals.grandTotal,
      commitmentDueDate: updated.commitmentDueDate,
    );
    final now = DateTime.now().toUtc().toIso8601String();

    await database.transaction((transaction) async {
      _requireOwner('Only the Owner can edit finalized invoices.');
      final rows = await transaction.query(
        'invoices',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Invoice was not found.');
      final current = rows.single;
      if (current['status'] != 'FINALIZED') {
        throw StateError('Only finalized invoices require this edit flow.');
      }
      final oldLines = await _readLines(transaction, id);
      final oldCustomerId = current['customer_id'] as String?;
      final oldBalanceDue = _number(current['balance_due']);
      final customerName = updated.customerName.trim();
      final customerPhone = updated.customerPhone.trim();
      if (customerName.isEmpty || customerPhone.isEmpty) {
        throw const FormatException(
          'Customer name and phone are required.',
        );
      }
      if (updated.lines.isEmpty) {
        throw const FormatException('An invoice must contain a line.');
      }

      final newCustomerId = await _ensureCustomer(
        transaction,
        {'customer_id': updated.customerId},
        profile,
        customerName: customerName,
        customerPhone: customerPhone,
      );
      final newCustomer = await _readCustomer(transaction, newCustomerId);
      final existingBalance =
          _number(newCustomer['total_unpaid_balance']) -
              (newCustomerId == oldCustomerId ? oldBalanceDue : 0);
      final projectedBalance = existingBalance + balanceDue;
      final creditLimit = _number(newCustomer['credit_limit']);
      if (projectedBalance > creditLimit && !confirmCreditLimitExceeded) {
        throw CreditLimitExceededException(
          currentBalance: existingBalance,
          projectedBalance: projectedBalance,
          creditLimit: creditLimit,
        );
      }

      final affectedItemIds = <String>{
        ..._itemIds(oldLines),
        ..._itemIds(updated.lines),
      };
      if (oldCustomerId != null) {
        await _adjustCustomerBalance(
          transaction,
          oldCustomerId,
          -oldBalanceDue,
          now,
        );
      }
      await _applyStockEffects(
        transaction,
        oldLines,
        multiplier: -1,
      );
      await transaction.delete(
        'invoice_items',
        where: 'invoice_id = ?',
        whereArgs: [id],
      );
      for (final line in updated.lines) {
        _validateLine(line);
        await transaction.insert(
          'invoice_items',
          _lineToRow(id, line),
        );
      }
      await _applyStockEffects(
        transaction,
        updated.lines,
        multiplier: 1,
      );

      final auditJson = _appendAuditEvent(
        current['edit_audit_log_json'] as String?,
        {
          'reason': trimmedReason,
          'ownerPinVerifiedAt': now,
          'editedAt': now,
          'before': _invoiceAuditSnapshot(current, oldLines),
          'after': _invoiceAuditSnapshot(
            {
              ...current,
              'customer_id': newCustomerId,
              'customer_name': customerName,
              'customer_phone': customerPhone,
              'vehicle_number': updated.vehicleNumber,
              'shop_snapshot_json': updated.shopSnapshotJson,
              'payment_mode': updated.paymentMode,
              'subtotal_mrp': totals.subtotalMrp,
              'total_discount_saved': totals.discountSaved,
              'total_gst': totals.totalGst,
              'grand_total': totals.grandTotal,
              'amount_paid': amountPaid,
              'balance_due': balanceDue,
              'commitment_due_date': updated.commitmentDueDate,
            },
            updated.lines,
          ),
        },
      );
      await transaction.update(
        'invoices',
        {
          'customer_id': newCustomerId,
          'customer_name': customerName,
          'customer_phone': customerPhone,
          'vehicle_number': _nullable(updated.vehicleNumber),
          'shop_snapshot_json': updated.shopSnapshotJson,
          'payment_mode': updated.paymentMode,
          'subtotal_mrp': totals.subtotalMrp,
          'total_discount_saved': totals.discountSaved,
          'total_gst': totals.totalGst,
          'grand_total': totals.grandTotal,
          'amount_paid': amountPaid,
          'balance_due': balanceDue,
          'commitment_due_date': _nullable(updated.commitmentDueDate),
          'edit_audit_log_json': auditJson,
          'sync_status': 'PENDING',
          'updated_at': now,
        },
        where: 'id = ? AND status = ?',
        whereArgs: [id, 'FINALIZED'],
      );
      await _adjustCustomerBalance(
        transaction,
        newCustomerId,
        balanceDue,
        now,
      );

      final affectedCustomers = <String>{
        if (oldCustomerId != null) oldCustomerId,
        newCustomerId,
      };
      for (final customerId in affectedCustomers) {
        await _reconcileCustomerBalance(transaction, customerId, now);
      }
      await _recomputeLastSoldDates(
        transaction,
        affectedItemIds,
        now,
      );
    });
  }

  Future<SalesRegisterResult> salesForRange({
    required DateTime start,
    required DateTime endExclusive,
    String? paymentMode,
  }) async {
    final where = <String>[
      'status = ?',
      'invoice_date >= ?',
      'invoice_date < ?',
    ];
    final whereArgs = <Object?>[
      'FINALIZED',
      _date(start),
      _date(endExclusive),
    ];
    if (paymentMode != null) {
      if (![unpaidMode, offlineMode, onlineMode, legacyPartialMode]
          .contains(paymentMode)) {
        throw ArgumentError.value(paymentMode, 'paymentMode');
      }
      where.add('payment_mode = ?');
      whereArgs.add(paymentMode);
    }

    final rows = await database.query(
      'invoices',
      columns: [
        'id',
        'invoice_number',
        'invoice_date',
        'customer_name',
        'payment_mode',
        'subtotal_mrp',
        'grand_total',
        'total_gst',
        'amount_paid',
        'balance_due',
        'total_discount_saved',
      ],
      where: where.join(' AND '),
      whereArgs: whereArgs,
      orderBy: 'invoice_date DESC, invoice_number DESC',
    );
    return SalesRegisterResult(
      entries: rows
          .map(
            (row) => SalesRegisterEntry(
              id: row['id']! as String,
              invoiceNumber: row['invoice_number']! as String,
              invoiceDate: row['invoice_date']! as String,
              customerName: row['customer_name']! as String,
              paymentMode: row['payment_mode']! as String,
              subtotalMrp: _number(row['subtotal_mrp']),
              totalGst: _number(row['total_gst']),
              grandTotal: _number(row['grand_total']),
              amountPaid: _number(row['amount_paid']),
              balanceDue: _number(row['balance_due']),
            ),
          )
          .toList(),
      totalSales: rows.fold<double>(
        0,
        (sum, row) => sum + _number(row['grand_total']),
      ),
      totalGst:
          rows.fold<double>(0, (sum, row) => sum + _number(row['total_gst'])),
      totalDiscountSaved: rows.fold<double>(
        0,
        (sum, row) => sum + _number(row['total_discount_saved']),
      ),
    );
  }

  Future<List<BillingBrand>> brands() async {
    final rows = await database.query('brands', orderBy: 'name COLLATE NOCASE');
    return rows
        .map(
          (row) => BillingBrand(
            id: row['id']! as String,
            name: row['name']! as String,
          ),
        )
        .toList();
  }

  Future<List<BillingTag>> tags({String? brandId}) async {
    final rows = await database.query(
      'sub_category_tags',
      where: brandId == null ? null : 'brand_id = ?',
      whereArgs: brandId == null ? null : [brandId],
      orderBy: 'tag_name COLLATE NOCASE',
    );
    return rows
        .map(
          (row) => BillingTag(
            id: row['id']! as String,
            brandId: row['brand_id']! as String,
            name: row['tag_name']! as String,
          ),
        )
        .toList();
  }

  Future<List<BillingCatalogItem>> searchCatalog({
    String searchTerm = '',
    String? brandId,
    String? tagId,
    int limit = 50,
  }) async {
    if (limit < 1) throw ArgumentError.value(limit, 'limit');
    final where = <String>[];
    final args = <Object?>[];
    final trimmed = searchTerm.trim();
    String? normalized;
    if (trimmed.isNotEmpty) {
      try {
        normalized = normalizePartNumber(trimmed);
      } on FormatException {
        normalized = null;
      }
      where.add(
        '(ii.part_number_normalized LIKE ? OR '
        'ii.part_name_normalized LIKE ? OR '
        'LOWER(COALESCE(b.name, \'\')) LIKE ?)',
      );
      args
        ..add('%${normalized ?? trimmed.toUpperCase()}%')
        ..add('%${trimmed.toLowerCase()}%')
        ..add('%${trimmed.toLowerCase()}%');
    }
    if (brandId != null) {
      where.add('ii.brand_id = ?');
      args.add(brandId);
    }
    if (tagId != null) {
      where.add('ii.tags_json LIKE ?');
      args.add('%$tagId%');
    }

    final orderArgs = <Object?>[];
    final orderBy = trimmed.isEmpty
        ? 'ii.part_number_normalized COLLATE NOCASE'
        : () {
            final prefix = '${normalized ?? trimmed.toUpperCase()}%';
            orderArgs
              ..add(normalized ?? trimmed.toUpperCase())
              ..add(prefix);
            return '''
              CASE
                WHEN ii.part_number_normalized = ? THEN 0
                WHEN ii.part_number_normalized LIKE ? THEN 1
                ELSE 2
              END,
              ii.part_number_normalized COLLATE NOCASE
            ''';
          }();
    final rows = await database.rawQuery(
      '''
      SELECT ii.id, ii.part_number_display, ii.part_name, ii.unit, ii.mrp,
             ii.discount_percent, ii.gst_rate_percent, ii.current_stock,
             ii.hsn_gst_sac_code, ii.tags_json, b.name AS brand_name
      FROM inventory_items ii
      LEFT JOIN brands b ON b.id = ii.brand_id
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY $orderBy
      LIMIT ?
      ''',
      [...args, ...orderArgs, limit],
    );
    final items = rows.map(_catalogItemFromRow).toList();
    if (tagId == null) return items;
    return items.where((item) => item.tags.contains(tagId)).toList();
  }

  Future<List<BillingCatalogItem>> recentItems({int limit = 8}) async {
    if (limit < 1) throw ArgumentError.value(limit, 'limit');
    final rows = await database.rawQuery(
      '''
      SELECT ii.id, ii.part_number_display, ii.part_name, ii.unit, ii.mrp,
             ii.discount_percent, ii.gst_rate_percent, ii.current_stock,
             ii.hsn_gst_sac_code, ii.tags_json, b.name AS brand_name,
             MAX(i.invoice_date) AS last_billed
      FROM invoice_items line
      JOIN invoices i ON i.id = line.invoice_id
      JOIN inventory_items ii ON ii.id = line.item_id
      LEFT JOIN brands b ON b.id = ii.brand_id
      WHERE i.status = 'FINALIZED' AND line.line_status = 'SOLD'
      GROUP BY ii.id
      ORDER BY last_billed DESC
      LIMIT ?
      ''',
      [limit],
    );
    return rows.map(_catalogItemFromRow).toList();
  }

  BillingCatalogItem _catalogItemFromRow(Map<String, Object?> row) =>
      BillingCatalogItem(
        id: row['id']! as String,
        partNumber: row['part_number_display']! as String,
        partName: row['part_name']! as String,
        unit: row['unit']! as String,
        mrp: _number(row['mrp']),
        discountPercent: _number(row['discount_percent']),
        gstRatePercent: _number(row['gst_rate_percent']),
        stock: _number(row['current_stock']),
        hsnCode: row['hsn_gst_sac_code'] as String?,
        brandName: row['brand_name'] as String?,
        tags: _decodeTagNames(row['tags_json'] as String?),
      );

  Future<List<InvoiceLineDraft>> _readLines(
    DatabaseExecutor executor,
    String invoiceId,
  ) async =>
      (await executor.query(
        'invoice_items',
        where: 'invoice_id = ?',
        whereArgs: [invoiceId],
        orderBy: 'rowid',
      ))
          .map(_lineFromRow)
          .toList();

  Map<String, Object?> _lineToRow(String invoiceId, InvoiceLineDraft line) => {
        'id': _uuid.v4(),
        'invoice_id': invoiceId,
        'item_id': line.itemId,
        'part_number_display': line.partNumber,
        'part_name': line.partName,
        'hsn_code': line.hsnCode,
        'unit': line.unit,
        'qty': line.quantity,
        'mrp': line.mrp,
        'discount_percent': line.discountPercent,
        'selling_price': line.sellingPrice,
        'gst_percent': line.gstRatePercent,
        'line_total': line.lineTotal,
        'line_status': _statusName(line.status),
      };

  InvoiceLineDraft _lineFromRow(Map<String, Object?> row) => InvoiceLineDraft(
        itemId: row['item_id'] as String?,
        partNumber: row['part_number_display'] as String? ?? '',
        partName: row['part_name'] as String? ?? '',
        hsnCode: row['hsn_code'] as String?,
        unit: row['unit'] as String? ?? '',
        quantity: _number(row['qty']),
        mrp: _number(row['mrp']),
        discountPercent: _number(row['discount_percent']),
        gstRatePercent: _number(row['gst_percent']),
        status: _parseStatus(row['line_status']! as String),
      );

  Future<String> _ensureCustomer(
    DatabaseExecutor transaction,
    Map<String, Object?> invoice,
    ShopProfile profile, {
    required String customerName,
    required String customerPhone,
  }) async {
    final currentId = invoice['customer_id'] as String?;
    Map<String, Object?>? existing;
    if (currentId != null) {
      final rows = await transaction.query(
        'customers',
        where: 'id = ?',
        whereArgs: [currentId],
        limit: 1,
      );
      if (rows.isNotEmpty) existing = rows.single;
    }
    if (existing == null) {
      final rows = await transaction.query(
        'customers',
        where: 'phone = ?',
        whereArgs: [customerPhone],
        orderBy: 'updated_at DESC',
        limit: 1,
      );
      if (rows.isNotEmpty) existing = rows.single;
    }

    final now = DateTime.now().toUtc().toIso8601String();
    if (existing != null) {
      final id = existing['id']! as String;
      await transaction.update(
        'customers',
        {
          'name': customerName,
          'phone': customerPhone,
          'sync_status': 'PENDING',
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      return id;
    }

    final id = _uuid.v4();
    await transaction.insert('customers', {
      'id': id,
      'name': customerName,
      'phone': customerPhone,
      'credit_limit': profile.defaultCreditLimit,
      'total_unpaid_balance': 0,
      'sync_status': 'PENDING',
      'updated_at': now,
    });
    return id;
  }

  Future<Map<String, Object?>> _readCustomer(
    DatabaseExecutor transaction,
    String id,
  ) async {
    final rows = await transaction.query(
      'customers',
      columns: ['id', 'credit_limit', 'total_unpaid_balance'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Customer was not found.');
    return rows.single;
  }

  Future<String> _nextInvoiceNumber(
    DatabaseExecutor transaction,
    String invoiceDate,
  ) async {
    final year = DateTime.parse(invoiceDate).year;
    final prefix = 'KF-$year-';
    final rows = await transaction.query(
      'invoices',
      columns: ['invoice_number'],
      where: 'invoice_number LIKE ?',
      whereArgs: ['$prefix%'],
    );
    var sequence = 0;
    for (final row in rows) {
      final number = row['invoice_number']! as String;
      final suffix = number.substring(prefix.length);
      final value = int.tryParse(suffix);
      if (value != null && value > sequence) sequence = value;
    }
    while (true) {
      sequence++;
      final candidate = '$prefix${sequence.toString().padLeft(6, '0')}';
      final collision = await transaction.query(
        'invoices',
        columns: ['id'],
        where: 'invoice_number = ?',
        whereArgs: [candidate],
        limit: 1,
      );
      if (collision.isEmpty) return candidate;
    }
  }

  Future<void> _applyStockEffects(
    DatabaseExecutor transaction,
    List<InvoiceLineDraft> lines, {
    required int multiplier,
  }) async {
    final deltas = <String, double>{};
    for (final line in lines) {
      final itemId = line.itemId;
      if (itemId == null) continue;
      final sign = line.status == InvoiceLineStatus.sold ? -1 : 1;
      deltas.update(
        itemId,
        (value) => value + sign * line.quantity * multiplier,
        ifAbsent: () => sign * line.quantity * multiplier,
      );
    }
    final now = DateTime.now().toUtc().toIso8601String();
    for (final entry in deltas.entries) {
      if (entry.value == 0) continue;
      final updated = await transaction.rawUpdate(
        '''
        UPDATE inventory_items
        SET current_stock = current_stock + ?,
            sync_status = 'PENDING',
            updated_at = ?
        WHERE id = ? AND current_stock + ? >= 0
        ''',
        [entry.value, now, entry.key, entry.value],
      );
      if (updated != 1) {
        throw StateError(
          'Stock reconciliation failed for inventory item ${entry.key}.',
        );
      }
    }
  }

  Future<void> _recomputeLastSoldDates(
    DatabaseExecutor transaction,
    Set<String> itemIds,
    String updatedAt,
  ) async {
    for (final itemId in itemIds) {
      final rows = await transaction.rawQuery(
        '''
        SELECT MAX(i.invoice_date) AS last_sold
        FROM invoice_items line
        JOIN invoices i ON i.id = line.invoice_id
        WHERE line.item_id = ? AND line.line_status = 'SOLD'
          AND i.status = 'FINALIZED'
        ''',
        [itemId],
      );
      await transaction.update(
        'inventory_items',
        {
          'last_sold_date': rows.single['last_sold'],
          'updated_at': updatedAt,
        },
        where: 'id = ?',
        whereArgs: [itemId],
      );
    }
  }

  Future<void> _reconcileCustomerBalance(
    DatabaseExecutor transaction,
    String customerId,
    String updatedAt,
  ) async {
    await transaction.rawUpdate(
      '''
      UPDATE customers
      SET total_unpaid_balance = COALESCE((
            SELECT SUM(balance_due)
            FROM invoices
            WHERE customer_id = ? AND status = 'FINALIZED'
          ), 0),
          sync_status = 'PENDING',
          updated_at = ?
      WHERE id = ?
      ''',
      [customerId, updatedAt, customerId],
    );
  }

  Future<void> _adjustCustomerBalance(
    DatabaseExecutor transaction,
    String customerId,
    double delta,
    String updatedAt,
  ) async {
    final updated = await transaction.rawUpdate(
      '''
      UPDATE customers
      SET total_unpaid_balance = total_unpaid_balance + ?,
          sync_status = 'PENDING',
          updated_at = ?
      WHERE id = ?
      ''',
      [delta, updatedAt, customerId],
    );
    if (updated != 1) throw StateError('Customer was not found.');
  }

  _InvoiceTotals _totals(List<InvoiceLineDraft> lines) {
    var subtotalMrp = 0.0;
    var discountSaved = 0.0;
    var totalGst = 0.0;
    var grandTotal = 0.0;
    for (final line in lines) {
      _validateLine(line);
      subtotalMrp += line.subtotalMrp;
      discountSaved += line.discountSaved;
      totalGst += line.gstAmount;
      grandTotal += line.lineTotal;
    }
    return _InvoiceTotals(
      subtotalMrp: _roundCurrency(subtotalMrp),
      discountSaved: _roundCurrency(discountSaved),
      totalGst: _roundCurrency(totalGst),
      grandTotal: _roundCurrency(grandTotal),
    );
  }

  void _validateLine(InvoiceLineDraft line) {
    if (!line.quantity.isFinite || line.quantity <= 0) {
      throw const FormatException('Line quantity must be greater than zero.');
    }
    if (!line.mrp.isFinite ||
        line.mrp < 0 ||
        !line.discountPercent.isFinite ||
        line.discountPercent < 0 ||
        line.discountPercent > 100 ||
        !line.gstRatePercent.isFinite ||
        line.gstRatePercent < 0) {
      throw const FormatException('Invoice line contains invalid pricing.');
    }
    if (line.partNumber.trim().isEmpty || line.partName.trim().isEmpty) {
      throw const FormatException(
        'Invoice lines require a part number and part name.',
      );
    }
  }

  double _validateFinalPayment({
    required String mode,
    required double amountPaid,
    required double grandTotal,
    required String? commitmentDueDate,
  }) {
    if (!grandTotal.isFinite || grandTotal < 0) {
      throw const FormatException('Invoice total cannot be negative.');
    }
    if (!amountPaid.isFinite || amountPaid < 0 || amountPaid > grandTotal) {
      throw const FormatException(
        'Amount paid must be between zero and the invoice total.',
      );
    }
    if (![unpaidMode, offlineMode, onlineMode, legacyPartialMode]
        .contains(mode)) {
      throw FormatException('Unsupported payment mode: $mode');
    }
    if (mode == unpaidMode && amountPaid != 0) {
      throw const FormatException(
        'An unpaid invoice cannot have an amount paid.',
      );
    }
    if ((mode == offlineMode || mode == onlineMode) && amountPaid <= 0) {
      throw const FormatException(
        'Select Unpaid or enter an amount for the selected payment method.',
      );
    }
    if (mode == legacyPartialMode &&
        (amountPaid <= 0 || amountPaid >= grandTotal)) {
      throw const FormatException(
        'Legacy partial mode requires an outstanding balance.',
      );
    }
    final due = _roundCurrency(grandTotal - amountPaid);
    if (due > 0 &&
        (commitmentDueDate == null || commitmentDueDate.trim().isEmpty)) {
      throw const FormatException(
        'A commitment due date is required when a balance is due.',
      );
    }
    return due;
  }

  void _validateDraftPayment({
    required String mode,
    required double amountPaid,
    required double grandTotal,
  }) {
    if (!amountPaid.isFinite || amountPaid < 0) {
      throw const FormatException('Amount paid must be non-negative.');
    }
    if (![unpaidMode, offlineMode, onlineMode, legacyPartialMode]
        .contains(mode)) {
      throw FormatException('Unsupported payment mode: $mode');
    }
    if (mode == unpaidMode && amountPaid != 0) {
      throw const FormatException(
        'An unpaid invoice cannot have an amount paid.',
      );
    }
    if (mode != unpaidMode && amountPaid > _maxZero(grandTotal)) {
      throw const FormatException(
        'Amount paid cannot exceed the current draft total.',
      );
    }
  }

  String _appendAuditEvent(
    String? previousJson,
    Map<String, Object?> event,
  ) {
    var preservedJson = previousJson;
    var events = <Object?>[];
    final decoded = _decodeJson(previousJson);
    if (decoded is Map) {
      final envelope = decoded[_auditKey];
      if (envelope is Map &&
          envelope['formatVersion'] == _auditVersion &&
          envelope.containsKey('previousAuditJson') &&
          (envelope['previousAuditJson'] == null ||
              envelope['previousAuditJson'] is String) &&
          envelope['events'] is List) {
        preservedJson = envelope['previousAuditJson'] as String?;
        events = List<Object?>.from(envelope['events'] as List);
      }
    }
    return jsonEncode({
      _auditKey: {
        'formatVersion': _auditVersion,
        'previousAuditJson': preservedJson,
        'events': [...events, event],
      },
    });
  }

  String? _latestAuditReason(String? auditJson) {
    final decoded = _decodeJson(auditJson);
    if (decoded is! Map) return null;
    final envelope = decoded[_auditKey];
    if (envelope is! Map ||
        envelope['formatVersion'] != _auditVersion ||
        envelope['events'] is! List ||
        (envelope['events'] as List).isEmpty) {
      return null;
    }
    final latest = (envelope['events'] as List).last;
    if (latest is! Map) return null;
    final reason = latest['reason'];
    return reason is String && reason.trim().isNotEmpty ? reason : null;
  }

  Object? _decodeJson(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    try {
      return jsonDecode(value);
    } on FormatException {
      return null;
    }
  }

  Map<String, Object?> _invoiceAuditSnapshot(
    Map<String, Object?> invoice,
    List<InvoiceLineDraft> lines,
  ) =>
      {
        'invoiceNumber': invoice['invoice_number'],
        'invoiceDate': invoice['invoice_date'],
        'customerId': invoice['customer_id'],
        'customerName': invoice['customer_name'],
        'customerPhone': invoice['customer_phone'],
        'vehicleNumber': invoice['vehicle_number'],
        'paymentMode': invoice['payment_mode'],
        'grandTotal': invoice['grand_total'],
        'amountPaid': invoice['amount_paid'],
        'balanceDue': invoice['balance_due'],
        'lines': [
          for (final line in lines)
            {
              'itemId': line.itemId,
              'partNumber': line.partNumber,
              'partName': line.partName,
              'quantity': line.quantity,
              'sellingPrice': line.sellingPrice,
              'discountPercent': line.discountPercent,
              'gstRatePercent': line.gstRatePercent,
              'status': _statusName(line.status),
            },
        ],
      };

  Set<String> _itemIds(List<InvoiceLineDraft> lines) => {
        for (final line in lines)
          if (line.itemId != null) line.itemId!,
      };

  InvoiceLineStatus _parseStatus(String status) => switch (status) {
        'SOLD' => InvoiceLineStatus.sold,
        'RETURNED' => InvoiceLineStatus.returned,
        'EXCHANGED' => InvoiceLineStatus.exchanged,
        _ => throw FormatException('Unsupported invoice line status: $status'),
      };

  String _statusName(InvoiceLineStatus status) => switch (status) {
        InvoiceLineStatus.sold => 'SOLD',
        InvoiceLineStatus.returned => 'RETURNED',
        InvoiceLineStatus.exchanged => 'EXCHANGED',
      };

  List<String> _decodeTagNames(String? tagsJson) {
    final decoded = _decodeJson(tagsJson);
    if (decoded is List) {
      return decoded
          .map((value) {
            if (value is String) return value;
            if (value is Map) {
              final name = value['name'] ?? value['tag_name'] ?? value['id'];
              return name?.toString() ?? '';
            }
            return '';
          })
          .where((value) => value.isNotEmpty)
          .toList();
    }
    return const [];
  }

  void _requireOwner(String message) {
    if (!_ownerAccess) throw OwnerAuthorizationRequiredException(message);
  }

  static double _number(Object? value) =>
      value == null ? 0 : (value as num).toDouble();

  static String? _nullable(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static String _today() => _date(DateTime.now());

  static String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  static double _roundCurrency(double value) =>
      double.parse(value.toStringAsFixed(2));

  static double _maxZero(double value) => value < 0 ? 0 : value;
}

double _roundCurrency(double value) => double.parse(value.toStringAsFixed(2));

class _InvoiceTotals {
  const _InvoiceTotals({
    required this.subtotalMrp,
    required this.discountSaved,
    required this.totalGst,
    required this.grandTotal,
  });

  final double subtotalMrp;
  final double discountSaved;
  final double totalGst;
  final double grandTotal;
}
