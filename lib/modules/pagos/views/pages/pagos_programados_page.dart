import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/network/api_error_model.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/utils/payment_alert_rules.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_data_column.dart';
import '../../../../core/widgets/app_filter_button.dart';
import '../../../../core/widgets/app_filter_dropdown.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_responsive_collection.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/auth.dart';
import '../../../contratos/controllers/servicios_controller.dart';
import '../../controllers/pagos_controller.dart';
import '../../models/pago_programado_model.dart';
import '../widgets/scheduled_payment_dialog.dart';

class PagosProgramadosPage extends ConsumerStatefulWidget {
  const PagosProgramadosPage(
      {this.initialStatus, this.notificationId, super.key});

  final String? initialStatus;
  final String? notificationId;

  @override
  ConsumerState<PagosProgramadosPage> createState() =>
      _PagosProgramadosPageState();
}

class _PagosProgramadosPageState extends ConsumerState<PagosProgramadosPage> {
  bool _upcoming = false;
  bool _expanded = false;
  String _query = '';
  String? _service;
  String? _status;
  int _page = 1;
  static const _pageSize = 5;

  @override
  void initState() {
    super.initState();
    _readInitialStatus();
    _openNotification();
  }

  @override
  void didUpdateWidget(covariant PagosProgramadosPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialStatus != widget.initialStatus) _readInitialStatus();
    if (oldWidget.notificationId != widget.notificationId) _openNotification();
  }

  void _openNotification() {
    final id = widget.notificationId;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || widget.notificationId != id) return;
      final session = ref.read(authControllerProvider).valueOrNull;
      if (session == null) return;
      final repository = ref.read(pagosRepositoryProvider);
      try {
        final payment = AppEnv.demoMode
            ? repository
                .loadScheduled(session.role, demoMode: true)!
                .firstWhere((entry) => entry.id == id)
            : await repository.schedule(id);
        if (mounted &&
            widget.notificationId == id &&
            ref.read(authControllerProvider).valueOrNull?.id == session.id) {
          await showScheduledPayment(context, ref, payment, session.role);
          if (mounted && widget.notificationId == id) {
            context.replace('/pagos-programados');
          }
        }
      } catch (error) {
        if (mounted && widget.notificationId == id) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ApiErrorModel.fromObject(error).message),
            action: SnackBarAction(
                label: 'Reintentar', onPressed: _openNotification),
          ));
        }
      }
    });
  }

  void _readInitialStatus() {
    _status = const {'Pendiente', 'Cubierto', 'Vencido', 'Cancelado'}
            .contains(widget.initialStatus)
        ? widget.initialStatus
        : null;
    _upcoming = false;
    _expanded = _status != null;
    _page = 1;
  }

  void _filter(VoidCallback change) => setState(() {
        change();
        _page = 1;
      });

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authControllerProvider).valueOrNull;
    if (session == null) {
      return const AppStatePanel(
          icon: Icons.lock_outline,
          title: 'Inicia sesión para continuar',
          message: 'Los pagos programados requieren sesión activa.');
    }
    final state = ref.watch(pagosControllerProvider(session.role));
    return state.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => AppStatePanel(
          icon: Icons.cloud_off_outlined,
          title: 'No se pudieron cargar los pagos programados',
          message: 'Inténtalo de nuevo.',
          action: TextButton.icon(
              onPressed: () => ref
                  .read(pagosControllerProvider(session.role).notifier)
                  .load(),
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'))),
      data: (value) => value == null
          ? const AppStatePanel(
              icon: Icons.link_off,
              title: 'Pagos programados no disponibles',
              message:
                  'Vuelve a abrir Pagos programados para consultar los cobros.')
          : value.scheduledError != null
              ? AppStatePanel(
                  icon: Icons.cloud_off_outlined,
                  title: 'No se pudo consultar cobranza',
                  message:
                      ApiErrorModel.fromObject(value.scheduledError!).message,
                  action: TextButton(
                      onPressed: () => ref
                          .read(pagosControllerProvider(session.role).notifier)
                          .load(),
                      child: const Text('Reintentar')))
              : _content(context, ref, session.role, value.scheduled),
    );
  }

  Widget _content(BuildContext context, WidgetRef ref, UserRole role,
      List<PagoProgramadoModel> all) {
    final now = DateTime.now();
    final catalogs = ref.watch(serviciosControllerProvider);
    final names = {
      ...?catalogs.valueOrNull?.map((s) => s.nombre),
      ...all.map((p) => p.servicioNombre).where((s) => s.isNotEmpty)
    };
    final query = _query.trim().toLowerCase();
    final filtered = all
        .where((p) =>
            (_service == null || p.servicioNombre == _service) &&
            (_status == null ||
                (AppEnv.demoMode ? p.estado : p.estadoOperativo) == _status) &&
            (!_upcoming || venceEnProximos30Dias(p, now)) &&
            (p.clienteNombre.toLowerCase().contains(query) ||
                p.contratoFolio.toLowerCase().contains(query)))
        .toList();
    final pages =
        filtered.isEmpty ? 1 : (filtered.length + _pageSize - 1) ~/ _pageSize;
    final page = _page.clamp(1, pages);
    final start = (page - 1) * _pageSize;
    final rows = filtered.skip(start).take(_pageSize).toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.space6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AppPageHeader(
            eyebrow: 'Calendario de cobros',
            title: 'Pagos programados',
            description: 'Consulta cargos esperados asociados a contratos.',
            actions: [
              OutlinedButton.icon(
                  onPressed: () => context.go('/pagos'),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Pagos recibidos')),
              FilledButton.icon(
                  onPressed: () => context.go('/pagos-programados/nuevo'),
                  icon: const Icon(Icons.add),
                  label: const Text('Programar pago')),
            ]),
        if (AppEnv.demoMode) ...[
          const AppNotice(
              text:
                  'Programar un pago representa un cobro esperado; no registra un pago recibido.'),
          const SizedBox(height: AppTheme.space4),
        ],
        Container(
          padding: const EdgeInsets.all(AppTheme.space4),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            border: Border.all(color: AppTheme.line),
            borderRadius: BorderRadius.circular(AppTheme.radius),
            boxShadow: AppTheme.elevation,
          ),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(
                spacing: AppTheme.space2,
                runSpacing: AppTheme.space2,
                children: [
                  SizedBox(
                      width: 330,
                      child: TextField(
                          onChanged: (value) => _filter(() => _query = value),
                          decoration: const InputDecoration(
                              hintText: 'Buscar por cliente o folio…',
                              prefixIcon: Icon(Icons.search),
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 14)))),
                  AppFilterButton(
                      expanded: _expanded,
                      onPressed: () => setState(() => _expanded = !_expanded)),
                  if (_expanded) ...[
                    _selector(
                        'Todos los servicios',
                        _service,
                        {...names, if (_service != null) _service!},
                        (s) => _filter(() => _service = s)),
                    _selector(
                        'Todos los estados',
                        _status,
                        const ['Pendiente', 'Cubierto', 'Vencido', 'Cancelado'],
                        (s) => _filter(() => _status = s)),
                    SizedBox(
                        width: 258,
                        child: AppFilterDropdown<bool>(
                            label: 'Vencimiento',
                            value: _upcoming,
                            items: const [
                              DropdownMenuItem(
                                  value: false,
                                  child: Text('Todos los vencimientos')),
                              DropdownMenuItem(
                                  value: true,
                                  child: Text('Próximos a vencer (30 días)'))
                            ],
                            onChanged: (v) =>
                                _filter(() => _upcoming = v ?? false))),
                  ],
                ]),
            const Divider(height: AppTheme.space6),
            if (rows.isEmpty)
              AppStatePanel(
                  icon: Icons.event_busy,
                  title: _upcoming
                      ? 'Sin próximos vencimientos'
                      : 'Sin pagos programados',
                  message: _upcoming
                      ? 'No hay obligaciones pendientes con vencimiento dentro de los próximos 30 días.'
                      : 'No hay obligaciones que coincidan con la búsqueda y los filtros.')
            else
              AppResponsiveCollection<PagoProgramadoModel>(
                rows: rows,
                onRowTap: (p) => showScheduledPayment(context, ref, p, role),
                columns: [
                  AppDataColumn(
                      label: 'Cliente / Contrato',
                      value: (p) => Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p.clienteNombre,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                Text(p.contratoFolio)
                              ])),
                  AppDataColumn(
                      label: 'Servicio',
                      showOnMedium: false,
                      value: (p) => Text(p.servicioNombre)),
                  AppDataColumn(
                      label: 'Pago', value: (p) => Text('N.º ${p.numeroPago}')),
                  AppDataColumn(
                      label: 'Fecha esperada',
                      showOnMedium: false,
                      value: (p) => Text(p.fechaEsperada == null
                          ? '—'
                          : MoneyFormatter.formatDate(p.fechaEsperada!))),
                  AppDataColumn(
                      label: 'Vencimiento',
                      value: (p) => Text(p.fechaVencimiento == null
                          ? '—'
                          : MoneyFormatter.formatDate(p.fechaVencimiento!))),
                  AppDataColumn(
                      label: 'Monto esperado',
                      numeric: true,
                      value: (p) => Text(p.montoEsperado == null
                          ? 'Sin monto'
                          : MoneyFormatter.format(p.montoEsperado!))),
                  AppDataColumn(label: 'Estado', value: (p) => _badge(p)),
                ],
                compactCardBuilder: (context, p) => InkWell(
                    onTap: () => showScheduledPayment(context, ref, p, role),
                    child: _card(context, p)),
              ),
            const Divider(height: AppTheme.space6),
            Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                      'Mostrando ${rows.isEmpty ? 0 : start + 1}–${start + rows.length} de ${filtered.length} obligaciones'),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        tooltip: 'Página anterior',
                        onPressed: page > 1
                            ? () => setState(() => _page = page - 1)
                            : null,
                        icon: const Icon(Icons.chevron_left)),
                    Text('$page de $pages'),
                    IconButton(
                        tooltip: 'Página siguiente',
                        onPressed: page < pages
                            ? () => setState(() => _page = page + 1)
                            : null,
                        icon: const Icon(Icons.chevron_right)),
                  ])
                ]),
          ]),
        ),
      ]),
    );
  }

  Widget _selector(String all, String? value, Iterable<String> options,
          ValueChanged<String?> changed) =>
      SizedBox(
          width: 220,
          child: AppFilterDropdown<String>(
              value: value ?? '',
              label: all,
              items: [
                DropdownMenuItem(value: '', child: Text(all)),
                for (final name in options)
                  DropdownMenuItem(value: name, child: Text(name))
              ],
              onChanged: (v) => changed(v == '' ? null : v)));

  Widget _badge(PagoProgramadoModel p) {
    final state = AppEnv.demoMode ? p.estado : p.estadoOperativo;
    return AppBadge(
        label: state ?? 'Sin estado operativo',
        tone: scheduledPaymentTone(state));
  }

  Widget _card(BuildContext context, PagoProgramadoModel p) => Container(
        padding: const EdgeInsets.all(AppTheme.space4),
        decoration: BoxDecoration(
            border: Border.all(color: AppTheme.line),
            borderRadius: BorderRadius.circular(AppTheme.radius)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text(p.clienteNombre,
                    style: const TextStyle(fontWeight: FontWeight.w700))),
            _badge(p)
          ]),
          Text('${p.contratoFolio} · ${p.servicioNombre}'),
          const Divider(height: AppTheme.space4),
          Text('Pago número ${p.numeroPago}'),
          Text(
              'Esperado: ${p.fechaEsperada == null ? '—' : MoneyFormatter.formatDate(p.fechaEsperada!)}'),
          Text(
              'Vencimiento: ${p.fechaVencimiento == null ? '—' : MoneyFormatter.formatDate(p.fechaVencimiento!)}'),
          Text(
              'Monto esperado: ${p.montoEsperado == null ? 'Sin monto' : MoneyFormatter.format(p.montoEsperado!)}'),
          Text('Pagos registrados: ${p.pagosRegistrados}'),
        ]),
      );
}

bool venceEnProximos30Dias(PagoProgramadoModel row, DateTime now) {
  final due = row.fechaVencimiento;
  final state = AppEnv.demoMode ? row.estado : row.estadoOperativo;
  if (due == null || state != 'Pendiente') return false;
  final days = daysUntilPayment(due, now);
  return days >= 0 && days <= 30;
}
