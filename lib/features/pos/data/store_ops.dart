import 'package:drift/drift.dart';
import '../../../core/database/database.dart';

class StoreOps {
  StoreOps(this.db);
  final AppDb db;
  List<Variable> _v(List<Object?> a) => [for (final x in a) Variable(x)];
  Future<int> _add(String s, List<Object?> a) =>
      db.customInsert(s, variables: _v(a));
  Future<List<QueryRow>> rows(String s, [List<Object?> a = const []]) =>
      db.customSelect(s, variables: _v(a)).get();
  int get _now => DateTime.now().millisecondsSinceEpoch;

  Future<List<QueryRow>> debtors() => rows(
      'SELECT c.id, c.name, SUM(l.amount) due FROM customers c '
      'JOIN customer_ledger l ON l.customer_id=c.id GROUP BY c.id HAVING due>0');

  Future<void> cancelDraft() =>
      db.customStatement("DELETE FROM sales WHERE status='draft'");

  Future<void> expense(String name, int amount) => db.transaction(() async {
        final id = await _add(
            'INSERT INTO expenses(category,amount,created_at) VALUES(?,?,?)',
            [name, amount, _now]);
        await _add(
            "INSERT INTO cash_transactions(type,amount,ref_id,created_at) VALUES('expense',?,?,?)",
            [-amount, id, _now]);
      });

  /// توريد بضاعة: فاتورة شراء ومخزون ودين المورد ونقد معاً.
  Future<void> receive(
          {required int unitId,
          required int qty,
          required int unitCost,
          required String supplier,
          required int paid}) =>
      db.transaction(() async {
        final total = qty * unitCost;
        if (qty <= 0 || unitCost < 0 || paid < 0 || paid > total) {
          throw StateError('بيانات الشراء غير صالحة');
        }
        final u = (await rows(
                'SELECT variant_id v, factor f FROM sell_units WHERE id=?',
                [unitId]))
            .first;
        final variant = u.read<int>('v'), factor = u.read<int>('f');
        final found =
            await rows('SELECT id FROM suppliers WHERE name=?', [supplier]);
        final s = found.isNotEmpty
            ? found.first.read<int>('id')
            : await _add('INSERT INTO suppliers(name) VALUES(?)', [supplier]);
        final p = await _add(
            'INSERT INTO purchases(supplier_id,total,paid,created_at) VALUES(?,?,?,?)',
            [s, total, paid, _now]);
        await _add(
            'INSERT INTO purchase_items(purchase_id,sell_unit_id,qty,factor,unit_cost) VALUES(?,?,?,?,?)',
            [p, unitId, qty, factor, unitCost]);
        await db.customStatement(
            'UPDATE product_variants SET stock_qty=stock_qty+?, stock_value=stock_value+? WHERE id=?',
            [qty * factor, total, variant]);
        await _add(
            "INSERT INTO stock_movements(variant_id,qty,value,reason,ref_id,created_at) VALUES(?,?,?,'purchase',?,?)",
            [variant, qty * factor, total, p, _now]);
        if (paid < total) {
          await _add(
              'INSERT INTO supplier_ledger(supplier_id,purchase_id,amount,created_at) VALUES(?,?,?,?)',
              [s, p, total - paid, _now]);
        }
        if (paid > 0) {
          await _add(
              "INSERT INTO cash_transactions(type,amount,ref_id,created_at) VALUES('purchase',?,?,?)",
              [-paid, p, _now]);
        }
      });

  Future<Map<String, int>> today() async {
    final n = DateTime.now();
    final from = DateTime(n.year, n.month, n.day).millisecondsSinceEpoch;
    Future<int> x(String sql) async =>
        (await rows(sql, [from])).first.read<int>('x');
    const done = "FROM sales s WHERE s.status='completed' AND s.created_at>=?";
    final sales = await x('SELECT COALESCE(SUM(total),0) x $done');
    final credit = await x('SELECT COALESCE(SUM(total-paid),0) x $done');
    final cogs = await x(
        'SELECT COALESCE(SUM(i.cost),0) x FROM sale_items i JOIN sales s ON s.id=i.sale_id '
        "WHERE s.status='completed' AND s.created_at>=?");
    final expenses = await x(
        'SELECT COALESCE(SUM(amount),0) x FROM expenses WHERE created_at>=?');
    final collected = await x(
        "SELECT COALESCE(SUM(amount),0) x FROM cash_transactions WHERE type='collection' AND created_at>=?");
    return {
      'المبيعات': sales,
      'منها آجل': credit,
      'تحصيل ديون': collected,
      'المصروفات': expenses,
      'الربح الإجمالي': sales - cogs,
      'صافي الربح': sales - cogs - expenses,
    };
  }
}
