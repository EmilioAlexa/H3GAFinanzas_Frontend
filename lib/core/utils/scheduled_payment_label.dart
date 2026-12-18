String scheduledPaymentLabel({
  required int? number,
  int? total,
  String? service,
  String? collectionType,
}) {
  if (number == null || number < 1) return 'Sin pago programado';

  final type = collectionType?.trim().toLowerCase().replaceAll('ú', 'u');
  final noTypeSpecified = type == null || type.isEmpty;
  final modality = service?.trim().toUpperCase();
  final monthly = type == 'mensual' ||
      type == 'mensualidad' ||
      type == 'mensualidades' ||
      (noTypeSpecified &&
          const {'M10', 'M40', 'MODALIDAD 10', 'MODALIDAD 40'}
              .contains(modality));
  if (number == 1 &&
      (total == null || total == 1) &&
      (type == 'pago unico' ||
          type == 'unico' ||
          (noTypeSpecified && !monthly && total == 1))) {
    return 'Pago único';
  }
  final prefix = monthly ? 'Mensualidad' : 'Pago';
  return total != null && total >= number
      ? '$prefix $number de $total'
      : '$prefix $number';
}
