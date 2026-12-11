import 'package:decimal/decimal.dart';

class CutCommissionLineModel {
  const CutCommissionLineModel({
    required this.destination,
    required this.percentage,
    required this.amount,
    this.recipient,
    this.status,
    this.confirmedAt,
    this.showsPercentage = true,
  });

  final String destination;
  final Decimal percentage;
  final Decimal amount;
  final String? recipient;
  final String? status;
  final DateTime? confirmedAt;
  final bool showsPercentage;
}
