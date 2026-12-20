// ==============================================================================
// Nutrient Earth — Single-Source Workspace Query & Context Coordinator
// Routes all AI questions, contextual follow-ups, and multimodal inquiries
// from every feature destination into the ONE central conversation workspace
// (/workspace) backed by chatStreamProvider.
// ==============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/input_gateway/universal_input_descriptor.dart';
import '../domain/chat_message.dart';
import '../domain/workspace_feature_context.dart';
import '../state/chat_stream_notifier.dart';
import 'widgets/multimodal_intake_sheet.dart';

class WorkspaceNavigationHelper {
  const WorkspaceNavigationHelper._();

  static void _navigateToWorkspaceIfNeeded(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    if (router.state.matchedLocation != '/workspace') {
      router.go('/workspace');
    }
  }

  /// Sends a contextual query straight into the ONE central conversation
  /// workspace (/workspace) and preserves feature provenance + history.
  static Future<bool> askInWorkspace(
    BuildContext context,
    WidgetRef ref, {
    required String query,
    WorkspaceFeatureContext? featureContext,
    bool startFreshConversation = true,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return false;

    final notifier = ref.read(chatStreamProvider.notifier);
    _navigateToWorkspaceIfNeeded(context);

    if (featureContext != null) {
      return notifier.askWithFeatureContext(
        query: cleanQuery,
        featureContext: featureContext,
        startFreshConversation: startFreshConversation,
      );
    }

    if (startFreshConversation) {
      notifier.startNewConversation();
    }
    return notifier.sendMessage(cleanQuery);
  }

  /// Opens the central conversation workspace with feature context attached to
  /// the ONE shared composer so the user can type or edit their own question.
  static void stageContextInWorkspace(
    BuildContext context,
    WidgetRef ref, {
    required WorkspaceFeatureContext featureContext,
    String? draftPrompt,
    bool startFreshConversation = true,
  }) {
    ref.read(chatStreamProvider.notifier).setPendingFeatureContext(
          featureContext,
          stagedPrompt: draftPrompt,
          startFreshConversation: startFreshConversation,
        );
    _navigateToWorkspaceIfNeeded(context);
  }

  /// Captures media/document/voice through the single shared multimodal intake
  /// sheet and submits it into the central conversation workspace (/workspace).
  static Future<void> launchMultimodalIntoWorkspace(
    BuildContext context,
    WidgetRef ref, {
    required MultimodalIntakeMode mode,
    WorkspaceFeatureContext? featureContext,
    bool startFreshConversation = false,
  }) async {
    final payload = await showMultimodalIntakeSheet(context, mode: mode);
    if (payload == null || !context.mounted) return;

    final promptText = payload.promptText.trim().isNotEmpty
        ? payload.promptText.trim()
        : (payload.inputType == UserInputType.barcode
            ? payload.promptText.trim()
            : 'Analyze attached ${payload.fileName ?? payload.inputType.name}');

    final attachments = <ChatAttachment>[
      if (payload.fileBytes != null || payload.fileName != null)
        ChatAttachment(
          id: 'att_${DateTime.now().millisecondsSinceEpoch}',
          fileName: payload.fileName ?? 'upload.bin',
          mimeType: payload.mimeType ?? 'application/octet-stream',
          fileBytes: payload.fileBytes,
          fileSizeBytes: payload.fileBytes?.length,
        ),
    ];

    final notifier = ref.read(chatStreamProvider.notifier);
    _navigateToWorkspaceIfNeeded(context);
    if (startFreshConversation) {
      notifier.startNewConversation();
    }
    unawaited(
      notifier.sendMessage(
        promptText,
        attachments: attachments,
        featureContext: featureContext,
      ),
    );
  }
}
