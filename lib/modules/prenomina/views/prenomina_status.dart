import '../../../core/widgets/app_badge.dart';

AppBadgeTone prenominaTone(String status) => switch (status) {
      'Generada' ||
      'Preparada' ||
      'Incluida' ||
      'Dispersada' ||
      'Cerrado' =>
        AppBadgeTone.success,
      'En preparación' || 'Abierto' || 'Elegible' => AppBadgeTone.info,
      'Pendiente de generar' ||
      'Pendiente de dispersión' =>
        AppBadgeTone.warning,
      'Cancelado' || 'Cancelada' => AppBadgeTone.danger,
      _ => AppBadgeTone.neutral,
    };
