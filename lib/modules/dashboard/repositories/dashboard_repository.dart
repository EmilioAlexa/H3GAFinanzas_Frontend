import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/config/env.dart';
import '../../../core/network/finanzas_api.dart';
import '../../auth/auth.dart';
import '../fixtures/dashboard_demo_fixtures.dart';
import '../models/dashboard_model.dart';
import '../presentation/dashboard_response_mapper.dart';

class DashboardRepository {
  const DashboardRepository({required this.demoMode, this.api});

  final bool demoMode;
  final FinanzasApi? api;

  Future<DashboardModel?> load(UserRole role) async {
    if (demoMode) return DashboardDemoFixtures.forRole(role);
    final body = await api!.detail('/finanzas/dashboard');
    return DashboardResponseMapper.fromResponse(body);
  }
}

final dashboardRepositoryProvider = Provider<DashboardRepository>(
  (ref) => DashboardRepository(
      demoMode: AppEnv.demoMode, api: ref.watch(finanzasApiProvider)),
);
