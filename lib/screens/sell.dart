import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import '../models.dart';
import '../scanner_view.dart';
import '../services.dart';
import '../ui.dart';

/// Kept global so the cart survives switching tabs
final List<CartItem> sellCart = [];

class SellScreen extends StatefulWidget {
  const SellScreen({super.key});
  @override
  State<SellScreen> createState() => _SellScreenState();
}

class _SellScreenState extends State<SellScreen> {
  final discount = TextEditingController(text: '0');
  final customer = TextEditingController();
  final doctor = TextEditingController();
  final rxNo = TextEditingController();
  String payment = 'cash';

  bool get needsRx => sellCart.any((c) => c.product.requiresRx || c.product.controlled);
  double get disc => double.tryParse(discount.text) ?? 0;

  Future<void> onScan(String code) async {
    final p = await Services.findProduct(code);
    if (!mounted) return;
    if (p == null) {
      toast(context, "Barcode $code isn't in inventory. Add it in the Receive tab.");
      return;
    }
    await _add(p);
  }

  Future<void> _add(Product p) async {
    final stock = await Services.stockOf(p.id);
    if (!mounted) return;
    final i = sellCart.indexWhere((c) => c.product.id == p.id);
    final have = i >= 0 ? sellCart[i].qty : 0;
    if (have + 1 > stock) {
      toast(context, '${p.name}: no more unexpired stock');
      return;
    }
    setState(() {
      if (i >= 0) {
        sellCart[i].qty++;
      } else {
        sellCart.add(CartItem(p, 1));
      }
    });
  }

  void _dec(CartItem c) => setState(() {
        c.qty--;
        if (c.qty <= 0) sellCart.remove(c);
      });

  Future<void> pay() async {
    if (sellCart.isEmpty) return;
    if (needsRx && (doctor.text.trim().isEmpty || rxNo.text.trim().isEmpty)) {
      toast(context, 'Prescription required: enter doctor name and Rx number.');
      return;
    }
    try {
      final t = Services.calcTotals(sellCart, disc);
      final id = await Services.checkout(sellCart,
          discount: disc,
          payment: payment,
          customer: customer.text.trim(),
          doctor: doctor.text.trim(),
          rxNo: rxNo.text.trim());
      final pdf = await Services.receiptPdf(id);
      if (!mounted) return;
      setState(() {
        sellCart.clear();
        discount.text = '0';
        customer.clear();
        doctor.clear();
        rxNo.clear();
      });
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Sale complete'),
          content: Text('Total ${money(t.total)}'),
          actions: [
            TextButton(
                onPressed: () => Printing.layoutPdf(onLayout: (_) async => pdf),
                child: const Text('Print')),
            TextButton(
                onPressed: () => Printing.sharePdf(bytes: pdf, filename: 'receipt_$id.pdf'),
                child: const Text('Share')),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
          ],
        ),
      );
    } catch (e) {
      if (mounted) toast(context, errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Services.calcTotals(sellCart, disc);
    return Column(children: [
      SizedBox(height: 200, child: ScannerView(onScan: onScan)),
      Expanded(
        child: sellCart.isEmpty
            ? const Center(child: Text('Scan a medicine to begin'))
            : ListView.separated(
                itemCount: sellCart.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final c = sellCart[i];
                  return ListTile(
                    title: Text('${c.product.name}${c.product.requiresRx ? '  ℞' : ''}'),
                    subtitle: Text('${money(c.product.price)} each'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () => _dec(c)),
                      Text('${c.qty}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      IconButton(
                          icon: const Icon(Icons.add_circle_outline),
                          onPressed: () => _add(c.product)),
                      SizedBox(
                          width: 64,
                          child: Text(money(c.product.price * c.qty),
                              textAlign: TextAlign.right,
                              style: const TextStyle(fontWeight: FontWeight.w600))),
                    ]),
                  );
                },
              ),
      ),
      Container(
        color: Colors.grey.shade200,
        padding: const EdgeInsets.all(10),
        constraints: const BoxConstraints(maxHeight: 290),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (needsRx)
              Row(children: [
                Expanded(child: _tf('Doctor *', doctor)),
                const SizedBox(width: 6),
                Expanded(child: _tf('Rx No. *', rxNo)),
              ]),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: _tf('Customer (optional)', customer)),
              const SizedBox(width: 6),
              SizedBox(
                  width: 90,
                  child: _tf('Discount', discount,
                      isNumber: true, onChanged: (_) => setState(() {}))),
            ]),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final m in ['cash', 'card', 'upi'])
                ChoiceChip(
                    label: Text(m.toUpperCase()),
                    selected: payment == m,
                    onSelected: (_) => setState(() => payment = m)),
            ]),
            const SizedBox(height: 4),
            Text('Subtotal ${money(t.subtotal)} · Tax ${money(t.tax)}'),
            const SizedBox(height: 6),
            FilledButton(
              style: FilledButton.styleFrom(padding: const EdgeInsets.all(14)),
              onPressed: pay,
              child: Text('CHARGE ${money(t.total)}', style: const TextStyle(fontSize: 18)),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _tf(String hint, TextEditingController c,
          {bool isNumber = false, ValueChanged<String>? onChanged}) =>
      TextField(
        controller: c,
        onChanged: onChanged,
        keyboardType: isNumber
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        decoration: InputDecoration(
            hintText: hint,
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            border: const OutlineInputBorder()),
      );
}
