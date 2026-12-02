import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class Db {
  static late Database db;

  static Future<void> init() async {
    final path = join(await getDatabasesPath(), 'pharmacy.db');
    db = await openDatabase(
      path,
      version: 1,
      onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
      onCreate: (d, v) async {
        final b = d.batch();
        b.execute('''CREATE TABLE products(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          barcode TEXT UNIQUE NOT NULL,
          name TEXT NOT NULL,
          generic_name TEXT DEFAULT '',
          manufacturer TEXT DEFAULT '',
          price REAL NOT NULL DEFAULT 0,
          tax_rate REAL NOT NULL DEFAULT 0,
          reorder_level INTEGER NOT NULL DEFAULT 10,
          requires_rx INTEGER NOT NULL DEFAULT 0,
          controlled INTEGER NOT NULL DEFAULT 0)''');
        b.execute('''CREATE TABLE batches(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          product_id INTEGER NOT NULL REFERENCES products(id),
          batch_no TEXT,
          expiry_date TEXT NOT NULL,
          qty INTEGER NOT NULL,
          cost REAL NOT NULL DEFAULT 0,
          supplier TEXT,
          received_at TEXT DEFAULT CURRENT_TIMESTAMP)''');
        b.execute('''CREATE TABLE sales(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          created_at TEXT DEFAULT CURRENT_TIMESTAMP,
          subtotal REAL, tax REAL, discount REAL, total REAL,
          payment TEXT, customer TEXT, doctor TEXT, rx_no TEXT,
          voided INTEGER DEFAULT 0)''');
        b.execute('''CREATE TABLE sale_items(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          sale_id INTEGER NOT NULL REFERENCES sales(id),
          product_id INTEGER NOT NULL,
          batch_id INTEGER NOT NULL,
          name TEXT, qty INTEGER, price REAL, cost REAL, tax_rate REAL)''');
        b.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT)');
        b.execute('CREATE INDEX idx_batches_prod ON batches(product_id, expiry_date)');
        b.insert('settings', {'key': 'owner_pin', 'value': '1234'});
        b.insert('settings', {'key': 'store_name', 'value': 'My Pharmacy'});
        await b.commit(noResult: true);
      },
    );
  }
}
