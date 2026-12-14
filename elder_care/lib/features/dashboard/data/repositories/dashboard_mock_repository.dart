import '../../domain/entities/dashboard_data.dart';
import '../../domain/repositories/dashboard_repository.dart';

class DashboardMockRepository implements DashboardRepository {
  final String userName;
  final String familyProfile;

  const DashboardMockRepository({
    this.userName = 'Chan',
    this.familyProfile = 'Father’s profile',
  });

  @override
  Future<DashboardData> fetchDashboard() async {
    return DashboardData(
      userName: userName,
      initials: userName.trim().split(RegExp(r'\s+')).length > 1
          ? userName
                .trim()
                .split(RegExp(r'\s+'))
                .take(2)
                .map((part) => part[0])
                .join()
                .toUpperCase()
          : userName.trim().isEmpty
          ? 'EC'
          : userName
                .trim()
                .substring(0, userName.trim().length < 2 ? 1 : 2)
                .toUpperCase(),
      familyProfile: familyProfile,
      vitals: [
        (
          kind: VitalKind.heartRate,
          label: 'Heart Rate',
          value: '78',
          unit: 'bpm',
        ),
        (
          kind: VitalKind.bloodPressure,
          label: 'Blood Pressure',
          value: '120/80',
          unit: 'mmHg',
        ),
        (
          kind: VitalKind.temperature,
          label: 'Temperature',
          value: '96.8',
          unit: '°F',
        ),
        (kind: VitalKind.oxygen, label: 'SpO₂', value: '98', unit: '%'),
      ],
      heartRateTrend: [
        (day: 'M', bpm: 68),
        (day: 'T', bpm: 74),
        (day: 'W', bpm: 78),
        (day: 'T', bpm: 74),
        (day: 'F', bpm: 78),
        (day: 'S', bpm: 66),
        (day: 'S', bpm: 78),
      ],
      careTasks: [
        (
          title: 'Morning medication',
          description: 'Sample medication reminder',
          time: '9:00 AM',
          status: 'Taken · demo',
          isMedication: true,
        ),
        (
          title: 'Doctor appointment',
          description: 'General physician',
          time: '4:30 PM · Today',
          status: 'Upcoming · demo',
          isMedication: false,
        ),
      ],
    );
  }
}
