import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khata_flow/data/invoice_repository.dart';
import 'package:khata_flow/services/export_service.dart';
import 'package:path/path.dart' as path;

void main() {
  test('CSV uses RFC 4180 quoting and allowlisted sales columns', () {
    final service = ExportService();
    final csv = service.buildSalesRegisterCsv(
      const SalesRegisterResult(
        entries: [
          SalesRegisterEntry(
            id: 'invoice-1',
            invoiceNumber: 'KF-2026-000001',
            invoiceDate: '2026-12-18',
            customerName: 'Parts, "North"',
            paymentMode: InvoiceRepository.offlineMode,
            subtotalMrp: 120,
            totalGst: 19.44,
            grandTotal: 127.44,
            amountPaid: 50,
            balanceDue: 77.44,
          ),
        ],
        totalSales: 127.44,
        totalGst: 19.44,
        totalDiscountSaved: 0,
      ),
    );

    expect(csv, contains('"invoice_number","invoice_date","customer"'));
    expect(csv, contains('"Parts, ""North"""'));
    expect(csv, contains('"120.00","19.44","50.00","77.44"'));
    expect(csv, contains('\r\n'));
    _expectNoSensitiveFields(csv);
  });

  test('statement CSV exports summary, running balance, and return markers',
      () {
    final service = ExportService();
    final csv = service.buildCustomerStatementCsv(
      const CustomerStatement(
        customerId: 'customer-1',
        customerName: '=Untrusted Customer',
        customerPhone: '5550100',
        creditLimit: 1000,
        totalUnpaidBalance: 77.44,
        entries: [
          CustomerStatementEntry(
            invoiceId: 'invoice-1',
            invoiceNumber: 'KF-2026-000001',
            invoiceDate: '2026-12-18',
            paymentMode: InvoiceRepository.offlineMode,
            grandTotal: 127.44,
            amountPaid: 50,
            balanceDue: 77.44,
            runningBalance: 77.44,
            lines: [
              CustomerStatementLine(
                partNumber: 'PART-1',
                partName: 'Returned item',
                quantity: 1,
                lineTotal: -127.44,
                status: InvoiceLineStatus.returned,
              ),
              CustomerStatementLine(
                partNumber: 'PART-2',
                partName: 'Replacement item',
                quantity: 1,
                lineTotal: -127.44,
                status: InvoiceLineStatus.exchanged,
              ),
            ],
          ),
        ],
      ),
    );

    expect(csv, contains('"CUSTOMER_SUMMARY"'));
    expect(csv, contains("\"'=Untrusted Customer\""));
    expect(csv, contains('"RETURNED"'));
    expect(csv, contains('"EXCHANGED"'));
    expect(csv, contains('"77.44"'));
    _expectNoSensitiveFields(csv);
  });

  test('saves CSV under KhataFlow/exports and returns the local path',
      () async {
    final tempDirectory =
        await Directory.systemTemp.createTemp('khata-flow-export-');
    try {
      final service = ExportService(
        directoryProvider: () async => tempDirectory,
        timestampProvider: () => 42,
      );
      final file = await service.saveSalesRegisterCsv(
        result: const SalesRegisterResult(
          entries: [],
          totalSales: 0,
          totalGst: 0,
          totalDiscountSaved: 0,
        ),
        periodLabel: '../CON:2026. ',
        paymentMode: 'PAID/ONLINE',
      );

      expect(await file.exists(), isTrue);
      expect(
        file.path,
        contains(path.join('KhataFlow', 'exports')),
      );
      expect(
        path.basename(file.path),
        'sales_register_.._CON_2026_PAID_ONLINE_42.csv',
      );
      final bytes = await file.readAsBytes();
      expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
      expect(path.dirname(file.path), isNot(tempDirectory.path));
    } finally {
      await tempDirectory.delete(recursive: true);
    }
  });
}

void _expectNoSensitiveFields(String csv) {
  final normalized = csv.toLowerCase();
  expect(normalized, isNot(contains('purchase_price')));
  expect(normalized, isNot(contains('margin')));
  expect(normalized, isNot(contains('edit_audit_log_json')));
}
