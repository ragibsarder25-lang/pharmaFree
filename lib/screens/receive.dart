import 'package:flutter/material.dart';
import '../gs1.dart';
import '../models.dart';
import '../scanner_view.dart';
import '../services.dart';
import '../ui.dart';

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key});
  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  String barcode = '';
  Product? product;
  bool rx = false, ctrl = false;

  final name = TextEditingController();
  final generic = TextEditingController();
  final mfr = TextEditingController();
  final price = TextEditingController();
  final tax = TextEditingController(text: '0');
  final reorder = TextEditingController(text: '10');
  final batch = TextEditingController();
  final expiry = TextEditingController();
  final qty = TextEditingController();
  final cost = TextEditingController();
  final supplier = TextEditingController();

  Future<void> onScan(String code) async {
    final g = parseGS1(code);
    final p = await Services.findProduct(code);
    if (!mounted) return;
    setState(() {
      barcode = p?.barcode ??
          (g.gtin != null ? g.gtin!.replaceFirst(RegExp(r'^0'), '') : code);
      product = p;
      if (g.batch != null) batch.text = g.batch!;
      if (g.expiry != null) expiry.text = g.expiry!;
    });
  }

  Future<void> pickDate() async {
    final d = await showDatePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
        initialDate: DateTime.now().add(const Duration(days: 365)));
    if (d != null) {
      expiry.text =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    }
  }

  Future<void> save() async {
    try {
      if (barcode.isEmpty) {
        toast(context, 'Scan a barcode first');
        return;
      }
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(expiry.text) ||
          DateTime.tryParse(expiry.text) == null) {
        toast(context, 'Expiry must be a valid date: YYYY-MM-DD');
        return;
      }
      final q = int.tryParse(qty.text) ?? 0;
      if (q <= 0) {
        toast(context, 'Enter quantity');
        return;
      }

      var id = product?.id;
      if (id == null) {
        final pr = double.tryParse(price.text);
        if (name.text.trim().isEmpty || pr == null) {
          toast(context, 'New product: name and price required');
          return;
        }
        id = await Services.saveProduct(Product(
          barcode: barcode,
          name: name.text.trim(),
          genericName: generic.text.trim(),
          manufacturer: mfr.text.trim(),
          price: pr,
          taxRate: double.tryParse(tax.text) ?? 0,
          reorderLevel: int.tryParse(reorder.text) ?? 10,
          requiresRx: rx,
          controlled: ctrl,
        ));
      }
      await Services.receiveStock(id,
          batchNo: batch.text.trim(),
          expiry: expiry.text,
          qty: q,
          cost: double.tryParse(cost.text) ?? 0,
          supplier: supplier.text.trim());
      if (!mounted) return;
      toast(context, 'Stock added');
      setState(() {
        barcode = '';
        product = null;
        rx = false;
        ctrl = false;
        for (final c in [name, generic, mfr, price, batch, expiry, qty, cost, supplier]) {
          c.clear();
        }
        tax.text = '0';
        reorder.text = '10';
      });
    } catch (e) {
      if (mounted) toast(context, errText(e));
    }
  }

  Widget _tf(String label, TextEditingController c,
          {bool isNumber = false, Widget? suffix}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          keyboardType: isNumber
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          decoration: InputDecoration(
              labelText: label,
              isDense: true,
              border: const OutlineInputBorder(),
              suffixIcon: suffix),
        ),
      );

  @override
  Widget build(BuildContext context) {
    const h = TextStyle(fontWeight: FontWeight.bold, fontSize: 16);
    return Column(children: [
      SizedBox(height: 180, child: ScannerView(onScan: onScan)),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          Text(barcode.isEmpty ? 'Scan a product…' : 'Barcode: $barcode', style: h),
          const SizedBox(height: 6),
          if (product != null)
            Text('✔ ${product!.name} (existing product)',
                style: const TextStyle(color: Colors.green))
          else if (barcode.isNotEmpty) ...[
            const Text('New product',
                style: TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            _tf('Name *', name),
            _tf('Generic name', generic),
            _tf('Manufacturer', mfr),
            _tf('Selling price *', price, isNumber: true),
            _tf('Tax %', tax, isNumber: true),
            _tf('Reorder level', reorder, isNumber: true),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Prescription only (℞)'),
                value: rx,
                onChanged: (v) => setState(() => rx = v)),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Controlled drug'),
                value: ctrl,
                onChanged: (v) => setState(() => ctrl = v)),
          ],
          const SizedBox(height: 8),
          const Text('Batch', style: h),
          const SizedBox(height: 6),
          _tf('Batch no.', batch),
          _tf('Expiry (YYYY-MM-DD)', expiry,
              suffix: IconButton(
                  icon: const Icon(Icons.calendar_month), onPressed: pickDate)),
          _tf('Quantity *', qty, isNumber: true),
          _tf('Cost price / unit', cost, isNumber: true),
          _tf('Supplier', supplier),
          FilledButton(onPressed: save, child: const Text('Save stock')),
        ]),
      ),
    ]);
  }
}
