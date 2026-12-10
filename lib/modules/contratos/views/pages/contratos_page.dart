import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/responsive/window_size_class.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_data_column.dart';
import '../../../../core/widgets/app_filter_button.dart';
import '../../../../core/widgets/app_filter_dropdown.dart';
import '../../../../core/widgets/app_metric_card.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_responsive_collection.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/auth.dart';
import '../../controllers/contratos_controller.dart';
import '../../models/contrato_model.dart';
import '../../models/estados_operativos.dart';
import '../presentation/contract_state_tone.dart';
import '../presentation/contratos_resumen_presentacion.dart';
import '../presentation/contratos_resumen_provider.dart';

class ContratosPage extends ConsumerStatefulWidget {
  const ContratosPage({super.key});

  @override
  ConsumerState<ContratosPage> createState() => _ContratosPageState();
}

class _ContratosPageState extends ConsumerState<ContratosPage> {
  final _searchController = TextEditingController();
  String _query = '';
  String _service = 'Todos los servicios';
  String _status = 'Todos los estados';
  bool? _filtersExpanded;
  Set<String> _serviceNames = {};
  static const _pageSize = 5;
  int _page = 1;
  bool _endingSoon = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    return auth.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stackTrace) => const AppStatePanel(
        icon: Icons.lock_outline,
        title: 'No se pudo cargar la sesión',
        message: 'Vuelve a iniciar sesión para consultar los contratos.',
      ),
      data: (session) {
        if (session == null) {
          return const AppStatePanel(
            icon: Icons.lock_outline,
            title: 'Inicia sesión para continuar',
            message: 'Contratos requiere una sesión activa.',
          );
        }
        final state = ref.watch(contratosControllerProvider(session.role));
        return state.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => AppStatePanel(
            icon: Icons.cloud_off_outlined,
            title: 'No se pudo cargar la lista',
            message: 'Inténtalo de nuevo.',
            action: TextButton.icon(
              onPressed: () => ref
                  .read(contratosControllerProvider(session.role).notifier)
                  .load(),
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ),
          data: (contracts) => contracts == null
              ? const AppStatePanel(
                  icon: Icons.description_outlined,
                  title: 'Sin contratos disponibles',
                  message: 'No fue posible consultar los contratos.',
                )
              : _content(context, contracts),
        );
      },
    );
  }

  Widget _content(BuildContext context, List<ContratoModel> contracts) {
    _serviceNames = contracts.map((e) => e.servicioNombre).toSet();
    if (!_serviceNames.contains(_service)) _service = 'Todos los servicios';
    final widthClass = Responsive.of(context);
    final filtered = contracts.where(_matches).toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.space6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeader(
            eyebrow: 'Gestión contractual',
            title: 'Contratos',
            description: 'Consulta acuerdos activos e históricos.',
            actions: [
              FilledButton.icon(
                onPressed: () => context.go('/contratos/nuevo'),
                icon: const Icon(Icons.add),
                label: const Text('Crear contrato'),
              ),
            ],
          ),
          _contractMetrics(context, contracts),
          const SizedBox(height: AppTheme.space4),
          _tablePanel(context, filtered, widthClass),
        ],
      ),
    );
  }

  Widget _contractMetrics(BuildContext context, List<ContratoModel> contracts) {
    final summary = AppEnv.demoMode
        ? null
        : ContratosResumenPresentacion.fromContracts(contracts,
            resumen: ref.watch(contratosResumenProvider).valueOrNull);
    final metrics = [
      (
        'Contratos activos',
        AppEnv.demoMode ? '248' : summary!.activos.toString(),
        'Total de la cartera'
      ),
      (
        'Por finalizar',
        AppEnv.demoMode ? '17' : summary?.porFinalizar?.toString() ?? '—',
        'Próximos 30 días'
      ),
      (
        'Saldo por cobrar programado',
        summary?.saldoPorCobrarProgramado == null
            ? '—'
            : MoneyFormatter.format(summary!.saldoPorCobrarProgramado!),
        'De obligaciones programadas'
      ),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final compact = Responsive.isCompact(constraints.maxWidth);
      final width = compact ? 210.0 : (constraints.maxWidth - 24) / 3;
      return SingleChildScrollView(
        scrollDirection: compact ? Axis.horizontal : Axis.vertical,
        child: Wrap(
          spacing: AppTheme.space3,
          runSpacing: AppTheme.space3,
          children: [
            for (var index = 0; index < metrics.length; index++)
              SizedBox(
                width: width,
                child: AppMetricCard(
                  label: metrics[index].$1,
                  value: metrics[index].$2,
                  detail: metrics[index].$3,
                  icon: switch (index) {
                    0 => Icons.description_outlined,
                    1 => Icons.schedule_outlined,
                    _ => Icons.bar_chart_outlined,
                  },
                  tone: index == 1
                      ? AppMetricTone.warning
                      : AppMetricTone.secondary,
                ),
              ),
          ],
        ),
      );
    });
  }

  bool _matches(ContratoModel contract) {
    if (_endingSoon && !contract.porFinalizar) return false;
    final query = _query.trim().toLowerCase();
    final matchesQuery = query.isEmpty ||
        contract.folio.toLowerCase().contains(query) ||
        contract.clienteNombre.toLowerCase().contains(query);
    return matchesQuery &&
        (_service == 'Todos los servicios' ||
            contract.servicioNombre == _service) &&
        (_status == 'Todos los estados' || contract.estadoNombre == _status);
  }

  Widget _tablePanel(
    BuildContext context,
    List<ContratoModel> contracts,
    WindowSizeClass size,
  ) {
    final pageCount =
        contracts.isEmpty ? 1 : (contracts.length + _pageSize - 1) ~/ _pageSize;
    _page = _page.clamp(1, pageCount);
    final visible =
        contracts.skip((_page - 1) * _pageSize).take(_pageSize).toList();
    return Container(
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
          _filters(context, size),
          const Divider(height: AppTheme.space6),
          if (contracts.isEmpty)
            const AppStatePanel(
              icon: Icons.search_off_outlined,
              title: 'Sin contratos para mostrar',
              message: 'Cambia los filtros o limpia la búsqueda.',
            )
          else
            AppResponsiveCollection<ContratoModel>(
              rows: visible,
              columns: [
                AppDataColumn(
                  label: 'Folio / Cliente',
                  value: (item) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.folio,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(item.clienteNombre,
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                AppDataColumn(
                  label: 'Servicio',
                  value: (item) => Text(item.servicioNombre),
                ),
                AppDataColumn(
                  label: 'Asesor',
                  showOnMedium: false,
                  value: (item) => Text(item.asesorNombre),
                ),
                AppDataColumn(
                  label: 'Fecha',
                  showOnMedium: false,
                  value: (item) => Text(_date(item.fechaContrato)),
                ),
                AppDataColumn(
                  label: 'Estado',
                  value: (item) => _statusBadge(item.estadoNombre),
                ),
                AppDataColumn(
                  label: '',
                  value: (item) => IconButton(
                    tooltip: 'Abrir contrato ${item.folio}',
                    onPressed: () => context.go('/contratos/${item.id}'),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ),
              ],
              compactCardBuilder: _contractCard,
              onRowTap: (item) => context.go('/contratos/${item.id}'),
            ),
          const Divider(height: AppTheme.space6),
          _pagination(contracts.length, pageCount),
        ],
      ),
    );
  }

  Widget _pagination(int count, int pageCount) {
    final first = count == 0 ? 0 : (_page - 1) * _pageSize + 1;
    final last = (_page * _pageSize).clamp(0, count);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppTheme.space3,
      runSpacing: AppTheme.space2,
      children: [
        Text('Mostrando $first–$last de $count contratos'),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Página anterior',
              onPressed: _page > 1 ? () => setState(() => _page--) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Text('$_page de $pageCount'),
            IconButton(
              tooltip: 'Página siguiente',
              onPressed:
                  _page < pageCount ? () => setState(() => _page++) : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ],
    );
  }

  Widget _filters(BuildContext context, WindowSizeClass size) {
    final filtersVisible = _filtersExpanded ?? false;
    final search = TextField(
      key: const Key('contratos-search'),
      controller: _searchController,
      onChanged: (value) => setState(() {
        _query = value;
        _page = 1;
      }),
      decoration: const InputDecoration(
        hintText: 'Buscar por cliente o folio…',
        prefixIcon: Icon(Icons.search),
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
    final filterButton = AppFilterButton(
      expanded: filtersVisible,
      onPressed: () => setState(() => _filtersExpanded = !filtersVisible),
    );
    final service = AppFilterDropdown<String>(
      value: _service,
      label: 'Servicio',
      items: [
        const DropdownMenuItem(
            value: 'Todos los servicios', child: Text('Todos los servicios')),
        for (final name in _serviceNames)
          DropdownMenuItem(value: name, child: Text(name)),
      ],
      onChanged: (value) => setState(() {
        _service = value ?? _service;
        _page = 1;
      }),
    );
    final status = AppFilterDropdown<String>(
      value: _status,
      label: 'Estado',
      items: [
        const DropdownMenuItem(
            value: 'Todos los estados', child: Text('Todos los estados')),
        for (final name in estadosContractualesOperativos)
          DropdownMenuItem(value: name, child: Text(name)),
      ],
      onChanged: (value) => setState(() {
        _status = value ?? _status;
        _page = 1;
      }),
    );
    final endingSoon = AppFilterDropdown<bool>(
      label: 'Terminación contractual',
      value: _endingSoon,
      items: const [
        DropdownMenuItem(value: false, child: Text('Cualquier término')),
        DropdownMenuItem(value: true, child: Text('Por finalizar (30 días)')),
      ],
      onChanged: (value) => setState(() {
        _endingSoon = value ?? false;
        _page = 1;
      }),
    );
    if (size == WindowSizeClass.compacto) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(child: search),
            const SizedBox(width: AppTheme.space2),
            filterButton,
          ]),
          if (filtersVisible) ...[
            const SizedBox(height: AppTheme.space2),
            service,
            const SizedBox(height: AppTheme.space2),
            status,
            if (!AppEnv.demoMode) endingSoon,
          ],
        ],
      );
    }
    return Wrap(
      spacing: AppTheme.space2,
      runSpacing: AppTheme.space2,
      children: [
        SizedBox(width: 330, child: search),
        filterButton,
        if (filtersVisible) ...[
          SizedBox(width: 220, child: service),
          SizedBox(width: 210, child: status),
          if (!AppEnv.demoMode) SizedBox(width: 230, child: endingSoon),
        ],
      ],
    );
  }

  Widget _contractCard(BuildContext context, ContratoModel contract) =>
      Container(
        padding: const EdgeInsets.all(AppTheme.space4),
        decoration: BoxDecoration(
          border: Border.all(color: AppTheme.line),
          borderRadius: BorderRadius.circular(AppTheme.radius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(contract.folio,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                _statusBadge(contract.estadoNombre),
              ],
            ),
            const SizedBox(height: AppTheme.space2),
            Text(contract.clienteNombre),
            const SizedBox(height: AppTheme.space2),
            _detail('Servicio', contract.servicioNombre),
            _detail('Asesor', contract.asesorNombre),
            _detail('Fecha', _date(contract.fechaContrato)),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => context.go('/contratos/${contract.id}'),
                icon: const Icon(Icons.arrow_forward, size: 18),
                label: const Text('Ver detalle'),
              ),
            ),
          ],
        ),
      );

  Widget _detail(String label, String value) => Padding(
        padding: const EdgeInsets.only(top: AppTheme.space1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 74, child: Text(label)),
            Expanded(child: Text(value)),
          ],
        ),
      );

  Widget _statusBadge(String status) =>
      AppBadge(label: status, tone: contractStateTone(status));

  String _date(DateTime date) => '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';
}
