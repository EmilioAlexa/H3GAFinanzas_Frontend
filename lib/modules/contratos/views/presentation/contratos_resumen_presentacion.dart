import 'package:decimal/decimal.dart';

import '../../models/contrato_model.dart';

/// Read-only summary for the main contracts screen, before its table filters.
class ContratosResumenPresentacion {
  const ContratosResumenPresentacion._({
    required this.activos,
    required this.porFinalizar,
    required this.saldoPorCobrarProgramado,
  });

  factory ContratosResumenPresentacion.fromContracts(
    List<ContratoModel> contracts, {
    Map<String, dynamic>? resumen,
  }) {
    // Match the catalog name, as the existing NestJS dashboard does. IDs vary
    // between environments; payment and tracking states are unrelated.
    final active = contracts.where((c) => c.estadoNombre == 'Activo').toList();
    int? endingSoon;
    Decimal? value;
    // Only NestJS establishes term and balance rules. Keep the active counter's
    // original source, and withhold summaries if the two snapshots disagree.
    if (_count(resumen?['contratos_activos_evaluados']) == active.length) {
      final ending = resumen?['por_finalizar'];
      if (ending is Map && ending['completo'] == true) {
        final evaluable = _count(ending['contratos_evaluables']);
        final unknown = _count(ending['contratos_sin_fecha_verificable']);
        final indefinite = _count(ending['indefinidos_sin_termino']);
        final notApplicable = _count(ending['no_aplica']);
        final count = _count(ending['cantidad']);
        if (evaluable != null &&
            unknown == 0 &&
            indefinite != null &&
            notApplicable != null &&
            count != null &&
            count <= evaluable &&
            evaluable + indefinite + notApplicable == active.length) {
          endingSoon = count;
        }
      }
      final amount = resumen?['saldo_por_cobrar_programado'];
      if (amount is Map &&
          amount['completo'] == true &&
          amount['moneda'] == 'MXN' &&
          _count(amount['obligaciones_no_evaluables']) == 0) {
        final scheduled = _count(amount['obligaciones_programadas']);
        final evaluable = _count(amount['obligaciones_evaluables']);
        final cancelled = _count(amount['obligaciones_canceladas']);
        final positive = _count(amount['obligaciones_con_saldo']);
        final raw = amount['total_calculado'];
        if (evaluable != null &&
            cancelled != null &&
            scheduled == evaluable + cancelled &&
            positive != null &&
            positive <= evaluable &&
            raw is String &&
            RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(raw)) {
          final parsed = Decimal.tryParse(raw);
          if (parsed != null && (parsed > Decimal.zero) == (positive > 0)) {
            value = parsed;
          }
        }
      }
    }

    return ContratosResumenPresentacion._(
      activos: active.length,
      porFinalizar: endingSoon,
      saldoPorCobrarProgramado: value,
    );
  }

  final int activos;
  final int? porFinalizar;
  final Decimal? saldoPorCobrarProgramado;

  static int? _count(dynamic value) =>
      value is int && value >= 0 ? value : null;
}
