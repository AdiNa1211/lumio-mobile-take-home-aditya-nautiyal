/// Small, explicit phone-number rules for the regions this app meets.
/// A production app would use libphonenumber; this keeps the matching rules
/// readable and testable.
class Region {
  const Region(this.iso, this.callingCode, this.patterns, this.groups);

  final String iso;
  final String callingCode;

  /// Valid national significant numbers (no trunk 0).
  final List<RegExp> patterns;

  /// Digit groups for display, picked by the NSN's first digit.
  final List<int> Function(String nsn) groups;

  bool isValid(String nsn) => patterns.any((p) => p.hasMatch(nsn));
}

final Region uae = Region('AE', '971', [
  RegExp(r'^5[024568]\d{7}$'),
  RegExp(r'^[2-46-79]\d{7}$'),
], (nsn) => nsn.startsWith('5') ? [2, 3, 4] : [1, 3, 4]);

final List<Region> knownRegions = [
  uae,
  Region('EG', '20', [
    RegExp(r'^1[0125]\d{8}$'),
    RegExp(r'^2\d{8}$'),
  ], (nsn) => nsn.startsWith('1') ? [3, 3, 4] : [1, 4, 4]),
  Region('SA', '966', [
    RegExp(r'^5\d{8}$'),
    RegExp(r'^1\d{7}$'),
  ], (nsn) => nsn.startsWith('5') ? [2, 3, 4] : [2, 3, 3]),
  Region('IN', '91', [RegExp(r'^[6-9]\d{9}$')], (_) => [5, 5]),
  // No UK area code starts 010, so Egyptian 010... mobiles stay unique.
  Region('GB', '44', [
    RegExp(r'^7\d{9}$'),
    RegExp(r'^(1[1-9]|2\d)\d{8}$'),
  ], (_) => [4, 6]),
];

/// Normalises numbers as people type them into E.164, or returns null when
/// a number can't be pinned to one country. Matching is then exact on the
/// E.164 string, never on the last N digits: "+966 50 555 0104" and
/// "+971 50 555 0104" share a tail but are different people.
class PhoneNumbers {
  PhoneNumbers({Region? home}) : home = home ?? uae;

  final Region home;

  String? toE164(String raw) {
    final trimmed = raw.trim();
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return null;

    if (trimmed.startsWith('+')) return _international(digits);
    if (digits.startsWith('00')) return _international(digits.substring(2));
    if (digits.startsWith('0')) return _national(digits.substring(1));
    // No prefix at all: only accept it if it is a valid home number.
    return home.isValid(digits) ? '+${home.callingCode}$digits' : null;
  }

  String? _international(String digits) {
    final region = _regionFor(digits);
    if (region == null) {
      // Unknown country: keep it if the length is plausible for E.164.
      return digits.length >= 8 && digits.length <= 15 ? '+$digits' : null;
    }
    var nsn = digits.substring(region.callingCode.length);
    // "+971 (0)50 ..." style: drop a trunk 0 written after the country code.
    if (nsn.startsWith('0')) nsn = nsn.substring(1);
    return region.isValid(nsn) ? '+${region.callingCode}$nsn' : null;
  }

  /// A number written with a trunk 0. Dialled from the home region it means
  /// a home number. If it isn't valid there, accept it as another country's
  /// local format only when exactly one known region says it is valid
  /// (for example an Egyptian mobile saved as 010...).
  String? _national(String nsn) {
    if (home.isValid(nsn)) return '+${home.callingCode}$nsn';
    final candidates = [
      for (final r in knownRegions)
        if (r != home && r.isValid(nsn)) r,
    ];
    return candidates.length == 1
        ? '+${candidates.single.callingCode}$nsn'
        : null;
  }

  static Region? _regionFor(String digits) {
    Region? best;
    for (final r in knownRegions) {
      if (digits.startsWith(r.callingCode) &&
          (best == null || r.callingCode.length > best.callingCode.length)) {
        best = r;
      }
    }
    return best;
  }

  /// "+971505550101" -> "+971 50 555 0101". Unknown shapes stay as given.
  static String format(String e164) {
    if (!e164.startsWith('+')) return e164;
    final digits = e164.substring(1);
    final region = _regionFor(digits);
    if (region == null) return e164;
    final nsn = digits.substring(region.callingCode.length);
    if (!region.isValid(nsn)) return e164;
    final parts = <String>[];
    var i = 0;
    for (final g in region.groups(nsn)) {
      if (i >= nsn.length) break;
      final end = i + g > nsn.length ? nsn.length : i + g;
      parts.add(nsn.substring(i, end));
      i = end;
    }
    if (i < nsn.length) parts.add(nsn.substring(i));
    return '+${region.callingCode} ${parts.join(' ')}';
  }
}

/// Builds E.164 -> name. Top-level so it can run in a background isolate.
/// The first contact wins when two share a number, so results are stable.
Map<String, String> buildPhoneIndex(List<(String, List<String>)> contacts) {
  final phones = PhoneNumbers();
  final index = <String, String>{};
  for (final (name, numbers) in contacts) {
    for (final raw in numbers) {
      final e164 = phones.toE164(raw);
      if (e164 != null) index.putIfAbsent(e164, () => name);
    }
  }
  return index;
}
