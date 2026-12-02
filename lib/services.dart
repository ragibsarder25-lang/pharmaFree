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

  static Future<void> voidSale(int saleId) => 
