import 'dart:math';
import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:sqflite/sqflite.dart';
import 'db.dart';
import 'gs1.dart';
import 'models.dart';

class DashData {
  double rev = 0, profit = 0, stockValue = 0;
  int bills = 0;
  List<Map<String, Object?>> low = [], expiring = [], expired = [], top = [], recent = [];
}

class Services {
  static const _today = "date('now','localtime')";

  // ---------- settings ----------
  static Future<String> setting(String key) async {
    final r = await Db.db.query('settings', where: 'key=?', whereArgs: [key]);
    return r.isEmpty ? '' : r.first['value'] as String;
  }

  static Future<void> setSetting(String key, String value) => Db.db.insert(
      'settings', {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace);

  // ---------- products ----------
  static Future<Product?> findProduct(String scanned) async {
    final tries = <String>[scanned];
    final g = parseGS1(scanned).gtin;
    if (g != null) {
      tries.addAll([g, g.replaceFirst(RegExp(r'^0+'), ''), g.substring(1)]); // GTIN-14 -> EAN-13/UPC
    }
    for (final code in tries) {
      final r = await Db.db.query('products', where: 'barcode=?', whereArgs: [code]);
      if (r.isNotEmpty) return Product.fromMap(r.first);
    }
    return null;
  }

  static Future<int> stockOf(int productId) async {
    final r = await Db.db.rawQuery(
        "SELECT COALESCE(SUM(qty),0) s FROM batches WHERE product_id=? AND expiry_date>=$_today",
        [productId]);
    return (r.first['s'] as num).toInt();
  }

  static Future<int> saveProduct(Product p) async {
    final m = {
      'name': p.name,
      'generic_name': p.genericName,
      'manufacturer': p.manufacturer,
      'price': p.price,
      'tax_rate': p.taxRate,
      'reorder_level': p.reorderLevel,
      'requires_rx': p.requiresRx ? 1 : 0,
      'controlled': p.controlled ? 1 : 0,
    };
    if (p.id != 0) {
      await Db.db.update('products', m, where: 'id=?', whereArgs: [p.id]);
      return p.id;
    }
    return Db.db.insert('products', {...m, 'barcode': p.barcode});
  }

  static Future<void> receiveStock(int productId,
      {required String batchNo,
      required String expiry,
      required int qty,
      required double cost,
      String supplier = ''}) async {
    await Db.db.insert('batches', {
      'product_id': productId,
      'batch_no': batchNo,
      'expiry_date': expiry,
      'qty': qty,
      'cost': cost,
      'supplier': supplier,
    });
  }

  // ---------- selling ----------
  static ({double subtotal, double tax, double total}) calcTotals(
      List<CartItem> cart, double discount) {
    final subtotal = cart.fold<double>(0, (a, c) => a + c.product.price * c.qty);
    final tax = cart.fold<double>(
        0, (a, c) => a + c.product.price * c.qty * c.product.taxRate / 100);
    return (subtotal: subtotal, tax: tax, total: max(0.0, subtotal + tax - discount));
  }

  /// Sells from earliest-expiring unexpired batches. Throws if stock is short.
  static Future<int> checkout(List<CartItem> cart,
      {required double discount,
      required String payment,
      String customer = '',
      String doctor = '',
      String rxNo = ''}) {
    return Db.db.transaction((txn) async {
      final lines = <({Product p, int batchId, int qty, double cost})>[];
      for (final c in cart) {
        var need = c.qty;
        final batches = await txn.rawQuery(
            "SELECT id, qty, cost FROM batches WHERE product_id=? AND qty>0 "
            "AND expiry_date>=$_today ORDER BY expiry_date ASC",
            [c.product.id]);
        for (final b in batches) {
          if (need <= 0) break;
          final take = min(b['qty'] as int, need);
          lines.add((
            p: c.product,
            batchId: b['id'] as int,
            qty: take,
            cost: (b['cost'] as num).toDouble()
          ));
          need -= take;
        }
        if (need > 0) throw Exception('Not enough unexpired stock for ${c.product.name}');
      }
      final t = calcTotals(cart, discount);
      final saleId = await txn.insert('sales', {
        'subtotal': t.subtotal,
        'tax': t.tax,
        'discount': discount,
        'total': t.total,
        'payment': payment,
        'customer': customer,
        'doctor': doctor,
        'rx_no': rxNo,
      });
      for (final l in lines) {
        await txn.rawUpdate('UPDATE batches SET qty=qty-? WHERE id=?', [l.qty, l.batchId]);
        await txn.insert('sale_items', {
          'sale_id': saleId,
          'product_id': l.p.id,
          'batch_id': l.batchId,
          'name': l.p.name,
          'qty': l.qty,
          'price': l.p.price,
          'cost': l.cost,
          'tax_rate': l.p.taxRate,
        });
      }
      return saleId;
    });
  }

  static Future<void> voidSale(int saleId) => Db.db.transaction((txn) async {
        final items = await txn.query('sale_items', where: 'sale_id=?', whereArgs: [saleId]);
        for (final i in items) {
          await txn.rawUpdate(
              'UPDATE batches SET qty=qty+? WHERE id=?', [i['qty'], i['batch_id']]);
        }
        await txn.update('sales', {'voided': 1}, where: 'id=?', whereArgs: [saleId]);
      });

  static Future<void> writeOffExpired() => Db.db.rawUpdate(
      "UPDATE batches SET qty=0 WHERE qty>0 AND expiry_date<$_today");

  // ---------- receipt ----------
  static Future<Uint8List> receiptPdf(int saleId) async {
    final s = (await Db.db.query('sales', where: 'id=?', whereArgs: [saleId])).first;
    final items = await Db.db.query('sale_items', where: 'sale_id=?', whereArgs: [saleId]);
    final store = await setting('store_name');
    final when = DateTime.parse('${s['created_at']}Z').toLocal().toString().substring(0, 16);
    double d(String k) => (s[k] as num).toDouble();

    pw.Widget row(String l, String r, {bool bold = false}) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Flexible(
                child: pw.Text(l,
                    style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal))),
            pw.Text(r,
                style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
          ],
        );

    final doc = pw.Document();
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.roll80,
      margin: const pw.EdgeInsets.all(8),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Center(
            child: pw.Text(store,
                style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold))),
        pw.SizedBox(height: 4),
        pw.Text('Receipt #$saleId   $when', style: const pw.TextStyle(fontSize: 8)),
        pw.Divider(),
        ...items.map((i) => row('${i['name']} x${i['qty']}',
            ((i['price'] as num) * (i['qty'] as num)).toStringAsFixed(2))),
        pw.Divider(),
        row('Subtotal', d('subtotal').toStringAsFixed(2)),
        row('Tax', d('tax').toStringAsFixed(2)),
        row('Discount', '-${d('discount').toStringAsFixed(2)}'),
        row('TOTAL', d('total').toStringAsFixed(2), bold: true),
        pw.SizedBox(height: 4),
        pw.Text('Paid by: ${s['payment']}', style: const pw.TextStyle(fontSize: 9)),
        pw.SizedBox(height: 8),
        pw.Center(
            child: pw.Text('Thank you! Get well soon.',
                style: const pw.TextStyle(fontSize: 9))),
      ]),
    ));
    return doc.save();
  }

  // ---------- dashboard ----------
  static Future<DashData> dashboard() async {
    final db = Db.db;
    final d = DashData();
    final todayRow = (await db.rawQuery(
            "SELECT COALESCE(SUM(total),0) rev, COUNT(*) n FROM sales "
            "WHERE voided=0 AND date(created_at,'localtime')=$_today"))
        .first;
    d.rev = (todayRow['rev'] as num).toDouble();
    d.bills = todayRow['n'] as int;
    d.profit = ((await db.rawQuery(
                "SELECT COALESCE(SUM((si.price-si.cost)*si.qty),0) p FROM sale_items si "
                "JOIN sales s ON s.id=si.sale_id WHERE s.voided=0 "
                "AND date(s.created_at,'localtime')=$_today"))
            .first['p'] as num)
        .toDouble();
    d.stockValue = ((await db.rawQuery('SELECT COALESCE(SUM(qty*cost),0) v FROM batches'))
            .first['v'] as num)
        .toDouble();
    d.low = await db.rawQuery(
        "SELECT p.name, p.reorder_level, "
        "COALESCE(SUM(CASE WHEN b.expiry_date>=$_today THEN b.qty END),0) AS s "
        "FROM products p LEFT JOIN batches b ON b.product_id=p.id "
        "GROUP BY p.id HAVING s<=p.reorder_level ORDER BY s");
    d.expiring = await db.rawQuery(
        "SELECT p.name,b.batch_no,b.expiry_date,b.qty FROM batches b "
        "JOIN products p ON p.id=b.product_id WHERE b.qty>0 "
        "AND b.expiry_date BETWEEN $_today AND date('now','localtime','+60 days') "
        "ORDER BY b.expiry_date");
    d.expired = await db.rawQuery(
        "SELECT p.name,b.batch_no,b.expiry_date,b.qty FROM batches b "
        "JOIN products p ON p.id=b.product_id WHERE b.qty>0 AND b.expiry_date<$_today");
    d.top = await db.rawQuery(
        "SELECT si.name, SUM(si.qty) q FROM sale_items si JOIN sales s ON s.id=si.sale_id "
        "WHERE s.voided=0 AND s.created_at>=date('now','-30 days') "
        "GROUP BY si.product_id ORDER BY q DESC LIMIT 5");
    d.recent = await db.rawQuery(
        "SELECT id,total,created_at,voided FROM sales ORDER BY id DESC LIMIT 10");
    return d;
  }
}
