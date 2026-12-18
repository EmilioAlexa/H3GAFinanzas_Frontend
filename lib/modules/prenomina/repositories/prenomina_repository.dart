import 'package:decimal/decimal.dart';

import '../../../core/network/finanzas_api.dart';
import '../../../core/utils/financial_date_format.dart';
import '../fixtures/prenomina_demo_fixtures.dart';
import '../models/prenomina_model.dart';
import '../models/prenomina_movement_model.dart';

class PrenominaRepository {
  PrenominaRepository({this.api});
  final FinanzasApi? api;
  Future<List<PrenominaModel>> loadReal() async {
    final records = await api!.list('/finanzas/prenominas');
    final recipients = <PrenominaModel>[];
    for (final record in records) {
      final row = await api!.detail('/finanzas/prenominas/${record['id']}');
      final cut = apiMap(row['cortes_financieros']);
      for (final raw in row['detalle_prenomina'] as List? ?? const []) {
        final detail = apiMap(raw);
        final concept =
            apiText(apiMap(detail['conceptos_dispersion'])['nombre']);
        final person =
            apiMap(detail['clientes_receptor'] ?? detail['usuarios']);
        final receiver = apiMap(detail['receptores_dispersion']);
        final name = [
          apiText(detail['receptor_nombre_snapshot']),
          [
            person['nombre'],
            person['apellido_paterno'],
            person['apellido_materno']
          ].whereType<String>().join(' '),
          apiText(receiver['nombre_externo']),
        ].map((part) => part.trim()).firstWhere((part) => part.isNotEmpty,
            orElse: () => 'Receptor sin nombre histórico');

        recipients.add(PrenominaModel(
            id: '${row['id']}/${detail['id']}',
            backendTotal: Decimal.tryParse(
                apiText(detail['monto_referencial'] ?? detail['monto_total'])),
            cutId: apiText(row['corte_id']),
            cutName: apiText(cut['numero_corte']),
            period: FinancialDateFormat.cutPeriod(
                cut['fecha_inicio'], cut['fecha_fin']),
            createdAt: row['creado_en'] as String?,
            recipientId: apiText(detail['receptor_cliente_id'] ??
                detail['beneficiario_id'] ??
                detail['receptor_dispersion_id']),
            recipient: name,
            position: concept,
            status: apiText(apiMap(row['estados_prenomina'])['nombre']),
            movements: (detail['comisiones'] as List? ?? const []).map((raw) {
              final c = apiMap(raw);
              final payment = apiMap(c['pagos']);
              return PrenominaMovementModel(
                  id: apiText(c['id']),
                  payment: apiText(c['pago_id']),
                  receipt: payment['folio_recibo'] as String?,
                  paidAt: payment['fecha_pago'] as String?,
                  commissionStatus:
                      apiMap(c['estados_comisiones'])['nombre'] as String?,
                  contract: apiText(apiMap(payment['contratos'])['folio']),
                  saleType: concept,
                  percentage: Decimal.parse(apiText(c['valor_aplicado'])),
                  baseAmount: Decimal.parse(apiText(c['monto_base'])),
                  commissionAmount: Decimal.parse(apiText(c['monto_comision'])),
                  status: 'Incluida');
            }).toList()));
      }
    }
    _recipients = recipients;
    return listDemo();
  }

  Future<void> generate(String cutId, String? observations) async {
    await api!.generatePayroll(cutId, observations);
  }

  Future<void> markGenerated(String payrollId) async {
    await api!.payrollAction(payrollId, 'generada');
  }

  Future<void> cancel(String payrollId) async {
    await api!.payrollAction(payrollId, 'cancelar');
  }

  Future<void> reactivate(String payrollId) async {
    await api!.payrollAction(payrollId, 'reactivar');
  }

  Future<void> updateObservations(
    String payrollId, {
    required String? observations,
    required String? expectedObservations,
  }) async {
    await api!.payrollAction(
      payrollId,
      'observaciones',
      observations: observations,
      expectedObservations: expectedObservations,
    );
  }

  List<PrenominaModel> _recipients =
      List<PrenominaModel>.of(PrenominaDemoFixtures.recipients);

  List<PrenominaModel> listDemo() => List.unmodifiable(_recipients);

  List<PrenominaModel> recipientsForCut(String cutId) =>
      List.unmodifiable(_recipients.where((item) => item.cutId == cutId));

  PrenominaModel? findDemo(String id) {
    for (final item in _recipients) {
      if (item.id == id) return item;
    }
    return null;
  }

  void generateDemo(String cutId) {
    final matching = _recipients.where((item) => item.cutId == cutId);
    if (matching.isEmpty) throw StateError('No hay movimientos para generar.');
    if (matching.every((item) => item.status == 'Preparada')) {
      throw StateError('Este corte ya tiene una prenómina demo.');
    }
    _recipients = [
      for (final item in _recipients)
        if (item.cutId == cutId)
          PrenominaModel(
            id: item.id,
            cutId: item.cutId,
            cutName: item.cutName,
            period: item.period,
            recipientId: item.recipientId,
            recipient: item.recipient,
            position: item.position,
            status: 'Preparada',
            movements: item.movements
                .map((movement) => movement.status == 'En preparación'
                    ? movement.copyWithStatus('Incluida')
                    : movement)
                .toList(),
          )
        else
          item,
    ];
  }
}
