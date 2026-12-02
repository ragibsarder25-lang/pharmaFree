import 'package:flutter/material.dart';

void toast(BuildContext c, String msg) {
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

String errText(Object e) => e.toString().replaceFirst('Exception: ', '');
String money(num v) => v.toStringAsFixed(2);
