import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/modules/contratos/models/contrato_model.dart';
import 'package:h3ga_finanzas/modules/contratos/views/presentation/contratos_resumen_presentacion.dart';

void main() {
  test('active counter keeps its original catalog-based source', () {
    final result = ContratosResumenPresentacion.fromContracts([
      _contract(),
      _contract(),
      for (final state in [
        'Borrador',
        'Pendiente de aprobación',
        'Finalizado',
        'Cancelado'
      ])
        _contract(state: state),
    ]);
    expect(result.activos, 2);
  });
  test(
      'missing server summary never falls back to local term or price estimates',
      () {
    final result = ContratosResumenPresentacion.fromContracts([_contract()]);
    expect(result.porFinalizar, isNull);
    expect(result.saldoPorCobrarProgramado, isNull);
  });
  test('complete server coverage supplies the ending count', () {
    final result = ContratosResumenPresentacion.fromContracts([_contract()],
        resumen: _remote());
    expect(result.porFinalizar, 1);
    expect(result.saldoPorCobrarProgramado, isNull);
  });
  test('partial server count is not presented as a total', () {
    final json = _remote();
    json['por_finalizar'] = {
      'cantidad': 1,
      'completo': false,
      'contratos_evaluables': 1,
      'contratos_sin_fecha_verificable': 1
    };
    final result = ContratosResumenPresentacion.fromContracts([_contract()],
        resumen: json);
    expect(result.porFinalizar, isNull);
  });
  test('APD exclusions and explicitly indefinite terms do not count as missing',
      () {
    final json = _remote();
    json['contratos_activos_evaluados'] = 3;
    json['por_finalizar'] = {
      'cantidad': 1,
      'completo': true,
      'contratos_evaluables': 1,
      'contratos_sin_fecha_verificable': 0,
      'indefinidos_sin_termino': 1,
      'no_aplica': 1
    };
    expect(
        ContratosResumenPresentacion.fromContracts(
                [_contract(), _contract(), _contract()],
                resumen: json)
            .porFinalizar,
        1);
  });
  test(
      'contradictory or incomplete coverage is rejected even if marked complete',
      () {
    for (final ending in [
      {
        'cantidad': 2,
        'completo': true,
        'contratos_evaluables': 1,
        'contratos_sin_fecha_verificable': 0,
        'indefinidos_sin_termino': 0,
        'no_aplica': 0
      },
      {
        'cantidad': 1,
        'completo': true,
        'contratos_evaluables': 1,
        'contratos_sin_fecha_verificable': 1,
        'indefinidos_sin_termino': 0,
        'no_aplica': 0
      },
      {'cantidad': 1, 'completo': true},
    ]) {
      final json = _remote()..['por_finalizar'] = ending;
      expect(
          ContratosResumenPresentacion.fromContracts([_contract()],
                  resumen: json)
              .porFinalizar,
          isNull);
    }
  });
  test('summary and list snapshots must agree on active portfolio size', () {
    final result = ContratosResumenPresentacion.fromContracts(
        [_contract(), _contract()],
        resumen: _remote());
    expect(result.activos, 2);
    expect(result.porFinalizar, isNull);
    expect(result.saldoPorCobrarProgramado, isNull);
  });
  test('verified MXN monetary response preserves Decimal precision', () {
    final json = _remote()
      ..['saldo_por_cobrar_programado'] = {
        'total_calculado': '9999999999999.99',
        'moneda': 'MXN',
        'completo': true,
        'obligaciones_programadas': 2,
        'obligaciones_evaluables': 1,
        'obligaciones_con_saldo': 1,
        'obligaciones_canceladas': 1,
        'obligaciones_no_evaluables': 0,
      };
    expect(
        ContratosResumenPresentacion.fromContracts([_contract()], resumen: json)
            .saldoPorCobrarProgramado,
        Decimal.parse('9999999999999.99'));
  });
  for (final raw in ['-1.00', '1e4', '10.001', 'not a price', 12.5]) {
    test('rejects malformed or unsupported price $raw', () {
      final json = _remote()
        ..['saldo_por_cobrar_programado'] = {
          'total_calculado': raw,
          'moneda': 'MXN',
          'completo': true,
          'obligaciones_programadas': 1,
          'obligaciones_evaluables': 1,
          'obligaciones_con_saldo': 1,
          'obligaciones_canceladas': 0,
          'obligaciones_no_evaluables': 0,
        };
      expect(
          ContratosResumenPresentacion.fromContracts([_contract()],
                  resumen: json)
              .saldoPorCobrarProgramado,
          isNull);
    });
  }
  test('partial sums and currency mismatches stay neutral', () {
    for (final overrides in [
      {'completo': false},
      {'obligaciones_no_evaluables': 1},
      {'obligaciones_evaluables': 0},
      {'moneda': 'USD'},
    ]) {
      final json = _remote()
        ..['saldo_por_cobrar_programado'] = {
          'total_calculado': '100.00',
          'moneda': 'MXN',
          'completo': true,
          'obligaciones_programadas': 1,
          'obligaciones_evaluables': 1,
          'obligaciones_con_saldo': 1,
          'obligaciones_canceladas': 0,
          'obligaciones_no_evaluables': 0,
          ...overrides,
        };
      expect(
          ContratosResumenPresentacion.fromContracts([_contract()],
                  resumen: json)
              .saldoPorCobrarProgramado,
          isNull);
    }
  });
  test('empty portfolio uses exact zeros from a complete server response', () {
    final json = _remote()..['contratos_activos_evaluados'] = 0;
    json['por_finalizar'] = {
      'cantidad': 0,
      'completo': true,
      'contratos_evaluables': 0,
      'contratos_sin_fecha_verificable': 0,
      'indefinidos_sin_termino': 0,
      'no_aplica': 0
    };
    json['saldo_por_cobrar_programado'] = {
      'total_calculado': '0.00',
      'moneda': 'MXN',
      'completo': true,
      'obligaciones_programadas': 0,
      'obligaciones_evaluables': 0,
      'obligaciones_con_saldo': 0,
      'obligaciones_canceladas': 0,
      'obligaciones_no_evaluables': 0
    };
    final result =
        ContratosResumenPresentacion.fromContracts([], resumen: json);
    expect(result.activos, 0);
    expect(result.porFinalizar, 0);
    expect(result.saldoPorCobrarProgramado, Decimal.zero);
  });
}

Map<String, dynamic> _remote() => {
      'contratos_activos_evaluados': 1,
      'por_finalizar': {
        'cantidad': 1,
        'completo': true,
        'contratos_evaluables': 1,
        'contratos_sin_fecha_verificable': 0,
        'indefinidos_sin_termino': 0,
        'no_aplica': 0
      },
      'saldo_por_cobrar_programado': {
        'total_calculado': '0.00',
        'moneda': 'MXN',
        'completo': false,
        'obligaciones_programadas': 1,
        'obligaciones_evaluables': 0,
        'obligaciones_con_saldo': 0,
        'obligaciones_canceladas': 0,
        'obligaciones_no_evaluables': 1
      },
    };
ContratoModel _contract({String state = 'Activo'}) => ContratoModel.fromJson({
      'id': 'contract',
      'cliente_id': 'client',
      'servicio_id': 72,
      'asesor_id': 'advisor',
      'folio': 'FOLIO',
      'fecha_contrato': '2025-01-01',
      'creado_en': '2025-01-01T15:00:00Z',
      'estado_contrato_id': 108,
      'estados_contratos': {'nombre': state},
      'seguimiento_m40': {
        'fecha_fin': '2026-12-15',
        'monto_mensual': '1500.25',
        'cantidad_meses': 12
      },
    });
