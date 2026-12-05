import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'core/config/app_config.dart';
import 'core/config/supabase_config.dart';
import 'core/design_system/theme.dart';
import 'core/services/profile_repository.dart';
import 'features/onboarding/data/onboarding_storage_service.dart';
import 'routing/app_router.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();

  try {
    await AppConfig.initialize();
  } catch (e) {
    debugPrint('[AppConfig] Initialization error: $e');
  }

  try {
    await SupabaseConfig.initialize();
    await SupabaseProfileRepository.initializeCurrentUserCache();
  } catch (e) {
    debugPrint('[SupabaseConfig] Initialization error: $e');
  }

  try {
    await OnboardingStorageService.initialize();
  } catch (e) {
    debugPrint('[OnboardingStorageService] Initialization error: $e');
  }

  runApp(const ProviderScope(child: NutrientEarthApp()));
}

class NutrientEarthApp extends ConsumerWidget {
  const NutrientEarthApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    return MaterialApp.router(
      title: 'Nutrient Earth',
      debugShowCheckedModeBanner: false,
      theme: NETheme.lightTheme,
      routerConfig: router,
    );
  }
}
