import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

class AppFilterButton extends StatelessWidget {
  const AppFilterButton(
      {required this.expanded,
      required this.onPressed,
      this.height,
      super.key});

  final bool expanded;
  final VoidCallback onPressed;

  /// Uses the theme's control density unless an explicit height is supplied.
  final double? height;

  @override
  Widget build(BuildContext context) {
    final controlHeight =
        height ?? 48 + Theme.of(context).visualDensity.baseSizeAdjustment.dy;
    return Semantics(
      button: true,
      label: expanded ? 'Ocultar filtros' : 'Mostrar filtros',
      child: SizedBox(
        width: 96,
        height: controlHeight,
        child: OutlinedButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.filter_list_rounded, size: 19),
          label: const Text('Filtros'),
          style: OutlinedButton.styleFrom(
            fixedSize: Size(96, controlHeight),
            minimumSize: Size(96, controlHeight),
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.space2),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ),
    );
  }
}
