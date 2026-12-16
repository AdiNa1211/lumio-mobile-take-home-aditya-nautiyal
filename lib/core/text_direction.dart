import 'package:flutter/widgets.dart';

final _rtlChars = RegExp(r'[֐-ࣿיִ-﷿ﹰ-﻿]');

/// Picks the direction from the first strong character, like most chat apps.
TextDirection textDirectionFor(String text) {
  for (final rune in text.runes) {
    final c = String.fromCharCode(rune);
    if (_rtlChars.hasMatch(c)) return TextDirection.rtl;
    if (RegExp(r'[A-Za-z]').hasMatch(c)) return TextDirection.ltr;
  }
  return TextDirection.ltr;
}
