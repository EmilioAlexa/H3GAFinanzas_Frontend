import '../../auth/models/user_role_model.dart';
import 'pago_model.dart';

bool awaitsPaymentAuthorization(String status) =>
    status == 'Pendiente de autorización' || status == 'por autorizar';

List<String> paymentReviewActions(PagoModel payment, UserRole role) {
  final initial = payment.estado == 'Pendiente de revisión financiera' ||
      payment.estado == 'Por revisar';
  if (role == UserRole.administradorFinanciero && initial) {
    return [
      'rechazar',
      if (payment.hasEvidenceForApproval) 'enviar_a_autorizacion'
    ];
  }
  if (role == UserRole.administrador &&
      (initial || awaitsPaymentAuthorization(payment.estado))) {
    return ['rechazar', if (payment.hasEvidenceForApproval) 'validar'];
  }
  return [];
}
