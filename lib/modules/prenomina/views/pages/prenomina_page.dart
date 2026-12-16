import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/utils/financial_date_format.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_data_column.dart';
import '../../../../core/widgets/app_filter_dropdown.dart';
import '../../../../core/widgets/app_metric_card.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_responsive_collection.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../../core/widgets/app_tab_strip.dart';
import '../../../cortes/controllers/cortes_controller.dart';
import '../../controllers/prenomina_controller.dart';
import '../../fixtures/prenomina_demo_fixtures.dart';
import '../../models/prenomina_cut_model.dart';
import '../../models/prenomina_model.dart';
import '../prenomina_status.dart';

class PrenominaPage extends ConsumerStatefulWidget {
  const PrenominaPage({super.key});

  @override
  ConsumerState<PrenominaPage> createState() => _PrenominaPageState();
}

class _PrenominaPageState extends ConsumerState<PrenominaPage> {
  var _tab = 0;
  var _position = 'Todos los puestos';

  @override
  Widget build(BuildContext context) {
    final prenominas = ref.watch(prenominaControllerProvider);
    return prenominas.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => AppStatePanel(
        icon: Icons.cloud_off_outlined,
        title: 'No se pudo cargar la prenómina',
        message: 'Inténtalo de nuevo.',
        action: TextButton.icon(
          onPressed: () =>
              ref.read(prenominaControllerProvider.notifier).load(),
          icon: const Icon(Icons.refresh),
          label: const Text('Reintentar'),
        ),
      ),
      data: (items) => items == null
          ? const AppStatePanel(
              icon: Icons.link_off_outlined,
              title: 'Sin prenómina disponible',
              message: 'No fue posible consultar la prenómina del periodo.',
            )
          : _content(items),
    );
  }

  Widget _content(List<PrenominaModel> allItems) {
    final filtered = allItems
        .where((item) =>
            _position == 'Todos los puestos' || item.position == _position)
        .toList();
    final total = filtered.fold(Decimal.zero, (sum, item) => sum + item.total);
    final ops =
        filtered.fold<int>(0, (sum, item) => sum + item.movements.length);
    final people = filtered
        .map((item) => item.recipientId)
        .where((id) => id.isNotEmpty)
        .toSet()
        .length;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.space6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppPageHeader(
            eyebrow: 'Concentrado de comisiones a personas',
            title: 'Prenómina',
            description:
                'Preparación de importes por persona: asesores y receptores externos.',
          ),
          const AppNotice(
            type: AppNoticeType.warning,
            text:
                'Información referencial. Esta aplicación prepara el concentrado; no realiza pagos de nómina.',
          ),
          const SizedBox(height: AppTheme.space4),
          _periodCard(allItems),
          const SizedBox(height: AppTheme.space4),
          LayoutBuilder(builder: (context, constraints) {
            final compact = Responsive.isCompact(constraints.maxWidth);
            final metrics = [
              AppMetricCard(
                label: 'Personas receptoras',
                value: '$people',
                detail: 'En los registros mostrados',
                icon: Icons.people_outline,
              ),
              AppMetricCard(
                label: 'Movimientos',
                value: '$ops',
                detail: 'Comisiones elegibles',
                icon: Icons.receipt_long_outlined,
                tone: AppMetricTone.info,
              ),
              AppMetricCard(
                label: 'Total a personas',
                value: MoneyFormatter.format(total),
                detail: 'Sin IMSS ni remanente de empresa',
                icon: Icons.account_balance_wallet_outlined,
                tone: AppMetricTone.accent,
              ),
            ];
            return compact
                ? Column(
                    children: [
                      for (final metric in metrics) ...[
                        metric,
                        const SizedBox(height: AppTheme.space3),
                      ],
                    ],
                  )
                : Row(
                    children: [
                      for (var i = 0; i < metrics.length; i++) ...[
                        Expanded(child: metrics[i]),
                        if (i != metrics.length - 1)
                          const SizedBox(width: AppTheme.space3),
                      ],
                    ],
                  );
          }),
          const SizedBox(height: AppTheme.space4),
          _tabs(),
          const SizedBox(height: AppTheme.space3),
          if (_tab == 0) _recipients(filtered) else _cuts(allItems),
        ],
      ),
    );
  }

  Widget _periodCard(List<PrenominaModel> allItems) {
    if (!AppEnv.demoMode && allItems.isEmpty) {
      return const AppStatePanel(
          icon: Icons.people_outline,
          title: 'Sin prenominas',
          message: 'No hay registros autorizados.');
    }
    final cut = AppEnv.demoMode
        ? PrenominaDemoFixtures.cuts.first
        : PrenominaCutModel(
            id: allItems.first.cutId,
            name: allItems.first.cutName,
            period: allItems.first.period,
            status: allItems.first.status,
            people: allItems.length,
            operations: 0,
            total: Decimal.zero,
            generated: true);
    final controller = ref.read(prenominaControllerProvider.notifier);
    final status = AppEnv.demoMode
        ? (controller.forCut(cut.id).every((item) => item.status == 'Preparada')
            ? 'Preparada'
            : 'En preparación')
        : cut.status;
    return Container(
      padding: const EdgeInsets.all(AppTheme.space5),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: AppTheme.line),
        boxShadow: AppTheme.elevation,
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final compact = Responsive.isCompact(constraints.maxWidth);
        final period = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Periodo relacionado'),
            const SizedBox(height: AppTheme.space1),
            Text(cut.period,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink,
                    )),
            Text('${cut.name} · Solo comisiones a personas'),
          ],
        );
        final total = allItems
            .where((item) => item.cutId == cut.id)
            .fold(Decimal.zero, (sum, item) => sum + item.total);
        final amount = Column(
          crossAxisAlignment:
              compact ? CrossAxisAlignment.start : CrossAxisAlignment.end,
          children: [
            const Text('Total a personas'),
            const SizedBox(height: AppTheme.space1),
            Text(MoneyFormatter.format(total),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink,
                    )),
            const Text('Sin IMSS ni Empresa'),
          ],
        );
        return compact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  period,
                  const SizedBox(height: AppTheme.space4),
                  amount,
                  const SizedBox(height: AppTheme.space3),
                  AppBadge(
                    label: status,
                    tone: prenominaTone(status),
                  ),
                ],
              )
            : Row(children: [
                Expanded(child: period),
                Expanded(child: amount),
                AppBadge(
                  label: status,
                  tone: prenominaTone(status),
                ),
              ]);
      }),
    );
  }

  Widget _tabs() => AppTabStrip(
        labels: const ['Por receptor', 'Pagos semanales por corte'],
        selectedIndex: _tab,
        onSelected: (index) => setState(() => _tab = index),
      );

  Widget _recipients(List<PrenominaModel> items) => _panel(
        title: 'Concentrado por receptor',
        subtitle: 'Importes agrupados por concepto y receptor.',
        children: [
          Padding(
            padding: const EdgeInsets.all(AppTheme.space4),
            child: Wrap(spacing: AppTheme.space3, children: [
              SizedBox(
                width: 230,
                child: AppFilterDropdown<String>(
                  value: _position,
                  label: 'Puesto o destino',
                  items: [
                    'Todos los puestos',
                    ...items.map((item) => item.position).toSet(),
                  ]
                      .map((value) =>
                          DropdownMenuItem(value: value, child: Text(value)))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) setState(() => _position = value);
                  },
                ),
              ),
            ]),
          ),
          AppResponsiveCollection<PrenominaModel>(
            rows: items,
            columns: [
              AppDataColumn(
                label: 'Receptor',
                value: (item) => Text(item.recipient,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              AppDataColumn(
                  label: 'Puesto', value: (item) => Text(item.position)),
              AppDataColumn(
                label: 'Movimientos',
                numeric: true,
                value: (item) => Text('${item.movements.length}'),
              ),
              AppDataColumn(
                label: 'Importe concentrado',
                numeric: true,
                value: (item) => Text(MoneyFormatter.format(item.total)),
              ),
              AppDataColumn(
                label: 'Estado',
                value: (item) => AppBadge(
                  label: item.status,
                  tone: prenominaTone(item.status),
                ),
              ),
            ],
            compactCardBuilder: (context, item) => _recipientCard(item),
            emptyTitle: 'Sin movimientos',
            emptyMessage: 'No hay receptores para este filtro.',
            onRowTap: (item) => context
                .go('/prenomina/detalle/${Uri.encodeComponent(item.id)}'),
          ),
        ],
      );

  Widget _recipientCard(PrenominaModel item) => Container(
        padding: const EdgeInsets.all(AppTheme.space4),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          border: Border.all(color: AppTheme.line),
          borderRadius: BorderRadius.circular(AppTheme.radius),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item.recipient,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('${item.position} · ${item.movements.length} movimientos'),
          const SizedBox(height: AppTheme.space2),
          Row(children: [
            Expanded(child: Text(MoneyFormatter.format(item.total))),
            AppBadge(
              label: item.status,
              tone: prenominaTone(item.status),
            ),
          ]),
          const Align(
            alignment: Alignment.centerRight,
            child: Text('Ver detalle',
                style: TextStyle(color: AppTheme.secondaryDark)),
          ),
        ]),
      );

  Widget _cuts(List<PrenominaModel> items) {
    if (!AppEnv.demoMode) {
      final result = ref.watch(cortesControllerProvider);
      if (result.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      if (result.hasError || result.valueOrNull == null) {
        return AppStatePanel(
          icon: Icons.cloud_off_outlined,
          title: 'No se pudieron cargar los cortes',
          message: 'Vuelve a consultar los cortes financieros.',
          action: TextButton(
            onPressed: () => ref.invalidate(cortesControllerProvider),
            child: const Text('Reintentar'),
          ),
        );
      }
    }
    final cuts = AppEnv.demoMode
        ? PrenominaDemoFixtures.cuts
        : (ref.watch(cortesControllerProvider).valueOrNull ?? [])
            .map((c) => PrenominaCutModel(
                id: c.id,
                name: c.folio,
                period: FinancialDateFormat.cutPeriod(
                    c.periodStart, c.periodEndExclusive),
                status: c.status,
                people: 0,
                operations: 0,
                total: Decimal.zero,
                generated: items.any((i) => i.cutId == c.id)))
            .toList();
    return _panel(
      title: 'Pagos semanales por corte',
      subtitle:
          'Consulta el período, los receptores y el total referencial de cada corte.',
      children: [
        if (cuts.isEmpty)
          const ListTile(title: Text('No hay cortes financieros disponibles.')),
        for (final cut in cuts)
          Builder(builder: (context) {
            final recipients =
                items.where((item) => item.cutId == cut.id).toList();
            final status = AppEnv.demoMode
                ? (recipients.isNotEmpty &&
                        recipients.every((item) => item.status == 'Preparada')
                    ? 'Preparada'
                    : cut.status)
                : recipients.firstOrNull?.status ?? cut.status;
            final total = recipients.fold(
              Decimal.zero,
              (sum, item) => sum + item.total,
            );
            final displayTotal = recipients.isEmpty ? cut.total : total;
            final displayPeople = recipients.isEmpty
                ? cut.people
                : recipients
                    .map((item) => item.recipientId)
                    .where((id) => id.isNotEmpty)
                    .toSet()
                    .length;
            final operations = AppEnv.demoMode
                ? cut.operations
                : recipients
                    .expand((item) => item.movements)
                    .map((item) => item.id)
                    .toSet()
                    .length;
            final hasTotal = AppEnv.demoMode || recipients.isNotEmpty;
            return ListTile(
              title: Text(cut.name,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                  '${cut.period} · Corte ${cut.status}${hasTotal ? ' · $displayPeople receptores · $operations movimientos' : ''}'),
              leading: const Icon(Icons.calendar_month_outlined),
              trailing: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppTheme.space2,
                children: [
                  if (hasTotal) Text(MoneyFormatter.format(displayTotal)),
                  AppBadge(
                    label: status,
                    tone: prenominaTone(status),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              onTap: !AppEnv.demoMode || recipients.isEmpty
                  ? () => context.go('/prenomina/preparacion/${cut.id}')
                  : () => context.go(
                      '/prenomina/detalle/${Uri.encodeComponent(recipients.first.id)}'),
            );
          }),
      ],
    );
  }

  Widget _panel(
          {required String title,
          required String subtitle,
          required List<Widget> children}) =>
      Container(
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(color: AppTheme.line),
          boxShadow: AppTheme.elevation,
        ),
        child: Material(
          type: MaterialType.transparency,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.all(AppTheme.space4),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    Text(subtitle,
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: AppTheme.muted)),
                  ]),
            ),
            ...children,
          ]),
        ),
      );
}
