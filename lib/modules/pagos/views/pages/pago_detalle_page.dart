import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/network/api_error_model.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/responsive/window_size_class.dart';
import '../../../../core/utils/financial_date_format.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_page_header.dart';
import '../../../../core/widgets/app_state_panel.dart';
import '../../../../core/widgets/record_retirement_dialog.dart';
import '../../../auth/auth.dart';
import '../../controllers/pagos_controller.dart';
import '../../models/evidencia_pago_model.dart';
import '../../models/pago_model.dart';
import '../../models/pago_review_policy.dart';
import '../../models/payment_api_error.dart';
import '../widgets/payment_evidence_widgets.dart';

class PagoDetallePage extends ConsumerStatefulWidget {
  const PagoDetallePage({required this.paymentId, super.key});

  final String paymentId;

  @override
  ConsumerState<PagoDetallePage> createState() => _PagoDetallePageState();
}

class _PagoDetallePageState extends ConsumerState<PagoDetallePage> {
  bool _deletingEvidence = false;

  String get paymentId => widget.paymentId;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authControllerProvider).valueOrNull;
    if (session == null) {
      return const AppStatePanel(
        icon: Icons.lock_outline,
        title: 'Inicia sesión para continuar',
        message: 'El detalle requiere una sesión activa.',
      );
    }
    final state = ref.watch(pagoDetailProvider(paymentId));
    final payment = state.valueOrNull;
    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.hasError) {
      return AppStatePanel(
          icon: Icons.cloud_off_outlined,
          title: 'No se pudo consultar el pago',
          message: ApiErrorModel.fromObject(state.error!).message,
          action: TextButton(
              onPressed: () => ref.invalidate(pagoDetailProvider(paymentId)),
              child: const Text('Reintentar')));
    }
    if (payment == null) {
      return const AppStatePanel(
        icon: Icons.search_off,
        title: 'Pago no encontrado',
        message: 'El registro puede no estar disponible para este perfil.',
      );
    }
    return _content(context, ref, session, payment);
  }

  Widget _content(BuildContext context, WidgetRef ref, AuthSessionModel session,
      PagoModel payment) {
    final compact = Responsive.of(context) == WindowSizeClass.compacto;
    final evidenceAnchor = GlobalKey();
    final canOpenReview =
        paymentReviewActions(payment, session.role).isNotEmpty;

    final information = _section(context, 'Información del pago', [
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth < 520 ? 1 : 2;
          final gap = AppTheme.space4;
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: AppTheme.space4,
            children: [
              for (final entry in <String, String>{
                'Cliente': payment.clienteNombre,
                'Contrato': payment.contratoFolio,
                'Servicio': payment.servicioNombre,
                'Número de pago':
                    payment.numeroPago == null ? '—' : payment.scheduleLabel,
                'Importe del pago': MoneyFormatter.format(payment.monto),
                'Fecha de pago': payment.fechaPago == null
                    ? 'Sin fecha histórica'
                    : MoneyFormatter.formatDate(payment.fechaPago!),
                'Método': payment.formaPago,
                'Referencia': payment.referencia.isEmpty
                    ? 'Sin referencia'
                    : payment.referencia,
                'Asesor': payment.asesorNombre,
              }.entries)
                SizedBox(
                  width: width,
                  child: _field(entry.key, entry.value),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: AppTheme.space4),
      _observations(payment.observaciones),
    ]);

    final evidence = _section(
      context,
      'Comprobante',
      [
        if (_deletingEvidence) const LinearProgressIndicator(),
        if (!AppEnv.demoMode &&
            payment.estado != 'Validado' &&
            payment.estado != 'Cancelado' &&
            payment.estado != 'Pendiente de autorización' &&
            !payment.coordinatedCorrection)
          PaymentEvidenceUploadButton(paymentId: payment.id),
        if (payment.evidencias.isEmpty) const Text('Sin evidencias adjuntas.'),
        for (final file in payment.evidencias)
          Material(
            type: MaterialType.transparency,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.description_outlined,
                  color: AppTheme.secondaryDark),
              title:
                  Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text([
                file.mimeType,
                _size(file.sizeBytes),
                if (!file.vigente)
                  switch (file.deletion) {
                    'eliminada' => 'Eliminada definitivamente',
                    'pendiente' => 'Borrado pendiente',
                    _ => file.retiredReason == null
                        ? 'Sustituida (histórica)'
                        : 'Retirada · ${file.retiredReason}',
                  },
              ].join(' · ')),
              trailing: file.canRetire || file.canRetryDeletion
                  ? IconButton(
                      tooltip: file.canRetryDeletion
                          ? 'Reintentar borrado'
                          : 'Eliminar evidencia',
                      onPressed: _deletingEvidence
                          ? null
                          : () => _deleteEvidence(context, file),
                      icon: const Icon(Icons.remove_circle_outline),
                    )
                  : null,
              onTap: file.deletion == null
                  ? () => showPaymentEvidence(context, file)
                  : null,
            ),
          ),
      ],
      key: evidenceAnchor,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.space6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppBackButton(
            label: 'Pagos',
            onPressed: () => context.go('/pagos'),
          ),
          AppPageHeader(
            eyebrow: 'Pago ${payment.folio}',
            title: payment.numeroPago == null
                ? payment.folio
                : payment.scheduleLabel,
            description:
                'Registrado el ${payment.fechaRegistro == null ? 'Sin fecha de registro' : MoneyFormatter.formatDate(payment.fechaRegistro!)}',
            actions: [
              if (session.role != UserRole.asesor &&
                  payment.evidencias.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => Scrollable.ensureVisible(
                    evidenceAnchor.currentContext!,
                    duration: const Duration(milliseconds: 250),
                    alignment: .15,
                  ),
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('Comprobante'),
                ),
              if (canOpenReview)
                FilledButton.icon(
                  onPressed: () => context.go('/validacion/${payment.id}'),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Revisar evidencia'),
                ),
              if (session.role == UserRole.asesor &&
                  payment.estado == 'Rechazado' &&
                  (AppEnv.demoMode || payment.registradoPor == session.id))
                FilledButton.icon(
                  onPressed: () => context.go('/pagos/${payment.id}/editar'),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Editar y reenviar'),
                ),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(AppTheme.space4),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              border: Border.all(color: AppTheme.line),
              borderRadius: BorderRadius.circular(AppTheme.radius),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppTheme.space4,
              runSpacing: AppTheme.space2,
              children: [
                AppBadge(
                  label: _displayState(payment.estado),
                  tone: _stateTone(payment.estado),
                ),
                Text(
                  MoneyFormatter.format(payment.monto),
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: AppTheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTheme.space4),
          if (compact) ...[
            information,
            const SizedBox(height: AppTheme.space4),
            evidence,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: information),
                const SizedBox(width: AppTheme.space4),
                Expanded(child: evidence),
              ],
            ),
          const SizedBox(height: AppTheme.space4),
          _stateHistory(context, payment),
        ],
      ),
    );
  }

  Future<void> _deleteEvidence(
      BuildContext context, EvidenciaPagoModel file) async {
    if (_deletingEvidence) return;
    final reason = file.canRetryDeletion
        ? file.retiredReason
        : await confirmFileDeletion(context,
            title: '¿Eliminar evidencia?', fileName: file.name);
    if (!context.mounted || reason == null || _deletingEvidence) return;
    setState(() => _deletingEvidence = true);
    try {
      await ref
          .read(pagosRepositoryProvider)
          .deleteEvidence(paymentId, file.id, reason);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Evidencia eliminada definitivamente.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(paymentApiMessage(error))));
      }
    } finally {
      if (mounted) {
        ref.invalidate(pagoDetailProvider(paymentId));
        setState(() => _deletingEvidence = false);
      }
    }
  }

  Widget _stateHistory(BuildContext context, PagoModel payment) {
    const states = [
      'Pendiente de revisión financiera',
      'por autorizar',
      'Validado',
    ];
    final activeIndex = _stateIndex(payment.estado);
    final rejected = payment.estado == 'Rechazado';
    return _section(context, 'Historial de estados', [
      if (rejected)
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.cancel_outlined, color: AppTheme.danger),
          title: Text('Rechazado'),
          subtitle: Text('Estado final'),
        )
      else
        for (var index = 0; index < states.length; index++)
          _progressRow(
            states[index],
            index,
            activeIndex,
            isLast: index == states.length - 1,
            history: payment.historial,
          ),
      const Divider(height: AppTheme.space5),
      for (final correction in payment.correcciones)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.edit_note, color: AppTheme.secondaryDark),
          title: Text(_correctionSummary(correction),
              style: const TextStyle(fontSize: 12)),
        ),
      if (payment.historial.isEmpty)
        const Text('Sin movimientos de historial.'),
      for (final entry in payment.historial)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.history, color: AppTheme.secondaryDark),
          title: Text(entry, style: const TextStyle(fontSize: 12)),
        ),
    ]);
  }

  String _correctionSummary(Map<String, dynamic> correction) {
    final actor = correction['actor_nombre'] as String?;
    final before = Decimal.tryParse('${correction['monto_anterior']}');
    final after = Decimal.tryParse('${correction['monto_nuevo']}');
    final oldMethod = correction['forma_pago_anterior'] as String?;
    final newMethod = correction['forma_pago_nueva'] as String?;
    return [
      [
        FinancialDateFormat.instant(correction['fecha_correccion']),
        'Corrección',
        actor == null || actor.trim().isEmpty ? 'Usuario histórico' : actor,
        if (correction['motivo'] case final String reason) reason,
      ].join(' · '),
      if (before != null && after != null && before != after)
        'Importe: ${MoneyFormatter.format(before)} → ${MoneyFormatter.format(after)}',
      if (correction['forma_pago_id_anterior'] !=
          correction['forma_pago_id_nueva'])
        'Método de pago: ${oldMethod ?? 'No registrado'} → ${newMethod ?? 'No registrado'}',
    ].join('\n');
  }

  Widget _progressRow(String label, int index, int activeIndex,
      {required bool isLast, required List<String> history}) {
    final completed =
        index != activeIndex && history.any((entry) => entry.contains(label));
    final current = index == activeIndex;
    final color =
        completed || current ? AppTheme.secondaryDark : AppTheme.lineStrong;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 30,
          child: Column(
            children: [
              Icon(
                completed
                    ? Icons.check_circle
                    : current
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                color: color,
                size: 20,
              ),
              if (!isLast)
                Container(
                  width: 2,
                  height: 28,
                  color: completed ? AppTheme.secondaryDark : AppTheme.line,
                ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 2, bottom: AppTheme.space3),
            child: Text(
              label,
              style: TextStyle(
                color: current || completed ? AppTheme.ink : AppTheme.muted,
                fontWeight: current ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
        if (current) const AppBadge(label: 'Actual', tone: AppBadgeTone.info),
        if (!current && !completed)
          const AppBadge(label: 'Por validar', tone: AppBadgeTone.neutral),
      ],
    );
  }

  Widget _observations(String value) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppTheme.space3),
        decoration: BoxDecoration(
          color: AppTheme.surfaceSecondary,
          borderRadius: BorderRadius.circular(AppTheme.radiusField),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Observaciones',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppTheme.space1),
            Text(
              value.isEmpty ? 'Sin observaciones registradas.' : value,
              style: const TextStyle(color: AppTheme.inkSecondary),
            ),
          ],
        ),
      );

  Widget _field(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(color: AppTheme.muted, fontSize: 11)),
          const SizedBox(height: AppTheme.space1),
          Text(value,
              style:
                  const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ],
      );

  Widget _section(
    BuildContext context,
    String title,
    List<Widget> children, {
    Key? key,
  }) =>
      Container(
        key: key,
        padding: const EdgeInsets.all(AppTheme.space4),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          border: Border.all(color: AppTheme.line),
          boxShadow: AppTheme.elevation,
          borderRadius: BorderRadius.circular(AppTheme.radius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const Divider(height: AppTheme.space5),
            ...children,
          ],
        ),
      );

  int _stateIndex(String status) => switch (status) {
        'Por revisar' || 'Pendiente de revisión financiera' => 0,
        'por autorizar' => 1,
        'Validado' => 2,
        _ => -1,
      };

  String _displayState(String status) =>
      status == 'Por revisar' ? 'Pendiente de revisión financiera' : status;

  AppBadgeTone _stateTone(String status) => switch (status) {
        'Validado' => AppBadgeTone.success,
        'Rechazado' => AppBadgeTone.danger,
        _ => AppBadgeTone.warning,
      };

  String _size(int? bytes) => bytes == null
      ? 'Tamaño no disponible'
      : bytes < 1024 * 1024
          ? '${(bytes / 1024).ceil()} KB'
          : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
