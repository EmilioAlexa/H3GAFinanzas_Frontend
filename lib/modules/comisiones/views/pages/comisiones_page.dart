import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/network/finanzas_api.dart';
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
import '../../../../core/widgets/app_search_field.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/auth.dart';
import '../../controllers/comisiones_controller.dart';
import '../../models/commission_payment_model.dart';
import '../../utils/commission_math.dart';

class ComisionesPage extends ConsumerStatefulWidget {
  const ComisionesPage({super.key});

  @override
  ConsumerState<ComisionesPage> createState() => _ComisionesPageState();
}

class _ComisionesPageState extends ConsumerState<ComisionesPage> {
  final _searchController = TextEditingController();
  String _query = '';
  String? _service;
  String? _status;
  bool _filtersVisible = false;
  int _page = 1;
  static const _pageSize = 5;
  static const _services = ['APD', 'M10', 'M40', 'M40R'];

  void _applyFilter(VoidCallback change) => setState(() {
        change();
        _page = 1;
      });

  String _normalize(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  Set<String> _states(CommissionPaymentModel payment) =>
      payment.snapshot.isEmpty
          ? {'Pendiente de configurar'}
          : payment.snapshot
              .map((line) => line.status)
              .where((name) => name.isNotEmpty)
              .toSet();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final session = auth.valueOrNull;
    if (auth.isLoading) return const Center(child: CircularProgressIndicator());
    if (session == null) {
      return const AppStatePanel(
        icon: Icons.lock_outline,
        title: 'Inicia sesión para continuar',
        message: 'Comisiones requiere una sesión activa.',
      );
    }
    final data = ref.watch(comisionesControllerProvider(session.role));
    return data.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stackTrace) => AppStatePanel(
        icon: Icons.cloud_off_outlined,
        title: 'No se pudieron cargar las comisiones',
        message: 'Inténtalo de nuevo.',
        action: TextButton.icon(
          onPressed: () => ref
              .read(comisionesControllerProvider(session.role).notifier)
              .load(),
          icon: const Icon(Icons.refresh),
          label: const Text('Reintentar'),
        ),
      ),
      data: (state) => state == null
          ? const AppStatePanel(
              icon: Icons.link_off,
              title: 'Sin comisiones disponibles',
              message: 'No fue posible consultar las comisiones.',
            )
          : _content(context, state.payments, session.role),
    );
  }

  Widget _content(
    BuildContext context,
    List<CommissionPaymentModel> payments,
    UserRole role,
  ) {
    final isAdvisor = role == UserRole.asesor;
    final catalog = !isAdvisor &&
            !ref.read(comisionesControllerProvider(role).notifier).demoMode
        ? ref.watch(_commissionStatesProvider).valueOrNull ?? const <String>[]
        : const <String>[];
    final states = {
      ...catalog,
      ...payments.expand(_states),
      if (_status != null) _status!
    }.toList()
      ..sort();
    final query = _normalize(_query);
    final filtered = payments.where((payment) {
      if (_service != null && payment.serviceCode != _service) return false;
      if (_status != null && !_states(payment).contains(_status)) return false;
      return [
        payment.clientName,
        payment.contractFolio,
        payment.paymentFolio,
        payment.paymentReference,
        payment.id,
      ].any((value) => _normalize(value).contains(query));
    }).toList();
    final paidTotal = payments.fold(
        Decimal.zero, (sum, payment) => sum + payment.paymentAmount);
    final advisorTotal = payments.fold(
      Decimal.zero,
      (sum, payment) => sum + _advisorAmount(payment),
    );
    final assignedTotal = payments.fold(
      Decimal.zero,
      (sum, payment) =>
          sum +
          payment.snapshot
              .fold(Decimal.zero, (part, line) => part + line.amount),
    );
    final imssTotal = payments.fold(
      Decimal.zero,
      (sum, payment) => sum + _amountForConcept(payment, 4),
    );
    final companyTotal = payments.fold(
      Decimal.zero,
      (sum, payment) => sum + _companyRemainder(payment),
    );
    final pendingMine = payments.fold(Decimal.zero, (sum, payment) {
      final advisor = payment.snapshot.where((item) => item.conceptId == 1);
      return sum +
          (advisor.isNotEmpty && advisor.first.isPendingDisbursement
              ? advisor.first.amount
              : Decimal.zero);
    });

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.space6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AppPageHeader(
          eyebrow: isAdvisor ? 'Mis comisiones' : 'Dispersión de recursos',
          title: isAdvisor ? 'Mis comisiones' : 'Comisiones por destino',
          description: isAdvisor
              ? 'Consulta tu comisión y los movimientos asociados a tus contratos.'
              : 'Consulta la distribución de cada pago y administra la dispersión.',
          actions: [
            if (!isAdvisor)
              OutlinedButton.icon(
                onPressed: () => context.go('/comisiones/receptores'),
                icon: const Icon(Icons.manage_accounts_outlined),
                label: const Text('Administrar receptores'),
              ),
          ],
        ),
        LayoutBuilder(builder: (context, constraints) {
          final compact = Responsive.of(context) == WindowSizeClass.compacto;
          final cards = isAdvisor
              ? [
                  AppMetricCard(
                      label: 'Mi comisión',
                      value: MoneyFormatter.format(advisorTotal),
                      detail: '${payments.length} pagos',
                      icon: Icons.account_balance_wallet_outlined),
                  AppMetricCard(
                      label: 'Pagos comisionables',
                      value: '${payments.length}',
                      detail: '${MoneyFormatter.format(paidTotal)} en pagos',
                      icon: Icons.receipt_long_outlined,
                      tone: AppMetricTone.info),
                  AppMetricCard(
                      label: 'Por dispersar',
                      value: MoneyFormatter.format(pendingMine),
                      detail: 'Importe de mi comisión pendiente',
                      icon: Icons.schedule_outlined,
                      tone: AppMetricTone.warning),
                ]
              : [
                  AppMetricCard(
                      label: 'Pagos del conjunto',
                      value: MoneyFormatter.format(paidTotal),
                      detail: '${payments.length} pagos consultados',
                      icon: Icons.bar_chart_outlined),
                  AppMetricCard(
                      label: 'Comisiones asignadas',
                      value: MoneyFormatter.format(assignedTotal),
                      detail: 'Suma de los destinos del conjunto',
                      icon: Icons.groups_outlined,
                      tone: AppMetricTone.info),
                  AppMetricCard(
                      label: 'IMSS',
                      value: MoneyFormatter.format(imssTotal),
                      detail: 'Solo servicios compatibles',
                      icon: Icons.account_balance_outlined,
                      tone: AppMetricTone.warning),
                  AppMetricCard(
                      label: 'Empresa (remanente)',
                      value: MoneyFormatter.format(companyTotal),
                      detail: 'Pago menos los importes asignados',
                      icon: Icons.business_outlined,
                      tone: AppMetricTone.accent),
                ];
          return Wrap(
            spacing: AppTheme.space3,
            runSpacing: AppTheme.space3,
            children: [
              for (final card in cards)
                SizedBox(
                  width: compact
                      ? constraints.maxWidth
                      : (constraints.maxWidth -
                              AppTheme.space3 * (cards.length > 3 ? 3 : 2)) /
                          (cards.length > 3 ? 4 : 3),
                  child: card,
                ),
            ],
          );
        }),
        const SizedBox(height: AppTheme.space4),
        _paymentList(context, filtered, states, isAdvisor),
      ]),
    );
  }

  Widget _paymentList(
      BuildContext context,
      List<CommissionPaymentModel> payments,
      List<String> states,
      bool isAdvisor) {
    final total = payments.length;
    final pageCount = total == 0 ? 1 : (total + _pageSize - 1) ~/ _pageSize;
    final page = _page.clamp(1, pageCount);
    final offset = (page - 1) * _pageSize;
    final visible = payments.skip(offset).take(_pageSize).toList();
    return Container(
      padding: const EdgeInsets.all(AppTheme.space4),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border.all(color: AppTheme.line),
        borderRadius: BorderRadius.circular(AppTheme.radius),
        boxShadow: AppTheme.elevation,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _filterBar(states),
        const Divider(height: AppTheme.space6),
        if (payments.isEmpty)
          const AppStatePanel(
            icon: Icons.search_off_outlined,
            title: 'No hay comisiones para mostrar',
            message: 'Ajusta la búsqueda o los filtros.',
          )
        else
          AppResponsiveCollection<CommissionPaymentModel>(
            rows: visible,
            columns: [
              AppDataColumn(
                label: 'Cliente / Folio',
                value: (payment) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        payment.clientName.isEmpty
                            ? 'Cliente no registrado'
                            : payment.clientName,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(payment.contractFolio.isEmpty
                        ? 'Folio no registrado'
                        : payment.contractFolio),
                  ],
                ),
              ),
              AppDataColumn(
                  label: 'Monto del pago',
                  value: (payment) =>
                      Text(MoneyFormatter.format(payment.paymentAmount))),
              if (isAdvisor)
                AppDataColumn(
                    label: 'Mi comisión',
                    value: (payment) =>
                        Text(MoneyFormatter.format(_advisorAmount(payment)))),
              if (isAdvisor)
                AppDataColumn(
                    label: 'Empresa (referencial)',
                    showOnMedium: false,
                    value: (payment) => Text(MoneyFormatter.format(
                        payment.paymentAmount - _advisorAmount(payment)))),
              if (!isAdvisor)
                AppDataColumn(
                    label: 'Asesor',
                    value: (payment) => Text(
                        MoneyFormatter.format(_amountForConcept(payment, 1)))),
              if (!isAdvisor)
                AppDataColumn(
                    label: 'IMSS',
                    showOnMedium: false,
                    value: (payment) => Text(payment.serviceName == 'APD'
                        ? 'No aplica'
                        : MoneyFormatter.format(
                            _amountForConcept(payment, 4)))),
              if (!isAdvisor)
                AppDataColumn(
                    label: 'Empresa',
                    showOnMedium: false,
                    value: (payment) => Text(
                        MoneyFormatter.format(_companyRemainder(payment)))),
              AppDataColumn(
                  label: 'Estado', value: (payment) => _statusBadge(payment)),
              AppDataColumn(
                  label: '',
                  value: (payment) => const Icon(Icons.chevron_right)),
            ],
            compactCardBuilder: (context, payment) =>
                _paymentCard(context, payment, isAdvisor),
            onRowTap: (payment) => context.go('/comisiones/${payment.id}'),
          ),
        const Divider(height: AppTheme.space6),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
                'Mostrando ${visible.isEmpty ? 0 : offset + 1}–${offset + visible.length} de $total pagos'),
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: 'Página anterior',
                onPressed:
                    page > 1 ? () => setState(() => _page = page - 1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Text('$page de $pageCount'),
              IconButton(
                tooltip: 'Página siguiente',
                onPressed: page < pageCount
                    ? () => setState(() => _page = page + 1)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ]),
          ],
        ),
      ]),
    );
  }

  Widget _filterBar(List<String> states) =>
      LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 460;
        final search = AppSearchField(
          controller: _searchController,
          onChanged: (value) => _applyFilter(() => _query = value),
          hintText: 'Buscar cliente, pago o contrato',
        );
        final toggle = AppFilterButton(
          expanded: _filtersVisible,
          onPressed: () => setState(() => _filtersVisible = !_filtersVisible),
        );
        return Wrap(
            spacing: AppTheme.space2,
            runSpacing: AppTheme.space2,
            children: [
              if (compact)
                Row(children: [
                  Expanded(child: search),
                  const SizedBox(width: AppTheme.space2),
                  toggle,
                ])
              else ...[SizedBox(width: 330, child: search), toggle],
              if (_filtersVisible) ...[
                _dropdown('Todos los servicios', _service, _services,
                    (value) => _service = value),
                _dropdown('Todos los estados', _status, states,
                    (value) => _status = value),
              ],
            ]);
      });

  Widget _dropdown(String all, String? selected, List<String> options,
          ValueChanged<String?> update) =>
      SizedBox(
        width: 210,
        child: AppFilterDropdown<String>(
          label: all,
          value: selected ?? '',
          items: [
            DropdownMenuItem(value: '', child: Text(all)),
            for (final value in options)
              DropdownMenuItem(value: value, child: Text(value)),
          ],
          onChanged: (value) =>
              _applyFilter(() => update(value == '' ? null : value)),
        ),
      );

  Widget _paymentCard(
    BuildContext context,
    CommissionPaymentModel payment,
    bool isAdvisor,
  ) =>
      Container(
        padding: const EdgeInsets.all(AppTheme.space4),
        decoration: BoxDecoration(
          border: Border.all(color: AppTheme.line),
          borderRadius: BorderRadius.circular(AppTheme.radius),
        ),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
              payment.clientName.isEmpty
                  ? 'Cliente no registrado'
                  : payment.clientName,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(payment.contractFolio.isEmpty
              ? 'Folio no registrado'
              : payment.contractFolio),
          const SizedBox(height: AppTheme.space2),
          _line('Servicio', payment.serviceName),
          _line('Monto del pago', MoneyFormatter.format(payment.paymentAmount)),
          if (isAdvisor) ...[
            _line(
                'Mi comisión', MoneyFormatter.format(_advisorAmount(payment))),
            _line(
                'Empresa (referencial)',
                MoneyFormatter.format(
                    payment.paymentAmount - _advisorAmount(payment))),
          ] else ...[
            _line(
                'Asesor', MoneyFormatter.format(_amountForConcept(payment, 1))),
            _line(
                'IMSS',
                payment.serviceName == 'APD'
                    ? 'No aplica'
                    : MoneyFormatter.format(_amountForConcept(payment, 4))),
            _line('Empresa (remanente)',
                MoneyFormatter.format(_companyRemainder(payment))),
          ],
          const SizedBox(height: AppTheme.space2),
          Wrap(alignment: WrapAlignment.spaceBetween, children: [
            _statusBadge(payment),
            IconButton(
              tooltip: 'Ver detalle de ${payment.contractFolio}',
              onPressed: () => context.go('/comisiones/${payment.id}'),
              icon: const Icon(Icons.chevron_right),
            ),
          ]),
        ]),
      );

  Widget _line(String label, String value) => Padding(
        padding: const EdgeInsets.only(top: AppTheme.space1),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 140, child: Text(label)),
          Expanded(child: Text(value)),
        ]),
      );

  Decimal _advisorAmount(CommissionPaymentModel payment) =>
      _amountForConcept(payment, 1);

  Decimal _amountForConcept(CommissionPaymentModel payment, int conceptId) =>
      payment.snapshot
          .where((item) => item.conceptId == conceptId)
          .fold(Decimal.zero, (sum, item) => sum + item.amount);

  Decimal _companyRemainder(CommissionPaymentModel payment) => !AppEnv.demoMode
      ? payment.snapshot
          .where((s) => s.concept == 'Empresa')
          .fold(Decimal.zero, (sum, s) => sum + s.amount)
      : CommissionMath.remainderAmount(
          payment.paymentAmount,
          payment.snapshot.map((item) => item.amount),
        );

  Widget _statusBadge(CommissionPaymentModel payment) {
    final states = _states(payment);
    if (states.isEmpty) return const AppBadge(label: 'Pendiente de configurar');
    return Wrap(
      spacing: AppTheme.space1,
      runSpacing: AppTheme.space1,
      children: [
        for (final status in states)
          AppBadge(
            label: status,
            tone: switch (status) {
              'Dispersada' => AppBadgeTone.success,
              'Pendiente de dispersión' || 'pendiente' => AppBadgeTone.warning,
              _ => AppBadgeTone.neutral,
            },
          ),
      ],
    );
  }
}

final _commissionStatesProvider =
    FutureProvider.autoDispose<List<String>>((ref) async {
  final rows = await ref
      .watch(finanzasApiProvider)
      .list('/finanzas/catalogos/estados-comision');
  return rows
      .map((row) => apiText(row['nombre']))
      .where((name) => name.isNotEmpty)
      .toList();
});
