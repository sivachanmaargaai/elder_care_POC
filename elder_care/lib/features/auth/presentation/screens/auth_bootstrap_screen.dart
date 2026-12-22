import 'package:flutter/material.dart';
import '../../../dashboard/data/repositories/dashboard_mock_repository.dart';
import '../../../dashboard/presentation/screens/family_dashboard_screen.dart';
import '../../data/repositories/auth_api_repository.dart';
import '../../domain/repositories/auth_repository.dart';
import 'sign_in_screen.dart';

class AuthBootstrapScreen extends StatefulWidget {
  final AuthApiRepository repository;
  final WidgetBuilder? signedInBuilder;
  const AuthBootstrapScreen({
    super.key,
    required this.repository,
    this.signedInBuilder,
  });
  @override
  State<AuthBootstrapScreen> createState() => _AuthBootstrapScreenState();
}

class _AuthBootstrapScreenState extends State<AuthBootstrapScreen> {
  late Future<bool> _restore = widget.repository.restoreSession();
  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _restore,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(
          body: Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Restoring session',
            ),
          ),
        );
      }
      if (snapshot.hasError) {
        final error = snapshot.error;
        return Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      error is AuthException
                          ? error.message
                          : 'Unable to restore your session.',
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: () => setState(() {
                        _restore = widget.repository.restoreSession();
                      }),
                      child: const Text('Retry'),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _restore = Future.value(false);
                      }),
                      child: const Text('Sign in instead'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
      final session = widget.repository.session;
      if (snapshot.data == true && session != null) {
        if (widget.signedInBuilder != null) {
          return widget.signedInBuilder!(context);
        }
        return FamilyDashboardScreen(
          showDemoNotice: true,
          repository: DashboardMockRepository(
            userName: session.fullName,
            familyProfile: 'Your care profiles',
          ),
        );
      }
      return SignInScreen(
        authRepository: widget.repository,
        passwordLoginOnly: true,
      );
    },
  );
}
