import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/network/finanzas_api.dart';
import 'package:h3ga_finanzas/modules/prenomina/views/pages/prenomina_preparacion_page.dart';

const _preview = {
  'corte': {
    'numero_corte': 'CF-AUDITORIA',
    'fecha_inicio': '2026-12-04',
    'fecha_fin': '2026-12-10',
    'estado': 'Generado',
  },
  'por_receptor': <Map<String, Object?>>[],
  'comisiones_elegibles': 0,
  'total_referencial': '0.00',
  'movimientos': <Map<String, Object?>>[],
};

void main() {
  testWidgets('demo opens preparation with a valid initial status',
      tags: 'demo-mode', (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(
        home: Scaffold(body: PrenominaPreparacionPage(cutId: 'demo-cut-021')),
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Preparación de prenómina'), findsOneWidget);
    final status = tester.widget<DropdownButtonFormField<String>>(
        find.byType(DropdownButtonFormField<String>));
    expect(status.initialValue, 'En preparación');
  });

  testWidgets('incomplete preview shows recoverable error and can reload',
      tags: 'api-mode', (tester) async {
    var attempts = 0;
    await _open(tester, (options, handler) {
      final Object data = switch (options.path) {
        '/finanzas/cortes/cut/prenomina/preparacion' =>
          ++attempts == 1 ? {..._preview, 'por_receptor': null} : _preview,
        '/finanzas/catalogos/estados-prenomina' => [
            {'id': 1, 'nombre': 'Preparada'},
          ],
        '/finanzas/prenominas' => <Map<String, Object?>>[],
        _ => throw StateError('Ruta inesperada: ${options.path}'),
      };
      handler.resolve(Response(requestOptions: options, data: data));
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('No se pudo preparar'), findsOneWidget);
    expect(find.text('La respuesta de prenómina está incompleta.'),
        findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
    expect(find.text('Preparación de prenómina'), findsOneWidget);
  });

  testWidgets('a late preview does not access providers after leaving',
      tags: 'api-mode', (tester) async {
    final requested = Completer<void>();
    late void Function() complete;
    var catalogCalls = 0;
    await _open(tester, (options, handler) {
      if (options.path.endsWith('/preparacion')) {
        complete = () =>
            handler.resolve(Response(requestOptions: options, data: _preview));
        requested.complete();
      } else {
        catalogCalls++;
        handler.resolve(
            Response(requestOptions: options, data: <Map<String, Object?>>[]));
      }
    });
    for (var i = 0; i < 10 && !requested.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(requested.isCompleted, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(catalogCalls, 0);
  });

  testWidgets('a forbidden preview shows a permission message',
      tags: 'api-mode', (tester) async {
    await _open(tester, (options, handler) {
      handler.reject(DioException.badResponse(
          statusCode: 403,
          requestOptions: options,
          response: Response(requestOptions: options, statusCode: 403)));
    });
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('No tienes permiso para realizar esta acción.'),
        findsOneWidget);
  });
}

Future<void> _open(
  WidgetTester tester,
  void Function(RequestOptions, RequestInterceptorHandler) onRequest,
) async {
  final dio = Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: onRequest));
  addTearDown(() => dio.close());
  await tester.pumpWidget(ProviderScope(
    overrides: [finanzasApiProvider.overrideWithValue(FinanzasApi(dio))],
    child: MaterialApp(
      theme: AppTheme.light,
      home: const Scaffold(body: PrenominaPreparacionPage(cutId: 'cut')),
    ),
  ));
}
