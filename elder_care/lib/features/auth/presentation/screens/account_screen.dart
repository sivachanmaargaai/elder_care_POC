import 'package:flutter/material.dart';

import '../../../../app/theme/theme_controller.dart';
import '../../../../app/theme/theme_settings.dart';
import '../../../../shared/widgets/app_bottom_navigation.dart';
import '../../../onboarding/domain/family_setup.dart';
import '../../../records/data/repositories/lab_report_api_repository.dart';
import '../../../records/domain/entities/lab_report.dart';
import '../../data/datasources/auth_mock_datasource.dart';
import '../../data/repositories/auth_api_repository.dart';
import '../../domain/repositories/auth_repository.dart';

class AccountScreen extends StatefulWidget {
  final AuthApiRepository? repository;
  final LabReportApiRepository? profilesRepository;
  final ThemeController? themeController;
  final FamilySetupStore demoSetup;
  final DemoAccount? demoAccount;
  final VoidCallback? onDemoLogout;

  const AccountScreen({
    super.key,
    this.repository,
    this.profilesRepository,
    this.themeController,
    required this.demoSetup,
    this.demoAccount,
    this.onDemoLogout,
  });

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  List<PatientChoice>? _profiles;
  bool _loading = false;
  bool _loggingOut = false;
  String? _accountError;
  String? _profilesError;
  String? _logoutError;

  @override
  void initState() {
    super.initState();
    if (widget.repository != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reload();
      });
    }
  }

  Future<void> _loadAccount(AuthApiRepository repository) async {
    try {
      await repository.loadCurrentUser();
    } catch (error) {
      if (mounted) {
        setState(() {
          _accountError = error is AuthException
              ? error.message
              : 'Unable to refresh account details.';
        });
      }
    }
  }

  Future<void> _loadProfiles({required bool forceRefresh}) async {
    final repository = widget.profilesRepository;
    if (repository == null) return;
    try {
      final profiles = await repository.fetchPatients(
        forceRefresh: forceRefresh,
      );
      if (mounted) setState(() => _profiles = profiles);
    } catch (error) {
      if (mounted) {
        setState(() => _profilesError = labErrorMessage(error));
      }
    }
  }

  Future<void> _reload({bool forceRefresh = false}) async {
    final repository = widget.repository;
    if (repository == null || _loading || _loggingOut) return;
    setState(() {
      _loading = true;
      _accountError = null;
      _profilesError = null;
    });
    try {
      await Future.wait([
        _loadAccount(repository),
        _loadProfiles(forceRefresh: forceRefresh),
      ]);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _logout() async {
    if (_loggingOut) return;
    final repository = widget.repository;
    if (repository == null) {
      widget.onDemoLogout?.call();
      return;
    }
    setState(() {
      _loggingOut = true;
      _logoutError = null;
    });
    try {
      await repository.logout();
    } catch (error) {
      if (mounted) {
        setState(() {
          _logoutError = error is AuthException
              ? error.message
              : 'Unable to log out. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _loggingOut = false);
    }
  }

  Widget _error(String message) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );

  Widget _detail(IconData icon, String label, String? value) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    subtitle: Text(value?.trim().isNotEmpty == true ? value! : 'Not provided'),
  );

  Widget _person({
    required String name,
    required String relationship,
    DateTime? dateOfBirth,
    String? gender,
    String? bloodGroup,
    String? conditions,
    String? allergies,
  }) {
    final localizations = MaterialLocalizations.of(context);
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.person_outline),
        title: Text(name),
        subtitle: Text(
          relationship == 'self' ? 'Myself' : relationship.replaceAll('_', ' '),
        ),
        children: [
          _detail(
            Icons.cake_outlined,
            'Date of birth',
            dateOfBirth == null
                ? null
                : localizations.formatMediumDate(dateOfBirth),
          ),
          _detail(Icons.person_outline, 'Gender', gender),
          _detail(Icons.bloodtype_outlined, 'Blood group', bloodGroup),
          _detail(
            Icons.medical_services_outlined,
            'Medical conditions',
            conditions,
          ),
          _detail(Icons.warning_amber_outlined, 'Allergies', allergies),
        ],
      ),
    );
  }

  Widget _content() {
    final repository = widget.repository;
    final session = repository?.session;
    final isDemo = repository == null;
    final user = widget.demoAccount;
    final demoSetup = widget.demoSetup;
    final fullName = isDemo
        ? user?.fullName ?? demoSetup.userName
        : session?.fullName;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        if (_loading)
          const LinearProgressIndicator(semanticsLabel: 'Loading profile'),
        if (_accountError != null) _error(_accountError!),
        if (_logoutError != null) _error(_logoutError!),
        if (fullName != null) ...[
          Text('Account details', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                _detail(Icons.badge_outlined, 'Full name', fullName),
                _detail(
                  Icons.mail_outline,
                  'Email',
                  isDemo ? user?.email : session?.email,
                ),
                _detail(
                  Icons.phone_outlined,
                  'Mobile number',
                  isDemo ? user?.phoneNumber : session?.phoneNumber,
                ),
                if (isDemo && demoSetup.careMode != null)
                  _detail(
                    Icons.favorite_outline,
                    'Care setup',
                    demoSetup.careMode!.label,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text('Family profiles', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (isDemo) ...[
            if (demoSetup.profiles.isEmpty)
              const Text('No family profiles have been set up.'),
            for (final profile in demoSetup.profiles)
              _person(
                name: profile.name,
                relationship: profile.relationship,
                dateOfBirth: profile.dateOfBirth,
                gender: profile.gender,
                bloodGroup: profile.bloodGroup,
                conditions: profile.conditions,
                allergies: profile.allergies,
              ),
          ] else ...[
            if (_profilesError != null) _error(_profilesError!),
            if (_profiles?.isEmpty == true && _profilesError == null)
              const Text('No family profiles have been set up.'),
            for (final profile in _profiles ?? const <PatientChoice>[])
              _person(
                name: profile.name,
                relationship: profile.relationship,
                dateOfBirth: profile.dateOfBirth,
                gender: profile.gender,
                bloodGroup: profile.bloodGroup,
                conditions: profile.conditions.join(', '),
                allergies: profile.allergies.join(', '),
              ),
          ],
          const SizedBox(height: 18),
        ],
        if (widget.themeController != null)
          ThemeSettings(controller: widget.themeController!),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        actions: [
          if (repository != null)
            IconButton(
              tooltip: 'Reload profile',
              onPressed: _loading || _loggingOut
                  ? null
                  : () => _reload(forceRefresh: true),
              icon: const Icon(Icons.refresh),
            ),
          if (repository != null || widget.onDemoLogout != null)
            TextButton.icon(
              onPressed: _loggingOut ? null : _logout,
              icon: const Icon(Icons.logout),
              label: Text(_loggingOut ? 'Logging out…' : 'Logout'),
            ),
        ],
      ),
      bottomNavigationBar: const AppBottomNavigation(selectedIndex: 3),
      body: SafeArea(
        child: repository == null
            ? _content()
            : ListenableBuilder(
                listenable: repository,
                builder: (_, _) => _content(),
              ),
      ),
    );
  }
}
