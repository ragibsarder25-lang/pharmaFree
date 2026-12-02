import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class ScannerView extends StatefulWidget {
  final void Function(String code) onScan;
  const ScannerView({super.key, required this.onScan});

  @override
  State<ScannerView> createState() => _ScannerViewState();
}

class _ScannerViewState extends State<ScannerView> {
  final _controller = MobileScannerController(formats: const [
    BarcodeFormat.ean13,
    BarcodeFormat.ean8,
    BarcodeFormat.upcA,
    BarcodeFormat.upcE,
    BarcodeFormat.code128,
    BarcodeFormat.code39,
    BarcodeFormat.qrCode,
    BarcodeFormat.dataMatrix,
  ]);
  String _last = '';
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);

  void _onDetect(BarcodeCapture cap) {
    for (final b in cap.barcodes) {
      final v = b.rawValue;
      if (v == null || v.isEmpty) continue;
      final now = DateTime.now();
      // Same code held in view = ignore. Move away ~1.5s to rescan it.
      final dup = v == _last && now.difference(_lastAt).inMilliseconds < 1500;
      _last = v;
      _lastAt = now;
      if (dup) return;
      HapticFeedback.mediumImpact();
      widget.onScan(v);
      return;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      MobileScanner(
        controller: _controller,
        onDetect: _onDetect,
      ),
      Positioned(
        right: 4,
        top: 4,
        child: IconButton(
          color: Colors.white,
          icon: const Icon(Icons.flashlight_on),
          onPressed: () => _controller.toggleTorch(),
        ),
      ),
    ]);
  }
}

/// Full-screen scanner that returns the scanned code via Navigator.pop
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  bool _done = false;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Scan barcode')),
        body: ScannerView(onScan: (c) {
          if (_done) return;
          _done = true;
          Navigator.pop(context, c);
        }),
      );
}
