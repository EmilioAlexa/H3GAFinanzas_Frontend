import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/widgets/app_searchable_select.dart';

void main() {
  final field = find.byType(AppSearchableSelect);
  final search = find.widgetWithText(TextField, 'Buscar');
  const options = [
    (id: 'first', label: 'Juanita Pérez'),
    (id: 'second', label: 'José  Juan Hernández'),
    (id: 'third', label: 'M40R202600001 · Fernando Medina'),
    (id: 'fourth', label: 'M40R202600002 · Fernando Medina'),
  ];

  testWidgets('search keeps labels, selects an ID and clears independently',
      (tester) async {
    String? id;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 275,
          child: StatefulBuilder(
              builder: (_, setState) => AppSearchableSelect(
                    decoration: const InputDecoration(labelText: 'Cliente'),
                    options: options,
                    value: id,
                    onChanged: (value) => setState(() => id = value),
                  )),
        ),
      ),
    )));
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.text(options.first.label), findsOneWidget);
    expect(find.text(options.last.label), findsOneWidget);

    await tester.enterText(search, '  JOSE   juan ');
    await tester.pumpAndSettle();
    expect(find.text(options.first.label), findsNothing);
    expect(find.text(options[1].label), findsOneWidget);
    await tester.tap(find.text(options[1].label));
    await tester.pumpAndSettle();
    expect(id, 'second');
    expect(find.text(options[1].label), findsOneWidget);
    expect(search, findsNothing);

    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.enterText(search, 'inexistente');
    await tester.pumpAndSettle();
    expect(find.text('No se encontraron resultados'), findsOneWidget);
    expect(id, 'second');
    await tester.tap(find.byTooltip('Limpiar búsqueda'));
    await tester.pumpAndSettle();
    expect(find.text(options.last.label), findsOneWidget);
    await tester.tap(find.text('Limpiar selección'));
    await tester.pumpAndSettle();
    expect(id, isNull);
    expect(search, findsNothing);
  });

  testWidgets('arrows mark a result, Enter selects, Escape and outside close',
      (tester) async {
    String? id;
    final key = GlobalKey<FormState>();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 275,
          child: Form(
              key: key,
              child: StatefulBuilder(
                builder: (_, setState) => AppSearchableSelect(
                  decoration: const InputDecoration(labelText: 'Contrato'),
                  options: options,
                  value: id,
                  validator: (value) =>
                      value == null ? 'Selecciona un contrato' : null,
                  onChanged: (value) => setState(() => id = value),
                ),
              )),
        ),
      ),
    )));
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.enterText(search, 'medina');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(id, isNull);
    expect(key.currentState!.validate(), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(id, 'fourth');
    expect(search, findsNothing);
    expect(key.currentState!.validate(), isTrue);
    await tester.pumpAndSettle();

    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.enterText(search, 'JUAN');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    expect(id, 'fourth');
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(700, 450));
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    expect(id, 'fourth');
  });

  testWidgets('shows loading, error and retry without choosing stale options',
      (tester) async {
    var loading = true;
    String? error;
    String? selected;
    late StateSetter update;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
            width: 270,
            child: StatefulBuilder(
              builder: (_, setState) {
                update = setState;
                return AppSearchableSelect(
                  decoration: const InputDecoration(labelText: 'Cliente'),
                  options: options,
                  value: selected,
                  loading: loading,
                  errorMessage: error,
                  onChanged: (id) => setState(() => selected = id),
                  onRetry: () => setState(() => error = null),
                );
              },
            )),
      ),
    )));
    await tester.tap(field);
    await tester.pump();
    expect(find.text('Cargando opciones…'), findsOneWidget);
    expect(find.text(options.first.label), findsNothing);
    update(() {
      loading = false;
      error = 'No se pudo cargar';
    });
    await tester.pumpAndSettle();
    expect(find.text('No se pudo cargar'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text(options.first.label), findsOneWidget);
    expect(selected, isNull);
  });

  testWidgets('keeps search reachable with a software keyboard and long list',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 520);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    String? selected;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 220,
            child: StatefulBuilder(
              builder: (_, setState) => AppSearchableSelect(
                decoration: const InputDecoration(labelText: 'Contrato'),
                options: [
                  for (var index = 1; index <= 135; index++)
                    (
                      id: 'contract-$index',
                      label: 'FOLIO-$index · Cliente $index'
                    ),
                ],
                value: selected,
                onChanged: (id) => setState(() => selected = id),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(field);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(search.hitTestable(), findsOneWidget);
    await tester.enterText(search, 'folio-135');
    await tester.pumpAndSettle();
    await tester.tap(find.text('FOLIO-135 · Cliente 135'));
    await tester.pumpAndSettle();
    expect(selected, 'contract-135');
    expect(tester.takeException(), isNull);
  });
}
