import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';
import '../data/pos_repository.dart';
import '../data/store_ops.dart';
import 'more_screen.dart';

// الإصدار 0.1: المبالغ تُدخل بالريال الصحيح وتُخزن ×100.
String money(int m) => '${m ~/ 100} ر.ي';
/// يحول الأرقام العربية ١٢٣ إلى 123.
String digits(String s) => s.trim().replaceAllMapped(RegExp('[٠-٩]'),
    (m) => '${m[0]!.codeUnitAt(0) - 0x660}');
int? rials(String s) {
  final n = int.tryParse(digits(s));
  return n == null || n < 0 ? null : n * 100;
}

class PosScreen extends StatefulWidget {
  const PosScreen(this.repo, {super.key});
  final PosRepository repo;
  @override
  State<PosScreen> createState() => _PosState();
}

class _PosState extends State<PosScreen> {
  final query = TextEditingController();
  List<QueryRow> cart = [], found = [];
  PosRepository get repo => widget.repo;
  int get total => cart.fold(
      0, (t, i) => t + i.read<int>('qty') * i.read<int>('price'));

  @override
  void initState() {
    super.initState();
    run(() async {});
  }

  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('تعذر التنفيذ: $e')));
      }
    }
    final c = await repo.cart();
    if (mounted) setState(() => cart = c);
  }

  Future<void> submit(String text) => run(() async {
        final unit = await repo.unitByBarcode(digits(text));
        if (unit != null) {
          await repo.addToCart(unit);
          query.clear();
          found = [];
        } else {
          found = await repo.search(text.trim());
        }
      });

  Future<List<String>?> form(String title, List<String> labels) {
    final c = [for (final _ in labels) TextEditingController()];
    return showDialog<List<String>>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(title),
              content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < labels.length; i++)
                  TextField(
                      controller: c[i],
                      decoration: InputDecoration(labelText: labels[i])),
              ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إلغاء')),
                FilledButton(
                    onPressed: () =>
                        Navigator.pop(ctx, [for (final x in c) x.text]),
                    child: const Text('حفظ')),
              ],
            ));
  }

  Future<void> addProduct() async {
    final f = await form('منتج جديد', [
      'الاسم',
      'سعر البيع',
      'سعر الشراء',
      'الكمية بالحبة',
      'الباركود (اختياري)',
      'حبات الكرتون (اختياري)',
      'سعر الكرتون',
      'باركود الكرتون'
    ]);
    if (f == null) return;
    await run(() async {
      final price = rials(f[1]), cost = rials(f[2]), qty = int.tryParse(digits(f[3]));
      if (price == null || cost == null || qty == null) {
        throw 'تحقق من الأرقام';
      }
      await repo.addProduct(
          name: f[0],
          price: price,
          cost: cost,
          stock: qty,
          barcode: digits(f[4]),
          cartonFactor: int.tryParse(digits(f[5])),
          cartonPrice: rials(f[6]),
          cartonBarcode: digits(f[7]));
    });
  }

  Future<void> credit() async {
    final f = await form('بيع بالدين',
        ['المدفوع الآن (0 = دين كامل)', 'اسم العميل (بدونه يصعب تتبع الدين)']);
    if (f == null) return;
    await run(() async {
      final paid = rials(f[0]);
      if (paid == null) throw 'أدخل المبلغ المدفوع';
      await repo.checkout(paid: paid, customerName: f[1]);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('رِفد | البيع'), actions: [
          IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () =>
                  run(() => StoreOps(repo.db).cancelDraft())),
          IconButton(
              icon: const Icon(Icons.menu_book),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) =>
                          MoreScreen(repo, (_, t, l) => form(t, l))))),
          IconButton(onPressed: addProduct, icon: const Icon(Icons.add_box))
        ]),
        body: Column(children: [
          Padding(
              padding: const EdgeInsets.all(8),
              child: TextField(
                  controller: query,
                  onSubmitted: submit,
                  decoration: const InputDecoration(
                      labelText: 'باركود أو اسم المنتج',
                      border: OutlineInputBorder()))),
          for (final r in found.take(4))
            ListTile(
                title: Text(
                    '${r.read<String>('label')} - ${r.read<String>('unit')}'),
                trailing: Text(money(r.read<int>('price'))),
                onTap: () => run(() async {
                      await repo.addToCart(r.read<int>('id'));
                      found = [];
                      query.clear();
                    })),
          Expanded(
              child: ListView(children: [
            for (final i in cart)
              ListTile(
                title: Text(
                    '${i.read<String>('label')} (${i.read<String>('unit')})'),
                subtitle: Text(money(i.read<int>('qty') * i.read<int>('price'))),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                      icon: const Icon(Icons.remove),
                      onPressed: () => run(() => repo.setQty(
                          i.read<int>('id'), i.read<int>('qty') - 1))),
                  Text('${i.read<int>('qty')}'),
                  IconButton(
                      icon: const Icon(Icons.add),
                      onPressed: () => run(() => repo.setQty(
                          i.read<int>('id'), i.read<int>('qty') + 1))),
                ]),
              )
          ])),
          SafeArea(
              child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(children: [
                    Text('الإجمالي: ${money(total)}',
                        style: Theme.of(context).textTheme.headlineMedium),
                    Row(children: [
                      Expanded(
                          child: FilledButton(
                              onPressed: cart.isEmpty
                                  ? null
                                  : () =>
                                      run(() => repo.checkout(paid: total)),
                              child: const Text('نقدي'))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: OutlinedButton(
                              onPressed: cart.isEmpty ? null : credit,
                              child: const Text('دين / جزئي'))),
                    ])
                  ])))
        ]),
      );
}
