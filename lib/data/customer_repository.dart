import 'package:sqflite/sqflite.dart';

enum CustomerBalanceFilter { all, unpaid, partial }

class CustomerAccount {
  const CustomerAccount({
    required this.id,
    required this.name,
    required this.phone,
    required this.creditLimit,
    required this.totalUnpaidBalance,
  });

  final String id;
  final String name;
  final String phone;
  final double creditLimit;
  final double totalUnpaidBalance;

  double? get creditLimitUtilizationPercent => creditLimit <= 0
      ? null
      : totalUnpaidBalance / creditLimit * 100;

  factory CustomerAccount.fromMap(Map<String, Object?> row) => CustomerAccount(
        id: row['id']! as String,
        name: row['name']! as String,
        phone: row['phone']! as String,
        creditLimit: (row['credit_limit'] as num).toDouble(),
        totalUnpaidBalance: (row['total_unpaid_balance'] as num).toDouble(),
      );
}

class CustomerRepository {
  const CustomerRepository(this.database);

  final Database database;

  Future<List<CustomerAccount>> listBalances({
    CustomerBalanceFilter filter = CustomerBalanceFilter.all,
    String searchTerm = '',
  }) async {
    final where = <String>[];
    final whereArgs = <Object?>[];
    if (filter == CustomerBalanceFilter.unpaid) {
      where.add('''
        EXISTS (
          SELECT 1
          FROM invoices i
          WHERE i.customer_id = c.id
            AND i.status = 'FINALIZED'
            AND i.balance_due > 0
            AND i.amount_paid <= 0
            AND i.payment_mode = 'UNPAID'
        )
      ''');
    } else if (filter == CustomerBalanceFilter.partial) {
      where.add('''
        EXISTS (
          SELECT 1
          FROM invoices i
          WHERE i.customer_id = c.id
            AND i.status = 'FINALIZED'
            AND i.balance_due > 0
            AND (i.amount_paid > 0 OR i.payment_mode = 'PARTIAL')
        )
      ''');
    }

    final term = searchTerm.trim();
    if (term.isNotEmpty) {
      final pattern = '%$term%';
      where.add('''
        (
          c.name LIKE ? COLLATE NOCASE
          OR c.phone LIKE ?
          OR EXISTS (
            SELECT 1
            FROM invoices i
            WHERE i.customer_id = c.id
              AND i.status = 'FINALIZED'
              AND UPPER(TRIM(COALESCE(i.vehicle_number, ''))) LIKE UPPER(?)
          )
        )
      ''');
      whereArgs.addAll([pattern, pattern, pattern]);
    }

    final rows = await database.rawQuery(
      '''
      SELECT c.id, c.name, c.phone, c.credit_limit,
             COALESCE((
               SELECT SUM(i.balance_due)
               FROM invoices i
               WHERE i.customer_id = c.id AND i.status = 'FINALIZED'
             ), 0) AS total_unpaid_balance
      FROM customers c
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY total_unpaid_balance DESC, c.name COLLATE NOCASE
      ''',
      whereArgs,
    );
    return rows.map(CustomerAccount.fromMap).toList();
  }

  Future<CustomerAccount?> findByPhoneOrVehicle({
    String phone = '',
    String vehicleNumber = '',
  }) async {
    final trimmedPhone = phone.trim();
    if (trimmedPhone.isNotEmpty) {
      final customers = await database.query(
        'customers',
        where: 'phone = ?',
        whereArgs: [trimmedPhone],
        orderBy: 'updated_at DESC',
        limit: 1,
      );
      if (customers.isNotEmpty) {
        return CustomerAccount.fromMap(customers.single);
      }
    }

    final trimmedVehicle = vehicleNumber.trim();
    if (trimmedVehicle.isEmpty) return null;

    final rows = await database.rawQuery(
      '''
      SELECT c.id, c.name, c.phone, c.credit_limit, c.total_unpaid_balance
      FROM invoices i
      JOIN customers c ON c.id = i.customer_id
      WHERE UPPER(TRIM(COALESCE(i.vehicle_number, ''))) = UPPER(?)
        AND i.status = 'FINALIZED'
      ORDER BY i.invoice_date DESC, i.updated_at DESC
      LIMIT 1
      ''',
      [trimmedVehicle],
    );
    return rows.isEmpty ? null : CustomerAccount.fromMap(rows.single);
  }

  Future<CustomerAccount?> findById(String id) async {
    final rows = await database.query(
      'customers',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : CustomerAccount.fromMap(rows.single);
  }
}
