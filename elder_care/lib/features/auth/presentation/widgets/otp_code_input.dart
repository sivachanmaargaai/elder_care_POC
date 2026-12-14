import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/constants/app_spacing.dart';

class OtpCodeInput extends StatefulWidget {
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;
  final bool enabled;

  const OtpCodeInput({
    super.key,
    required this.onChanged,
    required this.onSubmitted,
    this.enabled = true,
  });

  @override
  State<OtpCodeInput> createState() => _OtpCodeInputState();
}

class _OtpCodeInputState extends State<OtpCodeInput> {
  final _controllers = List.generate(
    AppConstants.otpLength,
    (_) => TextEditingController(),
  );
  final _focusNodes = List.generate(AppConstants.otpLength, (_) => FocusNode());

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    for (final node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _changed(int index, String value) {
    if (value.isEmpty) {
      if (index > 0) _focusNodes[index - 1].requestFocus();
    } else {
      final start = value.length == AppConstants.otpLength ? 0 : index;
      var last = start;
      for (var offset = 0; offset < value.length; offset++) {
        final target = start + offset;
        if (target >= _controllers.length) break;
        _controllers[target].value = TextEditingValue(
          text: value[offset],
          selection: const TextSelection.collapsed(offset: 1),
        );
        last = target;
      }
      _focusNodes[last < _focusNodes.length - 1 ? last + 1 : last]
          .requestFocus();
    }
    widget.onChanged(_controllers.map((controller) => controller.text).join());
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(AppConstants.otpLength, (index) {
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(
              right: index == AppConstants.otpLength - 1 ? 0 : AppSpacing.sm,
            ),
            child: Focus(
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.backspace &&
                    _controllers[index].text.isEmpty &&
                    index > 0) {
                  _focusNodes[index - 1].requestFocus();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                key: ValueKey('otp-digit-$index'),
                controller: _controllers[index],
                focusNode: _focusNodes[index],
                enabled: widget.enabled,
                keyboardType: TextInputType.number,
                textInputAction: index == AppConstants.otpLength - 1
                    ? TextInputAction.done
                    : TextInputAction.next,
                textAlign: TextAlign.center,
                autocorrect: false,
                enableSuggestions: false,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(AppConstants.otpLength),
                ],
                decoration: InputDecoration(
                  hintText: '–',
                  semanticCounterText:
                      'OTP digit ${index + 1} of ${AppConstants.otpLength}',
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: AppSpacing.md,
                  ),
                  constraints: const BoxConstraints(
                    minHeight: AppDimensions.otpFieldHeight,
                  ),
                ),
                onTap: () {
                  _controllers[index].selection = TextSelection(
                    baseOffset: 0,
                    extentOffset: _controllers[index].text.length,
                  );
                },
                onChanged: (value) => _changed(index, value),
                onSubmitted: (_) {
                  if (index == AppConstants.otpLength - 1) {
                    widget.onSubmitted();
                  } else {
                    _focusNodes[index + 1].requestFocus();
                  }
                },
              ),
            ),
          ),
        );
      }),
    );
  }
}
