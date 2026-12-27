import 'package:intl/intl.dart';

/// A currency the user can pick. Amounts are stored as whole minor units
/// (paisa, cents), never as doubles, so totals cannot drift.
class Currency {
  const Currency(this.code, this.symbol, this.name);

  final String code;
  final String symbol;
  final String name;

  /// Every currency shares one scale, so switching never changes amounts.
  static const decimals = 2;
  static const _scale = 100;

  /// Formats minor units, dropping the decimals when they are all zero.
  String format(int minor, {bool compact = false}) {
    final sign = minor < 0 ? '-' : '';
    final value = minor.abs() / _scale;
    final gap = symbol.length > 1 ? ' ' : '';
    if (compact && value >= 10000) {
      return '$sign$symbol$gap${NumberFormat.compact().format(value)}';
    }
    final digits = minor % _scale == 0 ? 0 : decimals;
    final number = NumberFormat.decimalPatternDigits(decimalDigits: digits);
    return '$sign$symbol$gap${number.format(value)}';
  }

  /// Plain text for editing in a form field, e.g. `1250.50`.
  String toInput(int minor) => minor % _scale == 0
      ? '${minor ~/ _scale}'
      : (minor / _scale).toStringAsFixed(decimals);

  /// Parses user input into minor units. Returns null unless it is a
  /// positive amount with no more decimals than the currency allows.
  int? parse(String input) {
    final text = input.trim().replaceAll(',', '');
    final match = RegExp(r'^(\d{0,10})(?:\.(\d*))?$').firstMatch(text);
    if (match == null) return null;
    final whole = match.group(1)!;
    final fraction = match.group(2) ?? '';
    if (whole.isEmpty && fraction.isEmpty) return null;
    if (fraction.length > decimals) return null;
    final padded = fraction.padRight(decimals, '0');
    final minor = (int.tryParse(whole) ?? 0) * _scale +
        (padded.isEmpty ? 0 : int.parse(padded));
    return minor > 0 ? minor : null;
  }

  static const all = [
    Currency('PKR', 'Rs', 'Pakistani Rupee'),
    Currency('USD', '\$', 'US Dollar'),
    Currency('EUR', '€', 'Euro'),
    Currency('GBP', '£', 'British Pound'),
    Currency('INR', '₹', 'Indian Rupee'),
    Currency('AED', 'AED', 'UAE Dirham'),
    Currency('SAR', 'SAR', 'Saudi Riyal'),
    Currency('BDT', '৳', 'Bangladeshi Taka'),
    Currency('CAD', 'CA\$', 'Canadian Dollar'),
    Currency('AUD', 'A\$', 'Australian Dollar'),
    Currency('TRY', '₺', 'Turkish Lira'),
  ];

  static Currency byCode(String? code) =>
      all.firstWhere((c) => c.code == code, orElse: () => all.first);
}
