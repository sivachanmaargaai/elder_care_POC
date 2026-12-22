import 'package:flutter/material.dart';

import '../../domain/entities/care_models.dart';

/// In-memory per-member care state for the Care tab preview/demo workflow.
/// Keeps separate medicines, tasks, appointments, emergency contacts,
/// location settings, and history for each family member.
class CareMockStore {
  final Map<String, MemberCareData> _data = {};
  int _counter = 100;

  String _nextId(String prefix) => '$prefix-${++_counter}';

  MemberCareData forMember(CareMember member) {
    return _data.putIfAbsent(member.id, () => _seedFor(member));
  }

  MemberCareData _seedFor(CareMember member) {
    final now = DateTime.now();
    final isElder =
        member.relationship.toLowerCase() == 'father' ||
        member.relationship.toLowerCase() == 'mother' ||
        member.relationship.toLowerCase() == 'parent';

    return MemberCareData(
      medicines: isElder
          ? [
              const MedicineReminder(
                id: 'med-1',
                name: 'Metformin',
                dosage: '500 mg · After breakfast',
                time: '8:30 AM',
                status: MedicineStatus.taken,
              ),
              const MedicineReminder(
                id: 'med-2',
                name: 'Amlodipine',
                dosage: '5 mg · Morning',
                time: '9:00 AM',
                status: MedicineStatus.pending,
              ),
              const MedicineReminder(
                id: 'med-3',
                name: 'Atorvastatin',
                dosage: '10 mg · After dinner',
                time: '8:30 PM',
                status: MedicineStatus.pending,
              ),
            ]
          : [
              const MedicineReminder(
                id: 'med-1',
                name: 'Vitamin D3',
                dosage: '1 tablet · After lunch',
                time: '1:30 PM',
                status: MedicineStatus.pending,
              ),
            ],
      appointments: [
        DoctorAppointment(
          id: 'apt-1',
          doctorName: isElder ? 'Dr. Ramesh Kumar' : 'Dr. Priya Nair',
          hospital: isElder ? 'City Care Hospital' : 'Apollo Wellness Clinic',
          dateTime: now.add(const Duration(days: 2, hours: 3)),
          reminderEnabled: true,
          reminderLead: '1 hour before',
        ),
      ],
      tasks: [
        const DailyCareTask(
          id: 'task-1',
          title: 'Drink water',
          category: 'water',
          target: '8 glasses today',
          completed: true,
        ),
        const DailyCareTask(
          id: 'task-2',
          title: 'Morning walk',
          category: 'walk',
          target: '20 min light walk',
        ),
        const DailyCareTask(
          id: 'task-3',
          title: 'Balanced meals',
          category: 'meals',
          target: 'Breakfast, lunch & dinner',
        ),
        const DailyCareTask(
          id: 'task-4',
          title: 'Light stretching',
          category: 'exercise',
          target: '10 min exercise',
        ),
        const DailyCareTask(
          id: 'task-5',
          title: 'Sleep routine',
          category: 'sleep',
          target: '7–8 hours rest',
        ),
      ],
      metrics: [
        HealthMonitorMetric(
          label: 'Heart rate',
          value: isElder ? '76' : '72',
          unit: 'bpm',
          status: 'Sample',
          recordedAt: now.subtract(const Duration(minutes: 25)),
          icon: Icons.monitor_heart_outlined,
        ),
        HealthMonitorMetric(
          label: 'Blood pressure',
          value: isElder ? '124/82' : '118/76',
          unit: 'mmHg',
          status: 'Sample',
          recordedAt: now.subtract(const Duration(hours: 2)),
          icon: Icons.bloodtype_outlined,
        ),
        HealthMonitorMetric(
          label: 'SpO₂',
          value: '98',
          unit: '%',
          status: 'Sample',
          recordedAt: now.subtract(const Duration(minutes: 25)),
          icon: Icons.air_rounded,
        ),
        HealthMonitorMetric(
          label: 'Temperature',
          value: '98.2',
          unit: '°F',
          status: 'Sample',
          recordedAt: now.subtract(const Duration(hours: 3)),
          icon: Icons.thermostat_outlined,
        ),
      ],
      emergencyContacts: const [
        EmergencyContact(
          id: 'emg-1',
          name: 'Primary Caregiver',
          relation: 'Family',
          phone: '+91 90000 00001',
        ),
      ],
      history: [
        CareHistoryEntry(
          id: 'his-1',
          type: CareHistoryType.medicine,
          title: isElder ? 'Metformin (500 mg)' : 'Multivitamin',
          detail: 'Marked as Taken · Sample history',
          timestamp: now.subtract(const Duration(hours: 3)),
          badge: 'Taken',
        ),
        CareHistoryEntry(
          id: 'his-2',
          type: CareHistoryType.task,
          title: 'Drink water',
          detail: 'Daily hydration check completed',
          timestamp: now.subtract(const Duration(hours: 4)),
          badge: 'Completed',
        ),
        CareHistoryEntry(
          id: 'his-3',
          type: CareHistoryType.appointment,
          title: 'Dr. Anand Raj · General checkup',
          detail: 'Metro Clinic · Previous visit',
          timestamp: now.subtract(const Duration(days: 12)),
          badge: 'Visited',
        ),
      ],
    );
  }

  void addMedicine(
    CareMember member, {
    required String name,
    required String dosage,
    required String time,
  }) {
    final current = forMember(member);
    final reminder = MedicineReminder(
      id: _nextId('med'),
      name: name.trim(),
      dosage: dosage.trim(),
      time: time.trim(),
    );
    _data[member.id] = current.copyWith(
      medicines: [reminder, ...current.medicines],
    );
  }

  void setMedicineStatus(
    CareMember member,
    String medicineId,
    MedicineStatus status,
  ) {
    final current = forMember(member);
    MedicineReminder? updated;
    final meds = current.medicines.map((m) {
      if (m.id == medicineId) {
        updated = m.copyWith(status: status);
        return updated!;
      }
      return m;
    }).toList();

    final history = [...current.history];
    if (updated != null && status != MedicineStatus.pending) {
      final label = status == MedicineStatus.taken ? 'Taken' : 'Skipped';
      history.insert(
        0,
        CareHistoryEntry(
          id: _nextId('his'),
          type: CareHistoryType.medicine,
          title: '${updated!.name} (${updated!.dosage})',
          detail: 'Marked as $label at ${updated!.time}',
          timestamp: DateTime.now(),
          badge: label,
        ),
      );
    }

    _data[member.id] = current.copyWith(medicines: meds, history: history);
  }

  void addAppointment(
    CareMember member, {
    required String doctorName,
    required String hospital,
    required DateTime dateTime,
    required bool reminderEnabled,
  }) {
    final current = forMember(member);
    final appointment = DoctorAppointment(
      id: _nextId('apt'),
      doctorName: doctorName.trim(),
      hospital: hospital.trim(),
      dateTime: dateTime,
      reminderEnabled: reminderEnabled,
    );
    _data[member.id] = current.copyWith(
      appointments: [appointment, ...current.appointments],
      history: [
        CareHistoryEntry(
          id: _nextId('his'),
          type: CareHistoryType.appointment,
          title: '${appointment.doctorName} · ${appointment.hospital}',
          detail: reminderEnabled
              ? 'Scheduled with 1 hour prior reminder'
              : 'Scheduled without reminder',
          timestamp: DateTime.now(),
          badge: 'Scheduled',
        ),
        ...current.history,
      ],
    );
  }

  void toggleAppointmentReminder(CareMember member, String appointmentId) {
    final current = forMember(member);
    final appointments = current.appointments
        .map(
          (a) => a.id == appointmentId
              ? a.copyWith(reminderEnabled: !a.reminderEnabled)
              : a,
        )
        .toList();
    _data[member.id] = current.copyWith(appointments: appointments);
  }

  void addTask(
    CareMember member, {
    required String title,
    required String category,
    required String target,
  }) {
    final current = forMember(member);
    final task = DailyCareTask(
      id: _nextId('task'),
      title: title.trim(),
      category: category,
      target: target.trim(),
    );
    _data[member.id] = current.copyWith(tasks: [...current.tasks, task]);
  }

  void toggleTask(CareMember member, String taskId) {
    final current = forMember(member);
    DailyCareTask? updated;
    final tasks = current.tasks.map((t) {
      if (t.id == taskId) {
        updated = t.copyWith(completed: !t.completed);
        return updated!;
      }
      return t;
    }).toList();

    final history = [...current.history];
    if (updated != null && updated!.completed) {
      history.insert(
        0,
        CareHistoryEntry(
          id: _nextId('his'),
          type: CareHistoryType.task,
          title: updated!.title,
          detail: '${updated!.target} · Completed',
          timestamp: DateTime.now(),
          badge: 'Completed',
        ),
      );
    }
    _data[member.id] = current.copyWith(tasks: tasks, history: history);
  }

  void addEmergencyContact(
    CareMember member, {
    required String name,
    required String relation,
    required String phone,
  }) {
    final current = forMember(member);
    _data[member.id] = current.copyWith(
      emergencyContacts: [
        ...current.emergencyContacts,
        EmergencyContact(
          id: _nextId('emg'),
          name: name.trim(),
          relation: relation.trim(),
          phone: phone.trim(),
        ),
      ],
    );
  }

  void removeEmergencyContact(CareMember member, String contactId) {
    final current = forMember(member);
    _data[member.id] = current.copyWith(
      emergencyContacts: current.emergencyContacts
          .where((c) => c.id != contactId)
          .toList(),
    );
  }

  void setLocationConsent(CareMember member, bool enabled) {
    final current = forMember(member);
    _data[member.id] = current.copyWith(locationConsent: enabled);
  }

  void setSafeRadius(CareMember member, double meters) {
    final current = forMember(member);
    _data[member.id] = current.copyWith(safeRadiusMeters: meters);
  }

  void logSosPreview(CareMember member) {
    final current = forMember(member);
    _data[member.id] = current.copyWith(
      history: [
        CareHistoryEntry(
          id: _nextId('his'),
          type: CareHistoryType.sos,
          title: 'SOS alert preview triggered',
          detail:
              '${current.emergencyContacts.length} contact(s) configured (demo preview — no SMS sent)',
          timestamp: DateTime.now(),
          badge: 'SOS Preview',
        ),
        ...current.history,
      ],
    );
  }
}
