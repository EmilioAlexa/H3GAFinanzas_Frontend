import 'package:flutter/material.dart';
import 'contract_state_change.dart';

enum FollowupFieldKind {
  date,
  money,
  percent,
  integer,
  text,
  provider,
  modality
}

class FollowupField {
  const FollowupField(this.key, this.label, this.kind);
  final String key, label;
  final FollowupFieldKind kind;
}

const _datesApd = [
  FollowupField('fecha_alta', 'Fecha de alta', FollowupFieldKind.date),
  FollowupField('fecha_baja', 'Fecha de baja', FollowupFieldKind.date),
  FollowupField(
      'fecha_reingreso', 'Fecha de reingreso', FollowupFieldKind.date),
  FollowupField(
      'fecha_alta_reingreso', 'Alta por reingreso', FollowupFieldKind.date),
  FollowupField(
      'fecha_baja_reingreso', 'Baja por reingreso', FollowupFieldKind.date),
  FollowupField('fecha_solicitud_recursos', 'Solicitud de recursos',
      FollowupFieldKind.date),
  FollowupField(
      'fecha_reflejo_recursos', 'Reflejo de recursos', FollowupFieldKind.date),
  FollowupField('fecha_cobro_cliente', 'Fecha de cobro al cliente',
      FollowupFieldKind.date),
];
const followupFields = <String, List<FollowupField>>{
  'APD': [
    FollowupField(
        'proveedor_id', 'Proveedor de alta/baja', FollowupFieldKind.provider),
    FollowupField(
        'modalidad_apd_id', 'Modalidad APD', FollowupFieldKind.modality),
    ..._datesApd,
    FollowupField('monto_recurso_cliente',
        'Cantidad recibida — histórico contractual', FollowupFieldKind.money),
    FollowupField(
        'porcentaje_cobro', 'Porcentaje de cobro', FollowupFieldKind.percent),
    FollowupField('monto_cobro_esperado', 'Cobro estimado del seguimiento',
        FollowupFieldKind.money),
    FollowupField('observaciones', 'Observaciones del seguimiento',
        FollowupFieldKind.text),
  ],
  'M10': [
    FollowupField(
        'fecha_inicio_tramite', 'Inicio del trámite', FollowupFieldKind.date),
    FollowupField('fecha_tramite_pago', 'Fecha de trámite de pago',
        FollowupFieldKind.date),
    FollowupField('monto_pago_inscripcion', 'Importe de inscripción acordado',
        FollowupFieldKind.money),
    FollowupField('observaciones', 'Observaciones del seguimiento',
        FollowupFieldKind.text),
  ],
  'M40': [
    FollowupField(
        'fecha_inicio', 'Inicio del seguimiento M40', FollowupFieldKind.date),
    FollowupField(
        'fecha_fin', 'Fin del seguimiento M40', FollowupFieldKind.date),
    FollowupField('observaciones', 'Observaciones del seguimiento',
        FollowupFieldKind.text),
  ],
  'M40R': [
    FollowupField(
        'fecha_solicitud', 'Fecha de solicitud', FollowupFieldKind.date),
    FollowupField('fecha_inicio_retroactivo', 'Inicio del período retroactivo',
        FollowupFieldKind.date),
    FollowupField('fecha_fin_retroactivo', 'Fin del período retroactivo',
        FollowupFieldKind.date),
    FollowupField(
        'meses_retroactivos', 'Meses retroactivos', FollowupFieldKind.integer),
    FollowupField('monto_estimado', 'Importe retroactivo estimado',
        FollowupFieldKind.money),
    FollowupField('monto_confirmado', 'Importe retroactivo confirmado',
        FollowupFieldKind.money),
    FollowupField('observaciones', 'Observaciones del seguimiento',
        FollowupFieldKind.text),
  ],
};

/// Holds persisted values and sends only explicit changes. Empty optional inputs
/// become null; zero remains zero. It never computes a debt or a payment.
class ContractFollowupDraft {
  final controllers = <String, TextEditingController>{};
  final reason = TextEditingController();
  Map<String, dynamic>? snapshot;
  Map<String, Object?> initial = {};
  Map<String, Object?>? _request;
  String? _fingerprint;
  int? provider;
  int? apdModality;
  void initialize(Map<String, dynamic> data, {bool force = false}) {
    if (!force &&
        snapshot != null &&
        (snapshot!['version'] == data['version'] || dirty)) {
      return;
    }
    snapshot = data;
    initial = Map<String, Object?>.from(data['valores'] as Map);
    provider = initial['proveedor_id'] as int?;
    apdModality = initial['modalidad_apd_id'] as int?;
    for (final field
        in followupFields[data['modalidad']] ?? <FollowupField>[]) {
      if ([FollowupFieldKind.provider, FollowupFieldKind.modality]
          .contains(field.kind)) {
        continue;
      }
      (controllers[field.key] ??= TextEditingController()).text =
          initial[field.key]?.toString() ?? '';
    }
    reason.clear();
    _request = null;
    _fingerprint = null;
  }

  Map<String, Object?> get changes {
    if (snapshot == null) return {};
    final allowed = Set<String>.from(snapshot!['campos_editables'] as List);
    final values = <String, Object?>{};
    for (final f
        in followupFields[snapshot!['modalidad']] ?? <FollowupField>[]) {
      if (!allowed.contains(f.key)) continue;
      Object? value;
      if (f.kind == FollowupFieldKind.provider) {
        value = provider;
      } else if (f.kind == FollowupFieldKind.modality) {
        value = apdModality;
      } else {
        final text = controllers[f.key]!.text.trim();
        value = text.isEmpty ? null : text;
        if (value != null && f.kind == FollowupFieldKind.integer) {
          value = int.tryParse(text) ?? text;
        }
        if (value != null &&
            [FollowupFieldKind.money, FollowupFieldKind.percent]
                .contains(f.kind) &&
            RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(text)) {
          final parts = text.split('.');
          value =
              '${parts.first.replaceFirst(RegExp(r'^0+(?=\d)'), '')}.${(parts.length == 1 ? '' : parts.last).padRight(2, '0')}';
        }
      }
      if (value != initial[f.key]) values[f.key] = value;
    }
    return values;
  }

  bool get dirty => changes.isNotEmpty;
  Map<String, Object?> payload() {
    final fingerprint =
        '${snapshot!['version']}|$changes|${reason.text.trim()}';
    if (_request == null || _fingerprint != fingerprint) {
      _fingerprint = fingerprint;
      _request = {
        'solicitud_id': ContractStateChange(state: '', reason: null).requestId,
        'version': snapshot!['version'],
        'motivo': reason.text.trim(),
        ...changes
      };
    }
    return _request!;
  }

  void reject() {
    if (snapshot != null) initialize(snapshot!, force: true);
  }

  void dispose() {
    for (final controller in controllers.values) {
      controller.dispose();
    }
    reason.dispose();
  }
}
