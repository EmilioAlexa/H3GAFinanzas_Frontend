import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:h3ga_finanzas/core/network/api_client.dart';
import 'package:h3ga_finanzas/core/notifications/finance_notification.dart';
import 'package:h3ga_finanzas/core/notifications/notification_bell.dart';
import 'package:h3ga_finanzas/core/notifications/notifications_controller.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';

const _account = (id: 'advisor', role: UserRole.asesor);
const _record = '30000000-0000-4000-8000-000000000001';
const _notice = FinanceNotification(
  key: 'pago_rechazado:payment:first',
  type: FinanceNotificationType.rejectedPayment,
  recordId: _record,
  client: 'Cliente de prueba',
  folio: 'M100001',
  date: '2026-12-15T01:30:00Z',
);

void main() {
  test('agrupa claves, elimina avisos inactivos y reconoce un nuevo rechazo',
      () async {
    var result = [_notice, _notice];
    var stored = '["inactivo"]';
    final controller = FinanceNotificationsController(
      fetch: () async => result,
      readStored: () async => stored,
      saveStored: (value) async => stored = value,
    );
    addTearDown(controller.dispose);
    await controller.refresh();
    expect(controller.state.requireValue.unread, 1);
    controller.markRead(_notice.key);
    expect(controller.state.requireValue.unread, 0);
    await controller.refresh();
    expect(stored, contains(_notice.key));
    result = [];
    await controller.refresh();
    expect(controller.state.requireValue.items, isEmpty);
    result = [
      const FinanceNotification(
        key: 'pago_rechazado:payment:second',
        type: FinanceNotificationType.rejectedPayment,
        recordId: _record,
        client: '',
        folio: 'M100001',
        date: null,
      ),
    ];
    await controller.refresh();
    expect(controller.state.requireValue.unread, 1);
  });

  test('agrupa refrescos y solicita otro si cambia un pago en pleno GET',
      () async {
    final first = Completer<List<FinanceNotification>>();
    var queries = 0;
    final controller = FinanceNotificationsController(
      fetch: () async => ++queries == 1 ? first.future : [],
      readStored: () async => null,
      saveStored: (_) async {},
    );
    addTearDown(controller.dispose);
    final pending = controller.refresh();
    expect(identical(controller.refresh(), pending), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(queries, 1);
    unawaited(controller.refresh(afterMutation: true));
    first.complete([_notice]);
    await pending;
    expect(queries, 2);
    expect(controller.state.requireValue.items, isEmpty);
  });

  test('usa el UUID de la programación y la fecha civil de Cancún', () {
    final overdue = FinanceNotification.fromJson({
      'clave': 'programacion_vencida:$_record',
      'tipo': 'programacion_vencida',
      'registro_id': _record,
      'cliente': '',
      'folio': 'M100001',
      'fecha': '2026-12-14',
    });
    expect(overdue.route, '/pagos-programados?aviso=$_record');
    expect(overdue.detail, 'M100001 · 14/12/2026');
    expect(_notice.detail, contains('14/12/2026 · 20:30 h'));
  });

  for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
    testWidgets('campana a ${width.toInt()} px, error recuperable y lectura',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var offline = true;
      final router = GoRouter(routes: [
        GoRoute(
            path: '/',
            builder: (_, __) => const Scaffold(
                  body: Align(
                      alignment: Alignment.topRight,
                      child: NotificationBell(account: _account)),
                )),
        GoRoute(
            path: '/pagos/:id',
            builder: (_, state) => Scaffold(
                  body: Text('Pago ${state.pathParameters['id']}'),
                )),
      ]);
      addTearDown(router.dispose);

      await tester.pumpWidget(ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((ref) => _TestAuth(
                AuthRepository(ref.read(apiClientProvider),
                    ref.read(tokenStorageProvider)),
              )),
          financeNotificationsProvider(_account).overrideWith((_) {
            final controller = FinanceNotificationsController(
              fetch: () async {
                if (offline) throw StateError('HTTP');
                return [_notice];
              },
              readStored: () async => null,
              saveStored: (_) async {},
            );
            unawaited(controller.refresh());
            return controller;
          }),
        ],
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Notificaciones'));
      await tester.pumpAndSettle();
      expect(find.text('No se pudieron cargar las notificaciones.'),
          findsOneWidget);
      offline = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Pago rechazado'), findsOneWidget);
      await tester.tap(find.byTooltip('Marcar como leída'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Marcar como leída'), findsNothing);
      await tester.tap(find.text('Pago rechazado'));
      await tester.pumpAndSettle();
      expect(find.text('Pago $_record'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

class _TestAuth extends AuthController {
  _TestAuth(super.repository)
      : super(
          demoMode: false,
          demoRole: _account.role,
        ) {
    state = const AsyncData(AuthSessionModel(
      id: 'advisor',
      name: 'Asesor de prueba',
      email: 'advisor@example.test',
      role: UserRole.asesor,
    ));
  }
}
