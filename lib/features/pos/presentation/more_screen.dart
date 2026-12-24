import 'package:flutter/material.dart';
import '../data/pos_repository.dart';
import '../data/store_ops.dart';
import 'pos_screen.dart';

class MoreScreen extends StatefulWidget {
  const MoreScreen(this.repo, this.form, {super.key});
  final PosRepository repo;
  final Future<List<String>?> Function(BuildContext, String, List<String>) form;
  @override
  State<MoreScreen> createState() => _MoreState();
}

class _MoreState extends State<MoreScreen> {
  late final ops = StoreOps(widget.repo.db);

  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('تعذر التنفيذ: $e')));
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> expense() async {
    final f = await widget.form(context, 'مصروف', ['البيان', 'المبلغ']);
    if (f == null) return;
    await run(() => ops.expense(f[0], rials(f[1]) ?? (throw 'مبلغ غير صالح')));
  }

  Future<void> receive() async {
    final f = await widget.form(context, 'توريد بضاعة', [
      'باركود الوحدة أو اسم المنتج',
      'الكمية',
      'سعر شراء الوحدة',
      'المورد',
      'المدفوع'
    ]);
    if (f == null) return;
    await run(() async {
      final q = digits(f[0]);
      var unit = await widget.repo.unitByBarcode(q);
      if (unit == null) {
        final found = await widget.repo.search(q);
        if (found.length != 1) throw 'حدد المنتج بالباركود';
        unit = found.first.read<int>('id');
      }
      await ops.receive(
          unitId: unit,
          qty: int.parse(digits(f[1])),
          unitCost: rials(f[2]) ?? (throw 'سعر غير صالح'),
          supplier: f[3].trim().isEmpty ? 'مورد نقدي' : f[3].trim(),
          paid: rials(f[4]) ?? (throw 'مبلغ غير صالح'));
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الديون واليومية')),
        body: ListView(children: [
          FutureBuilder(
              future: ops.today(),
              builder: (_, s) => Column(children: [
                    for (final e in (s.data ?? <String, int>{}).entries)
                      ListTile(
                          dense: true,
                          title: Text(e.key),
                          trailing: Text(money(e.value)))
                  ])),
          OverflowBar(children: [
            TextButton(onPressed: expense, child: const Text('مصروف')),
            TextButton(onPressed: receive, child: const Text('توريد بضاعة')),
          ]),
          const Divider(),
          FutureBuilder(
              future: ops.debtors(),
              builder: (_, s) => Column(children: [
                    for (final c in s.data ?? [])
                      ListTile(
                          title: Text(c.read<String>('name')),
                          subtitle: Text(money(c.read<int>('due'))),
                          trailing: const Text('سداد'),
                          onTap: () async {
                            final f = await widget
                                .form(context, 'سداد دين', ['المبلغ']);
                            if (f == null) return;
                            await run(() => widget.repo.collect(
                                c.read<int>('id'),
                                rials(f[0]) ?? (throw 'مبلغ غير صالح')));
                          })
                  ])),
        ]),
      );
}
