import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/config/env.dart';
import '../../../core/network/api_client.dart';
import '../../auth/auth.dart';
import '../../contratos/fixtures/contratos_demo_fixtures.dart';
import '../../pagos/fixtures/pagos_demo_fixtures.dart';
import '../fixtures/clientes_demo_fixtures.dart';
import '../models/cliente_model.dart';

final clientesRepositoryProvider = Provider<ClientesRepository>(
  (ref) => ClientesRepository(
    demoMode: AppEnv.demoMode,
    dio: ref.watch(apiClientProvider),
  ),
);

class ClientesRepository {
  ClientesRepository({required this.demoMode, Dio? dio})
      : _dio = dio,
        _clients = [...ClientesDemoFixtures.clients];

  final bool demoMode;
  final Dio? _dio;
  final List<ClienteModel> _clients;
  var _nextId = 6;

  Future<ClienteModel> create(ClienteModel client, {String? asesorId}) async {
    if (demoMode) throw StateError('Usa el registro demo en modo demo.');
    final response = await _dio!.post<Map<String, dynamic>>(
      '/clientes',
      data: {
        ...client.toApiPayload(),
        if (asesorId != null) 'asesor_id': asesorId
      },
    );
    if (response.data == null) throw const FormatException('Respuesta vacía.');
    return ClienteModel.fromApi(response.data!);
  }

  Future<ClienteModel> update(ClienteModel client,
      {bool includeOptionalFields = false,
      bool changeAdvisor = false,
      String? asesorId}) async {
    if (demoMode) return updateDemo(client);
    final response = await _dio!.patch<Map<String, dynamic>>(
      '/clientes/${client.id}',
      data: {
        ...client.toApiPayload(),
        if (changeAdvisor) 'asesor_id': asesorId,
        if (includeOptionalFields) ...{
          'fecha_nacimiento':
              client.fechaNacimiento?.toIso8601String().split('T').first,
          'domicilio': client.direccion,
          'referido_por': client.referidoPor,
          'observaciones_generales': client.observaciones,
        },
      },
    );
    if (response.data == null) throw const FormatException('Respuesta vacía.');
    return ClienteModel.fromApi(response.data!);
  }

  Future<List<ClienteAsesor>> loadActiveAdvisors() async {
    final response =
        await _dio!.get<List<dynamic>>('/clientes/asesores-activos');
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

  Future<void> setAdvisor(String clientId, String? asesorId) async {
    await _dio!.patch<void>('/clientes/$clientId/asesor',
        data: {'asesor_id': asesorId});
  }

  Future<bool> setPaused(String clientId, bool paused) async {
    final response = await _dio!.patch<Map<String, dynamic>>(
      '/clientes/$clientId/estado-operativo',
      data: {'pausado': paused},
    );
    final updated = response.data?['pausado'];
    if (updated is! bool) {
      throw const FormatException(
        'La respuesta no incluye el estado operativo actualizado.',
      );
    }
    return updated;
  }

  Future<List<ClienteModel>?> load(UserRole role) async {
    if (demoMode) return loadSynchronously(role);
    final clients = <ClienteModel>[];
    var page = 1;
    var totalPages = 1;
    do {
      final response = await _dio!.get<Map<String, dynamic>>(
        '/clientes',
        queryParameters: {'page': page, 'limit': 100},
      );
      final records = response.data?['data'];
      final pagination = response.data?['pagination'];
      if (records is! List || pagination is! Map) {
        throw const FormatException(
          'La respuesta de clientes no contiene data y pagination.',
        );
      }
      clients.addAll(records
          .whereType<Map<Object?, Object?>>()
          .map((record) => ClienteModel.fromApi(_map(record))));
      totalPages = int.tryParse('${pagination['totalPages']}') ?? page;
      page++;
    } while (page <= totalPages);
    return List.unmodifiable(clients);
  }

  Future<ClienteModel> findOne(String id) async {
    if (demoMode) {
      final client = _clients.where((item) => item.id == id).firstOrNull;
      if (client == null) throw StateError('Cliente no disponible.');
      return client;
    }
    final response = await _dio!.get<Map<String, dynamic>>('/clientes/$id');
    final record = response.data;
    if (record == null) {
      throw const FormatException('La respuesta de detalle está vacía.');
    }
    return ClienteModel.fromApi(record);
  }

  Map<String, dynamic> _map(Map<Object?, Object?> value) =>
      value.map((key, item) => MapEntry(key.toString(), item));

  List<ClienteModel>? loadSynchronously(UserRole role) {
    if (!demoMode) return null;
    final clients = role == UserRole.asesor
        ? _clients
            .where((client) =>
                client.demoMetadata?.assignedToCurrentAdvisor ?? false)
            .toList()
        : _clients;
    return List.unmodifiable(clients);
  }

  ClienteModel createDemo({
    required String nombre,
    required String apellidoPaterno,
    String? apellidoMaterno,
    String? telefono,
    String? correoElectronico,
    String? curp,
    String? rfc,
    String? asesorId,
    String? asesorNombre,
    DateTime? fechaIngreso,
    DateTime? fechaNacimiento,
  }) {
    _requireDemoMode();
    final client = ClienteModel(
      id: 'demo-client-${_nextId++}',
      nombre: nombre,
      apellidoPaterno: apellidoPaterno,
      apellidoMaterno: apellidoMaterno,
      telefono: telefono,
      correoElectronico: correoElectronico,
      curp: curp,
      rfc: rfc,
      asesorId: asesorId,
      fechaIngreso: fechaIngreso ?? DateTime.now(),
      fechaNacimiento: fechaNacimiento,
      demoMetadata: (
        status: 'Activo',
        advisorName: asesorNombre,
        service: null,
        assignedToCurrentAdvisor: true,
      ),
    );
    _clients.insert(0, client);
    return client;
  }

  ClienteModel updateDemo(ClienteModel updated) {
    _requireDemoMode();
    final index = _clients.indexWhere((client) => client.id == updated.id);
    if (index < 0) throw StateError('No se encontró el cliente de demo.');
    final current = _clients[index];
    final client = ClienteModel(
      id: current.id,
      nombre: updated.nombre,
      apellidoPaterno: updated.apellidoPaterno,
      apellidoMaterno: updated.apellidoMaterno,
      telefono: updated.telefono,
      correoElectronico: updated.correoElectronico,
      curp: updated.curp,
      rfc: updated.rfc,
      asesorId: updated.asesorId ?? current.asesorId,
      fechaIngreso: updated.fechaIngreso ?? current.fechaIngreso,
      fechaNacimiento: updated.fechaNacimiento ?? current.fechaNacimiento,
      direccion: updated.direccion,
      referidoPor: updated.referidoPor,
      observaciones: updated.observaciones,
      demoMetadata: updated.demoMetadata ?? current.demoMetadata,
    );
    _clients[index] = client;
    return client;
  }

  void deleteDemo(String clientId) {
    _requireDemoMode();
    final index = _clients.indexWhere((client) => client.id == clientId);
    if (index < 0) throw StateError('No se encontró el cliente de demo.');
    final client = _clients[index];
    if (client.demoMetadata?.status != 'Pausado') {
      throw StateError('Solo puedes eliminar clientes pausados.');
    }
    final contractIds = ContratosDemoFixtures.contracts
        .where((contract) => contract.clienteId == clientId)
        .map((contract) => contract.id)
        .toSet();
    if (contractIds.isNotEmpty ||
        PagosDemoFixtures.payments
            .any((payment) => contractIds.contains(payment.contratoId))) {
      throw StateError(
        'No puedes eliminar un cliente con contratos o pagos asignados.',
      );
    }
    _clients.removeAt(index);
  }

  ClienteModel toggleStatusDemo(String clientId) {
    _requireDemoMode();
    final index = _clients.indexWhere((client) => client.id == clientId);
    if (index < 0) throw StateError('No se encontrÃ³ el cliente de demo.');
    final current = _clients[index];
    final metadata = current.demoMetadata;
    if (metadata == null) return current;
    final updated = ClienteModel(
      id: current.id,
      nombre: current.nombre,
      apellidoPaterno: current.apellidoPaterno,
      apellidoMaterno: current.apellidoMaterno,
      telefono: current.telefono,
      correoElectronico: current.correoElectronico,
      curp: current.curp,
      rfc: current.rfc,
      asesorId: current.asesorId,
      fechaIngreso: current.fechaIngreso,
      fechaNacimiento: current.fechaNacimiento,
      direccion: current.direccion,
      referidoPor: current.referidoPor,
      observaciones: current.observaciones,
      demoMetadata: (
        status: metadata.status == 'Pausado' ? 'Activo' : 'Pausado',
        advisorName: metadata.advisorName,
        service: metadata.service,
        assignedToCurrentAdvisor: metadata.assignedToCurrentAdvisor,
      ),
    );
    _clients[index] = updated;
    return updated;
  }

  void _requireDemoMode() {
    if (!demoMode) {
      throw StateError(
          'Las acciones de muestra solo están disponibles en demo.');
    }
  }
}
