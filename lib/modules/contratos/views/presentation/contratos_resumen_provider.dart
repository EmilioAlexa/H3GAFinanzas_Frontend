import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/config/env.dart';
import '../../../../core/network/api_client.dart';
import '../../../auth/auth.dart';
import '../../controllers/contratos_controller.dart';

/// Main-screen-only read. Existing repositories and other contract screens keep
/// their HTTP behavior; no request is made for each contract or on table filters.
final contratosResumenProvider =
    FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
  if (AppEnv.demoMode) return null;
  final session = ref.watch(authControllerProvider).valueOrNull;
  if (session == null) return null;
  ref.watch(contratosControllerProvider(session.role)
      .select((state) => state.valueOrNull));
  final response = await ref.watch(apiClientProvider).get<Map<String, dynamic>>(
    '/finanzas/contratos',
    queryParameters: {'page': 1, 'limit': 1, 'incluir_resumen': true},
  );
  final summary = response.data?['resumen'];
  return summary is Map ? Map<String, dynamic>.from(summary) : null;
});
