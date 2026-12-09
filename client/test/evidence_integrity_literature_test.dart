import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_provider.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_router.dart';
import 'package:nutrient_earth_client/core/domain/evidence/scientific_evidence_contract.dart';
import 'package:nutrient_earth_client/core/domain/input_gateway/universal_input_descriptor.dart';
import 'package:nutrient_earth_client/core/services/acquisition/direct_acquisition_registry.dart';
import 'package:nutrient_earth_client/core/services/acquisition/direct_ayush_client.dart';
import 'package:nutrient_earth_client/core/services/acquisition/direct_europe_pmc_client.dart';
import 'package:nutrient_earth_client/core/services/acquisition/direct_openalex_client.dart';
import 'package:nutrient_earth_client/core/services/search/universal_intelligence_search_engine.dart';

class _CapturingProvider implements AIModelProvider {
  AIModelRequest? lastRequest;

  @override
  String get providerId => 'groq-cloud';

  @override
  String get modelName => 'qwen/qwen3.8-27b';

  @override
  bool get supportsMultimodal => false;

  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) async {
    lastRequest = request;
    return const AIModelResponse(
      answerText: 'Synthesis grounded in the retrieved reference material.',
      providerId: 'groq-cloud',
      modelName: 'qwen/qwen3.8-27b',
      latencyMs: 1,
      httpStatus: 200,
    );
  }
}

Map<String, dynamic> _epmcDoc(String pmid, String title, {bool retracted = false}) => {
      'id': pmid,
      'source': 'MED',
      'pmid': pmid,
      'doi': '10.1000/fixture.$pmid',
      'title': title,
      'abstractText': 'Fixture abstract for handler behavior testing.',
      'authorString': 'Fixture A, Fixture B',
      'journalTitle': 'Fixture Journal',
      'pubYear': '2025',
      'citedByCount': '0',
      'isOpenAccess': 'Y',
      'hasRetraction': retracted ? 'Y' : 'N',
      'pubType': 'journal article',
    };

void main() {
  group('ScientificSource humanness default', () {
    test('unknown design never defaults to human evidence', () {
      final direct = ScientificSource(
        title: 'Fixture',
        authorsOrJournal: 'Fixture',
        year: '2025',
        evidenceGrade: 'EuropePMC / PubMed Indexed Study',
      );
      expect(direct.isHumanTrial, isFalse);
      expect(direct.studyDesign, StudyDesignGrade.unspecified);

      final fromJson = ScientificSource.fromJson({'title': 'Fixture'});
      expect(fromJson.isHumanTrial, isFalse);
    });
  });

  group('Literature handler evidence integrity', () {
    test('retracted excluded, grounding forwarded, classification honest', () async {
      final epmeHttp = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'resultList': {
              'result': [
                _epmcDoc('99999001', 'Magnesium glycinate and sleep quality trial'),
                _epmcDoc('99999002', 'Dietary fibre and glycaemic control cohort'),
                _epmcDoc('99999003', 'Sleep duration and metabolic outcomes study'),
                _epmcDoc('99999009', 'RETRACTED fixture study on miracle cure', retracted: true),
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final failingHttp = MockClient((_) async => throw const SocketException('Offline'));
      final registry = DirectAcquisitionRegistry(
        europePmc: DirectEuropePmcClient(httpClient: epmeHttp),
        openAlex: DirectOpenAlexClient(httpClient: failingHttp),
        ayush: DirectAyushClient(httpClient: failingHttp),
      );
      final provider = _CapturingProvider();
      final engine = DefaultUniversalIntelligenceSearchEngine(
        acquisitionRegistry: registry,
        modelRouter: AIModelRouter(groqProvider: provider),
      );

      final res = await engine.executeSearch(
        inputDescriptor:
            UniversalInputDescriptor.fromText('Find current scientific evidence about dietary fibre.'),
      );

      // Retracted record excluded from citations presented to the user.
      final pmids = res.evidence.citations.map((c) => c.pmid).toList();
      expect(pmids, containsAll(<String?>['99999001', '99999002', '99999003']));
      expect(pmids, isNot(contains('99999009')));
      expect(
        res.evidence.citations.any((c) => c.title.contains('RETRACTED')),
        isFalse,
      );

      // Retrieved material travels as groundingContext (data), not embedded
      // in the system-prompt instruction; retracted title never reaches the model.
      final sent = provider.lastRequest!;
      expect(sent.groundingContext, contains('Magnesium glycinate and sleep quality trial'));
      expect(sent.groundingContext, isNot(contains('RETRACTED fixture')));
      expect(sent.systemPromptOverride ?? '', isNot(contains('Magnesium glycinate')));

      // Unknown-design live records are not presented as human/well-supported.
      expect(res.evidence.citations.every((c) => !c.isHumanTrial), isTrue);
      expect(res.evidence.classification, EvidenceClassification.limitedEvidence);
    });
  });
}
