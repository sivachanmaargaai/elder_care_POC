import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/theme_controller.dart';
import '../../../../app/theme/theme_settings.dart';
import '../../../../shared/widgets/app_bottom_navigation.dart';
import '../../../onboarding/domain/family_setup.dart';
import '../../../records/data/repositories/lab_report_api_repository.dart';
import '../../../records/domain/entities/lab_report.dart';
import '../../../records/presentation/screens/report_assistant_screen.dart';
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

class _ProfileDisplayData {
  final String name;
  final String relationship;
  final DateTime? dateOfBirth;
  final String? gender;
  final String? bloodGroup;
  final String? abhaValue;
  final bool abhaVerified;
  final String? conditions;
  final String? allergies;

  const _ProfileDisplayData({
    required this.name,
    required this.relationship,
    this.dateOfBirth,
    this.gender,
    this.bloodGroup,
    this.abhaValue,
    this.abhaVerified = false,
    this.conditions,
    this.allergies,
  });
}

class _AccountScreenState extends State<AccountScreen> {
  final _scrollController = ScrollController();

  List<PatientChoice>? _profiles;
  int _selectedProfileIndex = 0;
  bool _loading = false;
  bool _loggingOut = false;
  bool _openingAssistant = false;
  bool _showFamilySection = true;
  bool _showSettingsSection = false;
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

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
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

  Future<void> _openReportAssistant() async {
    final labRepo = widget.profilesRepository;
    if (labRepo == null) {
      _showInfo('Sign in with the live backend to use AI Report Assistant.');
      return;
    }
    if (_openingAssistant) return;
    setState(() => _openingAssistant = true);
    try {
      final patients = _profiles ?? await labRepo.fetchPatients();
      if (!mounted) return;
      if (patients.isEmpty) {
        _showInfo('Add a family member and upload a lab report first.');
        return;
      }
      final idx = _selectedProfileIndex.clamp(0, patients.length - 1);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReportAssistantScreen(
            repository: labRepo,
            initialPatient: patients[idx],
            patients: patients,
          ),
        ),
      );
    } catch (error) {
      if (mounted) _showInfo(labErrorMessage(error));
    } finally {
      if (mounted) setState(() => _openingAssistant = false);
    }
  }

  void _showInfo(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatAbha(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    final trimmed = raw.trim();
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 14 && !trimmed.contains('@')) {
      return '${digits.substring(0, 2)}-${digits.substring(2, 6)}-'
          '${digits.substring(6, 10)}-${digits.substring(10, 14)}';
    }
    return trimmed;
  }

  String _firstName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'Profile';
    return trimmed.split(RegExp(r'\s+')).first;
  }

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  String _formatRelationship(String relationship) {
    final lower = relationship.trim().toLowerCase();
    if (lower == 'self' || lower == 'myself') return 'Myself';
    return lower
        .replaceAll('_', ' ')
        .split(' ')
        .map(
          (word) => word.isEmpty
              ? word
              : '${word[0].toUpperCase()}${word.substring(1)}',
        )
        .join(' ');
  }

  String _shortAvatarLabel(_ProfileDisplayData profile) {
    final lower = profile.relationship.trim().toLowerCase();
    final rel = (lower == 'self' || lower == 'myself')
        ? 'You'
        : _formatRelationship(profile.relationship);
    return '${_firstName(profile.name)} ($rel)';
  }

  bool _isElderProfile(_ProfileDisplayData profile) {
    final lower = profile.relationship.trim().toLowerCase();
    return lower == 'father' ||
        lower == 'mother' ||
        lower == 'grandfather' ||
        lower == 'grandmother' ||
        lower == 'parent';
  }

  List<_ProfileDisplayData> _allProfiles() {
    final isDemo = widget.repository == null;
    if (isDemo) {
      final setup = widget.demoSetup;
      return [
        for (final p in setup.profiles)
          _ProfileDisplayData(
            name: p.name,
            relationship: p.relationship,
            dateOfBirth: p.dateOfBirth,
            gender: p.gender,
            bloodGroup: p.bloodGroup,
            abhaValue:
                setup.abhaDetails[p.relationship] ?? setup.abhaDetails[p.name],
            abhaVerified: false,
            conditions: p.conditions,
            allergies: p.allergies,
          ),
      ];
    }
    return [
      for (final p in _profiles ?? const <PatientChoice>[])
        _ProfileDisplayData(
          name: p.name,
          relationship: p.relationship,
          dateOfBirth: p.dateOfBirth,
          gender: p.gender,
          bloodGroup: p.bloodGroup,
          abhaValue: p.abhaNumber,
          abhaVerified: p.abhaVerified,
          conditions: p.conditions.join(', '),
          allergies: p.allergies.join(', '),
        ),
    ];
  }

  void _showHelpSheet() {
    final colorScheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Help & support',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              for (final item in const [
                (Icons.help_outline_rounded, 'FAQ', 'FAQ section coming soon.'),
                (
                  Icons.phone_in_talk_outlined,
                  'Contact Us',
                  'Support contact details coming soon.',
                ),
                (
                  Icons.privacy_tip_outlined,
                  'Privacy Policy',
                  'Privacy Policy will be added soon.',
                ),
                (
                  Icons.description_outlined,
                  'Terms of Use',
                  'Terms of Use will be added soon.',
                ),
              ])
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: Icon(item.$1, color: colorScheme.primary),
                  title: Text(item.$2),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _showInfo(item.$3);
                  },
                ),
            ],
          ),
        ),
      ),
    );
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
    dense: true,
    leading: Icon(icon, size: 20),
    title: Text(label),
    subtitle: Text(value?.trim().isNotEmpty == true ? value! : 'Not provided'),
  );

  Widget _personCard(_ProfileDisplayData profile) {
    final localizations = MaterialLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: CircleAvatar(
          radius: 19,
          backgroundColor: colorScheme.secondary,
          foregroundColor: colorScheme.primary,
          child: Text(
            _initials(profile.name),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
        title: Text(
          profile.name,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(_formatRelationship(profile.relationship)),
        children: [
          _detail(
            Icons.cake_outlined,
            'Date of birth',
            profile.dateOfBirth == null
                ? null
                : localizations.formatMediumDate(profile.dateOfBirth!),
          ),
          _detail(Icons.person_outline, 'Gender', profile.gender),
          _detail(Icons.bloodtype_outlined, 'Blood group', profile.bloodGroup),
          _detail(
            Icons.medical_services_outlined,
            'Medical conditions',
            profile.conditions,
          ),
          _detail(Icons.warning_amber_outlined, 'Allergies', profile.allergies),
          if (profile.abhaValue?.trim().isNotEmpty == true)
            _detail(
              Icons.badge_outlined,
              'ABHA Health ID',
              _formatAbha(profile.abhaValue),
            ),
        ],
      ),
    );
  }

  Widget _profilePicker({
    required List<_ProfileDisplayData> profiles,
    required String fallbackName,
    required int activeIndex,
    required Color headingColor,
    required Color accentColor,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final items = profiles.isEmpty
        ? [
            _ProfileDisplayData(
              name: fallbackName,
              relationship: 'self',
            ),
          ]
        : profiles;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            _AvatarChoice(
              label: _shortAvatarLabel(items[i]),
              initials: _initials(items[i].name),
              selected: i == activeIndex,
              isElder: _isElderProfile(items[i]),
              isDark: isDark,
              accentColor: accentColor,
              headingColor: headingColor,
              onTap: () => setState(() => _selectedProfileIndex = i),
            ),
            const SizedBox(width: 14),
          ],
          _AddProfileAvatar(
            accentColor: accentColor,
            headingColor: headingColor,
            isDark: isDark,
            onTap: () => _showInfo('Adding family profiles will be added soon.'),
          ),
        ],
      ),
    );
  }

  Widget _selectedDetailsCard({
    required String firstName,
    required _ProfileDisplayData? activeProfile,
    required String? email,
    required String? phoneNumber,
    required Color headingColor,
    required Color accentColor,
    required Color peachBg,
    required Color peachIcon,
    required Color lavenderBg,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final abhaFormatted = _formatAbha(activeProfile?.abhaValue);
    final hasAbha = abhaFormatted.isNotEmpty;
    final isVerified = activeProfile?.abhaVerified == true;
    final hasPhone = phoneNumber?.trim().isNotEmpty == true;
    final hasEmail = email?.trim().isNotEmpty == true;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark
              ? colorScheme.outlineVariant
              : colorScheme.outlineVariant.withValues(alpha: 0.65),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.045),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$firstName’s details',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: headingColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 22,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: lavenderBg,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _showInfo('Profile editing will be added soon.'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.edit_outlined,
                          size: 16,
                          color: headingColor,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Edit',
                          style: TextStyle(
                            color: headingColor,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Phone / Contact Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: peachBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.phone_outlined, color: peachIcon, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Phone',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasPhone ? phoneNumber! : 'Not provided',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: headingColor,
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                    if (hasEmail) ...[
                      const SizedBox(height: 2),
                      Text(
                        email!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: colorScheme.outlineVariant),
          const SizedBox(height: 14),
          // ABHA Health ID Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: peachBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.monitor_heart_outlined,
                  color: peachIcon,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ABHA Health ID',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (hasAbha)
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              abhaFormatted,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: headingColor,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (isVerified) ...[
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.verified_rounded,
                              color: Color(0xFF12B76A),
                              size: 18,
                            ),
                          ],
                        ],
                      )
                    else
                      Text(
                        'Not linked',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: const Color(0xFFC94A32),
                          fontWeight: FontWeight.w700,
                          fontSize: 15.5,
                        ),
                      ),
                  ],
                ),
              ),
              if (!hasAbha) ...[
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () => _showInfo(
                    'ABHA Health ID linking will be available with ABDM integration.',
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: headingColor,
                    side: BorderSide(color: accentColor, width: 1.4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Link ID',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _actionRowCard({
    required IconData icon,
    required String label,
    required Color headingColor,
    required Color lavenderBg,
    required VoidCallback onTap,
    Widget? expandedChild,
    bool expanded = false,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? colorScheme.outlineVariant
              : colorScheme.outlineVariant.withValues(alpha: 0.55),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: lavenderBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: headingColor, size: 22),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: headingColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 16.5,
                      ),
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.chevron_right_rounded,
                    color: headingColor,
                    size: 24,
                  ),
                ],
              ),
            ),
          ),
          if (expanded && expandedChild != null) ...[
            Divider(height: 1, color: colorScheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.all(14),
              child: expandedChild,
            ),
          ],
        ],
      ),
    );
  }

  Widget _content() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final repository = widget.repository;
    final session = repository?.session;
    final isDemo = repository == null;
    final user = widget.demoAccount;
    final demoSetup = widget.demoSetup;

    final fullName = isDemo
        ? user?.fullName ?? demoSetup.userName
        : session?.fullName;
    final email = isDemo ? user?.email : session?.email;
    final phoneNumber = isDemo ? user?.phoneNumber : session?.phoneNumber;
    final profiles = _allProfiles();
    final activeIndex = profiles.isEmpty
        ? 0
        : _selectedProfileIndex.clamp(0, profiles.length - 1);
    final activeProfile = profiles.isEmpty ? null : profiles[activeIndex];
    final displayFirstName = _firstName(
      activeProfile?.name ?? fullName ?? 'Your',
    );
    final canLogout = repository != null || widget.onDemoLogout != null;

    // Palette harmonizing screenshot's clean indigo + peach warmth with app theme
    final headingColor = colorScheme.onSurface;
    final accentColor = colorScheme.primary;
    final onAccentColor = colorScheme.onPrimary;
    final peachBg = isDark
        ? AppColors.darkPeachSurface
        : AppColors.peachSurface;
    final peachIcon = isDark ? AppColors.darkPeachIcon : AppColors.peachAccent;
    final lavenderBg = colorScheme.secondary;

    return SingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Text(
                  'Profiles',
                  style: theme.textTheme.displaySmall?.copyWith(
                    color: headingColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 32,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              if (repository != null)
                IconButton(
                  tooltip: 'Reload profile',
                  color: headingColor,
                  onPressed: _loading || _loggingOut
                      ? null
                      : () => _reload(forceRefresh: true),
                  icon: const Icon(Icons.refresh_rounded),
                ),
            ],
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(top: 6, bottom: 8),
              child: LinearProgressIndicator(semanticsLabel: 'Loading profile'),
            ),
          if (_accountError != null) _error(_accountError!),
          if (_logoutError != null) _error(_logoutError!),
          if (fullName != null) ...[
            const SizedBox(height: 6),
            Text(
              'Choose a profile',
              style: theme.textTheme.titleMedium?.copyWith(
                color: headingColor,
                fontWeight: FontWeight.w600,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 14),
            _profilePicker(
              profiles: profiles,
              fallbackName: fullName,
              activeIndex: activeIndex,
              headingColor: headingColor,
              accentColor: accentColor,
            ),
            const SizedBox(height: 20),
            _selectedDetailsCard(
              firstName: displayFirstName,
              activeProfile: activeProfile,
              email: email,
              phoneNumber: phoneNumber,
              headingColor: headingColor,
              accentColor: accentColor,
              peachBg: peachBg,
              peachIcon: peachIcon,
              lavenderBg: lavenderBg,
            ),
            const SizedBox(height: 16),
            // Primary CTA Button
            SizedBox(
              height: 56,
              child: ElevatedButton.icon(
                onPressed: () => AppBottomNavigation.selectTab(context, 1),
                style: ElevatedButton.styleFrom(
                  backgroundColor: accentColor,
                  foregroundColor: onAccentColor,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                icon: const Icon(Icons.medical_information_outlined, size: 22),
                label: Text('View $displayFirstName’s records'),
              ),
            ),
            const SizedBox(height: 16),
            // Manage family (contains Family profiles cards)
            _actionRowCard(
              icon: Icons.groups_rounded,
              label: 'Manage family',
              headingColor: headingColor,
              lavenderBg: lavenderBg,
              expanded: _showFamilySection,
              onTap: () =>
                  setState(() => _showFamilySection = !_showFamilySection),
              expandedChild: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Family profiles',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (!isDemo && _profilesError != null)
                    _error(_profilesError!),
                  if (profiles.isEmpty && (isDemo || _profilesError == null))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        'No family profiles have been set up.',
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                  for (final profile in profiles) _personCard(profile),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          // App settings (contains ThemeSettings dropdown when expanded)
          _actionRowCard(
            icon: Icons.settings_outlined,
            label: 'App settings',
            headingColor: headingColor,
            lavenderBg: lavenderBg,
            expanded: _showSettingsSection,
            onTap: () =>
                setState(() => _showSettingsSection = !_showSettingsSection),
            expandedChild: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.themeController != null) ...[
                  ThemeSettings(controller: widget.themeController!),
                  const SizedBox(height: 8),
                ],
                ListTile(
                  dense: true,
                  leading: Icon(Icons.translate_rounded, color: headingColor),
                  title: const Text('Change language'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () =>
                      _showInfo('Multi-language support is coming soon.'),
                ),
                ListTile(
                  dense: true,
                  leading: Icon(Icons.password_rounded, color: headingColor),
                  title: const Text('Reset password'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _showInfo('Password reset flow is coming soon.'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Help & support
          _actionRowCard(
            icon: Icons.headset_mic_outlined,
            label: 'Help & support',
            headingColor: headingColor,
            lavenderBg: lavenderBg,
            onTap: _showHelpSheet,
          ),
          if (canLogout) ...[
            const SizedBox(height: 18),
            SizedBox(
              height: 50,
              child: OutlinedButton.icon(
                onPressed: _loggingOut ? null : _logout,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFD92D20),
                  side: BorderSide(
                    color: const Color(0xFFD92D20).withValues(alpha: 0.45),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                icon: const Icon(Icons.logout_rounded, size: 20),
                label: Text(_loggingOut ? 'Logging out…' : 'Logout'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Scaffold(
      floatingActionButtonLocation: keyboardOpen
          ? null
          : FloatingActionButtonLocation.centerDocked,
      floatingActionButton: keyboardOpen
          ? null
          : ReportAssistantDockButton(onPressed: _openReportAssistant),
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

class _AvatarChoice extends StatelessWidget {
  final String label;
  final String initials;
  final bool selected;
  final bool isElder;
  final bool isDark;
  final Color accentColor;
  final Color headingColor;
  final VoidCallback onTap;

  const _AvatarChoice({
    required this.label,
    required this.initials,
    required this.selected,
    required this.isElder,
    required this.isDark,
    required this.accentColor,
    required this.headingColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = isDark
        ? Theme.of(context).colorScheme.secondary
        : (isElder ? const Color(0xFFFDE8E1) : const Color(0xFFE7EEFF));
    final fgColor = isDark
        ? Theme.of(context).colorScheme.primary
        : (isElder ? AppColors.peachAccent : AppColors.lightPrimary);

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: SizedBox(
        width: 102,
        child: Column(
          children: [
            SizedBox(
              width: 92,
              height: 92,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? accentColor : Colors.transparent,
                        width: 2.8,
                      ),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: bgColor,
                      ),
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isElder
                                ? Icons.elderly_rounded
                                : Icons.person_rounded,
                            size: 38,
                            color: fgColor,
                          ),
                          Text(
                            initials,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: fgColor,
                              height: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (selected)
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: accentColor,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Theme.of(context).scaffoldBackgroundColor,
                            width: 2.2,
                          ),
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          size: 15,
                          color: isDark ? Colors.black : Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: headingColor,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddProfileAvatar extends StatelessWidget {
  final Color accentColor;
  final Color headingColor;
  final bool isDark;
  final VoidCallback onTap;

  const _AddProfileAvatar({
    required this.accentColor,
    required this.headingColor,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = isDark
        ? Theme.of(context).colorScheme.outline
        : const Color(0xFFA7A2BE);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: SizedBox(
        width: 102,
        child: Column(
          children: [
            SizedBox(
              width: 92,
              height: 92,
              child: CustomPaint(
                painter: _DashedCirclePainter(color: borderColor),
                child: Center(
                  child: Icon(
                    Icons.add_rounded,
                    size: 36,
                    color: headingColor,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Add profile',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: headingColor,
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  final Color color;
  const _DashedCirclePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final radius = (math.min(size.width, size.height) - 4) / 2;
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2),
      radius: radius,
    );
    const dashCount = 24;
    const step = (2 * math.pi) / dashCount;
    for (var i = 0; i < dashCount; i++) {
      canvas.drawArc(rect, i * step, step * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}
