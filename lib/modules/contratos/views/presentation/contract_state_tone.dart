import '../../../../core/widgets/app_badge.dart';

AppBadgeTone contractStateTone(String state) => switch (state) {
      'Activo' => AppBadgeTone.success,
      'Finalizado' => AppBadgeTone.info,
      'Cancelado' || 'Pausado' => AppBadgeTone.danger,
      'En proceso' || 'Pago pendiente' => AppBadgeTone.warning,
      _ => AppBadgeTone.neutral,
    };
