import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../app/routes/app_routes.dart';
import '../../../../app/theme/dashboard_colors.dart';
import '../../../../core/utils/app_validators.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../shared/widgets/app_logo.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../../domain/family_setup.dart';
import '../../../auth/data/repositories/auth_api_repository.dart';
import '../../../auth/domain/entities/registration_draft.dart';
import '../../../auth/domain/repositories/auth_repository.dart';
import '../../../auth/presentation/screens/otp_verification_screen.dart';

class FamilySetupScreen extends StatefulWidget {
  final FamilySetupStore store;
  final String fullName;
  final RegistrationDraft? registration;
  final AuthApiRepository? authRepository;

  const FamilySetupScreen({
    super.key,
    required this.store,
    required this.fullName,
    this.registration,
    this.authRepository,
  });

  @override
  State<FamilySetupScreen> createState() => _FamilySetupScreenState();
}

class _FamilySetupScreenState extends State<FamilySetupScreen> {
  final _scrollController = ScrollController(keepScrollOffset: false);
  final _formKey = GlobalKey<FormState>();
  final _abhaFormKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _birth = TextEditingController();
  final _conditions = TextEditingController();
  final _allergies = TextEditingController();
  final _abha = TextEditingController();
  final _selected = <String>[];
  final _profiles = <String, FamilyProfile>{};
  final _drafts =
      <
        String,
        ({
          String name,
          String birth,
          String? gender,
          String? bloodGroup,
          String conditions,
          String allergies,
        })
      >{};
  final _abhaDetails = <String, String>{};
  CareMode? _mode;
  int _step = 0;
  int _memberIndex = 0;
  int _abhaIndex = 0;
  bool _editingReview = false;
  bool _submitted = false;
  String? _gender;
  String? _bloodGroup;
  String? _selectionError;
  bool _saving = false;
  bool _accountCreated = false;
  bool _needsVerification = false;
  String? _saveError;
  bool get _realRegistration =>
      widget.registration != null && widget.authRepository != null;

  String get _relationship => _selected[_memberIndex];
  ColorScheme get _colors => Theme.of(context).colorScheme;

  @override
  void dispose() {
    widget.registration?.clearSecrets();
    _scrollController.dispose();
    for (final controller in [_name, _birth, _conditions, _allergies, _abha]) {
      controller.dispose();
    }
    super.dispose();
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  DateTime? _parseDate(String text) {
    final parts = text.trim().split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null || parts[2].length != 4) {
      return null;
    }
    final date = DateTime(year, month, day);
    if (date.day != day ||
        date.month != month ||
        date.year != year ||
        year < 1900) {
      return null;
    }
    final now = DateUtils.dateOnly(DateTime.now());
    return date.isAfter(now) ? null : date;
  }

  void _loadProfile(int index) {
    _memberIndex = index;
    final profile = _profiles[_relationship];
    final draft = _drafts[_relationship];
    _name.text =
        draft?.name ??
        profile?.name ??
        (_relationship == 'Myself' ? widget.fullName : '');
    _birth.text =
        draft?.birth ??
        (profile == null ? '' : _formatDate(profile.dateOfBirth));
    _conditions.text = draft?.conditions ?? profile?.conditions ?? '';
    _allergies.text = draft?.allergies ?? profile?.allergies ?? '';
    _gender = draft?.gender ?? profile?.gender;
    _bloodGroup = draft?.bloodGroup ?? profile?.bloodGroup;
    _submitted = false;
    _step = 2;
  }

  void _captureDraft() {
    _drafts[_relationship] = (
      name: _name.text,
      birth: _birth.text,
      gender: _gender,
      bloodGroup: _bloodGroup,
      conditions: _conditions.text,
      allergies: _allergies.text,
    );
    final date = _parseDate(_birth.text);
    if (_step == 2 &&
        date != null &&
        _gender != null &&
        _name.text.trim().isNotEmpty) {
      _profiles[_relationship] = FamilyProfile(
        relationship: _relationship,
        name: _name.text.trim(),
        dateOfBirth: date,
        gender: _gender!,
        bloodGroup: _bloodGroup,
        conditions: _conditions.text.trim(),
        allergies: _allergies.text.trim(),
      );
    }
  }

  void _saveProfile() {
    setState(() => _submitted = true);
    if (!_formKey.currentState!.validate() || _gender == null) return;
    _captureDraft();
    FocusScope.of(context).unfocus();
    setState(() {
      if (_editingReview) {
        _editingReview = false;
        _step = 3;
      } else if (_memberIndex + 1 < _selected.length) {
        _loadProfile(_memberIndex + 1);
      } else {
        _step = 3;
      }
    });
  }

  void _back() {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _selectionError = null;
      if (_step == 4) {
        _abhaDetails[_selected[_abhaIndex]] = _abha.text.trim();
        if (_abhaIndex > 0) {
          _abhaIndex--;
          _abha.text = _abhaDetails[_selected[_abhaIndex]] ?? '';
        } else {
          _step = 3;
        }
      } else if (_step == 3) {
        _loadProfile(_selected.length - 1);
      } else if (_step == 2) {
        _captureDraft();
        if (_editingReview) {
          _editingReview = false;
          _step = 3;
        } else if (_memberIndex > 0) {
          _loadProfile(_memberIndex - 1);
        } else {
          _step = _mode == CareMode.myself ? 0 : 1;
        }
      } else if (_step == 1) {
        _step = 0;
      }
    });
  }

  void _chooseMode() {
    if (_mode == null) {
      setState(
        () => _selectionError = 'Choose who you are managing health for.',
      );
      return;
    }
    setState(() {
      _selectionError = null;
      if (_mode == CareMode.myself) {
        _selected
          ..clear()
          ..add('Myself');
        _loadProfile(0);
      } else {
        if (_mode == CareMode.family && !_selected.contains('Myself')) {
          _selected.insert(0, 'Myself');
        }
        if (_mode == CareMode.dependents) _selected.remove('Myself');
        _step = 1;
      }
    });
  }

  Future<void> _otherDependent() async {
    final relation = await showDialog<String>(
      context: context,
      builder: (_) => const _RelationshipDialog(),
    );
    if (!mounted || relation == null) return;
    if (_selected.any((item) => item.toLowerCase() == relation.toLowerCase())) {
      setState(
        () => _selectionError = 'That relationship is already selected.',
      );
      return;
    }
    setState(() {
      _selected.add(relation);
      _selectionError = null;
    });
  }

  Future<void> _finishAbha({required bool skip}) async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    if (!skip && !_abhaFormKey.currentState!.validate()) return;
    final relationship = _selected[_abhaIndex];
    if (!skip) {
      _abhaDetails[relationship] = _abha.text.trim();
    } else {
      _abhaDetails.remove(relationship);
    }
    if (_abhaIndex + 1 < _selected.length) {
      setState(() {
        _abhaIndex++;
        _abha.text = _abhaDetails[_selected[_abhaIndex]] ?? '';
      });
      return;
    }
    if (_realRegistration) {
      setState(() {
        _saving = true;
        _saveError = null;
      });
      try {
        await widget.authRepository!.register(
          draft: widget.registration!,
          mode: _mode!,
          profiles: [for (final relation in _selected) _profiles[relation]!],
          abha: _abhaDetails,
        );
        if (!mounted) return;
      } on AuthApiException catch (error) {
        if (mounted) {
          setState(() {
            _saveError = error.message;
            _needsVerification = error.requiresVerification;
          });
        }
        return;
      } on AccountCreatedException catch (error) {
        if (mounted) {
          setState(() {
            _saveError = error.message;
            _accountCreated = true;
          });
        }
        return;
      } on AuthException catch (error) {
        if (mounted) setState(() => _saveError = error.message);
        return;
      } catch (_) {
        if (mounted) {
          setState(
            () => _saveError =
                'Unable to confirm registration. Please retry or sign in if your account was created.',
          );
        }
        return;
      } finally {
        if (mounted) setState(() => _saving = false);
      }
    }
    widget.store.save(
      name: widget.fullName,
      mode: _mode!,
      members: [for (final relation in _selected) _profiles[relation]!],
      abha: _abhaDetails,
    );
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(AppRoutes.familyDashboard, (_) => false);
  }

  Future<void> _verifyAgain() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final repository = widget.authRepository!;
      final number = widget.registration!.mobileNumber;
      await repository.requestOtp(number);
      if (!mounted) return;
      final verified = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (otpContext) => OtpVerificationScreen(
            authRepository: repository,
            mobileNumber: number,
            onContinue: () => Navigator.of(otpContext).pop(true),
          ),
        ),
      );
      if (mounted && verified == true) {
        setState(() => _needsVerification = false);
      }
    } on AuthException catch (error) {
      if (mounted) setState(() => _saveError = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _asset(
    String name, {
    double width = 20,
    double height = 20,
    Color? color,
  }) => SvgPicture.asset(
    'assets/onboarding/$name.svg',
    width: width,
    height: height,
    colorFilter: ColorFilter.mode(color ?? _colors.tertiary, BlendMode.srcIn),
  );

  Widget _panel(List<Widget> children, {Color? color}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: color ?? _colors.surface,
      borderRadius: BorderRadius.circular(12),
    ),
    child: DefaultTextStyle.merge(
      style: TextStyle(
        color: color == _colors.tertiaryContainer
            ? _colors.onTertiaryContainer
            : _colors.onSurface,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );

  Widget _note(String title, String body, {bool champagne = false}) => _panel([
    Row(
      children: [
        _asset(
          '2_imgAkarIconsCircleAlert',
          width: 24,
          height: 24,
          color: champagne ? _colors.onTertiaryContainer : null,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
    const SizedBox(height: 8),
    Text(
      body,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: champagne ? _colors.onTertiaryContainer : _colors.onSecondary,
      ),
    ),
  ], color: champagne ? _colors.tertiaryContainer : _colors.secondary);

  Widget _heading(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 10),
      Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 22),
    ],
  );

  Widget _error() => _selectionError == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Semantics(
            liveRegion: true,
            child: Text(
              _selectionError!,
              style: TextStyle(color: _colors.error),
            ),
          ),
        );

  Widget _choice({
    required String title,
    required String subtitle,
    required Widget icon,
    required bool selected,
    required VoidCallback onTap,
  }) => Semantics(
    selected: selected,
    button: true,
    child: Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? _colors.tertiary : _colors.surface),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: selected
                          ? _colors.tertiaryContainer
                          : _colors.secondary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: selected
                          ? ColorFiltered(
                              colorFilter: ColorFilter.mode(
                                _colors.onTertiaryContainer,
                                BlendMode.srcIn,
                              ),
                              child: icon,
                            )
                          : icon,
                    ),
                  ),
                  const Spacer(),
                  if (selected)
                    _asset(
                      '1_imgAkarIconsCircleCheckFill',
                      width: 15,
                      height: 15,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _modeScreen() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(
        'Who are you managing health for?',
        'Choose how you’d like to use Elder Care. You can manage your own health or care for your family.',
      ),
      for (final mode in CareMode.values) ...[
        _choice(
          title: mode.label,
          subtitle: mode.description,
          icon: switch (mode) {
            CareMode.myself => _asset('0_imgBiPerson', width: 19),
            CareMode.dependents => _asset(
              '0_imgBiPeople',
              width: 21,
              height: 22,
            ),
            CareMode.family => _asset(
              '0_imgArcticonsFamilySpace',
              width: 23,
              height: 24,
            ),
          },
          selected: _mode == mode,
          onTap: () => setState(() {
            _mode = mode;
            _selectionError = null;
          }),
        ),
        const SizedBox(height: 16),
      ],
      _error(),
    ],
  );

  Widget _laterHint() => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Text(
      'You can add or manage family members later.',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );

  Widget _membersScreen() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(
        'Add your family members',
        'Who would you like to manage health information for?',
      ),
      LayoutBuilder(
        builder: (context, constraints) {
          final columns =
              constraints.maxWidth < 270 ||
                  MediaQuery.textScalerOf(context).scale(14) > 21
              ? 1
              : 2;
          return Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final relation in ['Father', 'Mother', 'Spouse', 'Child'])
                SizedBox(
                  width: (constraints.maxWidth - 14 * (columns - 1)) / columns,
                  child: _choice(
                    title: relation,
                    subtitle: 'Add your ${relation.toLowerCase()}',
                    icon: _asset(
                      relation == 'Mother' || relation == 'Child'
                          ? '1_imgBiPeople'
                          : '1_imgBiPerson',
                      width: relation == 'Mother' || relation == 'Child'
                          ? 21
                          : 19,
                      height: relation == 'Mother' || relation == 'Child'
                          ? 22
                          : 20,
                    ),
                    selected: _selected.contains(relation),
                    onTap: () => _toggleMember(relation),
                  ),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 16),
      Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: _asset(
            '1_imgAntDesignUserAddOutlined',
            width: 22,
            height: 22,
          ),
          title: const Text('Other dependent'),
          subtitle: const Text('Add another relationship'),
          trailing: _asset('1_imgAkarIconsChevronRight', width: 16, height: 16),
          onTap: _otherDependent,
        ),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Divider(),
      ),
      _panel([
        Text(
          'Selected family members · ${_selected.length}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final relation in _selected)
              if (relation == 'Myself' && _mode == CareMode.family)
                Chip(
                  label: Text(relation),
                  backgroundColor: _colors.secondary,
                  labelStyle: TextStyle(color: _colors.onSecondary),
                )
              else
                InputChip(
                  backgroundColor: _colors.secondary,
                  labelStyle: TextStyle(color: _colors.onSecondary),
                  label: Text(relation),
                  onDeleted: relation == 'Myself' && _mode == CareMode.family
                      ? null
                      : () => _toggleMember(relation),
                ),
          ],
        ),
      ], color: _colors.tertiaryContainer),
      const SizedBox(height: 20),
      _error(),
    ],
  );

  void _continueMembers() {
    if (_realRegistration &&
        _mode == CareMode.dependents &&
        !_selected.contains('Father') &&
        !_selected.contains('Mother')) {
      setState(
        () =>
            _selectionError = 'For this care mode, select at least one parent.',
      );
      return;
    }
    if (_selected.isEmpty ||
        (_mode == CareMode.family && _selected.length == 1)) {
      setState(() => _selectionError = 'Select at least one family member.');
      return;
    }
    setState(() {
      _selectionError = null;
      _loadProfile(0);
    });
  }

  void _toggleMember(String relation) => setState(() {
    _selectionError = null;
    if (_selected.contains(relation)) {
      _selected.remove(relation);
    } else {
      _selected.add(relation);
    }
  });

  Future<void> _pickDate() async {
    final now = DateUtils.dateOnly(DateTime.now());
    final chosen = await showDatePicker(
      context: context,
      initialDate: _parseDate(_birth.text) ?? DateTime(now.year - 40),
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (!mounted || chosen == null) return;
    setState(() => _birth.text = _formatDate(chosen));
  }

  Widget _detailsScreen() => Form(
    key: _formKey,
    autovalidateMode: _submitted
        ? AutovalidateMode.onUserInteraction
        : AutovalidateMode.disabled,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(
          'Personal & health details',
          'Provide the details below to create a health profile for your family member.',
        ),
        _panel([
          Text(
            'Family member ${_memberIndex + 1} of ${_selected.length} · $_relationship',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            'You are adding $_relationship’s profile.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ], color: _colors.secondary),
        const SizedBox(height: 18),
        const Text(
          'Personal information',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 14),
        AppTextField(
          label: 'Full name *',
          hint: 'Enter full name',
          controller: _name,
          validator: AppValidators.fullName,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 14),
        AppTextField(
          label: 'Date of birth *',
          hint: 'DD / MM / YYYY',
          controller: _birth,
          keyboardType: TextInputType.datetime,
          suffixIcon: IconButton(
            tooltip: 'Choose date of birth',
            onPressed: _pickDate,
            icon: _asset('2_imgGroup', width: 20, height: 21),
          ),
          validator: (value) => _parseDate(value ?? '') == null
              ? 'Enter a valid birth date (DD/MM/YYYY).'
              : null,
        ),
        const SizedBox(height: 14),
        const Text('Gender *'),
        Wrap(
          spacing: 8,
          children: [
            for (final gender in ['Male', 'Female', 'Other'])
              ChoiceChip(
                label: Text(gender),
                selected: _gender == gender,
                onSelected: (_) => setState(() => _gender = gender),
              ),
          ],
        ),
        if (_submitted && _gender == null)
          Text('Select a gender.', style: TextStyle(color: _colors.error)),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Divider(),
        ),
        const Text(
          'Health information (optional)',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          isExpanded: true,
          key: ValueKey('blood-$_relationship-$_bloodGroup'),
          initialValue: _bloodGroup,
          decoration: const InputDecoration(labelText: 'Blood group'),
          hint: const Text('Select blood group'),
          icon: _asset('2_imgAkarIconsChevronDown'),
          items: [
            for (final group in [
              'A+',
              'A-',
              'B+',
              'B-',
              'AB+',
              'AB-',
              'O+',
              'O-',
            ])
              DropdownMenuItem(value: group, child: Text(group)),
          ],
          onChanged: (value) => setState(() => _bloodGroup = value),
        ),
        const SizedBox(height: 14),
        AppTextField(
          label: 'Existing medical conditions',
          hint: 'e.g. Diabetes, Hypertension',
          controller: _conditions,
        ),
        const SizedBox(height: 14),
        AppTextField(
          label: 'Known allergies',
          hint: 'Enter known allergies',
          controller: _allergies,
        ),
        const SizedBox(height: 22),
        DefaultTextStyle.merge(
          style: TextStyle(color: _colors.onTertiaryContainer),
          child: _note(
            'You can update this later',
            'Only personal information is required. Health information can be added or updated anytime.',
            champagne: true,
          ),
        ),
        const SizedBox(height: 20),
      ],
    ),
  );

  Widget _reviewScreen() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(
        'Review family profiles',
        'Review the details before setting up medical history.',
      ),
      for (final relation in _selected) ...[
        _panel([
          Row(
            children: [
              Expanded(
                child: Text(
                  relation,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? DashboardColors.darkTakenBackground
                      : DashboardColors.lightTakenBackground,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Completed',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? DashboardColors.darkTakenText
                        : DashboardColors.lightTakenText,
                  ),
                ),
              ),
            ],
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: _colors.secondary,
              child: _asset('3_imgBiPerson', width: 19),
            ),
            title: Text(_profiles[relation]!.name),
            subtitle: Text(
              '${_formatDate(_profiles[relation]!.dateOfBirth)} · ${_profiles[relation]!.gender}\n'
              '${_profiles[relation]!.bloodGroup ?? 'Blood group not provided'} · ${_profiles[relation]!.conditions.isEmpty ? 'No conditions entered' : _profiles[relation]!.conditions}',
            ),
            trailing: IconButton(
              tooltip: 'Edit $relation',
              icon: _asset('3_imgEditHospital', width: 14, height: 14),
              onPressed: () => setState(() {
                _editingReview = true;
                _loadProfile(_selected.indexOf(relation));
              }),
            ),
          ),
        ]),
        const SizedBox(height: 14),
      ],
      _note(
        'Everything look correct?',
        'You can edit profile information before continuing. Health information can also be updated later.',
      ),
      const SizedBox(height: 24),
    ],
  );

  Widget _abhaScreen() {
    final relation = _selected[_abhaIndex];
    return Form(
      key: _abhaFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(
            'ABHA details',
            'Does ${_profiles[relation]!.name} have an ABHA account? Add their details to make it easier to access digital health records later.',
          ),
          _panel([
            Row(
              children: [
                _asset('4_imgGroup', width: 24, height: 24),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Ayushman Bharat Health Account',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            AppTextField(
              label: _realRegistration
                  ? 'ABHA Number'
                  : 'ABHA Number / ABHA Address',
              hint: _realRegistration
                  ? 'Enter 14-digit ABHA number'
                  : 'Enter demo ABHA number or address',
              controller: _abha,
              validator: (value) {
                final text = value?.trim() ?? '';
                final number = text.replaceAll(RegExp(r'[ -]'), '');
                if (RegExp(r'^\d{14}$').hasMatch(number) ||
                    (!_realRegistration &&
                        RegExp(r'^[a-zA-Z0-9._-]+@abdm$').hasMatch(text))) {
                  return null;
                }
                return _realRegistration
                    ? 'Enter a 14-digit ABHA number.'
                    : 'Enter a 14-digit number or an address ending @abdm.';
              },
            ),
            const SizedBox(height: 10),
            Text(
              'Enter the ABHA details belonging to $relation.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ]),
          const SizedBox(height: 22),
          _panel([
            Row(
              children: [
                _asset(
                  '4_imgAntDesignSafetyCertificateOutlined',
                  width: 24,
                  height: 24,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Your health information is protected',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _realRegistration
                  ? 'This optional number is saved with your profile. It is not verified and no medical records are requested.'
                  : 'Demo only. ABHA details stay in memory. No account is verified and no medical records are requested.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ], color: _colors.secondary),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _footerButton(
    String text,
    VoidCallback action, {
    AppButtonType type = AppButtonType.primary,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final metrics = TextPainter(
        text: TextSpan(
          text: text,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: Directionality.of(context),
        textAlign: TextAlign.center,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: constraints.maxWidth - 32);
      final contentHeight = metrics.height + 24;
      metrics.dispose();
      return AppButton(
        text: text,
        type: type,
        onPressed: _saving ? null : action,
        isLoading: _saving && type == AppButtonType.primary,
        height: contentHeight > 52 ? contentHeight : 52,
      );
    },
  );

  Widget _footer() => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).scaffoldBackgroundColor,
      border: Border(top: BorderSide(color: _colors.outline)),
    ),
    child: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 12, 28, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_saveError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _saveError!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _colors.error),
                    ),
                  ),
                ),
              if (_needsVerification)
                TextButton(
                  onPressed: _saving ? null : _verifyAgain,
                  child: const Text('Verify mobile again'),
                ),
              if (_realRegistration && _saveError != null && !_accountCreated)
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => Navigator.of(
                          context,
                        ).pushNamedAndRemoveUntil('/', (_) => false),
                  child: const Text('Go to sign in'),
                ),
              if (_accountCreated)
                _footerButton(
                  'Go to sign in',
                  () => Navigator.of(
                    context,
                  ).pushNamedAndRemoveUntil('/', (_) => false),
                )
              else
                switch (_step) {
                  0 => _footerButton('Continue', _chooseMode),
                  1 => _footerButton('Continue', _continueMembers),
                  2 => _footerButton('Save & Continue', _saveProfile),
                  3 => _footerButton(
                    'Continue to Medical History Setup',
                    () => setState(() {
                      _abhaIndex = 0;
                      _abha.text = _abhaDetails[_selected.first] ?? '';
                      _step = 4;
                    }),
                  ),
                  _ => _footerButton(
                    'Save & Continue',
                    () => _finishAbha(skip: false),
                  ),
                },
              if (_step < 2) _laterHint(),
              if (_step == 2 || _step == 4) ...[
                const SizedBox(height: 10),
                Text(
                  'Profile ${(_step == 2 ? _memberIndex : _abhaIndex) + 1} of ${_selected.length} · ${_step == 2 ? _relationship : _selected[_abhaIndex]}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (_step == 4 && !_accountCreated) ...[
                const SizedBox(height: 10),
                _footerButton(
                  'Skip for now',
                  () => _finishAbha(skip: true),
                  type: AppButtonType.outlined,
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  Widget _header() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LayoutBuilder(
        builder: (context, constraints) {
          final step = Text(
            'Step ${_step + 1} of 4',
            style: Theme.of(context).textTheme.bodySmall,
          );
          if (_step >= 4) return const AppLogo(size: 44);
          if (constraints.maxWidth < 310 ||
              MediaQuery.textScalerOf(context).scale(14) > 18) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AppLogo(size: 44),
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerRight, child: step),
              ],
            );
          }
          return Row(
            children: [
              const Expanded(child: AppLogo(size: 44)),
              step,
            ],
          );
        },
      ),
      const SizedBox(height: 12),
      if (_step < 4)
        LinearProgressIndicator(
          value: (_step + 1) / 4,
          minHeight: 4,
          borderRadius: BorderRadius.circular(4),
          backgroundColor: _colors.outline,
        ),
      const SizedBox(height: 20),
      if (_step > 0)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _back,
            icon: const Icon(Icons.arrow_back, size: 18),
            label: const Text('Back'),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _step == 0 && !_saving,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _step > 0) _back();
    },
    child: Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: SingleChildScrollView(
                    key: ValueKey(
                      'setup-scroll-$_step-$_memberIndex-$_abhaIndex',
                    ),
                    controller: _scrollController,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(28, 24, 28, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _header(),
                        KeyedSubtree(
                          key: ValueKey(
                            'setup-$_step-$_memberIndex-$_abhaIndex',
                          ),
                          child: switch (_step) {
                            0 => _modeScreen(),
                            1 => _membersScreen(),
                            2 => _detailsScreen(),
                            3 => _reviewScreen(),
                            _ => _abhaScreen(),
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            _footer(),
          ],
        ),
      ),
    ),
  );
}

class _RelationshipDialog extends StatefulWidget {
  const _RelationshipDialog();
  @override
  State<_RelationshipDialog> createState() => _RelationshipDialogState();
}

class _RelationshipDialogState extends State<_RelationshipDialog> {
  final _controller = TextEditingController();
  final _form = GlobalKey<FormState>();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Other dependent'),
    content: Form(
      key: _form,
      child: AppTextField(
        controller: _controller,
        label: 'Relationship',
        hint: 'e.g. Grandfather',
        maxLength: 30,
        validator: (value) {
          final text = value?.trim() ?? '';
          if (text.length < 2) return 'Enter a relationship.';
          if ([
            'myself',
            'father',
            'mother',
            'spouse',
            'child',
          ].contains(text.toLowerCase())) {
            return 'Select this relationship from the cards.';
          }
          return null;
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(context, _controller.text.trim());
          }
        },
        child: const Text('Add'),
      ),
    ],
  );
}
