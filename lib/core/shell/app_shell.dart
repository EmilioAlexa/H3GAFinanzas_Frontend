import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../modules/auth/auth.dart';
import '../../modules/busqueda/busqueda.dart';
import '../../modules/pagos/pagos.dart';
import '../responsive/responsive.dart';
import '../responsive/window_size_class.dart';
import '../utils/payment_alert_rules.dart';
import 'shell_item.dart';
import 'shell_navigation.dart';

class AppShell extends ConsumerWidget {
  const AppShell({required this.session, required this.child, super.key});

  final AuthSessionModel session;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => LayoutBuilder(
        builder: (context, constraints) {
          final size = Responsive.classify(constraints.maxWidth);
          final usesDrawer =
              Responsive.usesCollapsedNavigation(constraints.maxWidth);
          final items = visibleShellItems(session.role);
          final currentPath = GoRouterState.of(context).uri.path;

          return Scaffold(
            appBar: usesDrawer
                ? AppBar(
                    automaticallyImplyLeading: false,
                    leading: Builder(
                      builder: (scaffoldContext) => IconButton(
                        tooltip: 'Abrir navegación',
                        onPressed: () =>
                            Scaffold.of(scaffoldContext).openDrawer(),
                        icon: const Icon(Icons.menu),
                      ),
                    ),
                    title: _searchControl(context, session.role),
                    actions: [
                      _notificationButton(context, session.role, ref),
                      Padding(
                        padding: const EdgeInsets.only(right: AppTheme.space3),
                        child: CircleAvatar(
                          radius: 17,
                          backgroundColor: AppTheme.secondarySoft,
                          foregroundColor: AppTheme.primary,
                          child: Text(_initials(session.name)),
                        ),
                      ),
                    ],
                  )
                : null,
            drawer: usesDrawer
                ? Drawer(
                    width: constraints.maxWidth * .86 > 280
                        ? 280
                        : constraints.maxWidth * .86,
                    backgroundColor: AppTheme.primary,
                    child: SafeArea(
                      child: _fullNavigation(
                        context,
                        ref,
                        items,
                        currentPath,
                        session,
                        compact: true,
                      ),
                    ),
                  )
                : null,
            bottomNavigationBar: size == WindowSizeClass.compacto
                ? Builder(
                    builder: (scaffoldContext) =>
                        _mobileNavigation(scaffoldContext, items, currentPath))
                : null,
            body: Row(children: [
              if (!usesDrawer)
                SizedBox(
                  key: const Key('expanded-sidebar'),
                  width: 252,
                  child: _fullNavigation(
                    context,
                    ref,
                    items,
                    currentPath,
                    session,
                    compact: false,
                  ),
                ),
              Expanded(
                child: Column(children: [
                  if (!usesDrawer) _desktopTopBar(context, session, ref),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, contentConstraints) => Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: contentConstraints.maxWidth >
                                  Responsive.contentMaxWidth
                              ? Responsive.contentMaxWidth
                              : contentConstraints.maxWidth,
                          height: contentConstraints.maxHeight,
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ]),
          );
        },
      );

  Widget _mobileNavigation(
    BuildContext context,
    List<ShellItem> items,
    String currentPath,
  ) {
    const primaryPaths = ['/dashboard', '/clientes', '/servicios', '/pagos'];
    final selected = primaryPaths.indexWhere(
        (path) => currentPath == path || currentPath.startsWith('$path/'));
    return BottomNavigationBar(
      currentIndex: selected < 0 ? 4 : selected,
      items: const [
        BottomNavigationBarItem(
          icon: Icon(Icons.home_outlined),
          activeIcon: Icon(Icons.home),
          label: 'Inicio',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.people_outline),
          activeIcon: Icon(Icons.people),
          label: 'Clientes',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.business_center_outlined),
          activeIcon: Icon(Icons.business_center),
          label: 'Servicios',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.credit_card_outlined),
          activeIcon: Icon(Icons.credit_card),
          label: 'Pagos',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.menu),
          activeIcon: Icon(Icons.menu),
          label: 'Más',
        ),
      ],
      onTap: (index) {
        if (index < primaryPaths.length) {
          context.go(primaryPaths[index]);
          return;
        }
        Scaffold.of(context).openDrawer();
      },
    );
  }

  Widget _fullNavigation(
    BuildContext context,
    WidgetRef ref,
    List<ShellItem> items,
    String currentPath,
    AuthSessionModel user, {
    required bool compact,
  }) {
    final groupedItems = <ShellSection, List<ShellItem>>{};
    for (final item in items) {
      groupedItems.putIfAbsent(item.section, () => []).add(item);
    }

    return ColoredBox(
      color: AppTheme.primary,
      child: Column(children: [
        _brandHeader(context, compact),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: AppTheme.space2),
            children: [
              for (final section in ShellSection.values)
                if (groupedItems[section]?.isNotEmpty ?? false) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppTheme.space4,
                      AppTheme.space3,
                      AppTheme.space3,
                      AppTheme.space1,
                    ),
                    child: Text(
                      _sectionLabel(section).toUpperCase(),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppTheme.white.withValues(alpha: .43),
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                          ),
                    ),
                  ),
                  for (final item in groupedItems[section]!)
                    _navigationItem(
                      context,
                      item,
                      selected: _isSelected(item.path, currentPath),
                      compact: compact,
                      validationCount: _pendingValidationCount(ref, user.role),
                    ),
                ],
            ],
          ),
        ),
        _userArea(context, ref, user, compact: compact),
      ]),
    );
  }

  Widget _brandHeader(BuildContext context, bool compact) => Container(
        height: 74,
        padding: const EdgeInsets.fromLTRB(
          AppTheme.space4,
          AppTheme.space3,
          AppTheme.space3,
          AppTheme.space3,
        ),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: AppTheme.white.withValues(alpha: .08)),
          ),
        ),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
            child: Image.asset(
              'assets/images/h3ga_logo.png',
              width: 42,
              height: 42,
              fit: BoxFit.contain,
              semanticLabel: 'Logotipo H3GA',
            ),
          ),
          const SizedBox(width: AppTheme.space3),
          const Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'H3GA',
                  style: TextStyle(
                    color: AppTheme.white,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'Georgia',
                    fontSize: 19,
                    letterSpacing: .7,
                  ),
                ),
                Text(
                  'FINANZAS',
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 10,
                    letterSpacing: 2.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (compact)
            IconButton(
              tooltip: 'Cerrar navegación',
              color: AppTheme.white,
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.close),
            ),
        ]),
      );

  Widget _navigationItem(
    BuildContext context,
    ShellItem item, {
    required bool selected,
    required bool compact,
    required int validationCount,
  }) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.space2),
        child: Container(
          height: 43,
          margin: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            color: selected
                ? AppTheme.secondary.withValues(alpha: .15)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTheme.radiusField),
            border: Border(
              left: BorderSide(
                color: selected ? AppTheme.secondary : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radiusField),
            onTap: () {
              if (compact) Navigator.of(context).maybePop();
              context.go(item.path);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppTheme.space3),
              child: Row(children: [
                Icon(
                  item.icon,
                  size: 20,
                  semanticLabel: item.label,
                  color: selected
                      ? AppTheme.secondary
                      : AppTheme.white.withValues(alpha: .65),
                ),
                const SizedBox(width: AppTheme.space3),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected
                          ? AppTheme.white
                          : AppTheme.white.withValues(alpha: .76),
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (item.path == '/validacion' && validationCount > 0)
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppTheme.gold,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$validationCount',
                      style: const TextStyle(
                        color: AppTheme.black,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      );

  Widget _userArea(
    BuildContext context,
    WidgetRef ref,
    AuthSessionModel user, {
    required bool compact,
  }) {
    final roleText = switch (user.role) {
      UserRole.administrador => 'Administrador',
      UserRole.administradorFinanciero => 'Admin. financiero',
      UserRole.asesor => 'Asesor',
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.space3,
        AppTheme.space2,
        AppTheme.space3,
        AppTheme.space3,
      ),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: AppTheme.white.withValues(alpha: .08)),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextButton.icon(
          onPressed: () {
            if (compact) Navigator.of(context).maybePop();
            _logout(ref);
          },
          style: TextButton.styleFrom(
            foregroundColor: AppTheme.white.withValues(alpha: .78),
            alignment: Alignment.centerLeft,
            minimumSize: const Size(48, 48),
            backgroundColor: Colors.transparent,
            overlayColor: AppTheme.secondary,
          ),
          icon: const Icon(Icons.logout, size: 19),
          label: const Text('Cerrar sesión'),
        ),
        const SizedBox(height: AppTheme.space2),
        Divider(color: AppTheme.white.withValues(alpha: .08), height: 1),
        Padding(
          padding: const EdgeInsets.only(top: AppTheme.space3),
          child: Row(children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: AppTheme.secondary,
              foregroundColor: AppTheme.black,
              child: Text(_initials(user.name)),
            ),
            const SizedBox(width: AppTheme.space2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    roleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.white.withValues(alpha: .58),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _desktopTopBar(
    BuildContext context,
    AuthSessionModel user,
    WidgetRef ref,
  ) {
    final searchWidth =
        (MediaQuery.sizeOf(context).width * .38).clamp(300.0, 520.0).toDouble();
    final roleText = switch (user.role) {
      UserRole.administrador => 'Administrador',
      UserRole.administradorFinanciero => 'Admin. financiero',
      UserRole.asesor => 'Asesor',
    };
    return Container(
      key: const Key('desktop-shell-header'),
      height: 65,
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.space6),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: .96),
        border: const Border(bottom: BorderSide(color: AppTheme.line)),
        boxShadow: const [AppTheme.shadowXs],
      ),
      child: Row(children: [
        SizedBox(
          width: searchWidth,
          child: _searchControl(context, user.role),
        ),
        const Spacer(),
        _notificationButton(context, user.role, ref),
        const SizedBox(width: AppTheme.space3),
        const VerticalDivider(indent: 14, endIndent: 14),
        const SizedBox(width: AppTheme.space3),
        CircleAvatar(
          radius: 17,
          backgroundColor: AppTheme.secondarySoft,
          foregroundColor: AppTheme.primary,
          child: Text(_initials(user.name)),
        ),
        const SizedBox(width: AppTheme.space3),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(user.name,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(roleText,
                style: const TextStyle(color: AppTheme.muted, fontSize: 12)),
          ],
        ),
      ]),
    );
  }

  Widget _searchControl(BuildContext context, UserRole role) =>
      GlobalSearchBar(role: role);

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'
        .toUpperCase();
  }

  Widget _notificationButton(
    BuildContext context,
    UserRole role,
    WidgetRef ref,
  ) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final menuWidth = screenWidth < 352 ? screenWidth - 32 : 328.0;
    final notifications = _notifications(ref, role);
    return PopupMenuButton<int>(
      tooltip: 'Notificaciones',
      offset: const Offset(0, 46),
      color: AppTheme.surface,
      elevation: 12,
      shadowColor: AppTheme.primary.withValues(alpha: .16),
      menuPadding: EdgeInsets.zero,
      constraints: BoxConstraints(minWidth: menuWidth, maxWidth: menuWidth),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        side: const BorderSide(color: AppTheme.line),
      ),
      onSelected: (selection) {
        if (selection > 0 && selection <= notifications.length) {
          context.go(notifications[selection - 1].route);
        }
      },
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.notifications_none_outlined, color: AppTheme.muted),
          if (notifications.isNotEmpty)
            Positioned(
              top: -2,
              right: -2,
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: Colors.red,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.surface, width: 1.5),
                ),
              ),
            ),
        ],
      ),
      itemBuilder: (menuContext) => [
        PopupMenuItem<int>(
          enabled: false,
          padding: EdgeInsets.zero,
          child: SizedBox(
            width: menuWidth - 24,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.space4,
                AppTheme.space3,
                AppTheme.space4,
                AppTheme.space2,
              ),
              child: Row(
                children: [
                  const Icon(Icons.notifications_none_outlined,
                      color: AppTheme.secondaryDark),
                  const SizedBox(width: AppTheme.space2),
                  Text(
                    'Notificaciones',
                    style: Theme.of(menuContext)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (notifications.isEmpty)
          PopupMenuItem<int>(
            enabled: false,
            padding: EdgeInsets.zero,
            child: SizedBox(
              width: menuWidth - 24,
              child: const Padding(
                padding: EdgeInsets.fromLTRB(
                  AppTheme.space4,
                  AppTheme.space4,
                  AppTheme.space4,
                  AppTheme.space3,
                ),
                child: Column(
                  children: [
                    Icon(Icons.notifications_off_outlined,
                        size: 32, color: AppTheme.muted),
                    SizedBox(height: AppTheme.space2),
                    Text(
                      'No hay notificaciones nuevas',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: AppTheme.space1),
                    Text(
                      'Las alertas aparecerán aquí cuando estén disponibles.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          for (var index = 0; index < notifications.length; index++)
            PopupMenuItem<int>(
              value: index + 1,
              padding: EdgeInsets.zero,
              child: SizedBox(
                width: menuWidth - 24,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTheme.space2,
                    vertical: AppTheme.space1,
                  ),
                  child: ListTile(
                    leading: Icon(notifications[index].icon,
                        color: AppTheme.secondaryDark),
                    title: Text(notifications[index].title),
                    subtitle: Text(notifications[index].detail),
                    dense: true,
                  ),
                ),
              ),
            ),
      ],
    );
  }

  int _pendingValidationCount(WidgetRef ref, UserRole role) {
    final state = ref.watch(pagosControllerProvider(role)).valueOrNull;
    return state?.payments
            .where((payment) => needsFinancialReview(payment.estado))
            .length ??
        0;
  }

  List<({String title, String detail, String route, IconData icon})>
      _notifications(WidgetRef ref, UserRole role) {
    final state = ref.watch(pagosControllerProvider(role)).valueOrNull;
    if (state == null) return const [];
    final result =
        <({String title, String detail, String route, IconData icon})>[];
    if (role == UserRole.asesor) {
      for (final payment in state.payments.where((payment) =>
          payment.estado == 'Validado' || payment.estado == 'Rechazado')) {
        result.add((
          title:
              payment.estado == 'Validado' ? 'Pago validado' : 'Pago rechazado',
          detail: '${payment.folio} · ${payment.clienteNombre}',
          route: '/pagos/${payment.id}',
          icon: payment.estado == 'Validado'
              ? Icons.check_circle_outline
              : Icons.cancel_outlined,
        ));
      }
    } else {
      for (final payment in state.payments
          .where((payment) => needsFinancialReview(payment.estado))) {
        result.add((
          title: 'Pago pendiente de validar',
          detail: '${payment.folio} · ${payment.clienteNombre}',
          route: '/validacion/${payment.id}',
          icon: Icons.fact_check_outlined,
        ));
      }
    }
    // Date-only obligations are evaluated in America/Cancun (UTC-5).
    final now = DateTime.now();
    for (final schedule in state.scheduled) {
      final date = schedule.fechaVencimiento;
      if (!showsScheduledAlert(schedule.estado, date, now)) continue;
      final days = daysUntilPayment(date!, now);
      result.add((
        title: days < 0 ? 'Pago programado vencido' : 'Fecha proxima de pago',
        detail: '${schedule.clienteNombre} | ${schedule.contratoFolio}',
        route: '/pagos-programados',
        icon: days < 0 ? Icons.warning_amber_outlined : Icons.event_outlined,
      ));
    }
    return result.take(8).toList();
  }

  String _sectionLabel(ShellSection section) => switch (section) {
        ShellSection.general => 'General',
        ShellSection.seguimiento => 'Seguimiento',
        ShellSection.finanzas => 'Finanzas',
        ShellSection.administracion => 'Administración',
      };

  bool _isSelected(String path, String currentPath) => path == '/servicios'
      ? currentPath == path
      : currentPath == path || currentPath.startsWith('$path/');

  void _logout(WidgetRef ref) =>
      ref.read(authControllerProvider.notifier).logout();
}
