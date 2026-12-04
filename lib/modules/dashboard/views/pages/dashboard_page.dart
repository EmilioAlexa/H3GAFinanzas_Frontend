import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/export/document_export_service.dart';
import '../../../../core/platform/file_platform_factory.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/responsive/window_size_class.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_metric_card.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/auth.dart';
import '../../controllers/dashboard_controller.dart';
import '../../models/dashboard_model.dart';
import '../widgets/dashboard_weekly_chart.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    return auth.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stackTrace) => const AppStatePanel(
        icon: Icons.person_off_outlined,
        title: 'No se pudo cargar la sesión',
        message: 'Vuelve a iniciar sesión para consultar el Dashboard.',
      ),
      data: (session) {
        if (session == null) {
          return const AppStatePanel(
            icon: Icons.lock_outline,
            title: 'Inicia sesión para continuar',
            message: 'El Dashboard requiere una sesión activa.',
          );
        }

        final state = ref.watch(dashboardControllerProvider(session.role));
        return state.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => AppStatePanel(
            icon: Icons.cloud_off_outlined,
            title: 'No se pudo cargar el Dashboard',
            message: 'Inténtalo de nuevo.',
            action: AppButton(
              label: 'Reintentar',
              variant: AppButtonVariant.secondary,
              expand: false,
              onPressed: () => ref
                  .read(dashboardControllerProvider(session.role).notifier)
                  .load(),
            ),
          ),
          data: (model) => model == null
              ? const AppStatePanel(
                  icon: Icons.dashboard_customize_outlined,
                  title: 'Sin información disponible',
                  message: 'No fue posible cargar los indicadores del periodo.',
                )
              : _dashboardContent(context, session, model),
        );
      },
    );
  }

  Widget _dashboardContent(
    BuildContext context,
    AuthSessionModel session,
    DashboardModel model,
  ) {
    final today =
        model.isRealData ? dashboardCancunTime(DateTime.now()) : DateTime.now();
    final date = DateFormat('EEEE, d MMMM', 'es_MX').format(today);
    final firstName = session.name.trim().split(RegExp(r'\s+')).first;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Responsive.of(context);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(AppTheme.space6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppPageHeader(
                eyebrow: date,
                title: 'Buen día, $firstName',
                description: model.isAdvisor
                    ? 'Resumen de tus clientes y operaciones asignadas.'
                    : 'Este es el estado financiero y operativo de hoy.',
                actions: [
                  if (!model.isAdvisor)
                    OutlinedButton.icon(
                      onPressed: () => _exportDashboard(context, model),
                      icon: const Icon(Icons.download_outlined),
                      label: const Text('Exportar'),
                    ),
                  ElevatedButton.icon(
                    onPressed: () => context.go('/pagos/nuevo'),
                    icon: const Icon(Icons.add),
                    label: const Text('Registrar pago'),
                  ),
                ],
              ),
              const SizedBox(height: AppTheme.space4),
              Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTheme.space4,
                  vertical: AppTheme.space3,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.accentSoft,
                  border: Border.all(color: AppTheme.lineStrong),
                  borderRadius: BorderRadius.circular(AppTheme.radiusField),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.people_outline, color: AppTheme.primary),
                    const SizedBox(width: AppTheme.space3),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: 'Navegando como ',
                          children: [
                            TextSpan(
                              text: _roleLabel(session.role),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTheme.space5),
              _metrics(
                context,
                constraints.maxWidth - AppTheme.space6 * 2,
                model.metrics,
              ),
              const SizedBox(height: AppTheme.space5),
              if (model.isAdvisor)
                _advisorSections(context, model, size)
              else
                _managementSections(context, model, size),
            ],
          ),
        );
      },
    );
  }

  String _roleLabel(UserRole role) => switch (role) {
        UserRole.administrador => 'Administrador',
        UserRole.administradorFinanciero => 'Admin. financiero',
        UserRole.asesor => 'Asesor',
      };

  Widget _metrics(
    BuildContext context,
    double width,
    List<DashboardMetric> metrics,
  ) {
    if (Responsive.of(context) == WindowSizeClass.compacto) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final metric in metrics)
            Padding(
              padding: const EdgeInsets.only(right: AppTheme.space3),
              child: SizedBox(
                  width: 180,
                  child: AppMetricCard(
                    label: metric.label,
                    value: metric.value,
                    detail: metric.detail,
                    icon: _metricIcon(metric.icon),
                    tone: _metricTone(metric.tone),
                  )),
            ),
        ]),
      );
    }
    final columns =
        Responsive.dashboardMetricColumns(MediaQuery.sizeOf(context).width);
    final gap = AppTheme.space3;
    final itemWidth = (width - gap * (columns - 1)) / columns;
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final metric in metrics)
          SizedBox(
            width: itemWidth,
            child: AppMetricCard(
              label: metric.label,
              value: metric.value,
              detail: metric.detail,
              icon: _metricIcon(metric.icon),
              tone: _metricTone(metric.tone),
            ),
          ),
      ],
    );
  }

  Future<void> _exportDashboard(
    BuildContext context,
    DashboardModel model,
  ) async {
    var format = 'PDF';
    final selectedFormat = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AppDialog(
          title: 'Exportar',
          description: 'Selecciona el formato y periodo para la exportación.',
          icon: Icons.download_outlined,
          maxWidth: 560,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(format),
              child: const Text('Exportar archivo'),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: format,
                decoration: const InputDecoration(labelText: 'Formato'),
                items: const [
                  DropdownMenuItem(value: 'PDF', child: Text('PDF')),
                  DropdownMenuItem(value: 'Excel', child: Text('Excel')),
                ],
                onChanged: (value) =>
                    setDialogState(() => format = value ?? format),
              ),
              const SizedBox(height: AppTheme.space3),
              TextFormField(
                initialValue: model.periodLabel,
                readOnly: true,
                decoration: const InputDecoration(labelText: 'Periodo'),
              ),
            ],
          ),
        ),
      ),
    );
    if (selectedFormat == null || !context.mounted) return;
    final headers = const ['Indicador', 'Valor', 'Detalle'];
    final rows = [
      for (final metric in model.metrics)
        [metric.label, metric.value, metric.detail],
      for (final point in model.weeklyIncome)
        ['Ingresos · ${point.label}', point.amount.toString(), 'Periodo'],
    ];
    try {
      if (selectedFormat == 'PDF') {
        await DocumentExportService.pdf(
          filename: 'dashboard-${model.periodLabel}.pdf',
          title: 'H3GA Finanzas · Dashboard',
          subtitle: 'Periodo: ${model.periodLabel}',
          headers: headers,
          rows: rows,
        );
      } else {
        final bytes = DocumentExportService.excel(
          title: 'H3GA Finanzas · Dashboard',
          subtitle: 'Periodo: ${model.periodLabel}',
          headers: headers,
          rows: rows,
        );
        await createFilePlatform().downloadFile(
          'dashboard-${model.periodLabel}.xlsx',
          bytes,
        );
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Dashboard exportado en $selectedFormat.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo exportar: $error')),
        );
      }
    }
  }

  IconData _metricIcon(DashboardMetricIcon icon) => switch (icon) {
        DashboardMetricIcon.chart => Icons.bar_chart,
        DashboardMetricIcon.clock => Icons.schedule_outlined,
        DashboardMetricIcon.check => Icons.task_alt_outlined,
        DashboardMetricIcon.document => Icons.description_outlined,
        DashboardMetricIcon.briefcase => Icons.business_center_outlined,
        DashboardMetricIcon.people => Icons.people_outline,
        DashboardMetricIcon.warning => Icons.warning_amber_outlined,
      };

  AppMetricTone _metricTone(DashboardMetricTone tone) => switch (tone) {
        DashboardMetricTone.positive => AppMetricTone.secondary,
        DashboardMetricTone.info => AppMetricTone.info,
        DashboardMetricTone.warning => AppMetricTone.warning,
        DashboardMetricTone.soft => AppMetricTone.secondary,
        DashboardMetricTone.navy => AppMetricTone.accent,
      };

  Widget _managementSections(
    BuildContext context,
    DashboardModel model,
    WindowSizeClass size,
  ) =>
      Column(
        children: [
          _responsivePair(
            context,
            size,
            _incomePanel(context, model),
            _attentionPanel(context, model),
            firstFlex: 3,
            secondFlex: 2,
            equalHeight: true,
            useTableLayout: true,
          ),
          const SizedBox(height: AppTheme.space5),
          _responsivePair(
            context,
            size,
            _collectionsPanel(context, model.collections),
            _activityPanel(context, model.recentActivity),
            firstFlex: 3,
            secondFlex: 2,
            equalHeight: true,
            useTableLayout: model.isRealData,
          ),
        ],
      );

  Widget _advisorSections(
    BuildContext context,
    DashboardModel model,
    WindowSizeClass size,
  ) =>
      _responsivePair(
        context,
        size,
        _taskPanel(
          context,
          title: 'Mis clientes prioritarios',
          description: 'Operaciones que requieren seguimiento',
          tasks: model.advisorPriorities,
          emptyMessage: model.isRealData
              ? 'No hay próximos cobros disponibles para mostrar.'
              : null,
        ),
        _taskPanel(
          context,
          title: 'Mi agenda',
          description: 'Acciones pendientes',
          tasks: model.advisorAgenda,
          badge: model.isRealData ? null : '6 pendientes',
          emptyMessage: model.isRealData
              ? 'No hay acciones disponibles para mostrar.'
              : null,
        ),
        firstFlex: 3,
        secondFlex: 2,
      );

  Widget _responsivePair(
    BuildContext context,
    WindowSizeClass size,
    Widget first,
    Widget second, {
    required int firstFlex,
    required int secondFlex,
    bool equalHeight = false,
    bool useTableLayout = false,
  }) {
    if (size != WindowSizeClass.expandido) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          first,
          const SizedBox(height: AppTheme.space5),
          second,
        ],
      );
    }
    if (equalHeight && useTableLayout) {
      return Table(
        columnWidths: {
          0: FlexColumnWidth(firstFlex.toDouble()),
          1: const FixedColumnWidth(AppTheme.space5),
          2: FlexColumnWidth(secondFlex.toDouble()),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
        children: [
          TableRow(children: [first, const SizedBox.shrink(), second])
        ],
      );
    }
    final row = Row(
      crossAxisAlignment:
          equalHeight ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
      children: [
        Expanded(flex: firstFlex, child: first),
        const SizedBox(width: AppTheme.space5),
        Expanded(flex: secondFlex, child: second),
      ],
    );
    return equalHeight ? IntrinsicHeight(child: row) : row;
  }

  Widget _incomePanel(BuildContext context, DashboardModel model) => _panel(
        context,
        title: 'Ingresos por servicio',
        description: model.periodLabel,
        action: TextButton.icon(
          onPressed: () => context.go('/reportes'),
          icon: const Icon(Icons.arrow_forward, size: 18),
          label: const Text('Ver reporte'),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Total validado'),
                      const SizedBox(height: AppTheme.space1),
                      Text(
                        model.totalValidated == null
                            ? 'No disponible'
                            : MoneyFormatter.format(model.totalValidated!),
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                if (model.periodChange != null)
                  _changeBadge(model.periodChange!),
              ],
            ),
            const SizedBox(height: AppTheme.space3),
            DashboardWeeklyChart(model: model),
            const Divider(height: AppTheme.space6),
            _serviceLegend(context, model.serviceBreakdown),
          ],
        ),
      );

  Widget _changeBadge(Decimal change) => Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTheme.space3,
          vertical: AppTheme.space2,
        ),
        decoration: BoxDecoration(
          color: change < Decimal.zero
              ? AppTheme.dangerBackground
              : AppTheme.successBackground,
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        ),
        child: Text(
          '${change > Decimal.zero ? '+' : ''}$change%',
          style: TextStyle(
            color: change < Decimal.zero ? AppTheme.danger : AppTheme.success,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

  Widget _serviceLegend(
    BuildContext context,
    List<DashboardServiceBreakdown> items,
  ) {
    const colors = [
      AppTheme.primary,
      AppTheme.secondary,
      AppTheme.infoBase,
      AppTheme.gold,
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = constraints.maxWidth >= 600
            ? (constraints.maxWidth - AppTheme.space4) / 2
            : constraints.maxWidth;
        return Wrap(
          spacing: AppTheme.space4,
          runSpacing: AppTheme.space3,
          children: [
            for (var index = 0; index < items.length; index++)
              SizedBox(
                width: itemWidth,
                child: Row(
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: switch (
                            dashboardServiceCode(items[index].label)) {
                          'M40' => AppTheme.primary,
                          'APD' => AppTheme.secondary,
                          'M10' => AppTheme.infoBase,
                          'M40R' => AppTheme.gold,
                          _ => colors[index % colors.length],
                        },
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: AppTheme.space2),
                    Expanded(
                      child: Text(
                        items[index].label,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      MoneyFormatter.format(items[index].amount),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: AppTheme.space1),
                    Text(
                      items[index].percentage == null
                          ? '—'
                          : '${items[index].percentage}%',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _attentionPanel(BuildContext context, DashboardModel model) =>
      _taskPanel(
        context,
        title: 'Requieren atención',
        description: 'Prioridades para hoy',
        tasks: model.attentionItems,
        badge: model.attentionCount == null
            ? 'Pendientes no disponibles'
            : '${model.attentionCount} pendientes',
        footer: _nextCutNote(context, model),
        emptyMessage: model.isRealData
            ? 'No hay pagos por validar ni cobros vencidos reportados.'
            : null,
      );

  Widget _nextCutNote(BuildContext context, DashboardModel model) {
    final today =
        model.isRealData ? dashboardCancunTime(DateTime.now()) : DateTime.now();
    final daysUntilThursday = (DateTime.thursday - today.weekday + 7) % 7;
    final nextCut =
        DateTime(today.year, today.month, today.day + daysUntilThursday);
    final formattedDate = DateFormat('EEEE d MMMM', 'es_MX').format(nextCut);
    final dateLabel = formattedDate.isEmpty
        ? formattedDate
        : '${formattedDate[0].toUpperCase()}${formattedDate.substring(1)}';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: AppTheme.space3),
      padding: const EdgeInsets.all(AppTheme.space3),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSecondary,
        borderRadius: BorderRadius.circular(AppTheme.radiusField),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.schedule, color: AppTheme.primary),
          const SizedBox(width: AppTheme.space2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Próximo corte financiero',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  dateLabel,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.inkSecondary,
                  ),
                ),
                TextButton(
                  onPressed: () => context.go('/cortes'),
                  child: const Text('Consultar cortes'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _taskPanel(
    BuildContext context, {
    required String title,
    required String description,
    required List<DashboardTask> tasks,
    String? badge,
    Widget? footer,
    String? emptyMessage,
  }) =>
      _panel(
        context,
        title: title,
        description: description,
        badge: badge,
        child: Column(
          children: [
            if (tasks.isEmpty && emptyMessage != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppTheme.space3),
                child: Text(emptyMessage,
                    style: const TextStyle(color: AppTheme.muted)),
              ),
            for (final task in tasks)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _taskIcon(task.kind),
                title: Text(
                  task.title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(task.detail),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go(task.route),
              ),
            if (footer != null) footer,
          ],
        ),
      );

  Widget _taskIcon(DashboardTaskKind kind) {
    final (icon, foreground, background) = switch (kind) {
      DashboardTaskKind.validation => (
          Icons.task_alt_outlined,
          AppTheme.goldDark,
          AppTheme.goldSoft,
        ),
      DashboardTaskKind.overdue => (
          Icons.warning_amber_outlined,
          AppTheme.danger,
          AppTheme.dangerBackground,
        ),
      DashboardTaskKind.contract => (
          Icons.description_outlined,
          AppTheme.info,
          AppTheme.infoBackground,
        ),
      DashboardTaskKind.calendar => (
          Icons.calendar_month_outlined,
          AppTheme.goldDark,
          AppTheme.goldSoft,
        ),
      DashboardTaskKind.evidence => (
          Icons.error_outline,
          AppTheme.danger,
          AppTheme.dangerBackground,
        ),
      DashboardTaskKind.commission => (
          Icons.bar_chart,
          AppTheme.info,
          AppTheme.infoBackground,
        ),
    };
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTheme.radiusField),
      ),
      child: Icon(icon, color: foreground),
    );
  }

  Widget _collectionsPanel(
    BuildContext context,
    List<DashboardCollection> collections,
  ) =>
      _panel(
        context,
        title: 'Próximos cobros',
        description: 'Siguientes 7 días',
        action: TextButton.icon(
          onPressed: () => context.go('/pagos'),
          icon: const Icon(Icons.arrow_forward, size: 18),
          label: const Text('Ver pagos'),
        ),
        child: Column(
          children: [
            if (collections.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppTheme.space3),
                child: Text(
                    'No hay cobros programados para los siguientes 7 días.',
                    style: TextStyle(color: AppTheme.muted)),
              ),
            for (var index = 0; index < collections.length; index++) ...[
              if (index > 0) const Divider(height: AppTheme.space2),
              Semantics(
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppTheme.radiusField),
                  onTap: () => context.go('/pagos'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppTheme.space2,
                    ),
                    child: Row(
                      children: [
                        _dateChip(context, collections[index].dueDate),
                        const SizedBox(width: AppTheme.space2),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                collections[index].client,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${collections[index].service} · '
                                '${collections[index].description}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppTheme.space2),
                        Text(
                          MoneyFormatter.format(collections[index].amount),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      );

  Widget _dateChip(BuildContext context, DateTime date) => Container(
        constraints: const BoxConstraints(minWidth: 54, minHeight: 42),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.space2),
        decoration: BoxDecoration(
          color: AppTheme.surfaceSecondary,
          borderRadius: BorderRadius.circular(AppTheme.radiusField),
        ),
        child: Text(
          DateFormat('dd MMM', 'es_MX').format(date).toUpperCase(),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppTheme.muted,
                fontWeight: FontWeight.w700,
              ),
        ),
      );

  Widget _activityPanel(
    BuildContext context,
    List<DashboardActivity> activity,
  ) =>
      _panel(
        context,
        title: 'Actividad reciente',
        description: 'Últimos movimientos',
        action: TextButton.icon(
          onPressed: () => context.go('/pagos'),
          icon: const Icon(Icons.arrow_forward, size: 18),
          label: const Text('Ver pagos'),
        ),
        child: Column(
          children: [
            if (activity.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppTheme.space3),
                child: Text('No hay actividad reciente disponible.',
                    style: TextStyle(color: AppTheme.muted)),
              ),
            for (final item in activity)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _activityMarker(item.kind),
                title: Text(
                  item.title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(item.detail),
                trailing: Text(
                  item.elapsed,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      );

  Widget _activityMarker(DashboardActivityKind kind) {
    final color = switch (kind) {
      DashboardActivityKind.success => AppTheme.successBase,
      DashboardActivityKind.info => AppTheme.infoBase,
      DashboardActivityKind.danger => AppTheme.dangerBase,
      DashboardActivityKind.neutral => AppTheme.faint,
    };
    return Semantics(
      label: switch (kind) {
        DashboardActivityKind.success => 'Correcto',
        DashboardActivityKind.info => 'Información',
        DashboardActivityKind.danger => 'Atención',
        DashboardActivityKind.neutral => 'Movimiento',
      },
      child: CircleAvatar(radius: 6, backgroundColor: color),
    );
  }

  Widget _panel(
    BuildContext context, {
    required String title,
    required String description,
    required Widget child,
    String? badge,
    Widget? action,
  }) =>
      Container(
        padding: const EdgeInsets.all(AppTheme.space4),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          border: Border.all(color: AppTheme.line),
          borderRadius: BorderRadius.circular(AppTheme.radius),
          boxShadow: AppTheme.elevation,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppTheme.space2,
              runSpacing: AppTheme.space1,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: AppTheme.space1),
                      Text(
                        description,
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: AppTheme.muted),
                      ),
                    ],
                  ),
                ),
                if (badge != null)
                  AppBadge(label: badge, tone: AppBadgeTone.warning),
                if (action != null) action,
              ],
            ),
            const Divider(height: AppTheme.space6),
            Material(
              type: MaterialType.transparency,
              child: child,
            ),
          ],
        ),
      );
}
