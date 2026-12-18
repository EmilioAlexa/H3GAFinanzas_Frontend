import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/platform/selected_file.dart';
import 'package:h3ga_finanzas/modules/contratos/repositories/contratos_repository.dart';
import 'package:h3ga_finanzas/modules/contratos/views/widgets/contract_documents_panel.dart';

void main() {
  testWidgets('adjunta directamente sin clasificación ni campo auxiliar',
      (tester) async {
    final dio = Dio();
    addTearDown(dio.close);
    FormData? uploaded;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.method == 'POST') {
        expect(request.path, '/finanzas/contratos/contract/documentos');
        final form = request.data as FormData;
        uploaded = form;
        final requestId = form.fields.single.value;
        handler.resolve(Response(requestOptions: request, data: {
          'id': 'nuevo',
          'contrato_id': 'contract',
          'solicitud_id': requestId,
        }));
        return;
      }
      handler.resolve(Response(requestOptions: request, data: <Object>[]));
    }));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        contratosRepositoryProvider.overrideWithValue(
          ContratosRepository(demoMode: false, dio: dio),
        ),
        contractDocumentPickerProvider.overrideWithValue(() async =>
            SelectedFile(
                name: 'nuevo.pdf',
                bytes: Uint8List.fromList('%PDF-1.7 fixture %%EOF'.codeUnits))),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: ContractDocumentsPanel(contractId: 'contract', ready: true),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adjuntar documento'));
    await tester.pumpAndSettle();
    expect(uploaded?.fields.map((field) => field.key), ['solicitud_id']);
    expect(uploaded?.files.single.value.filename, 'nuevo.pdf');
    expect(find.text('Clasificar documento'), findsNothing);
    expect(tester.takeException(), isNull);
  }, tags: 'api-mode');

  for (final width in [390.0, 768.0, 1024.0, 1366.0, 1920.0]) {
    testWidgets('elimina únicamente el documento autorizado a $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dio = Dio();
      addTearDown(dio.close);
      final reasons = <String>[];
      var deleted = false;
      dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        if (request.method == 'PATCH') {
          expect(request.path,
              '/finanzas/contratos/contract/documentos/documento-editable/eliminar');
          reasons.add((request.data as Map)['motivo'] as String);
          if (width == 768 && reasons.length == 1) {
            handler.reject(DioException.badResponse(
                statusCode: 503,
                requestOptions: request,
                response: Response(requestOptions: request, statusCode: 503)));
            return;
          }
          deleted = true;
          handler.resolve(Response<void>(requestOptions: request));
          return;
        }
        handler.resolve(Response<List<dynamic>>(requestOptions: request, data: [
          for (final id in ['documento-otro-autor', 'documento-editable'])
            {
              'id': id,
              'nombre_original': '$id.pdf',
              'mime_type': 'application/pdf',
              'tamano_bytes': 10,
              'creado_en': '2026-12-14T12:00:00Z',
              'puede_eliminar': id == 'documento-editable' && reasons.isEmpty,
              'puede_reintentar_eliminacion':
                  id == 'documento-editable' && reasons.isNotEmpty && !deleted,
              'vigente': id == 'documento-otro-autor' || reasons.isEmpty,
              if (id == 'documento-otro-autor')
                'motivo_proteccion': 'El documento pertenece a otro autor.',
              if (id == 'documento-editable' && reasons.isNotEmpty)
                'eliminacion': deleted ? 'eliminada' : 'pendiente',
              if (id == 'documento-editable' && reasons.isNotEmpty)
                'retiro': {
                  'motivo': reasons.first,
                  'actor_nombre': 'Usuario de prueba',
                  'fecha': '2026-12-15T03:52:00Z',
                },
            },
        ]));
      }));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          contratosRepositoryProvider.overrideWithValue(
              ContratosRepository(demoMode: false, dio: dio)),
        ],
        child: const MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: ContractDocumentsPanel(
            contractId: 'contract',
            ready: true,
          ))),
        ),
      ));
      await tester.pumpAndSettle();
      final retire = find.widgetWithText(TextButton, 'Eliminar documento');
      expect(retire, findsOneWidget);
      await tester.tap(retire);
      await tester.pumpAndSettle();
      expect(find.textContaining('documento-editable.pdf'), findsWidgets);
      final confirm =
          find.widgetWithText(FilledButton, 'Eliminar definitivamente');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'Copia equivocada');
      await tester.pump();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(reasons, ['Copia equivocada']);
      if (width == 768) {
        expect(find.textContaining('Borrado pendiente'), findsOneWidget);
        expect(find.text('Descargar'), findsOneWidget);
        await tester.tap(find.text('Reintentar borrado'));
        await tester.pumpAndSettle();
        expect(reasons, ['Copia equivocada', 'Copia equivocada']);
      }
      expect(retire, findsNothing);
      expect(find.textContaining('14/12/2026 · 22:52 h · Usuario de prueba'),
          findsOneWidget);
      expect(find.text('Descargar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, tags: 'api-mode');
  }
}
