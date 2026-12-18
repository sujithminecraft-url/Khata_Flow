import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../data/invoice_repository.dart';

typedef ExportDirectoryProvider = Future<Directory> Function();

class ExportService {
  ExportService({
    ExportDirectoryProvider? directoryProvider,
    int Function()? timestampProvider,
  })  : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory,
        _timestampProvider = timestampProvider ??
            (() => DateTime.now().toUtc().microsecondsSinceEpoch);

  final ExportDirectoryProvider _directoryProvider;
  final int Function() _timestampProvider;

  String buildSalesRegisterCsv(SalesRegisterResult result) {
    final rows = <List<String>>[
      const [
        'invoice_number',
        'invoice_date',
        'customer',
        'payment_mode',
        'subtotal_mrp',
        'gst_total',
        'amount_paid',
        'balance_due',
      ].map(_textCell).toList(),
      for (final entry in result.entries)
        [
          _textCell(entry.invoiceNumber),
          _textCell(entry.invoiceDate),
          _textCell(entry.customerName),
          _textCell(entry.paymentMode),
          _numberCell(entry.subtotalMrp),
          _numberCell(entry.totalGst),
          _numberCell(entry.amountPaid),
          _numberCell(entry.balanceDue),
        ],
    ];
    return _encodeRows(rows);
  }

  String buildCustomerStatementCsv(CustomerStatement statement) {
    final rows = <List<String>>[
      const [
        'record_type',
        'customer_name',
        'customer_phone',
        'current_unpaid_total',
        'invoice_number',
        'invoice_date',
        'payment_mode',
        'grand_total',
        'amount_paid',
        'balance_due',
        'running_balance',
        'line_status',
        'part_number',
        'part_name',
        'quantity',
        'line_total',
      ].map(_textCell).toList(),
      [
        _textCell('CUSTOMER_SUMMARY'),
        _textCell(statement.customerName),
        _textCell(statement.customerPhone),
        _numberCell(statement.totalUnpaidBalance),
        ...List.filled(12, ''),
      ],
    ];

    for (final invoice in statement.entries) {
      if (invoice.lines.isEmpty) {
        rows.add([
          _textCell('INVOICE'),
          _textCell(statement.customerName),
          _textCell(statement.customerPhone),
          _numberCell(statement.totalUnpaidBalance),
          _textCell(invoice.invoiceNumber),
          _textCell(invoice.invoiceDate),
          _textCell(invoice.paymentMode),
          _numberCell(invoice.grandTotal),
          _numberCell(invoice.amountPaid),
          _numberCell(invoice.balanceDue),
          _numberCell(invoice.runningBalance),
          '',
          '',
          '',
          '',
          '',
        ]);
        continue;
      }

      for (final line in invoice.lines) {
        rows.add([
          _textCell('INVOICE_LINE'),
          _textCell(statement.customerName),
          _textCell(statement.customerPhone),
          _numberCell(statement.totalUnpaidBalance),
          _textCell(invoice.invoiceNumber),
          _textCell(invoice.invoiceDate),
          _textCell(invoice.paymentMode),
          _numberCell(invoice.grandTotal),
          _numberCell(invoice.amountPaid),
          _numberCell(invoice.balanceDue),
          _numberCell(invoice.runningBalance),
          _textCell(_lineStatusName(line.status)),
          _textCell(line.partNumber),
          _textCell(line.partName),
          _numberCell(line.quantity),
          _numberCell(line.lineTotal),
        ]);
      }
    }
    return _encodeRows(rows);
  }

  Future<File> saveSalesRegisterCsv({
    required SalesRegisterResult result,
    required String periodLabel,
    String? paymentMode,
  }) =>
      _saveCsv(
        'sales_register_${_safeFilenamePart(periodLabel)}_'
        '${_safeFilenamePart(paymentMode ?? 'all')}_'
        '${_timestampProvider()}.csv',
        buildSalesRegisterCsv(result),
      );

  Future<File> saveCustomerStatementCsv(CustomerStatement statement) =>
      _saveCsv(
        'customer_statement_${_safeFilenamePart(statement.customerName)}_'
        '${_timestampProvider()}.csv',
        buildCustomerStatementCsv(statement),
      );

  Future<File> _saveCsv(String filename, String contents) async {
    final documentsDirectory = await _directoryProvider();
    final exportDirectory = Directory(
      path.join(documentsDirectory.path, 'KhataFlow', 'exports'),
    );
    await exportDirectory.create(recursive: true);
    final safeFilename = _safeFilenamePart(filename);
    final file = File(path.join(exportDirectory.path, safeFilename));
    await file.writeAsBytes(
      [0xEF, 0xBB, 0xBF, ...utf8.encode(contents)],
      flush: true,
    );
    return file;
  }

  String _encodeRows(List<List<String>> rows) =>
      '${rows.map((row) => row.join(',')).join('\r\n')}\r\n';

  String _textCell(String value) {
    final formulaSafe =
        RegExp(r'^[\t\r\n ]*[=+\-@]').hasMatch(value) ? "'$value" : value;
    return '"${formulaSafe.replaceAll('"', '""')}"';
  }

  String _numberCell(num value) => '"${value.toStringAsFixed(2)}"';

  String _safeFilenamePart(String value) {
    var safe = value
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'[ .]+$'), '');
    if (safe.isEmpty) safe = 'export';
    final deviceName = safe.split('.').first;
    if (RegExp(
      r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$',
      caseSensitive: false,
    ).hasMatch(deviceName)) {
      safe = '_$safe';
    }
    return safe;
  }

  String _lineStatusName(InvoiceLineStatus status) => switch (status) {
        InvoiceLineStatus.sold => 'SOLD',
        InvoiceLineStatus.returned => 'RETURNED',
        InvoiceLineStatus.exchanged => 'EXCHANGED',
      };
}
