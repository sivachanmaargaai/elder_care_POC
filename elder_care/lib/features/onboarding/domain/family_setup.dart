enum CareMode {
  myself(
    'Myself',
    'Manage my personal health records, medications and appointments.',
  ),
  dependents(
    'My Parents / Dependents',
    'Manage health information and care activities for my loved ones.',
  ),
  family(
    'Myself and My Family',
    'Manage my health and my family’s health in one place.',
  );

  final String label;
  final String description;
  const CareMode(this.label, this.description);
}

class FamilyProfile {
  final String relationship;
  final String name;
  final DateTime dateOfBirth;
  final String gender;
  final String? bloodGroup;
  final String conditions;
  final String allergies;

  const FamilyProfile({
    required this.relationship,
    required this.name,
    required this.dateOfBirth,
    required this.gender,
    this.bloodGroup,
    this.conditions = '',
    this.allergies = '',
  });
}

/// App-owned demo state. No details are written to disk or sent to ABHA.
class FamilySetupStore {
  String userName = 'Chan';
  CareMode? careMode;
  List<FamilyProfile> profiles = const [];
  Map<String, String> abhaDetails = const {};

  void clear() {
    userName = 'Chan';
    careMode = null;
    profiles = const [];
    abhaDetails = const {};
  }

  void save({
    required String name,
    required CareMode mode,
    required List<FamilyProfile> members,
    required Map<String, String> abha,
  }) {
    userName = name;
    careMode = mode;
    profiles = List.unmodifiable(members);
    abhaDetails = Map.unmodifiable(abha);
  }

  String get dashboardProfile => profiles.isEmpty
      ? 'Father’s profile'
      : profiles.first.relationship == 'Myself'
      ? 'My profile'
      : '${profiles.first.relationship}’s profile';
}
