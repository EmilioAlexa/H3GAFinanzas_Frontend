import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/config/env.dart';
import '../../modules/auth/auth.dart';
import '../../modules/pagos/controllers/pagos_controller.dart';
import '../network/api_client.dart';
import '../utils/payment_alert_rules.dart';
import 'finance_notification.dart';
import 'notification_updates.dart';

typedef NotificationAccount = ({String id, UserRole role});

final financeNotificationsProvider = StateNotifierProvider.autoDispose.family<
    FinanceNotificationsController,
    AsyncValue<NotificationInbox>,
    NotificationAccount>((ref, account) {
  final storage = ref.watch(tokenStorageProvider);
  final key =
      'finance_notifications_v1_${AppEnv.demoMode}_${account.role.name}_${account.id}';
  final api = ref.watch(apiClientProvider);
  final cancellation = CancelToken();
  ref.onDispose(cancellation.cancel);
  final controller = FinanceNotificationsController(
    fetch: AppEnv.demoMode
        ? () async {
            final notifier =
                ref.read(pagosControllerProvider(account.role).notifier);
            final current =
                ref.read(pagosControllerProvider(account.role)).valueOrNull;
            if (current == null) await notifier.load();
            return _demoNotifications(
                ref.read(pagosControllerProvider(account.role)).requireValue,
                account.role,
                DateTime.now());
          }
        : () async {
            final response = await api.get<Map<String, dynamic>>(
                '/finanzas/notificaciones',
                cancelToken: cancellation);
            return (response.data!['data'] as List)
                .cast<Map<String, dynamic>>()
                .map(FinanceNotification.fromJson)
                .toList();
          },
    readStored: () => storage.readLocalValue(key),
    saveStored: (value) => storage.writeLocalValue(key, value),
  );
  if (AppEnv.demoMode) {
    ref.listen(pagosControllerProvider(account.role), (_, next) {
      if (next.hasValue) unawaited(controller.refresh(afterMutation: true));
    });
  } else {
    ref.listen(notificationUpdatesProvider,
        (_, __) => unawaited(controller.refresh(afterMutation: true)));
  }
  unawaited(controller.refresh());
  return controller;
});

class NotificationInbox {
  const NotificationInbox(this.items, this.readKeys);
  final List<FinanceNotification> items;
  final Set<String> readKeys;

  int get unread => items.length - readKeys.length;
}

class FinanceNotificationsController
    extends StateNotifier<AsyncValue<NotificationInbox>> {
  FinanceNotificationsController({
    required this.fetch,
    required this.readStored,
    required this.saveStored,
  }) : super(const AsyncLoading());

  final Future<List<FinanceNotification>> Function() fetch;
  final Future<String?> Function() readStored;
  final Future<void> Function(String) saveStored;
  Set<String>? _read;
  Future<void>? _pending;
  Future<void> _write = Future.value();
  bool _refreshAgain = false;

  Future<void> refresh({bool afterMutation = false}) {
    final pending = _pending;
    if (pending != null) {
      _refreshAgain |= afterMutation;
      return pending;
    }
    return _pending = Future.microtask(_refresh);
  }

  Future<void> _refresh() async {
    try {
      if (!mounted) return;
      do {
        _refreshAgain = false;
        if (!state.hasValue) state = const AsyncLoading();
        try {
          _read ??= await _loadRead();
          if (!mounted) return;
          final result = await fetch();
          if (!mounted) return;
          final unique = {for (final item in result) item.key: item};
          final activeRead = _read!.intersection(unique.keys.toSet());
          if (_read!.length != activeRead.length) _saveRead(activeRead);
          state =
              AsyncData(NotificationInbox(unique.values.toList(), activeRead));
        } catch (error, stack) {
          if (!mounted) return;
          state = AsyncError(error, stack);
        }
      } while (_refreshAgain);
    } finally {
      _pending = null;
    }
  }

  Future<Set<String>> _loadRead() async {
    try {
      final raw = await readStored();
      return raw == null
          ? {}
          : (jsonDecode(raw) as List).whereType<String>().toSet();
    } catch (_) {
      return {};
    }
  }

  void markRead(String key) {
    final current = state.valueOrNull;
    if (current == null ||
        current.readKeys.contains(key) ||
        !current.items.any((item) => item.key == key)) {
      return;
    }
    final updated = {...current.readKeys, key};
    _saveRead(updated);
    state = AsyncData(NotificationInbox(current.items, updated));
  }

  void _saveRead(Set<String> keys) {
    _read = keys;
    final value = jsonEncode(keys.toList());
    _write = _write.then((_) => saveStored(value)).catchError((Object _) {});
  }
}

List<FinanceNotification> _demoNotifications(
    PagosState? state, UserRole role, DateTime now) {
  if (state == null) return [];
  final items = <FinanceNotification>[];
  for (final payment in state.payments) {
    final type = switch ((role, payment.estado)) {
      (UserRole.asesor, 'Rechazado') => FinanceNotificationType.rejectedPayment,
      (
        UserRole.administradorFinanciero,
        'Por revisar' || 'Pendiente de revisión financiera'
      ) =>
        FinanceNotificationType.financialReview,
      (
        UserRole.administrador,
        'Por revisar' || 'Pendiente de revisi\u00f3n financiera'
      ) =>
        FinanceNotificationType.financialReview,
      (
        UserRole.administrador,
        'por autorizar' || 'Pendiente de autorización'
      ) =>
        FinanceNotificationType.finalAuthorization,
      _ => null,
    };
    if (type == null) continue;
    items.add(FinanceNotification(
      key: '${type.code}:${payment.id}:${payment.historial.length}',
      type: type,
      recordId: payment.id,
      client: payment.clienteNombre,
      folio: payment.contratoFolio,
      date: payment.fechaRegistro?.toUtc().toIso8601String(),
    ));
  }
  for (final schedule in state.scheduled) {
    final due = schedule.fechaVencimiento;
    if (due == null ||
        daysUntilPayment(due, now) >= 0 ||
        !const {'Pendiente', 'Vencido'}.contains(schedule.estado)) {
      continue;
    }
    final validated = state.payments
        .where(
            (p) => p.pagoProgramadoId == schedule.id && p.estado == 'Validado')
        .fold(Decimal.zero, (sum, p) => sum + p.monto);
    final balance = schedule.saldoPendienteConfirmado ??
        (schedule.montoEsperado == null
            ? null
            : schedule.montoEsperado! - validated);
    if (balance == null || balance <= Decimal.zero) continue;
    final date = due.toIso8601String().split('T').first;
    items.add(FinanceNotification(
      key: 'programacion_vencida:${schedule.id}:$date',
      type: FinanceNotificationType.overdueSchedule,
      recordId: schedule.id,
      client: schedule.clienteNombre,
      folio: schedule.contratoFolio,
      date: date,
    ));
  }
  return items;
}
