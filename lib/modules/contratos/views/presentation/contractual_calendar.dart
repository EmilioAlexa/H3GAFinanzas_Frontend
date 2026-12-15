const maxContractMonths = 32767;

int? contractualPeriodMonths(String period) {
  final match = RegExp(r'^([1-9]\d*)\s+mes(?:es)?$', caseSensitive: false)
      .firstMatch(period.trim());
  final months = match == null ? null : int.tryParse(match[1]!);
  return months != null && months <= maxContractMonths ? months : null;
}

/// Civil calendar arithmetic shared only by the contractual form and detail.
DateTime? contractualMinimumEnd(DateTime start, String period) {
  final months = contractualPeriodMonths(period);
  if (months == null) return null;
  final target = DateTime.utc(start.year, start.month + months);
  final lastDay = DateTime.utc(target.year, target.month + 1, 0).day;
  final end = DateTime.utc(
          target.year, target.month, start.day > lastDay ? lastDay : start.day)
      .subtract(const Duration(days: 1));
  return end.year <= 9999 ? end : null;
}

bool contractualDayBefore(DateTime date, DateTime minimum) =>
    DateTime.utc(date.year, date.month, date.day)
        .isBefore(DateTime.utc(minimum.year, minimum.month, minimum.day));
