import 'package:drift/drift.dart';
import '../../../core/database/database.dart';

/// كل المبالغ أعداد صحيحة بالوحدة الصغرى، وكل الكميات بالوحدة الأساسية.
class PosRepository {
  PosRepository(this.db);
  final AppDb db;

  List<Variable> _v(List<Object?> a) => [for (final x in a) Variable(x)];
  Future<int> _insert(String sql, List<Object?> a) =>
      db.customInsert(sql, variables: _v(a));
  Future<List<QueryRow>> _rows(String sql, [List<Object?> a = const []]) =>
      db.customSelect(sql, variables: _v(a)).get();
  int get _now => DateTime.now().millisecondsSinceEpoch;

  /// منتج جديد مع وحدة الحبة، وكرتون اختياري، ورصيد افتتاحي.
  Future<void> addProduct({
    required String name,
    required int price,
    required int cost,
    int stock = 0,
    String? barcode,
    int? cartonFactor,
    int? cartonPrice,
    String? cartonBarcode,
  }) =>
      db.transaction(() async {
        if (name.trim().isEmpty || price < 0 || cost < 0 || stock < 0) {
          throw ArgumentError('بيانات غير صالحة');
        }
        final p = await _insert('INSERT INTO products(name) VALUES(?)', [name]);
        final v = await _insert(
            'INSERT INTO product_variants(product_id,label,stock_qty,stock_value) VALUES(?,?,?,?)',
            [p, name, stock, stock * cost]);
        Future<void> unit(String n, int f, int pr, String? code) async {
          final u = await _insert(
              'INSERT INTO sell_units(variant_id,name,factor,price) VALUES(?,?,?,?)',
              [v, n, f, pr]);
          if (code != null && code.isNotEmpty) {
            await _insert(
                'INSERT INTO barcodes(code,sell_unit_id) VALUES(?,?)', [code, u]);
          }
        }

        await unit('حبة', 1, price, barcode);
        if (cartonFactor != null && cartonPrice != null) {
          await unit('كرتون', cartonFactor, cartonPrice, cartonBarcode);
        }
        if (stock > 0) {
          await _insert(
              "INSERT INTO stock_movements(variant_id,qty,value,reason,created_at) VALUES(?,?,?,'opening',?)",
              [v, stock, stock * cost, _now]);
        }
      });

  /// بحث بالباركود (مطابقة تامة) أو بالاسم.
  Future<List<QueryRow>> search(String q) => _rows(
      'SELECT u.id, v.label, u.name AS unit, u.price FROM sell_units u '
      'JOIN product_variants v ON v.id=u.variant_id '
      'LEFT JOIN barcodes b ON b.sell_unit_id=u.id '
      "WHERE b.code=?1 OR v.label LIKE '%'||?1||'%' GROUP BY u.id LIMIT 20",
      [q]);

  Future<int?> unitByBarcode(String code) async {
    final r =
        await _rows('SELECT sell_unit_id AS u FROM barcodes WHERE code=?', [code]);
    return r.isEmpty ? null : r.first.read<int>('u');
  }

  Future<int> _draft() async {
    final r = await _rows("SELECT id FROM sales WHERE status='draft'");
    if (r.isNotEmpty) return r.first.read<int>('id');
    return _insert(
        "INSERT INTO sales(status,created_at) VALUES('draft',?)", [_now]);
  }

  /// السلة محفوظة في القاعدة، فلا تضيع عند إغلاق التطبيق.
  Future<void> addToCart(int unitId) => db.transaction(() async {
        final sale = await _draft();
        await _insert(
            'INSERT INTO sale_items(sale_id,sell_unit_id,qty,factor,price) '
            'SELECT ?,id,1,factor,price FROM sell_units WHERE id=? '
            'ON CONFLICT(sale_id,sell_unit_id) DO UPDATE SET qty=qty+1',
            [sale, unitId]);
      });

  Future<void> setQty(int itemId, int qty) => db.customStatement(
      qty <= 0
          ? 'DELETE FROM sale_items WHERE id=?2 AND ?1<=0'
          : 'UPDATE sale_items SET qty=?1 WHERE id=?2',
      [qty, itemId]);

  Future<List<QueryRow>> cart() => _rows(
      'SELECT i.id, i.sale_id, i.qty, i.factor, i.price, u.name AS unit, '
      'u.variant_id, v.label FROM sale_items i JOIN sales s ON s.id=i.sale_id '
      'JOIN sell_units u ON u.id=i.sell_unit_id '
      "JOIN product_variants v ON v.id=u.variant_id WHERE s.status='draft' ORDER BY i.id");

  /// اعتماد ذري: الفاتورة والمخزون والدين والصندوق معاً أو لا شيء.
  Future<void> checkout(
          {required int paid,
          String? customerName,
          bool allowNegative = false}) =>
      db.transaction(() async {
        final items = await cart();
        if (items.isEmpty) throw StateError('الفاتورة فارغة');
        final sale = items.first.read<int>('sale_id');
        var total = 0;
        for (final i in items) {
          total += i.read<int>('qty') * i.read<int>('price');
        }
        if (paid < 0 || paid > total) throw StateError('مبلغ مدفوع غير صالح');

        for (final i in items) {
          final variant = i.read<int>('variant_id');
          final base = i.read<int>('qty') * i.read<int>('factor');
          final s = (await _rows(
                  'SELECT stock_qty q, stock_value val FROM product_variants WHERE id=?',
                  [variant]))
              .first;
          final q = s.read<int>('q'), value = s.read<int>('val');
          if (base > q && !allowNegative) {
            throw StateError('المخزون لا يكفي: ${i.read<String>('label')}');
          }
          // المتوسط المرجح المتحرك؛ عند نفاد المخزون تخرج القيمة كلها.
          // البيع بالسالب: الزيادة بلا تكلفة معروفة (انظر docs/STATUS.md).
          final cost = q <= 0
              ? 0
              : base >= q
                  ? value
                  : (value * base + q ~/ 2) ~/ q;
          await db.customStatement(
              'UPDATE product_variants SET stock_qty=stock_qty-?, stock_value=stock_value-? WHERE id=?',
              [base, cost, variant]);
          await db.customStatement('UPDATE sale_items SET cost=? WHERE id=?',
              [cost, i.read<int>('id')]);
          await _insert(
              "INSERT INTO stock_movements(variant_id,qty,value,reason,ref_id,created_at) VALUES(?,?,?,'sale',?,?)",
              [variant, -base, -cost, sale, _now]);
        }

        int? customer;
        final name = customerName?.trim() ?? '';
        if (paid < total && name.isNotEmpty) {
          final r =
              await _rows('SELECT id FROM customers WHERE name=?', [name]);
          customer = r.isNotEmpty
              ? r.first.read<int>('id')
              : await _insert('INSERT INTO customers(name) VALUES(?)', [name]);
        }
        await db.customStatement(
            "UPDATE sales SET status='completed', total=?, paid=?, customer_id=?, created_at=? WHERE id=?",
            [total, paid, customer, _now, sale]);
        if (paid > 0) {
          final p = await _insert(
              'INSERT INTO payments(customer_id,amount,created_at) VALUES(?,?,?)',
              [customer, paid, _now]);
          await _insert(
              'INSERT INTO payment_allocations(payment_id,sale_id,amount) VALUES(?,?,?)',
              [p, sale, paid]);
          await _insert(
              "INSERT INTO cash_transactions(type,amount,ref_id,created_at) VALUES('cash_sale',?,?,?)",
              [paid, p, _now]);
        }
        if (paid < total) {
          await _insert(
              'INSERT INTO customer_ledger(customer_id,sale_id,amount,created_at) VALUES(?,?,?,?)',
              [customer, sale, total - paid, _now]);
        }
      });

  Future<int> balance(int customerId) async => (await _rows(
          'SELECT COALESCE(SUM(amount),0) b FROM customer_ledger WHERE customer_id=?',
          [customerId]))
      .first
      .read<int>('b');

  /// تحصيل دين: دفعة وقيد، وليس عملية بيع.
  Future<void> collect(int customerId, int amount) => db.transaction(() async {
        if (amount <= 0 || amount > await balance(customerId)) {
          throw StateError('مبلغ سداد غير صالح');
        }
        final p = await _insert(
            'INSERT INTO payments(customer_id,amount,created_at) VALUES(?,?,?)',
            [customerId, amount, _now]);
        var left = amount;
        final open = await _rows(
            'SELECT s.id, s.total-COALESCE(SUM(a.amount),0) due FROM sales s '
            'LEFT JOIN payment_allocations a ON a.sale_id=s.id '
            'WHERE s.customer_id=? GROUP BY s.id HAVING due>0 ORDER BY s.id',
            [customerId]);
        for (final s in open) {
          if (left == 0) break;
          final due = s.read<int>('due');
          final part = left < due ? left : due;
          await _insert(
              'INSERT INTO payment_allocations(payment_id,sale_id,amount) VALUES(?,?,?)',
              [p, s.read<int>('id'), part]);
          left -= part;
        }
        await _insert(
            'INSERT INTO customer_ledger(customer_id,payment_id,amount,created_at) VALUES(?,?,?,?)',
            [customerId, p, -amount, _now]);
        await _insert(
            "INSERT INTO cash_transactions(type,amount,ref_id,created_at) VALUES('collection',?,?,?)",
            [amount, p, _now]);
      });
}
