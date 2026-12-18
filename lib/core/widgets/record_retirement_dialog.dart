import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import 'app_dialog.dart';

Future<String?> confirmFileDeletion(BuildContext context,
    {required String title, required String fileName, String? consequence}) {
  var reason = '';
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AppDialog(
        title: title,
        icon: Icons.warning_amber_rounded,
        iconColor: AppTheme.danger,
        description: [
          fileName,
          'El archivo se eliminará permanentemente y no podrás recuperarlo desde H3GA Finanzas. Si necesitas conservar una copia, descárgalo antes de continuar.',
          if (consequence != null) consequence,
        ].join('\n\n'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
              onPressed:
                  reason.isEmpty ? null : () => Navigator.pop(context, reason),
              child: const Text('Eliminar definitivamente')),
        ],
        child: TextField(
          maxLength: 1000,
          maxLines: 3,
          onChanged: (value) => update(() => reason = value.trim()),
          decoration: const InputDecoration(labelText: 'Motivo *'),
        ),
      ),
    ),
  );
}
