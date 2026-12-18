import 'package:decimal/decimal.dart';

import '../../../core/network/finanzas_api.dart';
import '../../../core/utils/financial_date_format.dart';

String describeConfigurationEvent(
  Map<String, dynamic> event, {
  required Map<int, String> concepts,
  required Map<String, String> receivers,
}) {
  final user = apiMap(event['usuarios']);
  final actor = [
    user['nombre'],
    user['apellido_paterno'],
    user['apellido_materno']
  ].whereType<String>().where((part) => part.trim().isNotEmpty).join(' ');
  final header = [
    FinancialDateFormat.instant(event['fecha_cambio']),
    if (actor.isNotEmpty) actor,
  ].join(' · ');
  if (event['accion'] == 'reconfigurar_pago') {
    final result =
        apiMap(apiMap(event['configuracion_nueva'])['aplicacion_pago']);
    final description = switch (result['estado']) {
      'actualizado' =>
        'Se recalculó la distribución pendiente del pago seleccionado.',
      'sin_cambios' => 'La distribución del pago seleccionado ya coincidía.',
      'solo_futuros' =>
        'Se conservó el pago seleccionado. ${apiText(result['motivo'])}',
      _ => 'Se revisó la distribución del pago seleccionado.',
    };
    return '$description\n$header';
  }
  if (event['accion'] != 'actualizar') {
    return 'Evento de configuración registrado.\n$header';
  }
  final before = _byConcept(event['configuracion_anterior']);
  final after = _byConcept(event['configuracion_nueva']);
  if (before == null || after == null) {
    return 'Se guardó la configuración.\n$header';
  }

  String receiver(Map<String, dynamic> row) {
    final id = apiText(row['receptor_dispersion_id']);
    return id.isEmpty
        ? 'Sin receptor individual'
        : receivers[id] ?? 'Receptor registrado';
  }

  final changes = <String>[];
  for (final id in {...before.keys, ...after.keys}) {
    final old = before[id];
    final next = after[id];
    final snapshot = apiText(old?['concepto']);
    final name =
        snapshot.isNotEmpty ? snapshot : concepts[id] ?? 'Concepto registrado';
    final oldPercentage = Decimal.tryParse(apiText(old?['porcentaje']));
    final newPercentage = Decimal.tryParse(apiText(next?['valor']));
    if (old == null) {
      changes.add(
          'Se agregó $name.${newPercentage == null ? '' : ' Porcentaje $newPercentage %.'}');
    } else if (next == null) {
      changes.add(
          'Se retiró $name.${oldPercentage == null ? '' : ' Porcentaje anterior $oldPercentage %.'}');
    } else {
      if (oldPercentage != null &&
          newPercentage != null &&
          oldPercentage != newPercentage) {
        changes.add(
            'Se actualizó el porcentaje de $name.\nAnterior $oldPercentage % · Nuevo $newPercentage %');
      }
      if (apiText(old['receptor_dispersion_id']) !=
          apiText(next['receptor_dispersion_id'])) {
        changes.add(
            'Se actualizó el receptor de $name.\nAnterior ${receiver(old)} · Nuevo ${receiver(next)}');
      }
    }
  }
  if (changes.isEmpty) changes.add('Se guardó la configuración de comisiones.');
  return [...changes, header].join('\n');
}

Map<int, Map<String, dynamic>>? _byConcept(Object? value) {
  if (value is! List) return null;
  final rows = value.map(apiMap).toList();
  if (rows.any((row) => row['concepto_id'] is! int)) return null;
  return {for (final row in rows) row['concepto_id'] as int: row};
}
