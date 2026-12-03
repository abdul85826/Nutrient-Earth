import 'dart:io';

import 'package:nutrient_earth_client/core/domain/ai_gateway/model_router.dart';
import 'package:nutrient_earth_client/core/domain/input_gateway/universal_input_descriptor.dart';
import 'package:nutrient_earth_client/core/services/search/universal_intelligence_search_engine.dart';

void main() async {
  stdout.writeln('================================================================');
  stdout.writeln('NUTRIENT EARTH — LIVE END-TO-END PIPELINE ACCEPTANCE VERIFICATION');
  stdout.writeln('Connecting to live production AI endpoints with active credentials');
  stdout.writeln('================================================================\n');

  final router = AIModelRouter();
  final engine = DefaultUniversalIntelligenceSearchEngine(modelRouter: router);

  final testQueries = [
    'hi',
    'what is apple',
    'what is diabetes',
    'calculate my BMR: 30yo male, 80kg, 180cm',
    'does magnesium glycinate improve sleep?',
    'severe chest pain and trouble breathing',
  ];

  for (int i = 0; i < testQueries.length; i++) {
    final query = testQueries[i];
    stdout.writeln('----------------------------------------------------------------');
    stdout.writeln('TEST QUERY #${i + 1}: "$query"');
    stdout.writeln('----------------------------------------------------------------');

    final sw = Stopwatch()..start();
    try {
      final answer = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText(query),
      );
      sw.stop();

      stdout.writeln('RESPONSE TYPE: ${answer.responseType.name}');
      stdout.writeln('HERO ANSWER: ${answer.heroAnswer}');
      stdout.writeln('LATENCY: ${sw.elapsedMilliseconds} ms');
      stdout.writeln('VERIFIED CITATIONS: ${answer.evidence.citations.length}');
      if (answer.evidence.citations.isNotEmpty) {
        for (final c in answer.evidence.citations) {
          stdout.writeln('  - [${c.pmid ?? "DOI"}] ${c.title} (${c.authorsOrJournal}, ${c.year})');
        }
      }
      stdout.writeln('RESPONSE BLOCKS: ${answer.blocks.map((b) => b.blockType).join(", ")}');
      stdout.writeln('\nFULL DETAILED EXPLANATION:');
      stdout.writeln(answer.detailedExplanation);
      stdout.writeln('\n[STATUS]: SUCCESS - REAL PIPELINE DELIVERED\n');
    } catch (e, stack) {
      sw.stop();
      stdout.writeln('ERROR: $e');
      stdout.writeln('STACK: $stack');
      stdout.writeln('\n[STATUS]: FAILED\n');
    }
  }

  stdout.writeln('================================================================');
  stdout.writeln('ALL 6 LIVE QUERIES COMPLETED');
  stdout.writeln('================================================================');
}
