import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/config/env.dart';
import '../../app/theme/app_theme.dart';
import '../../modules/auth/auth.dart';
import 'finance_notification.dart';
import 'notifications_controller.dart';

class NotificationBell extends ConsumerStatefulWidget {
  const NotificationBell({required this.account, super.key});
  final NotificationAccount account;

  @override
  ConsumerState<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends ConsumerState<NotificationBell>
    with WidgetsBindingObserver {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle == null || lifecycle == AppLifecycleState.resumed) {
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    if (!AppEnv.demoMode) {
      _timer = Timer.periodic(const Duration(minutes: 1), (_) => _refresh());
    }
  }

  void _refresh() => unawaited(ref
      .read(financeNotificationsProvider(widget.account).notifier)
      .refresh());

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startTimer();
      _refresh();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    final unread = ref.watch(financeNotificationsProvider(account)
        .select((state) => state.valueOrNull?.unread ?? 0));
    final screen = MediaQuery.sizeOf(context);
    final menuWidth = screen.width < 352 ? screen.width - 32 : 328.0;
    return PopupMenuButton<FinanceNotification>(
      tooltip:
          unread == 0 ? 'Notificaciones' : 'Notificaciones ($unread sin leer)',
      offset: const Offset(0, 46),
      color: AppTheme.surface,
      elevation: 12,
      shadowColor: AppTheme.primary.withValues(alpha: .16),
      menuPadding: EdgeInsets.zero,
      constraints: BoxConstraints.tightFor(width: menuWidth),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        side: const BorderSide(color: AppTheme.line),
      ),
      onOpened: _refresh,
      onSelected: (item) {
        if (!mounted || widget.account != account) return;
        ref
            .read(financeNotificationsProvider(account).notifier)
            .markRead(item.key);
        context.go(item.route);
      },
      icon: Badge(
        isLabelVisible: unread > 0,
        backgroundColor: Colors.red,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: const Icon(Icons.notifications_none_outlined,
            color: AppTheme.muted),
      ),
      itemBuilder: (_) => [
        PopupMenuItem<FinanceNotification>(
          enabled: false,
          padding: EdgeInsets.zero,
          child: SizedBox(
            width: menuWidth,
            child: _InboxMenu(account: account, maxHeight: screen.height * .55),
          ),
        ),
      ],
    );
  }
}

class _InboxMenu extends ConsumerWidget {
  const _InboxMenu({required this.account, required this.maxHeight});
  final NotificationAccount account;
  final double maxHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authControllerProvider).valueOrNull;
    if (session?.id != account.id || session?.role != account.role) {
      return const SizedBox.shrink();
    }
    final provider = financeNotificationsProvider(account);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTheme.space4,
            AppTheme.space3,
            AppTheme.space4,
            AppTheme.space2,
          ),
          child: Row(children: [
            const Icon(Icons.notifications_none_outlined,
                color: AppTheme.secondaryDark),
            const SizedBox(width: AppTheme.space2),
            Text('Notificaciones',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ]),
        ),
        state.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(AppTheme.space4),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, __) => Padding(
            padding: const EdgeInsets.all(AppTheme.space4),
            child: Column(
              children: [
                const Text('No se pudieron cargar las notificaciones.',
                    textAlign: TextAlign.center),
                TextButton(
                    onPressed: () => controller.refresh(),
                    child: const Text('Reintentar')),
              ],
            ),
          ),
          data: (inbox) => inbox.items.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(AppTheme.space4),
                  child: Column(children: [
                    Icon(Icons.notifications_off_outlined,
                        size: 32, color: AppTheme.muted),
                    SizedBox(height: AppTheme.space2),
                    Text('No hay notificaciones',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                )
              : ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxHeight),
                  child: ListView.builder(
                    shrinkWrap: true,
                    primary: false,
                    padding: EdgeInsets.zero,
                    itemCount: inbox.items.length,
                    itemBuilder: (context, index) {
                      final item = inbox.items[index];
                      final unread = !inbox.readKeys.contains(item.key);
                      return ListTile(
                        key: ValueKey(item.key),
                        dense: true,
                        leading: Padding(
                          padding:
                              const EdgeInsets.only(left: AppTheme.space4),
                          child: Icon(
                            switch (item.type) {
                              FinanceNotificationType.rejectedPayment =>
                                Icons.cancel_outlined,
                              FinanceNotificationType.overdueSchedule =>
                                Icons.warning_amber_outlined,
                              _ => Icons.fact_check_outlined,
                            },
                            color: AppTheme.secondaryDark,
                          ),
                        ),
                        title: Text(item.type.title,
                            style: TextStyle(
                                fontWeight: unread ? FontWeight.w700 : null)),
                        subtitle: Text(item.detail),
                        trailing: unread
                            ? IconButton(
                                tooltip: 'Marcar como leída',
                                onPressed: () => controller.markRead(item.key),
                                icon: const Icon(Icons.done,
                                    size: 18, color: AppTheme.secondaryDark),
                              )
                            : null,
                        onTap: () => Navigator.of(context).pop(item),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}
