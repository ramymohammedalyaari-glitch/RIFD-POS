import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rifd_pos/core/database/database.dart';
import 'package:rifd_pos/features/pos/data/pos_repository.dart';
import 'package:rifd_pos/features/pos/data/store_ops.dart';

void main() {
  late AppDb db;
  late PosRepository repo;
  setUp(() async {
    db = AppDb(NativeDatabase.memory());
    repo = PosRepository(db);
    await repo.addProduct(
        name: 'ماء', price: 100, cost: 60, stock: 48, barcode: '1',
        cartonFactor: 24, cartonPrice: 2200, cartonBarcode: '2');
  });
  tearDown(() => db.close());

  Future<int> scalar(String sql) async =>
      (await db.customSelect(sql).getSingle()).read<int>('x');
  Future<void> scan(String code) async =>
      repo.addToCart((await repo.unitByBarcode(code))!);

  test('تكرار المسح والكرتون يخصمان بالحبة', () async {
    await scan('1');
    await scan('1');
    await scan('2');
    expect((await repo.cart()).length, 2);
    await repo.checkout(paid: 2400);
    expect(await scalar('SELECT stock_qty x FROM product_variants'), 22);
    expect(await scalar('SELECT SUM(cost) x FROM sale_items'), 26 * 60);
  });

  test('دفع جزئي ثم سداد لا ينشئ بيعاً', () async {
    await scan('2');
    await repo.checkout(paid: 1000, customerName: 'أحمد');
    final c = await scalar('SELECT id x FROM customers');
    expect(await repo.balance(c), 1200);
    await repo.collect(c, 1200);
    expect(await repo.balance(c), 0);
    expect(await scalar('SELECT COUNT(*) x FROM sales'), 1);
  });

  test('نقص المخزون لا يترك أي تغيير', () async {
    await scan('2');
    final item = (await repo.cart()).first.read<int>('id');
    await repo.setQty(item, 3);
    await expectLater(repo.checkout(paid: 0), throwsStateError);
    expect(await scalar('SELECT stock_qty x FROM product_variants'), 48);
    expect((await repo.cart()).length, 1);
  });

  test('التوريد بالكرتون والمصروف', () async {
    final ops = StoreOps(db);
    final unit = (await repo.unitByBarcode('2'))!;
    await ops.receive(
        unitId: unit, qty: 2, unitCost: 1500, supplier: 'م', paid: 1000);
    await ops.expense('كهرباء', 500);
    expect(await scalar('SELECT stock_qty x FROM product_variants'), 96);
    expect(await scalar('SELECT SUM(amount) x FROM supplier_ledger'), 2000);
    expect((await ops.today())['صافي الربح'], -500);
  });

  test('الباركود المكرر مرفوض بالكامل', () async {
    await expectLater(
        repo.addProduct(name: 'آخر', price: 1, cost: 1, barcode: '1'),
        throwsA(anything));
    expect(await scalar('SELECT COUNT(*) x FROM products'), 1);
  });
}
