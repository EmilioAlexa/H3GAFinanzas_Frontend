import 'package:decimal/decimal.dart';

enum DashboardMetricIcon {
  chart,
  clock,
  check,
  document,
  briefcase,
  people,
  warning
}

enum DashboardMetricTone { positive, info, warning, soft, navy }

enum DashboardTaskKind {
  validation,
  overdue,
  contract,
  calendar,
  evidence,
  commission
}

enum DashboardActivityKind { success, info, danger, neutral }

typedef DashboardMetric = ({
  String label,
  String value,
  String detail,
  DashboardMetricIcon icon,
  DashboardMetricTone tone,
});

typedef DashboardChartPoint = ({String label, Decimal amount});

DateTime dashboardCancunTime(DateTime instant) =>
    instant.toUtc().subtract(const Duration(hours: 5));

DateTime? dashboardCivilDate(String label) {
  final date = RegExp(r'^\d{4}-\d{2}-\d{2}(?=$|[T ])').firstMatch(label);
  return date == null ? null : DateTime.tryParse('${date.group(0)!}T00:00:00Z');
}

typedef DashboardServiceBreakdown = ({
  String label,
  Decimal amount,
  Decimal? percentage,
});

/// Presentation aliases only; numeric database IDs are environment-specific.
String? dashboardServiceCode(String value) =>
    switch (value.trim().toUpperCase().replaceAll(RegExp(r'[\s_-]+'), ' ')) {
      'M40' || 'MODALIDAD 40' => 'M40',
      'APD' => 'APD',
      'M10' || 'MODALIDAD 10' => 'M10',
      'M40R' || 'M40 RETROACTIVA' || 'MODALIDAD 40 RETROACTIVA' => 'M40R',
      _ => null,
    };

typedef DashboardTask = ({
  String title,
  String detail,
  DashboardTaskKind kind,
  String route,
});

typedef DashboardCollection = ({
  String? contractId,
  DateTime dueDate,
  String client,
  String service,
  String description,
  Decimal amount,
});

String dashboardCollectionRoute(DashboardCollection collection) =>
    collection.contractId == null
        ? '/pagos'
        : '/contratos/${collection.contractId}';

typedef DashboardActivity = ({
  String title,
  String detail,
  String elapsed,
  DashboardActivityKind kind,
});

class DashboardModel {
  const DashboardModel({
    required this.isAdvisor,
    required this.metrics,
    this.isRealData = false,
    this.totalValidated,
    this.periodChange,
    this.periodLabel = '',
    this.weeklyIncome = const [],
    this.weeklyStart,
    this.serviceBreakdown = const [],
    this.attentionCount = 0,
    this.attentionItems = const [],
    this.collections = const [],
    this.recentActivity = const [],
    this.advisorPriorities = const [],
    this.advisorAgenda = const [],
  });

  final bool isAdvisor;
  final bool isRealData;
  final List<DashboardMetric> metrics;
  final Decimal? totalValidated;
  final Decimal? periodChange;
  final String periodLabel;
  final List<DashboardChartPoint> weeklyIncome;
  final DateTime? weeklyStart;
  final List<DashboardServiceBreakdown> serviceBreakdown;
  final int? attentionCount;
  final List<DashboardTask> attentionItems;
  final List<DashboardCollection> collections;
  final List<DashboardActivity> recentActivity;
  final List<DashboardTask> advisorPriorities;
  final List<DashboardTask> advisorAgenda;
}
