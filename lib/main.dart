import 'package:flutter/material.dart';
import 'db.dart';
import 'screens/dashboard.dart';
import 'screens/receive.dart';
import 'screens/sell.dart';
import 'screens/stock.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Db.init();
  runApp(const PharmaApp());
}

class PharmaApp extends StatelessWidget {
  const PharmaApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Pharmacy POS',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFF00A877),
          useMaterial3: true,
        ),
        home: const Home(),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int i = 0;

  // Only the current tab is built, so only one camera is open at a time.
  Widget get page {
    switch (i) {
      case 0:
        return const SellScreen();
      case 1:
        return const ReceiveScreen();
      case 2:
        return const StockScreen();
      default:
        return const DashboardScreen();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Pharmacy POS')),
        body: SafeArea(child: page),
        bottomNavigationBar: NavigationBar(
          selectedIndex: i,
          onDestinationSelected: (v) => setState(() => i = v),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.point_of_sale), label: 'Sell'),
            NavigationDestination(icon: Icon(Icons.move_to_inbox), label: 'Receive'),
            NavigationDestination(icon: Icon(Icons.inventory_2), label: 'Stock'),
            NavigationDestination(icon: Icon(Icons.lock), label: 'Owner'),
          ],
        ),
      );
}
