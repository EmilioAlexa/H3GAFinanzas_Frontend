import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/network/finanzas_api.dart';
import 'package:h3ga_finanzas/modules/prenomina/controllers/prenomina_controller.dart';
import 'package:h3ga_finanzas/modules/prenomina/repositories/prenomina_repository.dart';
import 'package:h3ga_finanzas/modules/prenomina/views/pages/prenomina_page.dart';

void main() {
  testWidgets('Pagos semanales abre el corte sin mostrar su total bruto',
      tags: 'api-mode', (tester) async {
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        final data = options.path == '/finanzas/cortes'
            ? [
                {
                  'id': 'cut',
                  'folio': 'CF-PREV',
                  'fecha_inicio': '2026-12-11T05:00:00Z',
                  'fecha_fin': '2026-12-18T05:00:00Z',
                  'creado_en': '2026-12-11T10:00:00Z',
                  'estados_corte': {'nombre': 'Abierto'},
                  'resumen': {
                    'total_ingresos': '9000',
                    'total_comisiones': '7777',
                    'cantidad_pagos': 5
                  },
                }
              ]
            : <Map<String, Object>>[];
        handler.resolve(Response(requestOptions: options, data: data));
      }));
    addTearDown(dio.close);
    final router = GoRouter(routes: [
      GoRoute(
          path: '/', builder: (_, __) => const Scaffold(body: PrenominaPage())),
      GoRoute(
          path: '/prenomina/preparacion/:id',
          builder: (_, state) =>
              Scaffold(body: Text('Consulta ${state.pathParameters['id']}'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [finanzasApiProvider.overrideWithValue(FinanzasApi(dio))],
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ));
    await tester.pumpAndSettle();
    final tab = find.text('Pagos semanales por corte');
    await tester.ensureVisible(tab);
    await tester.tap(tab);
    await tester.pumpAndSettle();
    final cut = find.text('CF-PREV');
    await tester.ensureVisible(cut);
    expect(find.text(r'$7,777.00'), findsNothing);
    await tester.tap(cut);
    await tester.pumpAndSettle();
    expect(find.text('Consulta cut'), findsOneWidget);
  });

  testWidgets('una Prenómina Demo seleccionada abre el detalle del corte',
      tags: 'demo-mode', (tester) async {
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => const Scaffold(body: PrenominaPage()),
      ),
      GoRoute(
        path: '/prenomina/preparacion/:id',
        builder: (_, state) => Scaffold(
          body: Text('Detalle del corte ${state.pathParameters['id']}'),
        ),
      ),
      GoRoute(
        path: '/prenomina/detalle/:id',
        builder: (_, state) => Scaffold(
          body: Text('Detalle del receptor ${state.pathParameters['id']}'),
        ),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        prenominaControllerProvider.overrideWith((ref) =>
            PrenominaController(PrenominaRepository(), demoMode: true)),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: router,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pagos semanales por corte'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('CF-2025-021'));
    await tester.tap(find.text('CF-2025-021'));
    await tester.pumpAndSettle();

    expect(find.text('Detalle del corte demo-cut-021'), findsOneWidget);
    expect(find.textContaining('Detalle del receptor'), findsNothing);
  });

  testWidgets('prenómina renders responsively and shows demo recipients',
      (tester) async {
    for (final size in [
      const Size(390, 844),
      const Size(768, 1024),
      const Size(1280, 900),
    ]) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            prenominaControllerProvider.overrideWith((ref) =>
                PrenominaController(PrenominaRepository(), demoMode: true)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: PrenominaPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Prenómina'), findsOneWidget);
      expect(find.text('Daniela Cruz'), findsOneWidget);
      expect(
          find.text(
              'Información referencial. Esta aplicación prepara el concentrado; no realiza pagos de nómina.'),
          findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'viewport $size');
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
