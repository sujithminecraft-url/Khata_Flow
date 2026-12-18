import 'package:sqflite/sqflite.dart';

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
      WHERE i.vehicle_number = ? AND i.status = 'FINALIZED'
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
