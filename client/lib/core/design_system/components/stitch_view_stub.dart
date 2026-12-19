// ==============================================================================
// Nutrient Earth — Native Mobile View Dispatcher (Screens 01..18)
// Replaces placeholder stub UI with complete real native implementations
// backed by StartupCoordinator, AuthService, OnboardingJourneyState, and TodayScreen.
// ==============================================================================

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../features/today/presentation/today_screen.dart';
import 'stitch_native_auth_welcome.dart';
import 'stitch_native_onboarding_screens.dart';
import 'stitch_view_interface.dart';

StitchViewPlatform getStitchViewPlatform() => _StitchViewStub();

class _StitchViewStub implements StitchViewPlatform {
  final StreamController<Map<String, dynamic>> _hostMessages =
      StreamController<Map<String, dynamic>>.broadcast();

  @override
  Widget buildView({
    required int screenIndex,
    required String initialUrl,
    required OnStitchMessageCallback onMessage,
  }) {
    switch (screenIndex) {
      case 1:
        return StitchNativeSplashScreen(onMessage: onMessage);
      case 2:
        // Welcome removed from startup journey: Screen 02 never builds.
        // Fall through to the onboarding dispatcher for safety.
        return buildNativeOnboardingScreen(
          screenIndex: screenIndex,
          initialUrl: initialUrl,
          onMessage: onMessage,
        );
      case 3:
        return StitchNativeAuthScreen(
          initialUrl: initialUrl,
          onMessage: onMessage,
          hostMessages: _hostMessages.stream,
        );
      case 18:
        return const TodayScreen();
      default:
        return buildNativeOnboardingScreen(
          screenIndex: screenIndex,
          initialUrl: initialUrl,
          onMessage: onMessage,
        );
    }
  }

  @override
  void sendMessage(Map<String, dynamic> message) {
    if (!_hostMessages.isClosed) {
      _hostMessages.add(message);
    }
  }
}
