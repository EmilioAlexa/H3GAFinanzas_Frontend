// Date-only obligations retain their calendar day. Audit/payment instants use
// America/Cancun (UTC-05:00), independently of the browser/device timezone.
String contractDate(DateTime? value, {bool instant = false}) {
  if (value == null) return 'No registrada';
  final date =
      instant ? value.toUtc().subtract(const Duration(hours: 5)) : value;
  final text =
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  return instant
      ? '$text ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')} (Cancún)'
      : text;
}
