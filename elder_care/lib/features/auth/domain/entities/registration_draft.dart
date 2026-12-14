import '../../../onboarding/domain/family_setup.dart';

/// Credentials live only while the registration route is open.
class RegistrationDraft {
  final String fullName;
  final String mobileNumber;
  final String email;
  String? _password;

  RegistrationDraft({
    required this.fullName,
    required this.mobileNumber,
    required this.email,
    required String this._password,
  });

  void clearSecrets() => _password = null;

  Map<String, dynamic> toJson({
    required String verificationId,
    required CareMode mode,
    required List<FamilyProfile> profiles,
    required Map<String, String> abha,
  }) {
    if (_password == null) {
      throw StateError('Registration draft is no longer available.');
    }
    return {
      'full_name': fullName,
      'phone_number': mobileNumber,
      'email': email,
      'password': _password,
      'verification_id': verificationId,
      'care_type': switch (mode) {
        CareMode.myself => 'myself',
        CareMode.dependents => 'my_parents',
        CareMode.family => 'myself_and_family',
      },
      'patient_profiles': profiles
          .map(
            (profile) => {
              'relationship': switch (profile.relationship) {
                'Myself' => 'self',
                'Father' => 'father',
                'Mother' => 'mother',
                'Spouse' => 'spouse',
                'Child' => 'child',
                _ => 'other_dependent',
              },
              'full_name': profile.name,
              'date_of_birth':
                  '${profile.dateOfBirth.year.toString().padLeft(4, '0')}-${profile.dateOfBirth.month.toString().padLeft(2, '0')}-${profile.dateOfBirth.day.toString().padLeft(2, '0')}',
              'gender': profile.gender.toLowerCase(),
              'blood_group': profile.bloodGroup,
              'medical_conditions': _names(profile.conditions),
              'allergies': _names(profile.allergies),
              'abha_number': abha[profile.relationship]?.replaceAll(
                RegExp(r'[ -]'),
                '',
              ),
            },
          )
          .toList(),
    };
  }

  static List<String> _names(String text) => text
      .split(RegExp(r'[,;\n]'))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList();
}
