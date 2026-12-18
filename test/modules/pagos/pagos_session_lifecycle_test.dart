import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/storage/token_storage.dart';
import 'package:h3ga_finanzas/modules/auth/auth.dart';
import 'package:h3ga_finanzas/modules/pagos/controllers/pagos_controller.dart';
import 'package:h3ga_finanzas/modules/pagos/models/pago_model.dart';
import 'package:h3ga_finanzas/modules/pagos/models/pago_programado_model.dart';
import 'package:h3ga_finanzas/modules/pagos/repositories/pagos_repository.dart';

void main() {
  test('payments and schedules load only while the real session is active',
      tags: 'api-mode', () async {
    final dio = Dio();
    addTearDown(dio.close);
    final repository = _CountingRepository();
    final auth = _TestAuthController(
        AuthRepository(dio, const TokenStorage(FlutterSecureStorage())));
    final container = ProviderContainer(overrides: [
      authControllerProvider.overrideWith((ref) => auth),
      pagosRepositoryProvider.overrideWithValue(repository),
    ]);
    addTearDown(container.dispose);

    final payments = pagosControllerProvider(UserRole.administrador);
    // Keep the old view subscribed across logout, as during route disposal.
    container.listen(payments, (_, __) {});
    container.listen(pagosControllerProvider(UserRole.asesor), (_, __) {});
    await container.pump();
    expect(repository.calls, isEmpty);

    auth.startSession();
    await container.pump();
    expect(repository.calls, ['payments', 'scheduled']);

    await auth.logout();
    await container.pump();
    expect(repository.calls, ['payments', 'scheduled']);
  });
}

class _TestAuthController extends AuthController {
  _TestAuthController(super.repository)
      : super(demoMode: false, demoRole: UserRole.administrador);

  void startSession() => state = const AsyncData(AuthSessionModel(
      id: 'test-admin',
      name: 'Administrador de prueba',
      email: 'admin@example.test',
      role: UserRole.administrador));

  @override
  Future<void> logout() async => state = const AsyncData(null);
}

class _CountingRepository extends PagosRepository {
  final calls = <String>[];

  @override
  Future<List<PagoModel>> payments(
      {Map<String, dynamic> filters = const {}}) async {
    calls.add('payments');
    return [];
  }

  @override
  Future<List<PagoProgramadoModel>> scheduled({String? contractId}) async {
    calls.add('scheduled');
    return [];
  }
}
