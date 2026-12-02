import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../db.dart';
import '../services.dart';
import '../ui.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool unlocked = false;
  final pin = TextEditingController();
  DashData? d;

  Future<void> unlock() async {
    final real = await Services.setting('owner_pin');
    if (pin.text == real) {
      setState(() => unlocked = true);
      await refresh();
    } else {
      if (mounted) toast(context, 'Wrong PIN');
    }
  }

  Future<void> refresh() async {
    final x = await Services.dashboard();
    if (mounted) setState(() => d = x);
  }

  Future<void> exportCsv(String name, String sql) async {
    final rows = await Db.db.rawQuery(sql);
    if (rows.isEmpty) {
      if (mounted) toast(context, 'Nothing to export');
      return;
    }
    final cols = rows.first.keys.toList();
    String esc(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';
    final csv = [
      cols.join(','),
      ...rows.map((r) => cols.map((c) => esc(r[c])).join(',')),
    ].join('\n');
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/$name');
    await f.writeAsString(csv);
    await Share.shareXFiles([XFile(f.path)]);
  }

  Future<void> editSetting(String key, String title, {bool digits = false}) async {
    final c = TextEditingController(text: digits ? '' : await Services.setting(key));
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
            controller: c,
            autofocus: true,
            obscureText: digits,
            keyboardType: digits ? TextInputType.number : TextInputType.text),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) {
      final v = c.text.trim();
      if (v.isEmpty || (digits && v.length < 4)) {
        if (mounted) {
          toast(context, digits ? 'PIN must be at least 4 digits' : 'Cannot be empty');
        }
        return;
      }
      await Services.setSetting(key, v);
      if (mounted) toast(context, 'Saved');
    }
  }

  Widget _card(String t, String v) => Expanded(
        child: Card(
          color: Colors.teal.shade50,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t),
              Text(v, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            ]),
          ),
        ),
      );

  Widget _h(String t) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)));

  @override
  Widget build(BuildContext context) {
    if (!unlocked) {
      return Padding(
        padding: const EdgeInsets.all(30),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Text('Owner PIN (default 1234)',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          TextField(
              controller: pin,
              obscureText: true,
              keyboardType: TextInputType.number,
              onSubmitted: (_) => unlock(),
              decoration: const InputDecoration(border: OutlineInputBorder())),
          const SizedBox(height: 10),
          FilledButton(onPressed: unlock, child: const Text('Unlock')),
        ]),
      );
    }
    final x = d;
    if (x == null) return const Center(child: CircularProgressIndicator());

    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [
          _card("Today's sales", money(x.rev)),
          _card("Today's profit", money(x.profit)),
        ]),
        Row(children: [
          _card('Bills today', '${x.bills}'),
          _card('Stock value (cost)', x.stockValue.toStringAsFixed(0)),
        ]),

        _h('🔴 Expired (${x.expired.length})'),
        ...x.expired.map((e) => Text(
            '${e['name']} · batch ${e['batch_no']} · ${e['expiry_date']} · ${e['qty']} pcs')),
        if (x.expired.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Write off expired stock?'),
                  content: const Text('Sets quantity to 0 for all expired batches.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await Services.writeOffExpired();
                          refresh();
                        },
                        child: const Text('Write off')),
                  ],
                ),
              ),
              child: const Text('Write off expired stock'),
            ),
          ),

        _h('🟠 Expiring in 60 days (${x.expiring.length})'),
        ...x.expiring
            .map((e) => Text('${e['name']} · ${e['expiry_date']} · ${e['qty']} pcs')),

        _h('📉 Low stock (${x.low.length})'),
        ...x.low.map(
            (l) => Text('${l['name']}: ${l['s']} (reorder at ${l['reorder_level']})')),

        _h('🏆 Top sellers (30 days)'),
        ...x.top.map((t) => Text('${t['name']} — ${t['q']}')),

        _h('Recent sales'),
        ...x.recent.map((r) {
          final voided = r['voided'] == 1;
          return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Flexible(
              child: Text('#${r['id']} · ${money(r['total'] as num)} · ${r['created_at']}',
                  style: TextStyle(
                      decoration: voided ? TextDecoration.lineThrough : null)),
            ),
            if (!voided)
              TextButton(
                onPressed: () => showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Void sale?'),
                    content: const Text('Stock will be restored.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () async {
                            Navigator.pop(ctx);
                            await Services.voidSale(r['id'] as int);
                            refresh();
                          },
                          child: const Text('Void')),
                    ],
                  ),
                ),
                child: const Text('Void', style: TextStyle(color: Colors.red)),
              ),
          ]);
        }),

        _h('Export / backup'),
        OutlinedButton(
            onPressed: () => exportCsv('sales.csv',
                'SELECT id,created_at,subtotal,tax,discount,total,payment,customer,doctor,rx_no,voided FROM sales ORDER BY id'),
            child: const Text('Export sales CSV')),
        OutlinedButton(
            onPressed: () => exportCsv('inventory.csv',
                'SELECT p.barcode,p.name,b.batch_no,b.expiry_date,b.qty,b.cost,p.price FROM batches b JOIN products p ON p.id=b.product_id'),
            child: const Text('Export inventory CSV')),

        _h('Settings'),
        OutlinedButton(
            onPressed: () => editSetting('owner_pin', 'New PIN', digits: true),
            child: const Text('Change PIN')),
        OutlinedButton(
            onPressed: () => editSetting('store_name', 'Store name'),
            child: const Text('Change store name')),
      ]),
    );
  }
}
