enum VitalKind { heartRate, bloodPressure, temperature, oxygen }

typedef VitalReading = ({
  VitalKind kind,
  String label,
  String value,
  String unit,
});

typedef TrendReading = ({String day, int bpm});

typedef CareTask = ({
  String title,
  String description,
  String time,
  String status,
  bool isMedication,
});

class DashboardData {
  final String userName;
  final String initials;
  final String familyProfile;
  final List<VitalReading> vitals;
  final List<TrendReading> heartRateTrend;
  final List<CareTask> careTasks;

  const DashboardData({
    required this.userName,
    required this.initials,
    required this.familyProfile,
    required this.vitals,
    required this.heartRateTrend,
    required this.careTasks,
  });

  bool get isEmpty =>
      vitals.isEmpty && heartRateTrend.isEmpty && careTasks.isEmpty;
}
