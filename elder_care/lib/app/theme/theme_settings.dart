import 'package:flutter/material.dart';
import 'theme_controller.dart';

class ThemeSettings extends StatelessWidget {
  final ThemeController controller;
  const ThemeSettings({super.key, required this.controller});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Appearance', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text('Choose how Elder Care looks.'),
            const SizedBox(height: 12),
            DropdownButtonFormField<ThemeMode>(
              key: ValueKey(controller.themeMode),
              initialValue: controller.themeMode,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Theme'),
              items: const [
                DropdownMenuItem(
                  value: ThemeMode.system,
                  child: Text('Device default'),
                ),
                DropdownMenuItem(
                  value: ThemeMode.light,
                  child: Text('Light mode'),
                ),
                DropdownMenuItem(
                  value: ThemeMode.dark,
                  child: Text('Dark mode'),
                ),
              ],
              onChanged: (mode) {
                if (mode != null) controller.setThemeMode(mode);
              },
            ),
            if (controller.error != null)
              Text(
                controller.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
  );
}
