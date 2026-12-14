import 'package:flutter/material.dart';

import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../../domain/entities/health_record_details.dart';

class EditRecordMetadataDialog extends StatefulWidget {
  final HealthRecordDetails details;

  const EditRecordMetadataDialog({super.key, required this.details});

  @override
  State<EditRecordMetadataDialog> createState() =>
      _EditRecordMetadataDialogState();
}

class _EditRecordMetadataDialogState extends State<EditRecordMetadataDialog> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _titleController;
  late final TextEditingController _hospitalController;

  DateTime? _reportDate;

  @override
  void initState() {
    super.initState();

    _titleController = TextEditingController(
      text: widget.details.summary.title,
    );

    _hospitalController = TextEditingController(
      text: widget.details.summary.hospital,
    );

    _reportDate = widget.details.summary.reportDate;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _hospitalController.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final today = DateTime.now();
    final firstDate = DateTime(1900);

    var initialDate = _reportDate ?? today;

    if (initialDate.isAfter(today)) initialDate = today;
    if (initialDate.isBefore(firstDate)) initialDate = firstDate;

    final selected = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: today,
    );

    if (!mounted || selected == null) return;

    setState(() => _reportDate = selected);
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();

    Navigator.of(context).pop(
      RecordMetadataEdit(
        title: _titleController.text.trim(),
        hospital: _hospitalController.text.trim(),
        reportDate: _reportDate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit record details'),
      content: SizedBox(
        width: AppDimensions.authMaxWidth,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTextField(
                  label: 'Document title',
                  controller: _titleController,
                  textInputAction: TextInputAction.next,
                  validator: (value) {
                    return value == null || value.trim().isEmpty
                        ? 'Enter a document title.'
                        : null;
                  },
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  label: 'Hospital / Clinic',
                  controller: _hospitalController,
                  textInputAction: TextInputAction.done,
                ),
                const SizedBox(height: AppSpacing.lg),
                const Text('Report date'),
                TextButton.icon(
                  onPressed: _chooseDate,
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(
                    _reportDate == null
                        ? 'Choose report date'
                        : MaterialLocalizations.of(
                            context,
                          ).formatMediumDate(_reportDate!),
                  ),
                ),
                if (_reportDate != null)
                  TextButton(
                    onPressed: () {
                      setState(() => _reportDate = null);
                    },
                    child: const Text('Clear report date'),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _save, child: const Text('Save changes')),
      ],
    );
  }
}
