import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/export/document_export_service.dart';
import '../../../../core/network/finanzas_api.dart';
import '../../../../core/utils/financial_date_format.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../auth/auth.dart';
import '../../controllers/comisiones_controller.dart';
import '../../models/commission_line_model.dart';
import '../../models/commission_payment_model.dart';
import '../../models/commission_snapshot_model.dart';
import '../../utils/commission_math.dart';
import '../widgets/distribution_actions.dart';

class ComisionDetallePage extends ConsumerWidget {
  const ComisionDetallePage({required this.paymentId, super.key});

  final String paymentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authControllerProvider).valueOrNull;
    if (session == null) {
      return const AppStatePanel(
        icon: Icons.lock_outline,
        title: 'Inicia sesión para continuar',
        message: 'El detalle de comisión requiere sesión.',
      );
    }
    final state = ref.watch(comisionesControllerProvider(session.role));
    final payment = ref
        .read(comisionesControllerProvider(session.role).notifier)
        .findPayment(paymentId);
    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (payment == null) {
      return const AppStatePanel(
        icon: Icons.search_off_outlined,
        title: 'Comisión no disponible',
        message:
            'No se encontró este pago o no está disponible para tu perfil.',
      );
    }
    return _page(context, ref, session, payment);
  }

  Widget _page(
    BuildContext context,
    WidgetRef ref,
    AuthSessionModel session,
    CommissionPaymentModel payment,
  ) {
    final advisor = session.role == UserRole.asesor;
    final dispersed = _isDispersed(payment);
    final totalAssigned =
        payment.snapshot.fold(Decimal.zero, (sum, item) => sum + item.amount);
    final companyAmount = !AppEnv.demoMode
        ? payment.snapshot
            .where((s) => s.concept == 'Empresa')
            .fold(Decimal.zero, (sum, s) => sum + s.amount)
        : CommissionMath.remainderAmount(
            payment.paymentAmount,
            payment.snapshot.map((item) => item.amount),
          );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.space6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppBackButton(
            label: 'Comisiones',
            onPressed: () => context.go('/comisiones'),
          ),
          AppPageHeader(
            eyebrow: advisor ? 'Mi comisión' : 'Dispersión del pago',
            title: MoneyFormatter.format(payment.paymentAmount),
            description: _paymentOrigin(payment),
            actions: [
              OutlinedButton.icon(
                onPressed: () => _exportCommission(context, payment),
                icon: const Icon(Icons.download_outlined),
                label: const Text('Exportar detalle'),
              ),
            ],
          ),
          _statusCard(context, payment, advisor, dispersed),
          const SizedBox(height: AppTheme.space4),
          LayoutBuilder(
            builder: (context, constraints) {
              final origin = _originCard(context, payment, advisor);
              final reconciliation = advisor
                  ? _advisorSummary(context, payment)
                  : _reconciliationCard(
                      context, payment, totalAssigned, companyAmount);
              if (constraints.maxWidth < 900) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    origin,
                    const SizedBox(height: AppTheme.space4),
                    reconciliation,
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 2, child: origin),
                    const SizedBox(width: AppTheme.space4),
                    Expanded(child: reconciliation),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: AppTheme.space4),
          advisor
              ? _advisorCommissionCard(context, payment)
              : _distributionCard(context, ref, session, payment),
          if (!advisor) ...[
            const SizedBox(height: AppTheme.space4),
            if (AppEnv.demoMode) ...[
              _configurationCard(context, payment, payment.configuration),
              const SizedBox(height: AppTheme.space4),
              _historyCard(context, AsyncData(payment.configurationHistory)),
            ] else
              Consumer(builder: (context, ref, _) {
                final config = ref
                    .watch(contractualCommissionProvider(payment.contractId));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _configurationCard(context, payment,
                        config.valueOrNull?.configuration ?? const []),
                    const SizedBox(height: AppTheme.space4),
                    _historyCard(context,
                        config.whenData((value) => value.configurationHistory),
                        retry: () => ref.invalidate(
                            contractualCommissionProvider(payment.contractId))),
                  ],
                );
              }),
          ],
        ],
      ),
    );
  }

  Widget _statusCard(
    BuildContext context,
    CommissionPaymentModel payment,
    bool advisor,
    bool dispersed,
  ) =>
      Container(
        padding: const EdgeInsets.all(AppTheme.space5),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          border: Border.all(color: AppTheme.line),
          borderRadius: BorderRadius.circular(AppTheme.radius),
          boxShadow: AppTheme.elevation,
        ),
        child: Row(
          children: [
            Flexible(
                child: _statusBadge(advisor
                    ? _myStatus(payment)
                    : dispersed
                        ? 'Dispersada'
                        : _generalStatus(payment))),
            const SizedBox(width: AppTheme.space4),
            Expanded(
              child: Text(
                advisor
                    ? (dispersed
                        ? 'Tu comisión ya fue dispersada.'
                        : 'Tu comisión queda pendiente.')
                    : dispersed
                        ? 'Dispersión conservada tal como se aplicó al validar el pago.'
                        : payment.snapshot
                                .any((item) => item.status == 'Dispersada')
                            ? 'Quedan comisiones por confirmar.'
                            : 'La distribución queda pendiente.',
                style: const TextStyle(color: AppTheme.muted),
              ),
            ),
          ],
        ),
      );

  Widget _originCard(
    BuildContext context,
    CommissionPaymentModel payment,
    bool advisor,
  ) =>
      _panel(
        context,
        title: 'Origen de los recursos',
        child: Wrap(
          spacing: AppTheme.space8,
          runSpacing: AppTheme.space5,
          children: [
            if (!advisor) _field('Asesor', payment.advisorName),
            _field('Cliente', payment.clientName),
            _field('Contrato', payment.contractFolio),
            _field('Servicio', payment.serviceName),
            _field(
                'Pago origen',
                payment.scheduledPaymentNumber == null
                    ? payment.paymentFolio
                    : 'Programación n.º ${payment.scheduledPaymentNumber}'),
            _field('Método de pago', payment.paymentMethod),
            _field(
                'Fecha de validación',
                AppEnv.demoMode && payment.paymentDate != null
                    ? FinancialDateFormat.civil(payment.paymentDate!)
                    : FinancialDateFormat.instant(payment.validatedAt)),
          ],
        ),
      );

  Widget _reconciliationCard(
    BuildContext context,
    CommissionPaymentModel payment,
    Decimal assigned,
    Decimal companyAmount,
  ) =>
      _panel(
        context,
        title: 'Conciliación',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _amountRow('Monto origen', payment.paymentAmount),
            _amountRow('Destinos', Decimal.fromInt(payment.snapshot.length)),
            _amountRow('Total distribuido', assigned),
            const Divider(height: AppTheme.space5),
            _amountRow('Diferencia', payment.paymentAmount - assigned),
            Text(
              companyAmount == Decimal.zero
                  ? 'Empresa recibe el remanente · 100% asignado.'
                  : 'Empresa recibe el remanente · ${_money(companyAmount)}.',
              style: const TextStyle(color: AppTheme.muted),
            ),
          ],
        ),
      );

  Widget _advisorSummary(
    BuildContext context,
    CommissionPaymentModel payment,
  ) {
    final mine = payment.snapshot.where((item) => item.concept == 'Asesor');
    final amount = mine.fold(Decimal.zero, (sum, item) => sum + item.amount);
    return _panel(
      context,
      title: 'Mi participación',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _amountRow('Monto del pago', payment.paymentAmount),
          _amountRow('Mi comisión', amount),
          _field('Estado', _myStatus(payment)),
          const SizedBox(height: AppTheme.space2),
          const Text(
            'Solo se muestra la comisión correspondiente a tu perfil.',
            style: TextStyle(color: AppTheme.muted),
          ),
        ],
      ),
    );
  }

  Widget _advisorCommissionCard(
    BuildContext context,
    CommissionPaymentModel payment,
  ) {
    final mine =
        payment.snapshot.where((item) => item.concept == 'Asesor').toList();
    return _panel(
      context,
      title: 'Mi comisión',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: mine.isEmpty
            ? [const Text('No hay una comisión asignada para este pago.')]
            : [
                for (final item in mine)
                  _commissionRow(context, item, showActions: false),
              ],
      ),
    );
  }

  Widget _distributionCard(
    BuildContext context,
    WidgetRef ref,
    AuthSessionModel session,
    CommissionPaymentModel payment,
  ) {
    final demo =
        ref.read(comisionesControllerProvider(session.role).notifier).demoMode;
    final scope = (session.id, payment.id);
    final previewState =
        demo ? null : ref.watch(distributionPreviewProvider(scope));
    final preview = previewState?.valueOrNull;
    final pendingConfiguration = !demo &&
        (payment.snapshot.isEmpty || preview?.needsConfiguration == true);
    return _panel(
      context,
      title: 'Dispersión aplicada a este pago',
      trailing: _statusBadge(_generalStatus(payment)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
              pendingConfiguration
                  ? 'Pago Validado con distribución pendiente. Configura IMSS en «Configurar contrato» antes de confirmar.'
                  : 'Porcentajes registrados para la distribución de este pago.',
              style: const TextStyle(color: AppTheme.muted)),
          const SizedBox(height: AppTheme.space4),
          if (previewState?.isLoading == true) const LinearProgressIndicator(),
          if (previewState?.hasError == true) ...[
            Text(distributionError(previewState!.error!)),
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                    onPressed: () =>
                        ref.invalidate(distributionPreviewProvider(scope)),
                    child: const Text('Volver a consultar la distribución'))),
          ],
          for (final item in payment.snapshot)
            _commissionRow(
              context,
              item,
              showActions: demo && item.isPendingDisbursement,
              onDisperse: demo
                  ? () =>
                      _confirmDispersion(context, ref, session, payment, item)
                  : null,
              detail: previewState?.isLoading == false &&
                      previewState?.hasError == false
                  ? preview?.line(item.id)
                  : null,
              actions: (line) => _lineActions(
                  context, ref, session, scope, line, preview!.version),
            ),
          if (demo)
            _commissionRow(context, _companySnapshot(payment),
                showActions: false),
          const Divider(height: AppTheme.space5),
          _amountRow(
              'Total distribuido',
              payment.snapshot.isEmpty && !demo
                  ? Decimal.zero
                  : payment.paymentAmount),
          if (!demo)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: pendingConfiguration ||
                        preview == null ||
                        previewState!.isLoading ||
                        previewState.hasError ||
                        !preview.lines.any((row) => !row.dispersed)
                    ? null
                    : () => _review(
                        context,
                        ref,
                        session,
                        scope,
                        AdministrativeDistributionDialog(
                            scope: scope,
                            general: true,
                            version: preview.version,
                            lines: preview.lines
                                .where((row) => !row.dispersed)
                                .toList())),
                child: const Text('Confirmar toda la dispersión'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _lineActions(
      BuildContext context,
      WidgetRef ref,
      AuthSessionModel session,
      (String, String) scope,
      DistributionLine line,
      String? version) {
    final transfer = line.transfer;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (!line.dispersed && line.block != null)
        Text(line.block!, style: const TextStyle(color: AppTheme.muted)),
      if (transfer.isNotEmpty)
        Text('Transferencia registrada · ${apiText(transfer['referencia'])}'),
      if (transfer['registrado_en'] != null)
        Text(FinancialDateFormat.instant(transfer['registrado_en'])),
      if (transfer.isEmpty && line.administrativelyConfirmed)
        const Text('Confirmación administrativa registrada'),
      if (line.confirmedAt != null)
        Text(FinancialDateFormat.instant(line.confirmedAt)),
      Wrap(spacing: AppTheme.space2, children: [
        if (!line.dispersed && line.block == null)
          TextButton(
            onPressed: () => _review(
                context,
                ref,
                session,
                scope,
                AdministrativeDistributionDialog(
                    scope: scope,
                    general: false,
                    lines: [line],
                    version: version)),
            child: const Text('Confirmar dispersión individual'),
          ),
        if (transfer.isNotEmpty)
          TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => CommissionProofDialog(
                id: apiText(transfer['id']),
                pdf: transfer['extension'] == 'pdf',
              ),
            ),
            child: const Text('Ver comprobante'),
          ),
        if (transfer.isNotEmpty)
          TextButton.icon(
            onPressed: () => _downloadProof(context, ref, transfer),
            icon: const Icon(Icons.download_outlined),
            label: const Text('Descargar comprobante'),
          ),
      ]),
    ]);
  }

  Future<void> _review(BuildContext context, WidgetRef ref,
      AuthSessionModel session, (String, String) scope, Widget dialog) async {
    final attempted = await showDialog<bool>(
        context: context, barrierDismissible: false, builder: (_) => dialog);
    if (!context.mounted) return;
    ref.invalidate(distributionPreviewProvider(scope));
    if (attempted != true) return;
    final currentSession = ref.read(authControllerProvider).valueOrNull;
    if (currentSession?.id != session.id ||
        currentSession?.role != session.role) {
      return;
    }
    final refreshed = await ref
        .read(comisionesControllerProvider(session.role).notifier)
        .refreshAfterDistribution();
    if (!refreshed && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'No se pudo recargar el listado. Consulta nuevamente la distribución.')));
    }
  }

  Future<void> _downloadProof(BuildContext context, WidgetRef ref,
      Map<String, dynamic> transfer) async {
    final id = apiText(transfer['id']);
    final extension = transfer['extension'] == 'pdf' ? 'pdf' : 'jpg';
    final platform = ref.read(commissionFilePlatformProvider);
    try {
      final bytes = await ref.read(finanzasApiProvider).proof(id);
      if (context.mounted) {
        await platform.downloadFile(
            'comprobante-dispersion-$id.$extension', bytes);
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(distributionError(error))));
      }
    }
  }

  Widget _configurationCard(
    BuildContext context,
    CommissionPaymentModel payment,
    List<CommissionLineModel> lines,
  ) =>
      _panel(
        context,
        title:
            'Configuración de comisiones del contrato ${payment.contractFolio}',
        trailing: FilledButton.icon(
          onPressed: () => context.go(Uri(
            path: '/comisiones/contratos/${payment.contractId}/configuracion',
            queryParameters: {'pago': payment.id},
          ).toString()),
          icon: const Icon(Icons.tune),
          label: const Text('Configurar contrato'),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'La configuración aplica a próximos pagos y puede actualizar este pago si toda su distribución sigue pendiente y disponible.',
              style: TextStyle(color: AppTheme.muted),
            ),
            const SizedBox(height: AppTheme.space3),
            for (final line in lines)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.circle,
                    size: 10, color: _conceptColor(line.conceptId)),
                title: Text(line.concept),
                subtitle: Text(line.receiverName),
                trailing: Text('${line.percentage}%'),
              ),
          ],
        ),
      );

  Widget _historyCard(BuildContext context, AsyncValue<List<String>> history,
          {VoidCallback? retry}) =>
      _panel(
        context,
        title: 'Historial de configuración',
        child: history.when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('No se pudo consultar el historial.'),
              TextButton(onPressed: retry, child: const Text('Reintentar')),
            ],
          ),
          data: (entries) => entries.isEmpty
              ? const Text('Aún no se registran cambios de configuración.')
              : Column(children: [
                  for (final entry in entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.history),
                      title: Text(entry),
                    ),
                ]),
        ),
      );

  String _paymentOrigin(CommissionPaymentModel payment) {
    final source = switch (payment.scheduledPaymentNumber) {
      final number? => 'del pago vinculado a la programación n.º $number',
      null when payment.paymentFolio.isNotEmpty =>
        'del pago con recibo ${payment.paymentFolio}',
      null => 'del pago asociado',
    };
    return 'Generada a partir $source del contrato ${payment.contractFolio.isEmpty ? 'sin folio registrado' : payment.contractFolio}.';
  }

  Widget _commissionRow(
    BuildContext context,
    CommissionSnapshotModel item, {
    required bool showActions,
    VoidCallback? onDisperse,
    DistributionLine? detail,
    Widget Function(DistributionLine)? actions,
  }) {
    final isCompany = item.conceptId == 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.circle,
                  size: 11, color: _conceptColor(item.conceptId)),
              const SizedBox(width: AppTheme.space2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.concept,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(item.receiverName,
                        style: const TextStyle(color: AppTheme.muted)),
                  ],
                ),
              ),
              Text('${item.percentage}%',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(width: AppTheme.space5),
              SizedBox(
                width: 100,
                child: Text(_money(item.amount),
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              if (showActions && onDisperse != null)
                TextButton(
                  onPressed: onDisperse,
                  child: const Text('Confirmar dispersión'),
                )
              else if (isCompany)
                const SizedBox(width: 48),
            ],
          ),
          const SizedBox(height: AppTheme.space2),
          LinearProgressIndicator(
            value: (item.percentage.toDouble() / 100).clamp(0, 1),
            backgroundColor: AppTheme.accentSoft,
            valueColor:
                AlwaysStoppedAnimation<Color>(_conceptColor(item.conceptId)),
          ),
          if (!isCompany)
            Padding(
              padding: const EdgeInsets.only(top: AppTheme.space1),
              child: Text(item.status,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 11)),
            ),
          if (detail != null && actions != null) actions(detail),
        ],
      ),
    );
  }

  CommissionSnapshotModel _companySnapshot(CommissionPaymentModel payment) {
    final assigned =
        payment.snapshot.fold(Decimal.zero, (sum, item) => sum + item.amount);
    return CommissionSnapshotModel(
      id: 'company',
      conceptId: 0,
      concept: 'Empresa',
      receiverName: 'Remanente · se calcula automáticamente',
      percentage: Decimal.fromInt(100) -
          payment.snapshot
              .fold(Decimal.zero, (sum, item) => sum + item.percentage),
      amount: payment.paymentAmount - assigned,
      status: 'Fija',
      history: const [],
    );
  }

  Future<void> _confirmDispersion(
    BuildContext context,
    WidgetRef ref,
    AuthSessionModel session,
    CommissionPaymentModel payment,
    CommissionSnapshotModel item,
  ) async {
    final comment = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AppDialog(
        title: 'Confirmar dispersión',
        description: 'Confirma administrativamente la dispersión seleccionada.',
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmar')),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${_money(item.amount)} · ${item.receiverName}'),
            const SizedBox(height: AppTheme.space3),
            TextField(
              controller: comment,
              maxLength: 500,
              maxLines: 3,
              decoration:
                  const InputDecoration(labelText: 'Comentario opcional'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !context.mounted) {
      comment.dispose();
      return;
    }
    try {
      ref
          .read(comisionesControllerProvider(session.role).notifier)
          .disperseDemo(
            paymentId: payment.id,
            commissionId: item.id,
            comment: comment.text,
            actor: session.name,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Dispersión actualizada.')));
      }
    } on StateError catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message.toString())));
      }
    } finally {
      comment.dispose();
    }
  }

  Widget _panel(
    BuildContext context, {
    required String title,
    required Widget child,
    Widget? trailing,
  }) =>
      Container(
        padding: const EdgeInsets.all(AppTheme.space5),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          border: Border.all(color: AppTheme.line),
          borderRadius: BorderRadius.circular(AppTheme.radius),
          boxShadow: AppTheme.elevation,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (trailing == null)
              Text(title,
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700))
            else
              LayoutBuilder(builder: (context, constraints) {
                final heading = Text(title,
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700));
                if (constraints.maxWidth < 480) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading,
                      const SizedBox(height: AppTheme.space2),
                      trailing
                    ],
                  );
                }
                return Row(children: [
                  Expanded(child: heading),
                  const SizedBox(width: AppTheme.space2),
                  trailing
                ]);
              }),
            const Divider(height: AppTheme.space6),
            child,
          ],
        ),
      );

  Widget _field(String label, String value) => SizedBox(
        width: 235,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: AppTheme.muted)),
            const SizedBox(height: AppTheme.space1),
            Text(value.trim().isEmpty ? 'No registrado' : value,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      );

  Widget _amountRow(String label, Decimal value) => Padding(
        padding: const EdgeInsets.only(bottom: AppTheme.space3),
        child: Row(
          children: [
            Expanded(
                child:
                    Text(label, style: const TextStyle(color: AppTheme.muted))),
            Text(_money(value),
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      );

  AppBadge _statusBadge(String status) => AppBadge(
        label: status,
        tone: status == 'Dispersada' || status == '100% conciliado'
            ? AppBadgeTone.success
            : AppBadgeTone.warning,
      );

  String _generalStatus(CommissionPaymentModel payment) {
    if (_isDispersed(payment)) return 'Dispersada';
    if (payment.snapshot.any((item) => item.status == 'Dispersada')) {
      return 'Distribución parcialmente dispersada';
    }
    return 'Pendiente de dispersión';
  }

  bool _isDispersed(CommissionPaymentModel payment) =>
      payment.snapshot.isNotEmpty &&
      payment.snapshot.every((item) => item.status == 'Dispersada');

  String _myStatus(CommissionPaymentModel payment) {
    final mine = payment.snapshot.where((item) => item.concept == 'Asesor');
    if (mine.isEmpty) return 'Sin comisión asignada';
    return mine.every((item) => item.status == 'Dispersada')
        ? 'Dispersada'
        : 'pendiente';
  }

  Color _conceptColor(int conceptId) => switch (conceptId) {
        1 => AppTheme.primary,
        2 => AppTheme.secondaryDark,
        3 => AppTheme.infoBase,
        4 => AppTheme.gold,
        0 => AppTheme.muted,
        _ => AppTheme.muted,
      };

  String _money(Decimal value) => MoneyFormatter.format(value);

  Future<void> _exportCommission(
    BuildContext context,
    CommissionPaymentModel payment,
  ) async {
    final rows = [
      for (final item in payment.snapshot)
        [
          item.concept,
          item.receiverName,
          '${item.percentage}%',
          _money(item.amount),
          item.status,
        ],
    ];
    try {
      await DocumentExportService.pdf(
        filename: 'comision-${payment.id}.pdf',
        title: 'H3GA Finanzas · Dispersión ${payment.contractFolio}',
        subtitle:
            '${payment.clientName} · Contrato ${payment.contractFolio} · ${_money(payment.paymentAmount)}',
        headers: const [
          'Destino',
          'Receptor',
          'Porcentaje',
          'Importe',
          'Estado'
        ],
        rows: rows,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Detalle exportado en PDF.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('No se pudo exportar: $error')));
      }
    }
  }
}
