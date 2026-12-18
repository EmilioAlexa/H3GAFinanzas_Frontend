import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_client.dart';

final finanzasApiProvider =
    Provider((ref) => FinanzasApi(ref.watch(apiClientProvider)));

/// Financial decisions and calculations remain exclusively in NestJS.
class FinanzasApi {
  FinanzasApi(this.dio);
  final Dio dio;

  Future<List<Map<String, dynamic>>> list(String path,
      {Map<String, dynamic> filters = const {}}) async {
    final rows = <Map<String, dynamic>>[];
    var page = 1;
    while (true) {
      final response = await dio.get<dynamic>(path,
          queryParameters: {...filters, 'page': page, 'limit': 100});
      final body = response.data;
      if (body is List) return body.map(apiMap).toList();
      final data = apiMap(body);
      if (data['data'] is! List) {
        throw const FormatException('Respuesta sin data');
      }
      final batch = (data['data'] as List).map(apiMap).toList();
      rows.addAll(batch);
      final total = data['total'] ?? apiMap(data['pagination'])['total'];
      if (batch.isEmpty ||
          total is num && rows.length >= total ||
          total == null && batch.length < 100) {
        break;
      }
      page++;
    }
    return rows;
  }

  Future<Map<String, dynamic>> detail(String path) async =>
      apiMap((await dio.get<dynamic>(path)).data);
  Future<List<Map<String, dynamic>>> configuration(String contractId) =>
      list('/finanzas/contratos/$contractId/comisiones');
  Future<List<Map<String, dynamic>>> configurationHistory(String contractId) =>
      list('/finanzas/contratos/$contractId/comisiones/historial');
  Future<Map<String, dynamic>> saveConfiguration(
    String contractId,
    List<Map<String, Object?>> lines, {
    String? paymentId,
    String? requestId,
  }) async {
    final response = await dio.put<dynamic>(
      '/finanzas/contratos/$contractId/comisiones',
      options: Options(receiveTimeout: const Duration(seconds: 30)),
      data: {
        'configuracion': lines,
        if (paymentId != null) 'pago_id': paymentId,
        if (requestId != null) 'solicitud_id': requestId,
      },
    );
    if (paymentId == null) {
      final configuration = response.data;
      if (configuration is! List ||
          configuration.any((line) =>
              line is! Map ||
              line['concepto_id'] is! int ||
              line['valor'] == null)) {
        throw const FormatException(
            'La API no devolvió la configuración guardada. Consulta nuevamente el contrato.');
      }
      return const {};
    }
    final result = apiMap(apiMap(response.data)['aplicacion_pago']);
    final state = result['estado'];
    final reason = result['motivo'];
    if (result['pago_id'] != paymentId ||
        !const {'actualizado', 'sin_cambios', 'solo_futuros'}.contains(state) ||
        (state == 'solo_futuros' &&
            (reason is! String || reason.trim().isEmpty))) {
      throw const FormatException(
          'La API no confirmó qué ocurrió con el pago seleccionado. Reintenta el mismo guardado o consulta el detalle.');
    }
    return result;
  }

  Future<void> createReceiver(Map<String, Object?> payload) async {
    await dio.post<dynamic>('/finanzas/receptores-dispersion', data: payload);
  }

  Future<void> deactivateReceiver(String id) async {
    await dio.patch<dynamic>('/finanzas/receptores-dispersion/$id/desactivar');
  }

  Future<Map<String, dynamic>> disperse(
      {required String commissionId,
      required String idempotencyKey,
      required String reference,
      required Uint8List bytes,
      required String fileName,
      String? version}) async {
    final mime = fileName.toLowerCase().endsWith('.pdf')
        ? 'application/pdf'
        : 'image/jpeg';
    final response = await dio.put<dynamic>(
        '/finanzas/comisiones/$commissionId/dispersar',
        options: Options(
            sendTimeout: const Duration(seconds: 30),
            receiveTimeout: const Duration(seconds: 30)),
        data: FormData.fromMap({
          'idempotency_key': idempotencyKey,
          'referencia_transferencia': reference,
          if (version != null) 'version_linea': version,
          'file': MultipartFile.fromBytes(bytes,
              filename: fileName, contentType: DioMediaType.parse(mime))
        }));
    return apiMap(response.data);
  }

  Future<Uint8List> proof(String dispersionId) async {
    final response = await dio.get<List<int>>(
        '/finanzas/dispersiones-comision/$dispersionId/comprobante',
        options: Options(responseType: ResponseType.bytes));
    final bytes = response.data;
    if (bytes == null || bytes.isEmpty) {
      throw const FormatException('El comprobante no está disponible.');
    }
    return Uint8List.fromList(bytes);
  }

  Future<Map<String, dynamic>> createCut(String civilFriday) async =>
      apiMap((await dio.post<dynamic>('/finanzas/cortes',
              data: {'periodo_inicio': civilFriday}))
          .data);
  Future<Map<String, dynamic>> cutAction(
      String id, String action, String comment) async {
    if (!{'generar', 'cerrar', 'cancelar'}.contains(action)) {
      throw ArgumentError.value(action);
    }
    return apiMap((await dio.post<dynamic>('/finanzas/cortes/$id/$action',
            data: {'comentario': comment}))
        .data);
  }

  Future<Map<String, dynamic>> generatePayroll(
          String cutId, String? observations) async =>
      apiMap((await dio.post<dynamic>(
              '/finanzas/cortes/$cutId/prenomina/generar',
              data: {
            if (observations != null) 'observaciones': observations
          }))
          .data);

  Future<Map<String, dynamic>> payrollAction(
    String id,
    String action, {
    String? observations,
    String? expectedObservations,
  }) async {
    if (!{'generada', 'cancelar', 'reactivar', 'observaciones'}.contains(action)) {
      throw ArgumentError.value(action);
    }
    return apiMap((await dio.patch<dynamic>(
      '/finanzas/prenominas/$id/$action',
      data: switch (action) {
        'cancelar' => const <String, Object?>{},
        'observaciones' => {
          'observaciones': observations,
          'observaciones_esperadas': expectedObservations,
        },
        _ => const <String, Object?>{},
      },
    )).data);
  }
}

Map<String, dynamic> apiMap(Object? value) => value is Map
    ? value.map((key, value) => MapEntry(key.toString(), value))
    : {};
String apiText(Object? value) => value?.toString() ?? '';
