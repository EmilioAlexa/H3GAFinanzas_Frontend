import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/config/env.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/network/api_error_model.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../auth/auth.dart';
import '../../controllers/pagos_controller.dart';
import '../../models/pago_programado_model.dart';

AppBadgeTone scheduledPaymentTone(String? state) => switch (state) {
      'Pendiente' => AppBadgeTone.warning,
      'Cubierto' => AppBadgeTone.success,
      'Vencido' => AppBadgeTone.danger,
      _ => AppBadgeTone.neutral,
    };

Future<void> showScheduledPayment(BuildContext context, WidgetRef ref,
    PagoProgramadoModel payment, UserRole role) async {
  final eligibleState =
      const {'Pendiente', 'Vencido'}.contains(payment.estadoOperativo);
  final administrative = !AppEnv.demoMode && role != UserRole.asesor;
  final canCancel =
      administrative && eligibleState && payment.pagosRegistrados == 0;
  var reason = '';
  final form = GlobalKey<FormState>();
  var saving = false;
  await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, setDialogState) => AppDialog(
              title: 'Cobro ${payment.numeroPago}',
              description:
                  '${payment.contratoFolio} · ${payment.clienteNombre}',
              actions: [
                TextButton(
                    onPressed:
                        saving ? null : () => Navigator.pop(dialogContext),
                    child: const Text('Cerrar')),
                if (canCancel)
                  FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.danger),
                      onPressed: saving
                          ? null
                          : () async {
                              if (!form.currentState!.validate()) return;
                              setDialogState(() => saving = true);
                              final controller = ref
                                  .read(pagosControllerProvider(role).notifier);
                              try {
                                await ref
                                    .read(pagosRepositoryProvider)
                                    .cancelSchedule(payment.id, reason);
                                await controller.load();
                                if (dialogContext.mounted) {
                                  Navigator.pop(dialogContext);
                                }
                              } catch (error) {
                                if (dialogContext.mounted) {
                                  setDialogState(() => saving = false);
                                  ScaffoldMessenger.of(dialogContext)
                                      .showSnackBar(SnackBar(
                                          content: Text(
                                              ApiErrorModel.fromObject(error)
                                                  .message)));
                                }
                              }
                            },
                      child: const Text('Cancelar obligación')),
              ],
              child: Form(
                  key: form,
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                            alignment: Alignment.centerLeft,
                            child: AppBadge(
                                label: payment.estadoOperativo ??
                                    (AppEnv.demoMode
                                        ? payment.estado
                                        : 'Sin estado operativo'),
                                tone: scheduledPaymentTone(AppEnv.demoMode
                                    ? payment.estado
                                    : payment.estadoOperativo))),
                        if (payment.motivoCancelacion != null)
                          Text(
                              'Cancelación: ${payment.motivoCancelacion}\nActor: ${payment.canceladoPor}\nFecha: ${payment.canceladoEn}'),
                        Text(
                            'Vencimiento: ${payment.fechaVencimiento == null ? 'Sin fecha histórica' : MoneyFormatter.formatDate(payment.fechaVencimiento!)}'),
                        Text(
                            'Monto esperado: ${payment.montoEsperado == null ? 'Sin importe definido' : MoneyFormatter.format(payment.montoEsperado!)}'),
                        Text(
                            'Abonado validado: ${payment.montoAbonadoValidado == null ? 'No disponible' : MoneyFormatter.format(payment.montoAbonadoValidado!)}'),
                        Text(
                            'Saldo confirmado: ${payment.saldoPendienteConfirmado == null ? 'No disponible' : MoneyFormatter.format(payment.saldoPendienteConfirmado!)}'),
                        if (payment.motivoSaldoNoDisponible != null)
                          Text('Motivo: ${payment.motivoSaldoNoDisponible}'),
                        Text('Pagos vinculados: ${payment.pagosRegistrados}'),
                        if (payment.tipoCobroNombre != null)
                          Text('Tipo de cobro: ${payment.tipoCobroNombre}'),
                        if (payment.motivoPenalizacion != null)
                          Text('Motivo: ${payment.motivoPenalizacion}'),
                        if (payment.clasificacionTopeApd != null)
                          Text(
                              'Clasificación APD: ${payment.clasificacionTopeApd}'),
                        if (payment.montoRecibidoBeneficiarioApd != null)
                          Text(
                              'Recibido por beneficiario: ${MoneyFormatter.format(payment.montoRecibidoBeneficiarioApd!)}'),
                        if (administrative &&
                            eligibleState &&
                            payment.pagosRegistrados > 0)
                          const Padding(
                              padding: EdgeInsets.only(top: 12),
                              child: Text(
                                  'La obligación tiene pagos vinculados y no se puede cancelar.')),
                        if (canCancel) ...[
                          const SizedBox(height: AppTheme.space4),
                          TextFormField(
                              onChanged: (value) => reason = value,
                              maxLength: 1000,
                              decoration: const InputDecoration(
                                  labelText: 'Motivo de cancelación *'),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                      ? 'Indica el motivo.'
                                      : null),
                          const SizedBox(height: AppTheme.space2),
                        ],
                      ])),
            ),
          ));
}
