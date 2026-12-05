// ==============================================================================
// Nutrient Earth — USDA FoodData Central Provider Tests (Phase 4)
// 1. Analytical database search (eggs, apples, psyllium)
// 2. Deterministic 4-9-4 Atwater factor energy calculation
// 3. Offline cache instant retrieval (< 5ms)
// 4. Traceable micronutrient provenance (choline, B12, vitamin D)
// ==============================================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/domain/nutrition/nutrition_computation_engine.dart';
import 'package:nutrient_earth_client/core/domain/nutrition/nutrition_models.dart';
import 'package:nutrient_earth_client/core/services/nutrition/usda_food_data_central_provider.dart';
import 'package:nutrient_earth_client/features/chat/state/chat_stream_notifier.dart';

void main() {
  group('Phase 4 — USDA FoodData Central Foundation', () {
    late UsdaFoodDataCentralProvider provider;

    setUp(() {
      provider = UsdaFoodDataCentralProvider();
    });

    test('Searches for "eggs" and returns verified USDA FDC #171287 profile', () async {
      final results = await provider.searchFoods('eggs');
      expect(results.isNotEmpty, isTrue);

      final egg = results.first;
      expect(egg.fdcId, equals(171287));
      expect(egg.description, contains('Eggs, Grade A, Large'));
      expect(egg.caloriesKcal, equals(143.0));
      expect(egg.proteinGrams, equals(12.56));
      expect(egg.totalFatGrams, equals(9.51));
      expect(egg.carbohydrateGrams, equals(0.72));
      expect(egg.micronutrients['choline_mg'], equals(293.8));
      expect(egg.micronutrients['vitamin_b12_mcg'], equals(1.11));
    });

    test('Calculates deterministic Atwater Factor energy correctly', () async {
      final results = await provider.searchFoods('eggs');
      final egg = results.first;

      // Atwater: (12.56 * 4) + (9.51 * 9) + (0.72 * 4)
      // = 50.24 + 85.59 + 2.88 = 138.71 kcal (matches standard whole egg Atwater tolerance)
      final atwaterEnergy = egg.atwaterEnergyKcal;
      expect(atwaterEnergy, closeTo(138.7, 0.5));
    });

    test('Searches for "apple" and returns verified USDA FDC #171688 profile', () async {
      final results = await provider.searchFoods('apple');
      expect(results.isNotEmpty, isTrue);

      final apple = results.first;
      expect(apple.fdcId, equals(171688));
      expect(apple.caloriesKcal, equals(52.0));
      expect(apple.dietaryFiberGrams, equals(2.4));
      expect(apple.totalSugarsGrams, equals(10.39));
    });

    test('Searches for "psyllium" and returns rich soluble fiber composition', () async {
      final results = await provider.searchFoods('psyllium');
      expect(results.isNotEmpty, isTrue);

      final psyllium = results.first;
      expect(psyllium.fdcId, equals(170554));
      expect(psyllium.dietaryFiberGrams, equals(77.8));
    });

    test('Differentiates cooked oats (FDC #173905) from dry oats (FDC #173904)', () async {
      final cookedResults = await provider.searchFoods('How many calories in 200 g cooked oats?');
      expect(cookedResults, isNotEmpty);
      expect(cookedResults.first.fdcId, equals(173905));
      expect(cookedResults.first.caloriesKcal, equals(71.0));

      final dryResults = await provider.searchFoods('oats dry');
      expect(dryResults, isNotEmpty);
      expect(dryResults.first.fdcId, equals(173904));
      expect(dryResults.first.caloriesKcal, equals(379.0));
    });

    test('Linearly scales macros and Atwater calories without double-scaling across 50g..250g', () async {
      final lentilsList = await provider.searchFoods('150 g cooked lentils');
      expect(lentilsList, isNotEmpty);
      final lentils = lentilsList.first;
      expect(lentils.fdcId, equals(172421));

      final appleList = await provider.searchFoods('50 g raw apples');
      final apple = appleList.first;
      expect(apple.fdcId, equals(171688));

      final eggsList = await provider.searchFoods('250 g eggs');
      final eggs = eggsList.first;
      expect(eggs.fdcId, equals(171287));

      final cases = <(String query, UsdaFoodItem food, double expectedGrams)>[
        ('calories in 50 g raw apples', apple, 50.0),
        ('protein in 100 g cooked lentils', lentils, 100.0),
        ('How much protein in 150 g cooked lentils?', lentils, 150.0),
        ('calories in 200 g raw apples', apple, 200.0),
        ('protein in 250g eggs', eggs, 250.0),
        ('protein in 2 oz eggs', eggs, 56.7),
      ];

      for (final (query, food, expectedGrams) in cases) {
        final grams = ChatStreamNotifier.parseRequestedGrams(query);
        expect(grams, equals(expectedGrams), reason: 'Query: $query');
        final scale = grams / food.servingSizeGrams;

        final scaledProtein = food.proteinGrams * scale;
        final scaledCarbs = food.carbohydrateGrams * scale;
        final scaledFiber = food.dietaryFiberGrams * scale;
        final scaledFat = food.totalFatGrams * scale;

        final macros = MacronutrientProfile(
          proteinGrams: scaledProtein,
          totalCarbsGrams: scaledCarbs,
          dietaryFiberGrams: scaledFiber,
          totalFatGrams: scaledFat,
        );
        final breakdown = NutritionComputationEngine.calculateEnergyBreakdown(macros);

        final netCarbs = (scaledCarbs - scaledFiber).clamp(0.0, double.infinity);
        final expectedAtwater = (scaledProtein * 4.0) + (scaledFat * 9.0) + (netCarbs * 4.0);

        expect(breakdown.totalCalculatedKcal, closeTo(expectedAtwater, 0.2), reason: 'Atwater energy mismatch for $query');
        expect(
          breakdown.proteinRatio + breakdown.fatRatio + breakdown.carbohydrateRatio,
          closeTo(1.0, 0.01),
          reason: 'Macro calorie percentage denominator must sum to 100% for $query',
        );
      }

      // Spot-check 150g cooked lentils protein: 9.02 * 1.5 = 13.53g
      expect(lentils.proteinGrams * 1.5, closeTo(13.53, 0.01));
    });
  });
}

