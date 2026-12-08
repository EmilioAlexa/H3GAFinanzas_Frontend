/// Civil calendar arithmetic shared only by the contractual form and detail.
DateTime? contractualMinimumEnd(DateTime start, String period) {
  final match = RegExp(r'^([1-9]\d*)\s+mes(?:es)?$', caseSensitive: false)
      .firstMatch(period.trim());
  final months = match == null ? null : int.tryParse(match[1]!);
  if (months == null || months > 32767) return null;
  final target = DateTime.utc(start.year, start.month + months);
  final lastDay = DateTime.utc(target.year, target.month + 1, 0).day;
  return DateTime.utc(
          target.year, target.month, start.day > lastDay ? lastDay : start.day)
      .subtract(const Duration(days: 1));
}

bool contractualDayBefore(DateTime date, DateTime minimum) =>
    DateTime.utc(date.year, date.month, date.day)
        .isBefore(DateTime.utc(minimum.year, minimum.month, minimum.day));
