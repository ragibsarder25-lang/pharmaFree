class Gs1 {
  String? gtin, expiry, batch;
}

String _expiry(String yymmdd) {
  final y = 2000 + int.parse(yymmdd.substring(0, 2));
  final m = int.parse(yymmdd.substring(2, 4));
  var d = int.parse(yymmdd.substring(4, 6));
  if (d == 0) d = DateTime(y, m + 1, 0).day; // 00 = last day of month
  return '$y-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
}

void _apply(Gs1 g, String ai, String v) {
  if (ai == '01' && v.length >= 14) g.gtin = v.substring(0, 14);
  if (ai == '17' && v.length >= 6) g.expiry = _expiry(v.substring(0, 6));
  if (ai == '10') g.batch = v;
}

/// Parses GS1 strings: (01)GTIN (17)expiry YYMMDD (10)batch
/// Plain EAN/UPC codes return an empty result.
Gs1 parseGS1(String raw) {
  final out = Gs1();
  final s = raw.replaceFirst(RegExp(r'^\]d2', caseSensitive: false), '');

  // Human-readable form: (01)123...(17)250131(10)ABC
  if (s.startsWith('(')) {
    for (final m in RegExp(r'\((\d{2})\)([^(]+)').allMatches(s)) {
      _apply(out, m[1]!, m[2]!);
    }
    return out;
  }

  // Raw form: must start with 01 + 14 digits, otherwise it's a normal barcode
  if (!RegExp(r'^01\d{14}').hasMatch(s)) return out;

  var i = 0;
  while (i + 2 <= s.length) {
    final ai = s.substring(i, i + 2);
    if (ai == '01' && i + 16 <= s.length) {
      out.gtin = s.substring(i + 2, i + 16);
      i += 16;
    } else if (ai == '17' && i + 8 <= s.length) {
      out.expiry = _expiry(s.substring(i + 2, i + 8));
      i += 8;
    } else if (ai == '10' || ai == '21') {
      var end = s.indexOf('\x1d', i + 2);
      if (end < 0) end = s.length;
      if (ai == '10') out.batch = s.substring(i + 2, end);
      i = end + 1;
    } else {
      break;
    }
  }
  return out;
}
