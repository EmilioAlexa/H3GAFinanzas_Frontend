import '../utils/financial_date_format.dart';

enum FinanceNotificationType {
  financialReview(
      'revision_financiera', 'Pago pendiente de revisión financiera'),
  finalAuthorization(
      'autorizacion_final', 'Pago pendiente de autorización final'),
  rejectedPayment('pago_rechazado', 'Pago rechazado'),
  overdueSchedule('programacion_vencida', 'Pago programado vencido');

  const FinanceNotificationType(this.code, this.title);
  final String code;
  final String title;
}

class FinanceNotification {
  const FinanceNotification({
    required this.key,
    required this.type,
    required this.recordId,
    required this.client,
    required this.folio,
    required this.date,
  });

  factory FinanceNotification.fromJson(Map<String, dynamic> json) =>
      FinanceNotification(
        key: json['clave'] as String,
        type: FinanceNotificationType.values
            .firstWhere((type) => type.code == json['tipo']),
        recordId: json['registro_id'] as String,
        client: json['cliente'] as String,
        folio: json['folio'] as String,
        date: json['fecha'] as String?,
      );

  final String key;
  final FinanceNotificationType type;
  final String recordId;
  final String client;
  final String folio;
  final String? date;

  String get route => switch (type) {
        FinanceNotificationType.overdueSchedule => Uri(
            path: '/pagos-programados',
            queryParameters: {'aviso': recordId},
          ).toString(),
        FinanceNotificationType.rejectedPayment => '/pagos/$recordId',
        _ => '/validacion/$recordId',
      };

  String get detail {
    final value = date;
    final formatted = value == null
        ? null
        : type == FinanceNotificationType.overdueSchedule
            ? FinancialDateFormat.civil(DateTime.parse(value))
            : FinancialDateFormat.instant(value);
    return [client, folio, if (formatted != null) formatted]
        .where((part) => part.isNotEmpty)
        .join(' · ');
  }
}
