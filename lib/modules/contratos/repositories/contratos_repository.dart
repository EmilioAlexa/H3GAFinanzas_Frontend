import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http_parser/http_parser.dart';

import '../../../app/config/env.dart';
import '../../../core/network/api_client.dart';
import '../../../core/platform/selected_file.dart';
import '../../auth/auth.dart';
import '../../pagos/models/pago_model.dart';
import '../../pagos/models/pago_programado_model.dart';
import '../../pagos/repositories/pagos_repository.dart';
import '../fixtures/contratos_demo_fixtures.dart';
import '../models/contract_document_model.dart';
import '../models/contract_state_change.dart';
import '../models/contrato_model.dart';
import '../models/penalizacion_model.dart';
import '../models/servicio_model.dart';

final contratosRepositoryProvider = Provider<ContratosRepository>(
  (ref) {
    ref.watch(authControllerProvider);
    return ContratosRepository(
        demoMode: AppEnv.demoMode, dio: ref.watch(apiClientProvider));
  },
);

class ContratosRepository {
  ContratosRepository({required this.demoMode, this.dio})
      : _contracts = [...ContratosDemoFixtures.contracts];

  final Dio? dio;
  final List<ContratoModel> _realContracts = [];
  final bool demoMode;
  final List<ContratoModel> _contracts;
  final List<PenalizacionModel> _penalties = [
    ...ContratosDemoFixtures.penalties,
  ];

  Future<List<ContratoModel>?> load(UserRole role) async {
    if (demoMode) return loadSynchronously(role);
    final rows = await readAll('/finanzas/contratos');
    _realContracts
      ..clear()
      ..addAll(rows.map(ContratoModel.fromJson));
    return List.unmodifiable(_realContracts);
  }

  Future<List<Map<String, dynamic>>> readAll(String path,
      {Map<String, dynamic> filters = const {}}) async {
    final rows = <Map<String, dynamic>>[];
    var page = 1;
    while (true) {
      final body = (await dio!.get<Map<String, dynamic>>(path,
              queryParameters: {...filters, 'page': page, 'limit': 100}))
          .data!;
      rows.addAll((body['data'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map)));
      final pagination = body['pagination'] as Map<String, dynamic>;
      if (page >= (pagination['totalPages'] as int)) break;
      page++;
    }
    return rows;
  }

  Future<Map<String, dynamic>> followup(String id) async {
    if (demoMode) throw StateError('Seguimiento disponible en modo real');
    return (await dio!
            .get<Map<String, dynamic>>('/finanzas/contratos/$id/seguimiento'))
        .data!;
  }

  Future<Map<String, dynamic>> updateFollowup(
          String id, Map<String, Object?> payload) async =>
      (await dio!.patch<Map<String, dynamic>>(
              '/finanzas/contratos/$id/seguimiento',
              data: payload))
          .data!;
  Future<List<PagoProgramadoModel>> scheduledForContract(String id) async {
    final rows = await PagosRepository(dio: dio)
        .readAll('/finanzas/pagos-programados', filters: {'contrato_id': id});
    return rows
        .where((row) => row['contrato_id'] == id)
        .map((row) => PagoProgramadoModel.fromJson({
              ...row,
              // A missing computed state must remain unknown in this read-only detail;
              // the stored legacy state is not an alternative operational calculation.
              if (row['estado_operativo'] == null)
                'estados_pago_programado': null,
            }))
        .toList();
  }

  Future<List<PagoModel>> paymentsForContract(String id) async =>
      (await PagosRepository(dio: dio).payments(filters: {'contrato_id': id}))
          .where((row) => row.contratoId == id)
          .toList();

  Future<List<Map<String, dynamic>>> contractHistory(String id) async =>
      ((await dio!.get<Map<String, dynamic>>(
                  '/finanzas/contratos/$id/historial'))
              .data!['data'] as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();

  Future<List<Map<String, dynamic>>> apdModalities() async => ((await dio!
              .get<Map<String, dynamic>>('/finanzas/contratos/modalidades-apd'))
          .data!['data'] as List)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
  Future<void> saveApdModality(Map<String, Object?> payload, {int? id}) async {
    if (id == null) {
      await dio!
          .post<dynamic>('/finanzas/contratos/modalidades-apd', data: payload);
    } else {
      await dio!.patch<dynamic>('/finanzas/contratos/modalidades-apd/$id',
          data: payload);
    }
  }

  Future<List<Map<String, dynamic>>> apdProviders() async => ((await dio!
              .get<Map<String, dynamic>>('/finanzas/contratos/proveedores-apd'))
          .data!['data'] as List)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
  Future<void> saveApdProvider(Map<String, Object?> payload, {int? id}) async {
    if (id == null) {
      await dio!
          .post<dynamic>('/finanzas/contratos/proveedores-apd', data: payload);
    } else {
      await dio!.patch<dynamic>('/finanzas/contratos/proveedores-apd/$id',
          data: payload);
    }
  }

  Future<List<ContractDocument>> documents(String id) async => ((await dio!
              .get<List<dynamic>>('/finanzas/contratos/$id/documentos'))
          .data!)
      .map(
          (e) => ContractDocument.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();
  Future<void> uploadDocument(
      String id, PendingContractDocument pending) async {
    final mime = contractFileMime(pending.file);
    final response =
        await dio!.post<dynamic>('/finanzas/contratos/$id/documentos',
            data: FormData.fromMap({
              'solicitud_id': pending.requestId,
              if (pending.replacedId != null)
                'sustituye_id': pending.replacedId,
              if (pending.replacedId != null) 'eliminar_original': 'true',
              if (pending.reason != null) 'motivo': pending.reason,
              'file': MultipartFile.fromBytes(pending.file.bytes,
                  filename: pending.file.name,
                  contentType: MediaType.parse(mime))
            }));
    final metadata = response.data;
    if (metadata is! Map ||
        metadata['id'] is! String ||
        metadata['contrato_id'] != id ||
        metadata['solicitud_id'] != pending.requestId) {
      throw const FormatException(
          'La respuesta no confirma la persistencia del documento');
    }
  }

  Future<void> deleteDocument(
      String contractId, String documentId, String reason) async {
    await dio!.patch<void>(
        '/finanzas/contratos/$contractId/documentos/$documentId/eliminar',
        data: {'motivo': reason});
  }

  Future<Uint8List> documentBytes(String id, String documentId) async =>
      Uint8List.fromList((await dio!.get<List<int>>(
              '/finanzas/contratos/$id/documentos/$documentId/archivo',
              options: Options(responseType: ResponseType.bytes)))
          .data!);
  final Map<String, List<PendingContractDocument>> _pendingDocuments = {};
  List<PendingContractDocument> pendingDocuments(String id) =>
      List.unmodifiable(_pendingDocuments[id] ?? []);
  void retainPendingDocuments(String id, List<PendingContractDocument> files) {
    _pendingDocuments[id] = List.of(files);
  }

  Future<void> retryDocuments(String id) async {
    final remaining =
        List.of(_pendingDocuments[id] ?? <PendingContractDocument>[]);
    for (final pending in List.of(remaining)) {
      await uploadDocument(id, pending);
      remaining.remove(pending);
      retainPendingDocuments(id, remaining);
    }
  }

  Future<ContratoModel> detail(String id, UserRole role) async {
    if (demoMode) return findById(id, role)!;
    return ContratoModel.fromJson(
        (await dio!.get<Map<String, dynamic>>('/finanzas/contratos/$id'))
            .data!);
  }

  Future<ContratoModel> create(Map<String, dynamic> payload) async {
    final contract = ContratoModel.fromJson((await dio!
            .post<Map<String, dynamic>>('/finanzas/contratos', data: payload))
        .data!);
    _realContracts.insert(0, contract);
    return contract;
  }

  Future<ContratoModel> updateObservations(
      String id, String? observations, UserRole role) async {
    if (demoMode) {
      return updateObservationsDemo(
          contractId: id, observations: observations, role: role);
    }
    final contract = ContratoModel.fromJson((await dio!
            .patch<Map<String, dynamic>>('/finanzas/contratos/$id',
                data: {'observaciones': observations}))
        .data!);
    final index = _realContracts.indexWhere((e) => e.id == id);
    if (index >= 0) _realContracts[index] = contract;
    return contract;
  }

  Future<Map<String, dynamic>?> correctionOptions(String id) async {
    if (demoMode) return null;
    final data = (await dio!.get<Map<String, dynamic>>(
            '/finanzas/contratos/$id/condiciones/opciones'))
        .data;
    return data?['valores'] is Map ? data : null;
  }

  Future<Map<String, dynamic>?> correctConditions(
      String id, Map<String, Object?> payload) async {
    if (demoMode) throw StateError('Corrección no disponible en demo');
    final data = (await dio!.patch<Map<String, dynamic>>(
            '/finanzas/contratos/$id/condiciones',
            data: payload))
        .data!;
    final contract = ContratoModel.fromJson(data);
    final index = _realContracts.indexWhere((c) => c.id == id);
    if (index >= 0) _realContracts[index] = contract;
    final options = data['correccion'];
    return options is Map
        ? Map<String, dynamic>.from(options)
        : await correctionOptions(id);
  }

  Future<bool> stateChangeAvailable(String id) async {
    if (demoMode) return false;
    final response = await dio!
        .get<Map<String, dynamic>>('/finanzas/contratos/$id/estado/opciones');
    return response.data?['disponible'] == true;
  }

  Future<ContratoModel> changeState(
      String id, ContractStateChange change) async {
    if (demoMode) {
      throw StateError('El modo demo conserva la edición de observaciones');
    }
    final response = await dio!.patch<Map<String, dynamic>>(
        '/finanzas/contratos/$id/estado',
        data: change.toJson());
    final contract = ContratoModel.fromJson(response.data!);
    final index = _realContracts.indexWhere((e) => e.id == id);
    if (index >= 0) _realContracts[index] = contract;
    return contract;
  }

  Future<List<({int id, String name})>> loadStates() async {
    if (demoMode) return [(id: 1, name: 'Activo')];
    return (await readAll('/finanzas/catalogos/estados-contrato'))
        .map((e) => (id: e['id'] as int, name: e['nombre'] as String))
        .toList();
  }

  Future<ServicioModel> serviceDetail(int id) async =>
      ServicioModel.fromJson((await dio!
              .get<Map<String, dynamic>>('/finanzas/catalogos/servicios/$id'))
          .data!);

  List<ContratoModel>? loadSynchronously(UserRole role) {
    if (!demoMode) return List.unmodifiable(_realContracts);
    final contracts = role == UserRole.asesor
        ? _contracts.where((item) => item.assignedToCurrentAdvisor)
        : _contracts;
    return List.unmodifiable(contracts.toList());
  }

  Future<List<ServicioModel>?> loadServices() async => demoMode
      ? List.unmodifiable(ContratosDemoFixtures.services)
      : (await readAll('/finanzas/catalogos/servicios'))
          .map(ServicioModel.fromJson)
          .toList();

  ContratoModel? findById(String id, UserRole role) =>
      loadSynchronously(role)?.where((item) => item.id == id).firstOrNull;

  List<PenalizacionModel> penaltiesFor(String contractId) => List.unmodifiable(
        _penalties.where((item) => demoMode && item.contratoId == contractId),
      );

  PenalizacionModel createPenaltyDemo({
    required String contractId,
    required String concepto,
    required Decimal monto,
    required DateTime fecha,
    required String estado,
    required String? observaciones,
  }) {
    _requireDemoMode();
    final penalty = PenalizacionModel(
      id: 'demo-penalty-${_penalties.length + 1}',
      contratoId: contractId,
      concepto: concepto,
      monto: monto,
      fecha: fecha,
      estado: estado,
      observaciones: observaciones,
    );
    _penalties.insert(0, penalty);
    return penalty;
  }

  ContratoModel createDemo({
    required String clienteId,
    required String clienteNombre,
    required int servicioId,
    required String folio,
    required DateTime fechaContrato,
    required int estadoContratoId,
    required String estadoNombre,
    required int? cantidadPagos,
    required String? observaciones,
    required UserRole role,
    required String currentUserId,
    required String currentUserName,
    String? advisorId,
    String? advisorName,
    List<SelectedFile> documentos = const [],
    String? periodoContrato,
    DateTime? fechaTerminoEstimada,
    bool? plazoIndefinido,
  }) {
    _requireDemoMode();
    final service = ContratosDemoFixtures.services
        .firstWhere((item) => item.id == servicioId);
    final isAdvisor = role == UserRole.asesor;
    final contract = ContratoModel(
      id: 'demo-contract-${_contracts.length + 1}',
      clienteId: clienteId,
      servicioId: servicioId,
      asesorId: isAdvisor ? currentUserId : advisorId!,
      folio: folio,
      fechaContrato: fechaContrato,
      estadoContratoId: estadoContratoId,
      cantidadPagos: cantidadPagos,
      observaciones: observaciones,
      creadoEn: DateTime.now(),
      clienteNombre: clienteNombre,
      servicioNombre: service.nombre,
      asesorNombre: isAdvisor ? currentUserName : advisorName!,
      estadoNombre: estadoNombre,
      documentos: List.unmodifiable(documentos),
      periodoContrato: periodoContrato,
      fechaTerminoEstimada: fechaTerminoEstimada,
      plazoIndefinido: plazoIndefinido,
      assignedToCurrentAdvisor: isAdvisor,
    );
    _contracts.insert(0, contract);
    return contract;
  }

  ContratoModel updateObservationsDemo({
    required String contractId,
    required String? observations,
    required UserRole role,
  }) {
    _requireDemoMode();
    final index = _contracts.indexWhere((item) => item.id == contractId);
    if (index < 0) throw StateError('No se encontró el contrato de muestra.');
    final current = _contracts[index];
    if (role == UserRole.asesor && !current.assignedToCurrentAdvisor) {
      throw StateError('El contrato no está asignado a esta sesión demo.');
    }
    final updated = ContratoModel(
      id: current.id,
      clienteId: current.clienteId,
      servicioId: current.servicioId,
      asesorId: current.asesorId,
      folio: current.folio,
      fechaContrato: current.fechaContrato,
      estadoContratoId: current.estadoContratoId,
      cantidadPagos: current.cantidadPagos,
      observaciones: observations,
      totalPagar: current.totalPagar,
      montoMensual: current.montoMensual,
      saldoPendiente: current.saldoPendiente,
      periodoContrato: current.periodoContrato,
      fechaTerminoEstimada: current.fechaTerminoEstimada,
      plazoIndefinido: current.plazoIndefinido,
      documentos: current.documentos,
      creadoEn: current.creadoEn,
      clienteNombre: current.clienteNombre,
      servicioNombre: current.servicioNombre,
      asesorNombre: current.asesorNombre,
      estadoNombre: current.estadoNombre,
      assignedToCurrentAdvisor: current.assignedToCurrentAdvisor,
    );
    _contracts[index] = updated;
    return updated;
  }

  void _requireDemoMode() {
    if (!demoMode) {
      throw StateError(
          'Las acciones de muestra solo están disponibles en demo.');
    }
  }
}
