import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/network/api_error_model.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/utils/scheduled_payment_label.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../pagos/models/pago_model.dart';
import '../../../pagos/models/pago_programado_model.dart';
import '../../repositories/contratos_repository.dart';
import '../presentation/contract_detail_format.dart';

final contractSchedulesProvider = FutureProvider.autoDispose
    .family<List<PagoProgramadoModel>, String>((ref, id) =>
        ref.watch(contratosRepositoryProvider).scheduledForContract(id));
final contractPaymentsProvider = FutureProvider.autoDispose
    .family<List<PagoModel>, String>((ref, id) =>
        ref.watch(contratosRepositoryProvider).paymentsForContract(id));
final contractHistoryProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, id) =>
        ref.watch(contratosRepositoryProvider).contractHistory(id));

String _money(Decimal? value) =>
    value == null ? 'No registrado' : MoneyFormatter.format(value);
AppBadgeTone _tone(String state) => switch (state) {
      'Cubierto' || 'Validado' => AppBadgeTone.success,
      'Vencido' || 'Rechazado' => AppBadgeTone.danger,
      'Cancelado' => AppBadgeTone.neutral,
      'Pendiente' ||
      'Pendiente de revisión financiera' ||
      'Pendiente de autorización' =>
        AppBadgeTone.warning,
      _ => AppBadgeTone.info,
    };
Widget _retry(Object error, VoidCallback retry) =>
    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(ApiErrorModel.fromObject(error).message),
      TextButton(onPressed: retry, child: const Text('Reintentar')),
    ]);

/// Read-only obligations; backend is the only source of balances and operational states.
class ContractScheduleSection extends ConsumerWidget {
  const ContractScheduleSection(
      {required this.id, required this.code, this.paymentCount, super.key});
  final String id;
  final String? code;
  final int? paymentCount;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(contractSchedulesProvider(id));
    final rows = state.valueOrNull ?? <PagoProgramadoModel>[];
    final monthly = {'M10', 'M40'}.contains(code) &&
        rows.isNotEmpty &&
        rows.every((row) => {'mensualidad', 'mensualidades'}
            .contains(row.tipoCobroNombre?.toLowerCase().trim()));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: AppTheme.space3,
          runSpacing: AppTheme.space2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(monthly ? 'Calendario de mensualidades' : 'Cobros programados',
                style: Theme.of(context).textTheme.titleLarge),
            TextButton.icon(
                onPressed: () => context.push('/pagos-programados').then((_) {
                      if (context.mounted) {
                        ref.invalidate(contractSchedulesProvider(id));
                      }
                    }),
                icon: const Icon(Icons.event_note_outlined),
                label: const Text('Ver programaciones')),
          ]),
      const Divider(height: AppTheme.space6),
      state.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) =>
              _retry(e, () => ref.invalidate(contractSchedulesProvider(id))),
          data: (rows) {
            if (rows.isEmpty) return const Text('Sin cobros programados');
            return LayoutBuilder(builder: (context, constraints) {
              const gap = AppTheme.space3;
              final columns = !monthly || constraints.maxWidth < 600
                  ? 1
                  : constraints.maxWidth < 990
                      ? 2
                      : 3;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(spacing: gap, runSpacing: gap, children: [
                for (final row in rows)
                  SizedBox(
                    width: width,
                    child: _ScheduleEntry(
                        row: row, monthly: monthly, paymentCount: paymentCount),
                  ),
              ]);
            });
          }),
    ]);
  }
}

class _ScheduleEntry extends StatelessWidget {
  const _ScheduleEntry(
      {required this.row, required this.monthly, required this.paymentCount});
  final PagoProgramadoModel row;
  final bool monthly;
  final int? paymentCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final period = row.periodo;
    final type = row.tipoCobroNombre ?? 'Sin tipo registrado';
    final label = scheduledPaymentLabel(
      number: row.numeroPago,
      total: paymentCount,
      service: row.servicioNombre,
      collectionType: row.tipoCobroNombre,
    );
    final background = switch (row.estado) {
      'Cubierto' => AppTheme.successBackground,
      'Pendiente' => AppTheme.warningBackground,
      'Vencido' => AppTheme.dangerBackground,
      _ => AppTheme.surfaceSecondary,
    };

    Widget value(String label, String detail) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: theme.bodySmall?.copyWith(color: AppTheme.inkSecondary)),
            Text(detail,
                style: theme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          ],
        );

    return Container(
      padding: const EdgeInsets.all(AppTheme.space3),
      decoration: BoxDecoration(
        color: monthly ? background : AppTheme.surface,
        border: Border.all(color: AppTheme.line),
        borderRadius: BorderRadius.circular(AppTheme.radiusField),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppTheme.space2,
          runSpacing: AppTheme.space2,
          children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                monthly
                    ? period == null
                        ? 'Sin período registrado'
                        : _month(period)
                    : type,
                style: theme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (monthly || type != label) Text(label, style: theme.bodySmall),
            ]),
            AppBadge(label: row.estado, tone: _tone(row.estado)),
          ],
        ),
        const Divider(height: AppTheme.space5),
        LayoutBuilder(builder: (context, constraints) {
          const gap = AppTheme.space2;
          final columns = constraints.maxWidth >= 760
              ? 5
              : constraints.maxWidth >= 460
                  ? 3
                  : constraints.maxWidth >= 235
                      ? 2
                      : 1;
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(spacing: gap, runSpacing: AppTheme.space2, children: [
            for (final field in [
              value('Importe esperado', _money(row.montoEsperado)),
              value('Abonos validados', _money(row.montoAbonadoValidado)),
              value(
                  'Saldo pendiente',
                  row.saldoPendienteConfirmado == null
                      ? 'Sin confirmar'
                      : _money(row.saldoPendienteConfirmado)),
              value('Fecha esperada', contractDate(row.fechaEsperada)),
              value('Vencimiento', contractDate(row.fechaVencimiento)),
              if (!monthly && period != null)
                value('Período', contractDate(period)),
            ])
              SizedBox(width: width, child: field),
          ]);
        }),
      ]),
    );
  }

  String _month(DateTime date) {
    const months = [
      'Enero',
      'Febrero',
      'Marzo',
      'Abril',
      'Mayo',
      'Junio',
      'Julio',
      'Agosto',
      'Septiembre',
      'Octubre',
      'Noviembre',
      'Diciembre',
    ];
    return '${months[date.month - 1]} ${date.year}';
  }
}

class ContractPaymentsRow extends ConsumerWidget {
  const ContractPaymentsRow({required this.id, super.key});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(contractPaymentsProvider(id));
    return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.credit_card_outlined,
            color: AppTheme.secondaryDark),
        title: const Text('Pagos realizados'),
        subtitle: const Text('Abonos registrados y su estado de validación'),
        trailing: state.isLoading
            ? const SizedBox.square(
                dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : state.hasError
                ? const Icon(Icons.error_outline)
                : Text('${state.valueOrNull?.length ?? 0}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
        onTap: () => showDialog<void>(
            context: context, builder: (_) => ContractPaymentsDialog(id: id)));
  }
}

class ContractPaymentsDialog extends ConsumerWidget {
  const ContractPaymentsDialog({required this.id, super.key});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AppDialog(
      title: 'Pagos registrados del contrato',
      maxWidth: 760,
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'))
      ],
      child: ref.watch(contractPaymentsProvider(id)).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) =>
              _retry(e, () => ref.invalidate(contractPaymentsProvider(id))),
          data: (rows) =>
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (rows.isEmpty) const Text('Sin pagos registrados'),
                for (final row in rows)
                  Padding(
                      padding: const EdgeInsets.only(bottom: AppTheme.space4),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(MoneyFormatter.format(row.monto),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            AppBadge(
                                label: row.estado.isEmpty
                                    ? 'Sin estado registrado'
                                    : row.estado,
                                tone: _tone(row.estado)),
                            Text(
                                'Fecha de pago: ${contractDate(row.fechaPago, instant: true)}'),
                            Text(row.pagoProgramadoId == null
                                ? 'Sin programación vinculada'
                                : 'Programación ${row.numeroPago ?? row.pagoProgramadoId}'),
                            if (row.formaPago.isNotEmpty)
                              Text('Método: ${row.formaPago}'),
                            if (row.folioRecibo?.isNotEmpty == true)
                              Text('Recibo: ${row.folioRecibo}'),
                            TextButton(
                                onPressed: () {
                                  Navigator.pop(context);
                                  context.push('/pagos/${row.id}');
                                },
                                child: const Text('Ver pago')),
                          ])),
              ])));
}

class ContractHistoryDialog extends ConsumerWidget {
  const ContractHistoryDialog({required this.id, super.key});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AppDialog(
      title: 'Historial de cambios',
      maxWidth: 760,
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'))
      ],
      child: ref.watch(contractHistoryProvider(id)).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) =>
              _retry(e, () => ref.invalidate(contractHistoryProvider(id))),
          data: (rows) =>
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (rows.isEmpty)
                  const Text('Sin cambios contractuales registrados'),
                for (final row in rows)
                  Padding(
                      padding: const EdgeInsets.only(bottom: AppTheme.space4),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(row['tipo'] as String,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            Text(contractDate(
                                DateTime.tryParse(row['fecha'].toString()),
                                instant: true)),
                            Text('Responsable: ${row['responsable']}'),
                            if (row['estado_anterior'] != null)
                              Text(
                                  '${row['estado_anterior']} → ${row['estado_nuevo']}'),
                            for (final change
                                in row['cambios'] as List? ?? []) ...[
                              Text((change as Map)['campo'].toString()),
                              if (change.containsKey('anterior'))
                                Text(
                                    '${_value(change['anterior'])} → ${_value(change['nuevo'])}'),
                            ],
                            if (row['motivo'] != null)
                              Text('Motivo: ${row['motivo']}'),
                          ])),
              ])));
}

String _value(dynamic value) => value == null
    ? 'No registrado'
    : value == true
        ? 'Sí'
        : value == false
            ? 'No'
            : value.toString();
