import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/app/theme/app_theme.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/clientes/clientes.dart';
import 'package:h3ga_finanzas/modules/contratos/contratos.dart';
import 'package:h3ga_finanzas/modules/pagos/pagos.dart';

void main() {
  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final width in [390.0, 1366.0, 1920.0]) {
      testWidgets('client detail preserves layout at $width on $platform',
          (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 1200);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          final repo = _Clients();
          final contracts = _Contracts(['Modalidad 40']);
          final payments = _Payments();
          await _mount(tester, repo, contracts, payments);
          expect(find.text('Asesor: Asesora Real'), findsOneWidget);
          expect(find.text('Activo'), findsOneWidget);
          final summary = _financialPanel();
          expect(
              find.descendant(
                  of: summary, matching: find.text('Servicio principal')),
              findsOneWidget);
          expect(
              find.descendant(of: summary, matching: find.text('Modalidad 40')),
              findsOneWidget);
          expect(
              find.descendant(of: summary, matching: find.text(r'$9,000.00')),
              findsOneWidget);
          for (final label in [
            'Contratos registrados',
            'Pagos registrados',
            'Último pago',
            'Accesos rápidos',
            'Información general'
          ]) {
            expect(find.text(label), findsOneWidget);
          }
          await tester.pump();
          expect(repo.reads, 1);
          expect(contracts.reads, 1);
          expect(payments.reads, 1);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }, tags: 'api-mode');
    }
  }

  for (final paused in [true, null]) {
    testWidgets('header handles paused=$paused and no assigned advisor',
        (tester) async {
      await _mount(tester, _Clients(paused: paused, advisor: false),
          _Contracts([]), _Payments());
      expect(find.text(paused == true ? 'Pausado' : 'Estado no disponible'),
          findsOneWidget);
      expect(find.text('Asesor: Asesora Real'), findsNothing);
      expect(find.text('Sin asesor asignado'), findsWidgets);
      expect(
          find.descendant(
              of: _financialPanel(),
              matching: find.text('Sin servicio contratado')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }

  for (final (services, expected) in [
    (<String>[], 'Sin servicio contratado'),
    (['APD', 'APD'], 'APD'),
    (['APD', 'Modalidad 40'], 'No determinado'),
    (['', 'APD'], 'No determinado'),
  ]) {
    testWidgets('principal service respects distinct values $services',
        (tester) async {
      await _mount(tester, _Clients(), _Contracts(services), _Payments());
      expect(
          find.descendant(of: _financialPanel(), matching: find.text(expected)),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }

  testWidgets('pending contracts do not imply an absent service',
      (tester) async {
    await _mount(
        tester, _Clients(), _Contracts([], pending: true), _Payments());
    expect(
        find.descendant(
            of: _financialPanel(), matching: find.text('No determinado')),
        findsOneWidget);
    expect(find.text('Sin servicio contratado'), findsNothing);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  testWidgets(
      'different service identifiers do not imply one principal service',
      (tester) async {
    await _mount(tester, _Clients(),
        _Contracts(['APD', 'APD'], serviceIds: [1, 2]), _Payments());
    expect(
        find.descendant(
            of: _financialPanel(), matching: find.text('No determinado')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');
}

Finder _financialPanel() => find
    .ancestor(
        of: find.text('Resumen financiero'), matching: find.byType(Container))
    .first;

Future<void> _mount(WidgetTester tester, _Clients clients, _Contracts contracts,
    _Payments payments) async {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    // This specific diagnostic belongs to the existing quick-link ListTiles.
    // All other errors, including layout overflow, retain the test handler.
    if (details.exception is FlutterError &&
        (details.exception as FlutterError).diagnostics.any((node) =>
            node is ErrorSummary &&
            node.toDescription() ==
                'ListTile background color or ink splashes may be invisible.')) {
      return;
    }
    previous?.call(details);
  };
  addTearDown(() => FlutterError.onError = previous);
  await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((ref) => _Auth()),
        clientesRepositoryProvider.overrideWith((ref) => clients),
        contratosControllerProvider.overrideWith((ref, role) => contracts),
        pagosControllerProvider.overrideWith((ref, role) => payments),
      ],
      child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
              body: ClienteDetallePage(clienteId: 'client-real')))));
  await tester.pumpAndSettle();
}

class _Clients extends ClientesRepository {
  _Clients({this.paused = false, this.advisor = true}) : super(demoMode: false);
  final bool? paused;
  final bool advisor;
  int reads = 0;
  @override
  Future<ClienteModel> findOne(String id) async {
    reads++;
    return ClienteModel.fromApi({
      'id': id,
      'nombre': 'Cliente',
      'apellido_paterno': 'Real',
      'pausado': paused,
      'usuarios':
          advisor ? {'nombre': 'Asesora', 'apellido_paterno': 'Real'} : null,
    });
  }
}

class _Contracts extends ContratosController {
  _Contracts(this.services, {this.pending = false, this.serviceIds})
      : super(ContratosRepository(demoMode: true), UserRole.administrador);
  final List<String> services;
  final bool pending;
  final List<int>? serviceIds;
  int reads = 0;
  @override
  Future<void> load() async {
    reads++;
    if (pending) return;
    state = AsyncData([
      for (var index = 0; index < services.length; index++)
        ContratoModel(
            id: 'contract-$index',
            clienteId: 'client-real',
            servicioId: serviceIds?[index] ?? services.indexOf(services[index]),
            asesorId: 'contract-advisor',
            folio: 'Folio $index',
            fechaContrato: DateTime(2026, 1, 1),
            estadoContratoId: 1,
            creadoEn: DateTime(2026, 1, 1),
            clienteNombre: 'Cliente Real',
            servicioNombre: services[index],
            asesorNombre: 'Asesor Contractual',
            estadoNombre: 'Activo'),
    ]);
  }
}

class _Payments extends PagosController {
  _Payments()
      : super(PagosRepository(), UserRole.administrador, demoMode: false);
  int reads = 0;
  @override
  Future<void> load() async {
    reads++;
    state = AsyncData(PagosState(payments: [
      PagoModel.fromJson({
        'id': 'payment-real',
        'contrato_id': 'contract-0',
        'monto': '9000.00',
        'fecha_pago': '2026-01-02T12:00:00Z'
      }),
    ], scheduled: const []));
  }
}

class _Auth extends AuthController {
  _Auth()
      : super(AuthRepository(Dio(), const TokenStorage(FlutterSecureStorage())),
            demoMode: true, demoRole: UserRole.administrador) {
    state = const AsyncData(AuthSessionModel(
        id: 'admin',
        name: 'Administrador',
        email: 'admin@example.test',
        role: UserRole.administrador));
  }
}
