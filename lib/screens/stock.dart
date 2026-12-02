import 'package:flutter/material.dart';
import '../db.dart';
import '../models.dart';
import '../scanner_view.dart';
import '../services.dart';
import '../ui.dart';

class _Row {
  final Product p;
  final int stock;
  final String? nextExp;
  _Row(this.p, this.stock, this.nextExp);
}

class StockScreen extends StatefulWidget {
  const StockScreen({super.key});
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  final q = TextEditingController();
  List<_Row> rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final like = '%${q.text}%';
    final r = await Db.db.rawQuery(
        "SELECT p.*, "
        "COALESCE(SUM(CASE WHEN b.expiry_date>=date('now','localtime') THEN b.qty END),0) AS stock, "
        "MIN(CASE WHEN b.qty>0 THEN b.expiry_date END) AS next_exp "
        "FROM products p LEFT JOIN batches b ON b.product_id=p.id "
        "WHERE p.name LIKE ? OR p.barcode LIKE ? OR p.generic_name LIKE ? "
        "GROUP BY p.id ORDER BY p.name",
        [like, like, like]);
    if (!mounted) return;
    setState(() => rows = r
        .map((m) => _Row(Product.fromMap(m), (m['stock'] as num).toInt(),
            m['next_exp'] as String?))
        .toList());
  }

  Future<void> _scan() async {
    final code = await Navigator.push<String>(
        context, MaterialPageRoute(builder: (_) => const ScanPage()));
    if (code != null) {
      q.text = code;
      _load();
    }
  }

  Future<void> _edit(Product p) async {
    final name = TextEditingController(text: p.name);
    final price = TextEditingController(text: p.price.toString());
    final tax = TextEditingController(text: p.taxRate.toString());
    final reorder = TextEditingController(text: p.reorderLevel.toString());
    var rx = p.requiresRx;
    var ctrl = p.controlled;

    Widget tf(String l, TextEditingController c, {bool isNumber = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(
              controller: c,
              keyboardType: isNumber
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.text,
              decoration: InputDecoration(
                  labelText: l, isDense: true, border: const OutlineInputBorder())),
        );

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Edit product'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              tf('Name', name),
              tf('Selling price', price, isNumber: true),
              tf('Tax %', tax, isNumber: true),
              tf('Reorder level', reorder, isNumber: true),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Prescription only'),
                  value: rx,
                  onChanged: (v) => setS(() => rx = v)),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Controlled drug'),
                  value: ctrl,
                  onChanged: (v) => setS(() => ctrl = v)),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok == true) {
      await Services.saveProduct(Product(
        id: p.id,
        barcode: p.barcode,
        name: name.text.trim().isEmpty ? p.name : name.text.trim(),
        genericName: p.genericName,
        manufacturer: p.manufacturer,
        price: double.tryParse(price.text) ?? p.price,
        taxRate: double.tryParse(tax.text) ?? p.taxRate,
        reorderLevel: int.tryParse(reorder.text) ?? p.reorderLevel,
        requiresRx: rx,
        controlled: ctrl,
      ));
      if (mounted) toast(context, 'Product updated');
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now().toString().substring(0, 10);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: q,
              onChanged: (_) => _load(),
              decoration: const InputDecoration(
                  hintText: 'Search name / generic / barcode',
                  isDense: true,
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.search)),
            ),
          ),
          IconButton(icon: const Icon(Icons.qr_code_scanner), onPressed: _scan),
        ]),
      ),
      Expanded(
        child: rows.isEmpty
            ? const Center(child: Text('No products found'))
            : ListView.separated(
                itemCount: rows.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final r = rows[i];
                  final low = r.stock <= r.p.reorderLevel;
                  final exp = r.nextExp == null
                      ? '—'
                      : (r.nextExp!.compareTo(today) < 0 ? 'EXPIRED' : r.nextExp!);
                  return ListTile(
                    onTap: () => _edit(r.p),
                    title: Text('${r.p.name}${r.p.requiresRx ? '  ℞' : ''}'),
                    subtitle: Text('${r.p.barcode} · Next expiry: $exp'),
                    trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('${r.stock} in stock',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: low ? Colors.red : null)),
                          Text(money(r.p.price)),
                        ]),
                  );
                },
              ),
      ),
    ]);
  }
}
