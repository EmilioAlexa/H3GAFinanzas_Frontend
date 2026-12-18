import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:excel_plus/excel_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:h3ga_finanzas/core/export/report_export_service.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_data_model.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_row_model.dart';
import 'package:h3ga_finanzas/modules/reportes/models/report_type_model.dart';

void main() {
  for (final type in ReportType.values) {
    for (final count in [0, 88]) {
      test(
          '${type.key} generates readable XLSX and PDF with $count filtered rows',
          () async {
        const period = '01/04/2026 - 30/04/2026 · Mensual · M10';
        final rows = List.generate(
            count,
            (i) => ReportRowModel(
                title: 'Movimiento $i',
                period: '2026-04-01',
                service: 'M10',
                amount: Decimal.parse('12.34')));
        final report = ReportDataModel(
            type: type,
            total: Decimal.parse('12.34') * Decimal.fromInt(count),
            rows: rows);
        final book = Excel.decodeBytes(ReportExportService.excel(
            report: report, rows: rows, period: period));
        final sheet = book.tables['Reporte']!;
        expect(sheet.rows[0][0]!.value.toString(), contains(type.title));
        expect(sheet.rows[1][0]!.value.toString(), contains(period));
        expect(sheet.rows[2][0]!.value.toString(),
            contains(report.total.toString()));
        expect(sheet.maxRows, 5 + count);
        if (count > 0) {
          expect(
              sheet.rows.last[1]!.value.toString(), 'Movimiento ${count - 1}');
          expect(sheet.rows.last[5]!.value.toString(), '12.34');
        }
        final pdf = await ReportExportService.pdf(
            report: report, rows: rows, period: period);
        final file = latin1.decode(pdf);
        expect(file, startsWith('%PDF-'));
        expect(file, contains('%%EOF'));
        final pages = RegExp(r'/Type\s*/Page\b').allMatches(file).length;
        expect(pages, count == 0 ? 1 : greaterThan(1));
        // Read the content streams from the actual generated document.
        final content = StringBuffer();
        for (final match in RegExp(r'stream\r?\n([\s\S]*?)\r?\n?endstream')
            .allMatches(file)) {
          final bytes = latin1.encode(match[1]!);
          try {
            content.write(latin1.decode(zlib.decode(bytes)));
          } on FormatException {
            content.write(match[1]);
          }
        }
        final words = RegExp(r'\[\(([^()]*)\)\]TJ')
            .allMatches(content.toString())
            .map((m) => m[1]!)
            .join(' ');
        expect(words, contains('Total: ${report.total}'));
        if (count > 0) expect(words, contains('Movimiento ${count - 1}'));
      });
    }
  }
}
