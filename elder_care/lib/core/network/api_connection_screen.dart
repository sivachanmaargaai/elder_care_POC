import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';

class ApiConnectionScreen extends StatefulWidget {
  const ApiConnectionScreen({super.key});

  @override
  State<ApiConnectionScreen> createState() => _ApiConnectionScreenState();
}

class _ApiConnectionScreenState extends State<ApiConnectionScreen> {
  final _client = http.Client();

  bool _isChecking = false;
  bool _hasError = false;
  String _message = 'Tap Check Connection to test the backend.';

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  void _showError(String message) {
    if (!mounted) return;

    setState(() {
      _hasError = true;
      _message = message;
    });
  }

  Future<void> _checkConnection() async {
    if (_isChecking) return;

    setState(() {
      _isChecking = true;
      _hasError = false;
      _message = 'Connecting...';
    });

    try {
      final response = await _client
          .get(
            ApiConfig.healthUri,
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 10));

      if (!mounted) return;

      if (response.statusCode != 200) {
        _showError('Backend returned HTTP ${response.statusCode}.');
        return;
      }

      final body = jsonDecode(utf8.decode(response.bodyBytes));

      if (body is! Map<String, dynamic> || body['status'] != 'healthy') {
        throw const FormatException(
          'The server returned an unexpected health response.',
        );
      }

      setState(() {
        _message =
            'Backend connected successfully.\n'
            'Service: ${body['service'] ?? 'Elder Care API'}';
      });
    } on TimeoutException {
      _showError(
        'Connection timed out. Check the server, PC IP '
        'address and local network.',
      );
    } on http.ClientException {
      _showError(
        'Unable to reach the backend. Confirm the health '
        'URL works in your phone browser.',
      );
    } on FormatException catch (error) {
      _showError(error.message);
    } on StateError catch (error) {
      _showError(error.message);
    } catch (_) {
      _showError('Connection failed. Please try again.');
    } finally {
      if (mounted) {
        setState(() => _isChecking = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Development API Check')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Backend connection', style: theme.textTheme.headlineSmall),
              const SizedBox(height: 16),
              SelectableText(
                ApiConfig.serverUrl.isEmpty
                    ? 'API_BASE_URL is not configured.'
                    : ApiConfig.serverUrl,
              ),
              const SizedBox(height: 24),
              Semantics(
                liveRegion: true,
                child: Text(
                  _message,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: _hasError
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _isChecking ? null : _checkConnection,
                child: Text(_isChecking ? 'Checking...' : 'Check Connection'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
