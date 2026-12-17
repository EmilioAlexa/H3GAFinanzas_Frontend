import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/network/finanzas_api.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/controllers/auth_controller.dart';
import 'package:h3ga_finanzas/modules/auth/models/auth_session_model.dart';
import 'package:h3ga_finanzas/modules/auth/models/user_role_model.dart';
import 'package:h3ga_finanzas/modules/auth/repositories/auth_repository.dart';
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
  testWidgets('demo opens preparation without an editable state selector',
      tags: 'demo-mode', (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(
        home: Scaffold(body: PrenominaPreparacionPage(cutId: 'demo-cut-021')),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(tester.takeException(), isNull);
    expect(find.text('Preparación de prenómina'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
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

  for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
    testWidgets('corte generado con receptores homónimos a $width px',
        tags: 'api-mode', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 840);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var requests = 0;
      await _open(tester, (options, handler) {
        requests++;
        expect(options.path, '/finanzas/cortes/cut/prenomina/preparacion');
        handler.resolve(Response(requestOptions: options, data: _generated));
      });
      await tester.pumpAndSettle();
      expect(find.text('Prenómina del corte'), findsOneWidget);
      expect(find.text('Mismo nombre'), findsNWidgets(2));
      expect(find.text('Administrar Prenómina'), findsNothing);
      expect(find.text('Marcar como Generada'), findsNothing);
      await tester.ensureVisible(find.text('Mismo nombre').first);
      await tester.tap(find.text('Mismo nombre').first);
      await tester.pumpAndSettle();
      expect(find.text('RECIBO-A'), findsOneWidget);
      expect(find.text('RECIBO-B'), findsNothing);
      expect(find.text('Generar prenómina'), findsNothing);
      expect(requests, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('administra el estado global desde Prenómina del corte',
      tags: 'api-mode', (tester) async {
    var status = 'En preparación';
    var previewRequests = 0;
    final paths = <String>[];
    await _open(tester, (options, handler) {
      paths.add('${options.method} ${options.path}');
      if (options.path == '/finanzas/cortes/cut/prenomina/preparacion') {
        previewRequests++;
        handler.resolve(Response(requestOptions: options, data: {
          ..._generated,
          'prenomina': {
            ...(_generated['prenomina'] as Map<String, Object?>),
            'id': 'payroll-uuid',
            'estado': status,
            'observaciones': 'Nota vigente',
          },
        }));
      } else if (options.method == 'PATCH') {
        status = 'Generada';
        handler.resolve(
            Response(requestOptions: options, data: {'id': 'payroll-uuid'}));
      } else if (options.path == '/finanzas/prenominas') {
        handler.resolve(Response(requestOptions: options, data: <Object?>[]));
      } else {
        throw StateError('Ruta inesperada: ${options.path}');
      }
    }, role: UserRole.administrador);
    await tester.pumpAndSettle();

    expect(find.text('Prenómina: En preparación'), findsOneWidget);
    expect(find.text('Observaciones: Nota vigente'), findsOneWidget);
    expect(find.text('Administrar Prenómina'), findsNothing);
    final generate = find.text('Marcar como Generada');
    expect(generate, findsOneWidget);
    await tester.ensureVisible(generate);
    await tester.tap(generate);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();

    expect(status, 'Generada');
    expect(find.text('Prenómina: Generada'), findsOneWidget);
    expect(find.text('Marcar como Generada'), findsNothing);
    expect(find.text('Cancelar Prenómina'), findsNothing);
    expect(paths.where((path) => path.contains('/generada')).length, 1);
    expect(previewRequests, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no muestra acciones globales a Asesor', tags: 'api-mode',
      (tester) async {
    await _open(tester, (options, handler) {
      handler.resolve(Response(requestOptions: options, data: _generated));
    }, role: UserRole.asesor);
    await tester.pumpAndSettle();

    expect(find.text('Prenómina: Generada'), findsOneWidget);
    expect(find.text('Editar observaciones'), findsNothing);
    expect(find.text('Marcar como Generada'), findsNothing);
    expect(find.text('Cancelar Prenómina'), findsNothing);
    expect(find.text('Reactivar Prenómina'), findsNothing);
  });

  testWidgets('muestra reactivación en Cancelada, pero no edición',
      tags: 'api-mode', (tester) async {
    await _open(tester, (options, handler) {
      handler.resolve(Response(requestOptions: options, data: {
        ..._generated,
        'prenomina': {
          ...(_generated['prenomina'] as Map<String, Object?>),
          'estado': 'Cancelada',
        },
      }));
    }, role: UserRole.administradorFinanciero);
    await tester.pumpAndSettle();

    expect(find.text('Prenómina: Cancelada'), findsOneWidget);
    expect(find.text('Reactivar Prenómina'), findsOneWidget);
    expect(find.text('Editar observaciones'), findsNothing);
    expect(find.text('Cancelar Prenómina'), findsNothing);
  });

  testWidgets('reactiva la misma Prenómina desde su detalle de corte',
      tags: 'api-mode', (tester) async {
    var status = 'Cancelada';
    String? reactivationPath;
    await _open(tester, (options, handler) {
      if (options.path == '/finanzas/cortes/cut/prenomina/preparacion') {
        handler.resolve(Response(requestOptions: options, data: {
          ..._generated,
          'prenomina': {
            ...(_generated['prenomina'] as Map<String, Object?>),
            'id': 'payroll-original-uuid',
            'estado': status,
          },
        }));
      } else if (options.method == 'PATCH') {
        reactivationPath = options.path;
        status = 'En preparación';
        handler.resolve(Response(
            requestOptions: options, data: {'id': 'payroll-original-uuid'}));
      } else if (options.path == '/finanzas/prenominas') {
        handler.resolve(Response(requestOptions: options, data: <Object?>[]));
      } else {
        throw StateError('Ruta inesperada: ${options.path}');
      }
    }, role: UserRole.administradorFinanciero);
    await tester.pumpAndSettle();

    final reactivate = find.text('Reactivar Prenómina');
    await tester.ensureVisible(reactivate);
    await tester.tap(reactivate);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();

    expect(reactivationPath,
        '/finanzas/prenominas/payroll-original-uuid/reactivar');
    expect(status, 'En preparación');
    expect(find.text('Prenómina: En preparación'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('corte vacío explica el impedimento sin cargar el catálogo',
      tags: 'api-mode', (tester) async {
    final paths = <String>[];
    await _open(tester, (options, handler) {
      paths.add(options.path);
      handler.resolve(Response(requestOptions: options, data: {
        ..._preview,
        'impedimento_generacion':
            'Este corte todavía no contiene movimientos elegibles para Prenómina.',
      }));
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('no contiene movimientos elegibles'),
        findsOneWidget);
    expect(find.text('Generar prenómina'), findsNothing);
    expect(paths, ['/finanzas/cortes/cut/prenomina/preparacion']);
  });

  testWidgets('una respuesta perdida se concilia con la prenómina del corte',
      tags: 'api-mode', (tester) async {
    var posts = 0;
    await _open(tester, (options, handler) {
      if (options.method == 'POST') {
        posts++;
        handler.reject(DioException(
            requestOptions: options, type: DioExceptionType.receiveTimeout));
        return;
      }
      final data =
          posts == 0 ? ({..._generated}..remove('prenomina')) : _generated;
      handler.resolve(Response(requestOptions: options, data: data));
    });
    await tester.pumpAndSettle();
    final generate = find.text('Generar prenómina').last;
    await tester.ensureVisible(generate);
    await tester.tap(generate);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(posts, 1);
    expect(find.text('Prenómina del corte'), findsOneWidget);
    expect(
        find.text('La prenómina del corte está disponible.'), findsOneWidget);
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

final _generated = {
  ..._preview,
  'prenomina': {
    'id': 'nomina',
    'estado': 'Generada',
    'creado_en': '2026-12-16T12:00:00Z'
  },
  'total_referencial': '30.30',
  'comisiones_elegibles': 2,
  'por_receptor': [
    for (final (id, amount) in [('A', '10.10'), ('B', '20.20')])
      {
        'receptor_cliente_id': id,
        'receptor': 'Mismo nombre',
        'destino': 'Referidor',
        'comision_ids': [id],
        'monto_referencial': amount,
      },
  ],
  'movimientos': [
    for (final (id, amount) in [('A', '10.10'), ('B', '20.20')])
      {
        'comision_id': id,
        'concepto': 'Referidor',
        'monto_base': '100.00',
        'porcentaje_aplicado': amount,
        'monto_referencial': amount,
        'pago': {
          'id': 'pago-$id',
          'folio_recibo': 'RECIBO-$id',
          'contratos': {'folio': 'CON-$id'}
        },
      },
  ],
};

Future<void> _open(
  WidgetTester tester,
  void Function(RequestOptions, RequestInterceptorHandler) onRequest, {
  UserRole? role,
}) async {
  final dio = Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: onRequest));
  addTearDown(() => dio.close());
  await tester.pumpWidget(ProviderScope(
    overrides: [
      finanzasApiProvider.overrideWithValue(FinanzasApi(dio)),
      if (role != null)
        authControllerProvider.overrideWith((ref) => _RoleAuthController(role)),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      home: const Scaffold(body: PrenominaPreparacionPage(cutId: 'cut')),
    ),
  ));
}

class _RoleAuthController extends AuthController {
  _RoleAuthController(UserRole role)
      : super(
          AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
          demoMode: false,
          demoRole: role,
        ) {
    state = AsyncData(AuthSessionModel(
      id: 'user-id',
      name: 'Usuario de prueba',
      email: 'test@example.invalid',
      role: role,
    ));
  }
}
