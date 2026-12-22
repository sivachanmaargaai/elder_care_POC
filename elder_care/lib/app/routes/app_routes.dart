import 'package:flutter/material.dart';
import 'app_tab_shell.dart';

import '../../features/auth/presentation/screens/verify_email_screen.dart';
import '../../features/auth/data/repositories/auth_api_repository.dart';
import '../../features/auth/data/datasources/auth_mock_datasource.dart';
import '../../features/auth/domain/entities/registration_draft.dart';
import '../../features/auth/presentation/screens/account_screen.dart';
import '../../features/care/presentation/screens/care_screen.dart';
import '../../features/onboarding/domain/family_setup.dart';
import '../../features/onboarding/presentation/screens/family_setup_screen.dart';
import '../../features/dashboard/data/repositories/dashboard_mock_repository.dart';
import '../../features/dashboard/presentation/screens/family_dashboard_screen.dart';
import '../../features/records/data/repositories/record_review_mock_repository.dart';
import '../../features/records/data/repositories/record_upload_mock_repository.dart';
import '../../features/records/data/repositories/records_mock_repository.dart';
import '../../features/records/domain/entities/health_record.dart';
import '../../features/records/domain/entities/lab_report.dart';
import '../../features/records/domain/entities/record_upload.dart';
import '../../features/records/domain/repositories/records_repository.dart';
import '../../features/records/presentation/screens/health_records_screen.dart';
import '../../features/records/presentation/screens/live_health_insights_screen.dart';
import '../../features/records/presentation/screens/record_details_screen.dart';
import '../../features/records/presentation/screens/review_extracted_data_screen.dart';
import '../../features/records/presentation/screens/upload_record_screen.dart';
import '../../features/records/presentation/screens/live_lab_report_screen.dart';
import '../../features/records/presentation/screens/live_health_records_screen.dart';
import '../../features/records/data/repositories/lab_report_api_repository.dart';
import '../theme/theme_controller.dart';

class AppRoutes {
  AppRoutes._();

  static const familyDashboard = '/family-dashboard';
  static const healthRecords = '/health-records';
  static const care = '/care';
  static const healthInsights = '/health-insights';
  static const uploadRecord = '/upload-record';
  static const reviewExtractedData = '/review-extracted-data';
  static const recordDetails = '/record-details';
  static const verifyEmail = '/verify-email';
  static const familySetup = '/family-setup';
  static const profile = '/profile';

  // Retained for existing tests and standalone previews.
  static Map<String, WidgetBuilder> get routes =>
      routesFor(RecordsMockRepository());

  static Map<String, WidgetBuilder> routesFor(
    RecordsRepository recordsRepository, {
    FamilySetupStore? familySetupStore,
    String? Function()? signedInUserName,
    AuthApiRepository? authRepository,
    ThemeController? themeController,
    LabReportApiRepository? labReportsRepository,
    DemoAccount? Function()? demoAccount,
    VoidCallback? onDemoLogout,
  }) {
    final setup = familySetupStore ?? FamilySetupStore();
    final liveReports = authRepository == null
        ? null
        : labReportsRepository ?? LabReportApiRepository(authRepository);
    late final Map<String, WidgetBuilder> routeBuilders;
    routeBuilders = {
      profile: (_) => AccountScreen(
        repository: authRepository,
        profilesRepository: liveReports,
        themeController: themeController,
        demoSetup: setup,
        demoAccount: demoAccount?.call(),
        onDemoLogout: onDemoLogout,
      ),
      familySetup: (context) => FamilySetupScreen(
        store: setup,
        fullName:
            ModalRoute.of(context)?.settings.arguments is RegistrationDraft
            ? (ModalRoute.of(context)!.settings.arguments as RegistrationDraft)
                  .fullName
            : ModalRoute.of(context)?.settings.arguments as String? ??
                  'Demo User',
        registration:
            ModalRoute.of(context)?.settings.arguments is RegistrationDraft
            ? ModalRoute.of(context)!.settings.arguments as RegistrationDraft
            : null,
        authRepository: authRepository,
      ),
      verifyEmail: (_) => const VerifyEmailScreen(),
      familyDashboard: (_) {
        final authenticatedName = signedInUserName?.call();

        return AppTabShell(
          routes: routeBuilders,
          pages: {
            0: (_) => FamilyDashboardScreen(
              showDemoNotice: authRepository != null,
              labReportsRepository: liveReports,
              repository: DashboardMockRepository(
                userName:
                    authenticatedName ??
                    demoAccount?.call()?.fullName ??
                    setup.userName,
                familyProfile: authenticatedName == null
                    ? setup.dashboardProfile
                    : 'Your care profiles',
              ),
            ),
            1: routeBuilders[healthRecords]!,
            2: routeBuilders[care]!,
            3: routeBuilders[profile]!,
          },
        );
      },
      care: (_) => CareScreen(
        labReportsRepository: liveReports,
        demoSetup: setup,
        demoUserName: signedInUserName?.call() ?? demoAccount?.call()?.fullName,
      ),
      healthRecords: (_) => authRepository == null
          ? HealthRecordsScreen(repository: recordsRepository)
          : LiveHealthRecordsScreen(repository: liveReports!),
      recordDetails: (context) {
        final argument = ModalRoute.of(context)?.settings.arguments;
        if (argument is! String) {
          return Scaffold(
            appBar: AppBar(title: const Text('Record Details')),
            body: const Center(
              child: Text('Choose a record from Records first.'),
            ),
          );
        }
        return RecordDetailsScreen(
          recordId: argument,
          repository: recordsRepository,
        );
      },
      uploadRecord: (context) {
        if (authRepository != null) {
          return LiveLabReportScreen(repository: liveReports!);
        }
        final argument = ModalRoute.of(context)?.settings.arguments;

        return UploadRecordScreen(
          repository: const RecordUploadMockRepository(),
          initialMember: argument is FamilyMember
              ? argument
              : FamilyMember.father,
        );
      },
      reviewExtractedData: (context) {
        final argument = ModalRoute.of(context)?.settings.arguments;

        if (argument is! RecordUploadDraft) {
          return Scaffold(
            appBar: AppBar(title: const Text('Review record')),
            body: const Center(
              child: Text('Choose a document from Upload Record first.'),
            ),
          );
        }

        return ReviewExtractedDataScreen(
          draft: argument,
          reviewRepository: const RecordReviewMockRepository(),
          recordsRepository: recordsRepository,
        );
      },
      healthInsights: (context) {
        final argument = ModalRoute.of(context)?.settings.arguments;
        if (authRepository == null || argument is! PatientChoice) {
          return Scaffold(
            appBar: AppBar(title: const Text('Health Summary')),
            body: const Center(
              child: Text('Choose a family member from Records first.'),
            ),
          );
        }
        return LiveHealthInsightsScreen(
          repository: liveReports!,
          patient: argument,
        );
      },
    };
    return routeBuilders;
  }
}
