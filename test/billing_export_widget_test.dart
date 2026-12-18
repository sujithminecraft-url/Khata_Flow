import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khata_flow/data/customer_repository.dart';
import 'package:khata_flow/data/invoice_repository.dart';
import 'package:khata_flow/data/shop_profile_repository.dart';
import 'package:khata_flow/screens/billing/sales_register_screen.dart';
import 'package:khata_flow/screens/ledger/customer_statement_screen.dart';
import 'package:khata_flow/security/pin_service.dart';
import 'package:khata_flow/services/export_service.dart';
import 'package:khata_flow/state/session_controller.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  testWidgets('sales export is disabled while loading and when empty',
      (tester) async {
    final result = Completer<SalesRegisterResult>();
    final repository = _TestInvoiceRepository(
      salesLoader: () => result.future,
      statementLoader: (_) async => null,
    );
    final auth = _sessionFor(UserRole.owner);
    addTearDown(auth.session.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SalesRegisterScreen(
          invoices: repository,
          customers: CustomerRepository(_StubDatabase()),
          exportService: ExportService(),
          profile: auth.profile,
          session: auth.session,
        ),
      ),
    );
    expect(_exportButton(tester).onPressed, isNull);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    result.complete(_salesResult(const []));
    await _pumpUntilGone(tester, find.byType(LinearProgressIndicator));
    expect(_exportButton(tester).onPressed, isNull);
  });

  testWidgets(
      'sales export enables for rows, ignores duplicate taps, and '
      'shows selectable saved path', (tester) async {
    final exportCompleter = Completer<File>();
    var exportCalls = 0;
    final exportService = _FakeExportService(
      salesExport: () {
        exportCalls++;
        return exportCompleter.future;
      },
    );
    final auth = _sessionFor(UserRole.owner);
    addTearDown(auth.session.dispose);
    final repository = _TestInvoiceRepository(
      salesLoader: () async => _salesResult([_salesEntry()]),
      statementLoader: (_) async => null,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SalesRegisterScreen(
          invoices: repository,
          customers: CustomerRepository(_StubDatabase()),
          exportService: exportService,
          profile: auth.profile,
          session: auth.session,
        ),
      ),
    );
    const invoiceTitle = 'KF-2026-000001 · Test Customer';
    await _pumpUntilVisible(tester, find.text(invoiceTitle));
    expect(find.text(invoiceTitle), findsOneWidget);
    expect(_exportButton(tester).onPressed, isNotNull);

    await tester.tap(find.byTooltip('Export CSV'));
    await tester.pump();
    expect(_exportButton(tester).onPressed, isNull);
    expect(exportCalls, 1);

    await tester.tap(find.byTooltip('Export CSV'));
    await tester.pump();
    expect(exportCalls, 1);

    exportCompleter.complete(File(r'C:\KhataFlow\exports\sales.csv'));
    await _pumpUntilVisible(tester, find.text('Export saved'));
    final savedPath = tester.widget<SelectableText>(
      find.byType(SelectableText),
    );
    expect(savedPath.data, contains('KhataFlow'));
    expect(savedPath.data, contains('exports'));
    await tester.tap(find.text('Close'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  });

  testWidgets('sales export shows a clear error when saving fails',
      (tester) async {
    final auth = _sessionFor(UserRole.owner);
    addTearDown(auth.session.dispose);
    final repository = _TestInvoiceRepository(
      salesLoader: () async => _salesResult([_salesEntry()]),
      statementLoader: (_) async => null,
    );
    final exportService = ExportService(
      directoryProvider: () async => throw FileSystemException('disk full'),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SalesRegisterScreen(
          invoices: repository,
          customers: CustomerRepository(_StubDatabase()),
          exportService: exportService,
          profile: auth.profile,
          session: auth.session,
        ),
      ),
    );
    const invoiceTitle = 'KF-2026-000001 · Test Customer';
    await _pumpUntilVisible(tester, find.text(invoiceTitle));
    expect(find.text(invoiceTitle), findsOneWidget);
    await tester.tap(_exportButtonFinder(tester));
    await _pumpUntilVisible(tester, find.text('Export failed'));

    expect(find.text('Export failed'), findsOneWidget);
    expect(find.textContaining('disk full'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  });

  testWidgets('customer statement export is disabled while loading and empty',
      (tester) async {
    final statement = Completer<CustomerStatement?>();
    final repository = _TestInvoiceRepository(
      salesLoader: () async => _salesResult(const []),
      statementLoader: (_) => statement.future,
    );
    final auth = _sessionFor(UserRole.owner);
    addTearDown(auth.session.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerStatementScreen(
          customer: _customer(),
          invoices: repository,
          exportService: ExportService(),
          profile: auth.profile,
          session: auth.session,
        ),
      ),
    );
    expect(_exportButton(tester).onPressed, isNull);

    statement.complete(_statement(const []));
    await _pumpUntilVisible(tester, find.text('No finalized invoices.'));
    expect(_exportButton(tester).onPressed, isNull);
  });

  testWidgets(
      'staff can export a statement without cost data or settlement '
      'controls', (tester) async {
    final auth = _sessionFor(UserRole.staff);
    addTearDown(auth.session.dispose);
    final repository = _TestInvoiceRepository(
      salesLoader: () async => _salesResult(const []),
      statementLoader: (_) async => _statement([_statementEntry()]),
    );
    final exportService = _FakeExportService();

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerStatementScreen(
          customer: _customer(),
          invoices: repository,
          exportService: exportService,
          profile: auth.profile,
          session: auth.session,
        ),
      ),
    );
    await _pumpUntilVisible(tester, find.text('KF-2026-000001'));
    await _pumpUntil(
      tester,
      () => _exportButton(tester).onPressed != null,
    );

    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Loading statement…'), findsNothing);
    expect(find.text('No finalized invoices.'), findsNothing);
    expect(
      find.textContaining('Could not load customer statement'),
      findsNothing,
    );
    expect(find.text('Record payment'), findsNothing);
    final visibleText = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data ?? '')
        .join(' ')
        .toLowerCase();
    expect(visibleText, isNot(contains('purchase')));
    expect(visibleText, isNot(contains('margin')));
    expect(visibleText, isNot(contains('profit')));

    expect(_exportButton(tester).onPressed, isNotNull);
    final exportButtonFinder = _exportButtonFinder(tester);
    await _pumpUntilGone(tester, find.byType(AlertDialog));
    expect(find.byType(AlertDialog), findsNothing);
    final buttonCenter = tester.getCenter(exportButtonFinder);
    expect(buttonCenter, const Offset(776, 28));
    final iconFinder = find.descendant(
      of: exportButtonFinder,
      matching: find.byIcon(Icons.download_outlined),
    );
    expect(iconFinder, findsOneWidget);
    final iconRenderObject = tester.element(iconFinder).findRenderObject();
    final hitTestResult = HitTestResult();
    tester.binding.hitTest(hitTestResult, buttonCenter);
    expect(
      hitTestResult.path.any(
        (entry) => identical(entry.target, iconRenderObject),
      ),
      isTrue,
      reason: 'The export icon should receive pointer hits at its center.',
    );
    await tester.tap(exportButtonFinder);
    await tester.pump();
    expect(exportService.statementExportCalls, 1);
    expect(_exportButton(tester).onPressed, isNull);
    expect(exportService.lastCsv, isNotNull);
    await _pumpUntilVisible(tester, find.text('Export saved'));
    final pathText = tester.widget<SelectableText>(
      find.byType(SelectableText),
    );
    expect(pathText.data, contains('Saved locally to:'));
    final normalizedCsv = exportService.lastCsv!.toLowerCase();
    expect(normalizedCsv, isNot(contains('purchase_price')));
    expect(normalizedCsv, isNot(contains('margin')));
    expect(normalizedCsv, isNot(contains('edit_audit_log_json')));
    await tester.tap(find.text('Close'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  });

  testWidgets('owner sees settlement controls and can open PIN authorization',
      (tester) async {
    final auth = _sessionFor(UserRole.owner);
    addTearDown(auth.session.dispose);
    final repository = _TestInvoiceRepository(
      salesLoader: () async => _salesResult(const []),
      statementLoader: (_) async => _statement([_statementEntry()]),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerStatementScreen(
          customer: _customer(),
          invoices: repository,
          exportService: ExportService(),
          profile: auth.profile,
          session: auth.session,
        ),
      ),
    );
    await _pumpUntilVisible(tester, find.text('KF-2026-000001'));

    expect(find.text('Record payment'), findsOneWidget);
    await tester.tap(find.text('Record payment'));
    await _pumpUntilVisible(tester, find.text('Owner PIN'));
    expect(find.text('Owner PIN'), findsOneWidget);
    expect(find.text('Authorize & record'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  });

  testWidgets('customer statement export shows an error when saving fails',
      (tester) async {
    final auth = _sessionFor(UserRole.staff);
    addTearDown(auth.session.dispose);
    final repository = _TestInvoiceRepository(
      salesLoader: () async => _salesResult(const []),
      statementLoader: (_) async => _statement([_statementEntry()]),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerStatementScreen(
          customer: _customer(),
          invoices: repository,
          exportService: ExportService(
            directoryProvider: () async =>
                throw FileSystemException('disk unavailable'),
          ),
          profile: auth.profile,
          session: auth.session,
        ),
      ),
    );
    await _pumpUntilVisible(tester, find.text('KF-2026-000001'));
    await tester.tap(find.byTooltip('Export CSV'));
    await _pumpUntilVisible(tester, find.text('Export failed'));

    expect(find.text('Export failed'), findsOneWidget);
    expect(find.textContaining('disk unavailable'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  });
}

Finder _exportButtonFinder(WidgetTester tester) {
  final tooltip = find.byTooltip('Export CSV');
  expect(tooltip, findsOneWidget, reason: 'Export tooltip should be present.');
  final button = find.ancestor(
    of: tooltip,
    matching: find.byType(IconButton),
  );
  expect(button, findsOneWidget, reason: 'Export control should be present.');
  return button;
}

IconButton _exportButton(WidgetTester tester) =>
    tester.widget<IconButton>(_exportButtonFinder(tester));

_AuthFixture _sessionFor(UserRole role) {
  final profile = ShopProfile(
    shopName: 'Test Shop',
    ownerNames: 'Test Owner',
    phonePrimary: '5550100',
    gmail: 'test@example.com',
    ownerPinHash: 'test-owner-hash',
    staffPinHash: 'test-staff-hash',
  );
  final session = _TestSessionController(role == UserRole.owner);
  return _AuthFixture(profile: profile, session: session);
}

Future<void> _pumpUntilVisible(WidgetTester tester, Finder finder) async {
  for (var frame = 0; frame < 30; frame++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  fail('Timed out waiting for $finder');
}

Future<void> _pumpUntilGone(WidgetTester tester, Finder finder) async {
  for (var frame = 0; frame < 30; frame++) {
    if (finder.evaluate().isEmpty) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  fail('Timed out waiting for $finder to disappear');
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var frame = 0; frame < 30; frame++) {
    if (condition()) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  fail('Timed out waiting for widget state condition.');
}

CustomerAccount _customer() => const CustomerAccount(
      id: 'customer-1',
      name: 'Test Customer',
      phone: '5550100',
      creditLimit: 500,
      totalUnpaidBalance: 20,
    );

CustomerStatement _statement(List<CustomerStatementEntry> entries) =>
    CustomerStatement(
      customerId: 'customer-1',
      customerName: 'Test Customer',
      customerPhone: '5550100',
      creditLimit: 500,
      totalUnpaidBalance: entries.isEmpty ? 0 : 20,
      entries: entries,
    );

CustomerStatementEntry _statementEntry() => const CustomerStatementEntry(
      invoiceId: 'invoice-1',
      invoiceNumber: 'KF-2026-000001',
      invoiceDate: '2026-12-01',
      paymentMode: InvoiceRepository.unpaidMode,
      grandTotal: 20,
      amountPaid: 0,
      balanceDue: 20,
      runningBalance: 20,
      lines: [
        CustomerStatementLine(
          partNumber: 'PART-1',
          partName: 'Brake Pad',
          quantity: 1,
          lineTotal: 20,
          status: InvoiceLineStatus.sold,
        ),
      ],
    );

SalesRegisterResult _salesResult(List<SalesRegisterEntry> entries) =>
    SalesRegisterResult(
      entries: entries,
      totalSales: entries.fold(0, (sum, entry) => sum + entry.grandTotal),
      totalGst: entries.fold(0, (sum, entry) => sum + entry.totalGst),
      totalDiscountSaved: 0,
    );

SalesRegisterEntry _salesEntry() => const SalesRegisterEntry(
      id: 'invoice-1',
      invoiceNumber: 'KF-2026-000001',
      invoiceDate: '2026-12-01',
      customerName: 'Test Customer',
      paymentMode: InvoiceRepository.unpaidMode,
      subtotalMrp: 20,
      totalGst: 0,
      grandTotal: 20,
      amountPaid: 0,
      balanceDue: 20,
    );

class _AuthFixture {
  const _AuthFixture({required this.profile, required this.session});

  final ShopProfile profile;
  final SessionController session;
}

class _TestSessionController extends SessionController {
  _TestSessionController(this._isOwner) : super(PinService());

  final bool _isOwner;

  @override
  bool get canViewSensitiveFinancials => _isOwner;
}

class _TestInvoiceRepository extends InvoiceRepository {
  _TestInvoiceRepository({
    required Future<SalesRegisterResult> Function() salesLoader,
    required Future<CustomerStatement?> Function(String) statementLoader,
  })  : _salesLoader = salesLoader,
        _statementLoader = statementLoader,
        super(
          _StubDatabase(),
          isOwner: () => false,
          pinService: PinService(),
        );

  final Future<SalesRegisterResult> Function() _salesLoader;
  final Future<CustomerStatement?> Function(String) _statementLoader;

  @override
  Future<SalesRegisterResult> salesForRange({
    required DateTime start,
    required DateTime endExclusive,
    String? paymentMode,
  }) =>
      _salesLoader();

  @override
  Future<CustomerStatement?> customerStatement(String customerId) =>
      _statementLoader(customerId);
}

class _FakeExportService extends ExportService {
  _FakeExportService({this.salesExport});

  static const _savedPath = r'C:\KhataFlow\exports\widget_export.csv';
  final Future<File> Function()? salesExport;

  String? lastCsv;
  int statementExportCalls = 0;

  @override
  Future<File> saveSalesRegisterCsv({
    required SalesRegisterResult result,
    required String periodLabel,
    String? paymentMode,
  }) {
    lastCsv = buildSalesRegisterCsv(result);
    return salesExport?.call() ?? Future.value(File(_savedPath));
  }

  @override
  Future<File> saveCustomerStatementCsv(CustomerStatement statement) async {
    statementExportCalls++;
    lastCsv = buildCustomerStatementCsv(statement);
    return File(_savedPath);
  }
}

class _StubDatabase implements Database {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
