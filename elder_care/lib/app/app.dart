import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';

import '../core/config/api_config.dart';
import '../core/network/api_connection_screen.dart';
import '../features/auth/data/datasources/auth_mock_datasource.dart';
import '../features/auth/data/repositories/auth_api_repository.dart';
import '../features/auth/data/repositories/auth_repository_impl.dart';
import '../features/auth/domain/repositories/auth_repository.dart';
import '../features/auth/presentation/screens/sign_in_screen.dart';
import '../features/auth/presentation/screens/auth_bootstrap_screen.dart';
import '../features/onboarding/domain/family_setup.dart';
import '../features/records/data/repositories/records_mock_repository.dart';
import '../features/records/data/repositories/lab_report_api_repository.dart';
import 'routes/app_routes.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';

class ElderCareApp extends StatefulWidget {
  final AuthApiRepository? authApiRepository;
  final bool? useRealAuth;
  const ElderCareApp({super.key, this.authApiRepository, this.useRealAuth});

  @override
  State<ElderCareApp> createState() => _ElderCareAppState();
}

class _ElderCareAppState extends State<ElderCareApp> {
  final _themeController = ThemeController();
  var _recordsRepository = RecordsMockRepository();
  final _familySetupStore = FamilySetupStore();
  final _navigatorKey = GlobalKey<NavigatorState>();
  bool _hadSession = false;

  bool get _useRealAuth => widget.useRealAuth ?? ApiConfig.useRealAuth;
  late final _realAuthRepository =
      widget.authApiRepository ?? AuthApiRepository();

  late final _labReportsRepository = LabReportApiRepository(
    _realAuthRepository,
  );
  final _demoAuth = AuthMockDatasource();

  late final AuthRepository _authRepository = _useRealAuth
      ? _realAuthRepository
      : AuthRepositoryImpl(_demoAuth);

  @override
  void initState() {
    super.initState();
    _themeController.load();
    if (_useRealAuth && !ApiConfig.showConnectionCheck) {
      _hadSession = _realAuthRepository.session != null;
      _realAuthRepository.addListener(_sessionChanged);
    }
  }

  void _sessionChanged() {
    final signedIn = _realAuthRepository.session != null;
    final needsSignIn = _hadSession && !signedIn;
    _hadSession = signedIn;
    if (needsSignIn) {
      _labReportsRepository.clearCache();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _realAuthRepository.session == null) {
          _familySetupStore.clear();
          _navigatorKey.currentState?.pushNamedAndRemoveUntil(
            '/',
            (_) => false,
          );
        }
      });
      // A session can end while no listening page is rebuilding. Scheduling a
      // post-frame redirect alone does not request that frame.
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  void _logoutDemo() {
    _demoAuth.logout();
    _familySetupStore.clear();
    setState(() => _recordsRepository = RecordsMockRepository());
    _navigatorKey.currentState?.pushNamedAndRemoveUntil('/', (_) => false);
  }

  @override
  void dispose() {
    if (_useRealAuth) {
      _realAuthRepository.removeListener(_sessionChanged);
      _realAuthRepository.dispose();
    }

    _themeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _themeController,
      builder: (context, _) {
        final routes = AppRoutes.routesFor(
          _recordsRepository,
          labReportsRepository: _useRealAuth ? _labReportsRepository : null,
          themeController: _themeController,
          familySetupStore: _familySetupStore,
          authRepository: _useRealAuth && !ApiConfig.showConnectionCheck
              ? _realAuthRepository
              : null,
          signedInUserName: _useRealAuth
              ? () => _realAuthRepository.session?.fullName
              : null,
          demoAccount: _useRealAuth ? null : () => _demoAuth.currentAccount,
          onDemoLogout: _useRealAuth ? null : _logoutDemo,
        );
        return MaterialApp(
          navigatorKey: _navigatorKey,
          title: 'Elder Care',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: _themeController.themeMode,
          routes: routes,
          home: kDebugMode && ApiConfig.showConnectionCheck
              ? const ApiConnectionScreen()
              : _useRealAuth
              ? AuthBootstrapScreen(
                  repository: _realAuthRepository,
                  signedInBuilder: routes[AppRoutes.familyDashboard],
                )
              : SignInScreen(authRepository: _authRepository),
        );
      },
    );
  }
}
