import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';

import '../../../core/network/finanzas_api.dart';
import '../../auth/models/user_role_model.dart';
import '../../clientes/models/cliente_model.dart';
import '../fixtures/comisiones_demo_fixtures.dart';
import '../models/commission_concept_model.dart';
import '../models/commission_line_model.dart';
import '../models/commission_payment_model.dart';
import '../models/commission_snapshot_model.dart';
import '../models/dispersion_receiver_model.dart';
import '../utils/commission_math.dart';

class ComisionesRepository {
  ComisionesRepository({this.api});
  final FinanzasApi? api;
  List<CommissionConceptModel>? _realConcepts;
  Future<void> loadReal(UserRole role) async {
    final rows = await api!.list('/finanzas/comisiones');
    if (role != UserRole.asesor) {
      final concepts =
          await api!.list('/finanzas/catalogos/conceptos-dispersion');
      _realConcepts = concepts
          .map((r) => CommissionConceptModel(
                id: r['id'] as int,
                name: apiText(r['nombre']),
                external: r['tipo_destino'] != 'usuario',
              ))
          .toList();
    }
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      groups.putIfAbsent(apiText(row['pago_id']), () => []).add(row);
    }
    final pending = <Map<String, dynamic>>[];
    if (role != UserRole.asesor) {
      try {
        pending.addAll(
            await api!.list('/finanzas/comisiones/pagos-sin-distribucion'));
      } on DioException catch (error) {
        if (error.response?.statusCode != 404) rethrow;
      }
    }
    final payments = <CommissionPaymentModel>[];
    for (final (payment, lines) in [
      for (final lines in groups.values) (apiMap(lines.first['pagos']), lines),
      for (final payment in pending)
        if (!groups.containsKey(apiText(payment['id'])))
          (payment, <Map<String, dynamic>>[]),
    ]) {
      final contract = apiMap(payment['contratos']);
      payments.add(CommissionPaymentModel(
        id: apiText(lines.isEmpty ? payment['id'] : lines.first['pago_id']),
        paymentFolio: apiText(payment['folio_recibo']),
        paymentReference: apiText(payment['referencia_pago']),
        serviceCode: apiText(apiMap(contract['servicios'])['codigo_folio']),
        contractId: apiText(contract['id']),
        contractFolio: apiText(contract['folio']),
        clientName: _personName(contract['clientes']),
        serviceName: apiText(apiMap(contract['servicios'])['nombre']),
        advisorName: _personName(contract['usuarios']),
        paymentAmount: Decimal.parse(apiText(
            lines.isEmpty ? payment['monto'] : lines.first['monto_base'])),
        paymentDate: DateTime.tryParse(apiText(payment['fecha_pago'])),
        scheduledPaymentNumber:
            apiMap(payment['pagos_programados'])['numero_pago'] as int?,
        validatedAt: _validatedAt(payment),
        paymentMethod: apiText(apiMap(payment['formas_pago'])['nombre']),
        assignedToCurrentAdvisor: role == UserRole.asesor,
        configuration: const [],
        configurationHistory: const [],
        snapshot: lines
            .map((r) => CommissionSnapshotModel(
                  id: apiText(r['id']),
                  conceptId: r['concepto_id'] as int,
                  concept: apiText(apiMap(r['conceptos_dispersion'])['nombre']),
                  receiverId: r['receptor_dispersion_id'] as String?,
                  receiverName:
                      apiText(apiMap(r['conceptos_dispersion'])['nombre']) ==
                              'Referidor'
                          ? 'Referidor'
                          : apiText(r['receptor_nombre_snapshot']),
                  percentage: Decimal.parse(apiText(r['valor_aplicado'])),
                  amount: Decimal.parse(apiText(r['monto_comision'])),
                  status: apiText(apiMap(r['estados_comisiones'])['nombre']),
                  history: (r['historial_estados_comisiones'] as List? ??
                          const <dynamic>[])
                      .map(apiMap)
                      .map((h) =>
                          '${h['fecha_cambio']} · ${h['cambiado_por']} · ${h['comentario'] ?? ''}')
                      .toList(),
                ))
            .toList(),
      ));
    }
    final receivers = role == UserRole.asesor
        ? <Map<String, dynamic>>[]
        : await api!.list('/finanzas/receptores-dispersion',
            filters: const {'incluir_inactivos': true});
    _payments
      ..clear()
      ..addAll(payments);
    _receivers
      ..clear()
      ..addAll(receivers.map((r) {
        final concept = apiMap(r['conceptos_dispersion']);
        final user = apiMap(r['usuarios_receptor']);
        return DispersionReceiverModel(
            id: apiText(r['id']),
            conceptId: r['concepto_id'] as int,
            concept: apiText(concept['nombre']),
            name: apiText(r['nombre_externo']).isNotEmpty
                ? apiText(r['nombre_externo'])
                : [
                    user['nombre'],
                    user['apellido_paterno'],
                    user['apellido_materno']
                  ].whereType<String>().join(' '),
            active: r['activo'] == true,
            external: r['usuario_id'] == null,
            userId: r['usuario_id'] as String?);
      }));
  }

  Future<List<ClienteAsesor>> loadEligibleAdvisorUsers(UserRole role) async {
    _requireManagementRole(role);
    final response =
        await api!.dio.get<List<dynamic>>('/clientes/asesores-activos');
    final rows = response.data;
    if (rows == null) {
      throw const FormatException('Respuesta de asesores vacía.');
    }
    return [
      for (final row in rows)
        if (row is Map)
          if (clienteAsesorFromApi(row) case final advisor?) advisor,
    ];
  }

  final List<CommissionPaymentModel> _payments =
      List.of(ComisionesDemoFixtures.payments);
  final List<DispersionReceiverModel> _receivers =
      List.of(ComisionesDemoFixtures.receivers);
  int _nextReceiverId = 1;

  List<CommissionPaymentModel>? loadPayments(
    UserRole role, {
    required bool demoMode,
  }) =>
      demoMode ? _visiblePayments(role) : null;

  List<DispersionReceiverModel>? loadReceivers(
    UserRole role, {
    required bool demoMode,
  }) =>
      demoMode && role != UserRole.asesor
          ? List.of(_receivers)
          : demoMode
              ? const []
              : null;

  CommissionPaymentModel? findPayment(String id, UserRole role) {
    for (final payment in _visiblePayments(role)) {
      if (payment.id == id) return payment;
    }
    return null;
  }

  CommissionPaymentModel? findContract(String contractId, UserRole role) {
    for (final payment in _visiblePayments(role)) {
      if (payment.contractId == contractId) return payment;
    }
    return null;
  }

  List<DispersionReceiverModel> activeReceiversFor(int conceptId) => _receivers
      .where((item) => item.active && item.conceptId == conceptId)
      .toList();

  List<CommissionConceptModel> get concepts =>
      _realConcepts ??
      (api == null ? ComisionesDemoFixtures.concepts : const []);

  CommissionPaymentModel saveConfigurationDemo({
    required String contractId,
    required List<CommissionLineModel> lines,
    required UserRole role,
    required String actor,
  }) {
    _requireManagementRole(role);
    if (lines.length > 20) throw StateError('El máximo es 20 receptores.');
    final contractIndex =
        _payments.indexWhere((item) => item.contractId == contractId);
    if (contractIndex < 0) throw StateError('Contrato demo no disponible.');
    final current = _payments[contractIndex];
    if (lines
        .any((line) => !CommissionMath.isAllowedPercentage(line.percentage))) {
      throw StateError('Usa porcentajes en pasos de 0.5 entre 0 y 100.');
    }
    if (CommissionMath.sum(lines.map((line) => line.percentage)) >
        Decimal.fromInt(100)) {
      throw StateError('La suma no puede superar 100%.');
    }
    if (current.serviceName == 'APD' &&
        lines.any((line) => line.conceptId == 4)) {
      throw StateError('IMSS no aplica para APD.');
    }
    for (final line in lines) {
      final receiver = _receivers.where((item) => item.id == line.receiverId);
      if (receiver.isEmpty ||
          !receiver.first.active ||
          receiver.first.conceptId != line.conceptId) {
        throw StateError('Selecciona un receptor activo del concepto.');
      }
    }
    final updated = current.withConfiguration(
      lines: List.unmodifiable(lines),
      historyEntry: 'Comisiones del contrato editadas por · $actor',
    );
    _payments[contractIndex] = updated;
    return updated;
  }

  DispersionReceiverModel createReceiverDemo({
    required int conceptId,
    required String? userId,
    required String? externalName,
    required UserRole role,
  }) {
    _requireManagementRole(role);
    final concept = concepts.where((item) => item.id == conceptId);
    if (concept.isEmpty) throw StateError('Selecciona un concepto demo.');
    final definition = concept.first;
    String name;
    String? receiverUserId;
    if (definition.external) {
      name = externalName?.trim() ?? '';
      if (name.isEmpty || name.length > 150) {
        throw StateError(
            'El nombre externo debe tener entre 1 y 150 caracteres.');
      }
    } else {
      final user = _receivers.where((item) =>
          item.active && item.conceptId == conceptId && item.userId == userId);
      if (user.isEmpty) {
        throw StateError('Selecciona un usuario activo del concepto.');
      }
      name = user.first.name;
      receiverUserId = userId;
    }
    final receiver = DispersionReceiverModel(
      id: 'demo-receiver-new-${_nextReceiverId++}',
      conceptId: conceptId,
      concept: definition.name,
      name: name,
      active: true,
      external: definition.external,
      userId: receiverUserId,
      role: definition.external ? 'Externo' : 'Usuario activo demo',
    );
    _receivers.add(receiver);
    return receiver;
  }

  DispersionReceiverModel deactivateReceiverDemo(
    String receiverId,
    UserRole role,
  ) {
    _requireManagementRole(role);
    final index = _receivers.indexWhere((item) => item.id == receiverId);
    if (index < 0 || !_receivers[index].active) {
      throw StateError('El receptor ya está inactivo o no existe.');
    }
    final deactivated = _receivers[index].deactivate();
    _receivers[index] = deactivated;
    return deactivated;
  }

  Future<void> editReceiver(String id, String name, UserRole role,
      {required bool demoMode}) async {
    _requireManagementRole(role);
    if (!demoMode) {
      await api!.dio.patch<dynamic>('/finanzas/receptores-dispersion/$id',
          data: {'nombre_externo': name.trim()});
      return;
    }
    final index = _receiverIndex(id);
    final receiver = _receivers[index];
    if (!receiver.active || !receiver.external) {
      throw StateError(
          'Solo se puede corregir el nombre de un receptor externo activo.');
    }
    if (name.trim().isEmpty || name.trim().length > 150) {
      throw StateError('Indica un nombre externo de hasta 150 caracteres.');
    }
    if (receiver.name == name.trim()) {
      throw StateError('El nombre no contiene cambios.');
    }
    _ensureReceiverUnreferenced(id);
    if (_receivers.any((r) =>
        r.id != id &&
        r.conceptId == receiver.conceptId &&
        r.name == name.trim())) {
      throw StateError('Ya existe un receptor con ese nombre.');
    }
    _receivers[index] = _updatedReceiver(receiver, name: name.trim());
  }

  Future<void> reactivateReceiver(String id, UserRole role,
      {required bool demoMode}) async {
    _requireManagementRole(role);
    if (!demoMode) {
      await api!.dio
          .patch<dynamic>('/finanzas/receptores-dispersion/$id/reactivar');
      return;
    }
    final index = _receiverIndex(id);
    final receiver = _receivers[index];
    if (receiver.active) throw StateError('El receptor ya está activo.');
    if (_payments.any((p) =>
        p.configuration.any((line) => line.receiverId == id) ||
        p.snapshot.any((line) =>
            line.receiverId == id &&
            !const {'dispersada', 'cancelada'}
                .contains(line.status.toLowerCase())))) {
      throw StateError(
          'La reactivación podría habilitar una configuración o comisión pendiente.');
    }
    _receivers[index] = _updatedReceiver(receiver, active: true);
  }

  Future<void> deleteReceiver(String id, UserRole role,
      {required bool demoMode}) async {
    _requireManagementRole(role);
    if (!demoMode) {
      await api!.dio.delete<dynamic>('/finanzas/receptores-dispersion/$id');
      return;
    }
    final index = _receiverIndex(id);
    if (_receivers[index].active) {
      throw StateError(
          'Primero debe desactivar el receptor antes de eliminarlo definitivamente.');
    }
    _ensureReceiverUnreferenced(id);
    _receivers.removeAt(index);
  }

  int _receiverIndex(String id) {
    final index = _receivers.indexWhere((r) => r.id == id);
    if (index < 0) throw StateError('Receptor no encontrado.');
    return index;
  }

  void _ensureReceiverUnreferenced(String id) {
    if (_payments.any((p) =>
        p.configuration.any((line) => line.receiverId == id) ||
        p.snapshot.any((line) => line.receiverId == id))) {
      throw StateError(
          'El receptor conserva comisiones o referencias contractuales; no se permite esta operación.');
    }
  }

  DispersionReceiverModel _updatedReceiver(DispersionReceiverModel receiver,
          {String? name, bool? active}) =>
      DispersionReceiverModel(
        id: receiver.id,
        conceptId: receiver.conceptId,
        concept: receiver.concept,
        name: name ?? receiver.name,
        active: active ?? receiver.active,
        external: receiver.external,
        userId: receiver.userId,
        role: receiver.role,
      );

  CommissionSnapshotModel disperseDemo({
    required String paymentId,
    required String commissionId,
    required UserRole role,
    required String comment,
    required String actor,
  }) {
    _requireManagementRole(role);
    if (comment.length > 500) {
      throw StateError('El comentario no puede superar 500 caracteres.');
    }
    final paymentIndex = _payments.indexWhere((item) => item.id == paymentId);
    if (paymentIndex < 0) throw StateError('Comisión demo no disponible.');
    final payment = _payments[paymentIndex];
    final itemIndex =
        payment.snapshot.indexWhere((item) => item.id == commissionId);
    if (itemIndex < 0) throw StateError('Comisión demo no disponible.');
    final commission = payment.snapshot[itemIndex];
    if (commission.status != 'pendiente') {
      throw StateError('Solo se dispersan comisiones pendientes.');
    }
    final updatedCommission = commission.copyWithStatus(
      'Dispersada',
      'Dispersada por $actor${comment.trim().isEmpty ? '' : ' · ${comment.trim()}'}',
    );
    final snapshot = List<CommissionSnapshotModel>.of(payment.snapshot)
      ..[itemIndex] = updatedCommission;
    _payments[paymentIndex] = payment.withSnapshot(snapshot);
    return updatedCommission;
  }

  List<CommissionPaymentModel> _visiblePayments(UserRole role) => _payments
      .where((item) => role != UserRole.asesor || item.assignedToCurrentAdvisor)
      .toList();

  void _requireManagementRole(UserRole role) {
    if (role == UserRole.asesor) {
      throw StateError('Esta operación requiere rol administrativo.');
    }
  }
}

String _personName(Object? value) {
  final person = apiMap(value);
  return [
    person['nombre'],
    person['apellido_paterno'],
    person['apellido_materno']
  ].whereType<String>().where((part) => part.trim().isNotEmpty).join(' ');
}

String? _validatedAt(Map<String, dynamic> payment) {
  final history = payment['historial_estados_pago'];
  if (history is! List || history.isEmpty) return null;
  return apiMap(history.first)['fecha_cambio'] as String?;
}
