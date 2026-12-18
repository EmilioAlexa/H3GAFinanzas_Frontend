import 'package:intl/intl.dart';

abstract final class FinancialDateFormat {
  static final _date = DateFormat('dd/MM/yyyy');
  static final _dateTime = DateFormat("dd/MM/yyyy · HH:mm 'h'");

  // Cancún uses UTC-05 year-round for the periods covered by the system.
  static String instant(Object? value) {
    final local = _cancun(value);
    return local == null ? 'No registrado' : _dateTime.format(local);
  }

  static DateTime? _cancun(Object? value) {
    if (value is DateTime) {
      return value.toUtc().subtract(const Duration(hours: 5));
    }
    final raw = value?.toString() ?? '';
    if (!RegExp(r'T.*(Z|[+-]\d{2}:?\d{2})$', caseSensitive: false)
        .hasMatch(raw)) {
      return null;
    }
    final parsed = DateTime.tryParse(raw);
    return parsed?.toUtc().subtract(const Duration(hours: 5));
  }

  static String civil(DateTime value) => _date.format(value);

  static String cutPeriod(Object? start, Object? exclusiveEnd) {
    final from = _cancun(start);
    final to = _cancun(exclusiveEnd)?.subtract(const Duration(days: 1));
    return from == null || to == null
        ? 'Período no registrado'
        : 'Del ${civil(from)} al ${civil(to)}';
  }
}
