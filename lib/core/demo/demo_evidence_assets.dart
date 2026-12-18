import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract final class DemoEvidenceAssets {
  static const pdf = 'assets/demo/comprobante_ejemplo.pdf';
  static const pagare = 'assets/demo/pagare_ejemplo.jpeg';

  static Future<Uint8List> load(String asset) async {
    final data = await rootBundle.load(asset);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}

final demoEvidenceAssetProvider = FutureProvider.family<Uint8List, String>(
  (ref, asset) => DemoEvidenceAssets.load(asset),
);
