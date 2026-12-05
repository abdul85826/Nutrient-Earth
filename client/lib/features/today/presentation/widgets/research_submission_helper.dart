// ==============================================================================
// Nutrient Earth — Shared Multimodal & Research Submission Helper
// Reused identically by TodayScreen (mobile native) and StitchScreenHostWidget
// so image scan, barcode, PDF, and voice capture behave uniformly.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/design_system/tokens/ne_tokens.dart';
import '../../../../core/domain/input_gateway/universal_input_descriptor.dart';
import '../../../chat/presentation/widgets/multimodal_intake_sheet.dart';
import '../../state/today_state.dart';
import 'research_result_modal.dart';

Future<void> launchMultimodalResearchIntake(
  BuildContext context,
  WidgetRef ref, {
  required MultimodalIntakeMode mode,
}) async {
  final payload = await showMultimodalIntakeSheet(
    context,
    mode: mode,
  );
  if (payload == null || !context.mounted) return;
  await submitMultimodalResearchPayload(context, ref, payload);
}

Future<void> submitMultimodalResearchPayload(
  BuildContext context,
  WidgetRef ref,
  MultimodalSubmissionPayload payload,
) async {
  final notifier = ref.read(todayStateProvider.notifier);
  if (ref.read(todayStateProvider).isResearchLoading) return;

  final rawContent = payload.promptText.trim().isNotEmpty
      ? payload.promptText.trim()
      : (payload.fileName ?? 'Uploaded media attachment');

  final metadata = <String, dynamic>{
    if (payload.fileName != null) 'fileName': payload.fileName,
    if (payload.imageQuality != null) ...{
      'blurScore': payload.imageQuality!.blurScore,
      'exposureScore': payload.imageQuality!.exposureScore,
      'isSuitableForTask': payload.imageQuality!.isSuitableForTask,
    },
  };

  final descriptor = UniversalInputDescriptor(
    id: DateTime.now().millisecondsSinceEpoch.toString(),
    type: payload.inputType,
    source: payload.sourceType,
    rawContent: rawContent,
    sanitizedContent: rawContent,
    fileBytes: payload.fileBytes,
    mimeType: payload.mimeType,
    fileSizeBytes: payload.fileBytes?.length,
    barcodeValue: payload.inputType == UserInputType.barcode ? rawContent : null,
    metadata: metadata,
    createdAt: DateTime.now(),
  );

  await notifier.submitUniversalInquiry(descriptor);

  if (!context.mounted) return;
  final currentState = ref.read(todayStateProvider);
  if (currentState.activeAnswer != null) {
    ResearchResultModal.show(
      context,
      currentState.activeAnswer!,
      onSuggestionTap: (prompt) => submitTextResearchQuery(context, ref, prompt),
      onRetry: () => submitMultimodalResearchPayload(context, ref, payload),
    );
  } else if (currentState.researchError != null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(currentState.researchError!),
        backgroundColor: NETokens.error,
        action: SnackBarAction(
          label: 'Retry',
          textColor: Colors.white,
          onPressed: () => submitMultimodalResearchPayload(context, ref, payload),
        ),
      ),
    );
  }
}

Future<void> submitTextResearchQuery(
  BuildContext context,
  WidgetRef ref,
  String query,
) async {
  final notifier = ref.read(todayStateProvider.notifier);
  await notifier.submitResearch(query);

  if (!context.mounted) return;
  final currentState = ref.read(todayStateProvider);
  if (currentState.activeAnswer != null) {
    ResearchResultModal.show(
      context,
      currentState.activeAnswer!,
      onSuggestionTap: (followUp) => submitTextResearchQuery(context, ref, followUp),
      onRetry: () => submitTextResearchQuery(context, ref, query),
    );
  } else if (currentState.researchError != null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(currentState.researchError!),
        backgroundColor: NETokens.error,
        action: SnackBarAction(
          label: 'Retry',
          textColor: Colors.white,
          onPressed: () => submitTextResearchQuery(context, ref, query),
        ),
      ),
    );
  }
}
