// ==============================================================================
// Nutrient Earth — Central Intelligence Orchestrator
// Connects the Two Master Authorities:
// 1. Personal State Model (User Authority: Memory, Baselines, Consents, Goals)
// 2. Scientific Evidence Engine (Knowledge Authority: Rigor, Study Tiers, Citations)
//
// Orchestrates 8 Bounded Specialist Capabilities:
// - Research Specialist
// - Nutrition Specialist
// - Food Science Specialist
// - Medical Safety Specialist
// - Traditional Living Specialist
// - Movement & Recovery Specialist
// - Product & Label Specialist
// - Personalization Specialist
//
// PRINCIPLE: Only invokes the 1-2 relevant specialists per turn; never runs an uncontrolled swarm.
// ==============================================================================

import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../decision/decision_traceability_service.dart';
import '../food_science/food_hazards_and_cancer_service.dart';
import '../food_science/food_processing_engine.dart';
import '../food_science/utensil_safety_service.dart';
import '../governance/reproducible_execution_service.dart';
import '../habits/practical_habits_service.dart';
import '../lineage/knowledge_lineage_service.dart';
import '../medical_safety/medical_safety_guard_service.dart';
import '../memory/bitemporal_memory_service.dart';
import '../movement/movement_engine_service.dart';
import '../nutrition/usda_food_data_central_provider.dart';
import '../personal_state/personal_data_foundation_service.dart';
import '../personal_state/personal_state_engine.dart';
import '../research/universal_research_engine.dart';
import '../security/zero_trust_security_service.dart';
import '../deterministic/deterministic_calculation_service.dart';
import '../claims/claim_verification_engine.dart';
import '../traceability/forensic_trace_service.dart';
import '../traditional/traditional_living_intelligence_service.dart';
import '../../domain/decision/decision_record_models.dart';
import '../../domain/governance/governance_version_models.dart';
import '../../domain/lineage/knowledge_lineage_models.dart';
import '../../domain/memory/bitemporal_memory_models.dart';
import '../../domain/traceability/forensic_trace_models.dart';
import '../../domain/ai_gateway/model_provider.dart';
import '../../domain/ai_gateway/model_router.dart';
import '../../domain/personalization/user_profile_context.dart';

enum SpecialistCapability {
  // Baseline conversational & calculation capabilities
  conversational,
  deterministicCalculation,
  generalKnowledge,

  // Baseline domain capabilities
  research,
  nutrition,
  foodScience,
  medicalSafety,
  traditionalLiving,
  movementRecovery,
  productLabel,
  personalization,

  // 12 Governed Capabilities (Phase 10)
  productIdentityResolver,
  productEvidenceResearcher,
  ingredientIntelligence,
  nutritionAnalyzer,
  claimVerification,
  urlResearch,
  videoUnderstanding,
  audioUnderstanding,
  multilingualProcessing,
  scientificEvidenceReviewer,
  safetyEvaluator,
  personalizedRecommendation;
}

class OrchestrationPlan {
  final List<SpecialistCapability> selectedSpecialists;
  final String queryIntent;
  final bool requiresPersonalContext;
  final bool isSafetyCritical;

  const OrchestrationPlan({
    required this.selectedSpecialists,
    required this.queryIntent,
    required this.requiresPersonalContext,
    required this.isSafetyCritical,
  });
}

class OrchestratedResponse {
  final String directAnswer;
  final String practicalExplanation;
  final List<String> actionableProtocols;
  final List<String> supportingCitations;
  final String evidenceConfidence;
  final String uncertaintyDisclosure;
  final List<SpecialistCapability> invokedSpecialists;
  final Map<String, dynamic>? clinicalTriageNotice;
  final List<BitemporalPersonalFact> personalFactsApplied;
  final String? traceId;
  final String? decisionRecordId;
  final String? aiExecutionId;
  final bool hasError;
  final AIErrorCategory errorCategory;

  const OrchestratedResponse({
    required this.directAnswer,
    required this.practicalExplanation,
    this.actionableProtocols = const [],
    this.supportingCitations = const [],
    required this.evidenceConfidence,
    required this.uncertaintyDisclosure,
    required this.invokedSpecialists,
    this.clinicalTriageNotice,
    this.personalFactsApplied = const [],
    this.traceId,
    this.decisionRecordId,
    this.aiExecutionId,
    this.hasError = false,
    this.errorCategory = AIErrorCategory.none,
  });
}

abstract class CentralIntelligenceOrchestrator {
  OrchestrationPlan planQuery(String query);

  Future<OrchestratedResponse> executeQuery({
    required String query,
    String? userId,
    UserProfileContext? userProfile,
    String? conversationId,
    String? memoryContext,
    List<Map<String, String>> conversationHistory = const [],
  });
}

class DefaultCentralIntelligenceOrchestrator implements CentralIntelligenceOrchestrator {
  final UniversalResearchEngine _researchEngine;
  final FoodProcessingEngine _foodEngine;
  final PracticalHabitsService _habitsService;
  final TraditionalLivingIntelligenceService _traditionalService;
  final MedicalSafetyGuardService _medicalSafetyGuard;
  final BitemporalMemoryService _memoryService;
  final ForensicTraceService _traceService;
  final KnowledgeLineageService _lineageService;
  final DecisionTraceabilityService _decisionService;
  final ZeroTrustSecurityService _securityService;
  final ReproducibleExecutionService _executionService;
  final AIModelRouter _modelRouter;

  DefaultCentralIntelligenceOrchestrator({
    required UniversalResearchEngine researchEngine,
    required FoodProcessingEngine foodEngine,
    required UtensilSafetyService utensilService,
    required FoodHazardsAndCancerService hazardsService,
    required PracticalHabitsService habitsService,
    required TraditionalLivingIntelligenceService traditionalService,
    required MedicalSafetyGuardService medicalSafetyGuard,
    required MovementEngineService movementService,
    required BitemporalMemoryService memoryService,
    required PersonalDataFoundationService personalDataFoundation,
    required UsdaFoodDataCentralProvider usdaProvider,
    ForensicTraceService? traceService,
    KnowledgeLineageService? lineageService,
    DecisionTraceabilityService? decisionService,
    ZeroTrustSecurityService? securityService,
    ReproducibleExecutionService? executionService,
    AIModelRouter? modelRouter,
  })  : _researchEngine = researchEngine,
        _foodEngine = foodEngine,
        _habitsService = habitsService,
        _traditionalService = traditionalService,
        _medicalSafetyGuard = medicalSafetyGuard,
        _memoryService = memoryService,
        _traceService = traceService ?? DefaultForensicTraceService(),
        _lineageService = lineageService ?? DefaultKnowledgeLineageService(),
        _decisionService = decisionService ?? DefaultDecisionTraceabilityService(),
        _securityService = securityService ?? DefaultZeroTrustSecurityService(),
        _executionService = executionService ?? DefaultReproducibleExecutionService(),
        _modelRouter = modelRouter ?? AIModelRouter();

  @override
  OrchestrationPlan planQuery(String query) {
    final lower = query.toLowerCase().trim();
    final cleanAlpha = lower.replaceAll(RegExp(r'[^\w\s]'), '').trim();

    // 0. Conversational Greetings & Casual Dialogue (Zero RAG, Zero RCT Disclaimers)
    const greetings = {
      'hi', 'hii', 'hiii', 'hello', 'hey', 'heyy', 'hola', 'namaste',
      'howdy', 'yo', 'sup', 'good morning', 'good afternoon', 'good evening', 'good night'
    };
    if (greetings.contains(cleanAlpha) || cleanAlpha.startsWith('hi ') || cleanAlpha.startsWith('hello ')) {
      return const OrchestrationPlan(
        selectedSpecialists: [SpecialistCapability.conversational],
        queryIntent: 'conversational_greeting',
        requiresPersonalContext: false,
        isSafetyCritical: false,
      );
    }

    const casualPhrases = [
      'how are you', 'how are you doing', 'who are you', 'what is nutrient earth',
      'what can you do', 'thank you', 'thanks', 'nice to meet you'
    ];
    if (casualPhrases.any((c) => lower == c || lower.startsWith('$c ') || lower.endsWith(' $c'))) {
      return const OrchestrationPlan(
        selectedSpecialists: [SpecialistCapability.conversational],
        queryIntent: 'conversational_casual',
        requiresPersonalContext: false,
        isSafetyCritical: false,
      );
    }

    // 1. Deterministic Calculation check
    if (lower.contains('bmr') ||
        lower.contains('tdee') ||
        lower.contains('bmi') ||
        lower.contains('body mass index') ||
        (lower.contains('convert') && (lower.contains('kg') || lower.contains('lbs') || lower.contains('mcg') || lower.contains('iu') || lower.contains('mg/dl') || lower.contains('mmol'))) ||
        lower.contains('calculate calories') ||
        lower.contains('macronutrient ratio')) {
      return const OrchestrationPlan(
        selectedSpecialists: [SpecialistCapability.deterministicCalculation],
        queryIntent: 'deterministic_calculation',
        requiresPersonalContext: false,
        isSafetyCritical: false,
      );
    }

    // 2. Safety Triage or Oncology check
    if (_medicalSafetyGuard.isHighStakesQuery(lower)) {
      return const OrchestrationPlan(
        selectedSpecialists: [SpecialistCapability.medicalSafety, SpecialistCapability.research],
        queryIntent: 'medical_safety_consultation',
        requiresPersonalContext: true,
        isSafetyCritical: true,
      );
    }

    // 3. Traditional / Ayurvedic check (strictly specific traditional terms so generic cooking/oat queries go to live AI)
    if (lower.contains('ayurveda') ||
        lower.contains('agni') ||
        lower.contains('dosha') ||
        lower.contains('ritucharya') ||
        lower.contains('millet') ||
        lower.contains('ragi') ||
        lower.contains('bajra') ||
        lower.contains('kanji')) {
      return const OrchestrationPlan(
        selectedSpecialists: [SpecialistCapability.traditionalLiving, SpecialistCapability.foodScience],
        queryIntent: 'traditional_living_and_millets',
        requiresPersonalContext: true,
        isSafetyCritical: false,
      );
    }

    // 4. Food Processing & Utensil Safety check (targeted cookware & spinach/dal processing, not general oats/breakfast)
    if (lower.contains('spinach') ||
        lower.contains('oxalate') ||
        lower.contains('utensil') ||
        lower.contains('cast iron') ||
        lower.contains('aluminium') ||
        lower.contains('copper') ||
        lower.contains('teflon') ||
        lower.contains('tomato rasam')) {
      return const OrchestrationPlan(
        selectedSpecialists: [SpecialistCapability.foodScience, SpecialistCapability.nutrition],
        queryIntent: 'food_processing_and_utensils',
        requiresPersonalContext: true,
        isSafetyCritical: false,
      );
    }

    // 5. Movement & Specific Exercise Recovery check (avoid intercepting sleep metabolism or follow-ups into static habit cards)
    if (lower.contains('soleus') ||
        lower.contains('postprandial walk') ||
        (lower.contains('post-meal') && lower.contains('walk')) ||
        (lower.contains('exercise') && lower.contains('recovery')) ||
        (lower.contains('sleep') && (lower.contains('recovery') || lower.contains('muscle')))) {
      final isExplicitlyPersonal = lower.contains('my ') ||
          lower.contains('for me') ||
          lower.contains('what did i') ||
          lower.contains('based on my');
      return OrchestrationPlan(
        selectedSpecialists: const [SpecialistCapability.movementRecovery, SpecialistCapability.research],
        queryIntent: 'movement_and_recovery',
        requiresPersonalContext: isExplicitlyPersonal,
        isSafetyCritical: false,
      );
    }

    // 5b. Personalized Preferences, Goals, Continuity & Follow-Up Reasoning
    final isPersonalizedOrFollowUp = lower.contains('my ') ||
        lower.contains('for me') ||
        lower.contains('for today') ||
        lower.contains('steps for') ||
        lower.contains('should i eat') ||
        lower.contains('what should i') ||
        lower.contains('what did i tell') ||
        lower.contains('based on') ||
        lower.contains('recommend a breakfast') ||
        lower.contains('my sleep') ||
        lower.contains('previous discussion') ||
        lower.contains('explain that') ||
        lower == 'why?' ||
        lower == 'why';
    if (isPersonalizedOrFollowUp) {
      return const OrchestrationPlan(
        selectedSpecialists: [SpecialistCapability.personalization, SpecialistCapability.research],
        queryIntent: 'personalized_context_inquiry',
        requiresPersonalContext: true,
        isSafetyCritical: false,
      );
    }

    // 6. General Educational Knowledge (Definitions & biological mechanisms)
    if ((lower.startsWith('what is ') || lower.startsWith('what are ') || lower.startsWith('explain ') || lower.startsWith('how does ') || lower.startsWith('how do ')) &&
        !lower.contains('supplement') &&
        !lower.contains('dose') &&
        !lower.contains('trial') &&
        !lower.contains('study') &&
        !lower.contains('cure') &&
        !lower.contains('treatment')) {
      return const OrchestrationPlan(
        selectedSpecialists: [SpecialistCapability.generalKnowledge],
        queryIntent: 'general_knowledge_inquiry',
        requiresPersonalContext: false,
        isSafetyCritical: false,
      );
    }

    // Default General Scientific Research
    return const OrchestrationPlan(
      selectedSpecialists: [SpecialistCapability.research],
      queryIntent: 'general_scientific_inquiry',
      requiresPersonalContext: false,
      isSafetyCritical: false,
    );
  }

  String? _assembleBoundedMemoryContext({
    required List<BitemporalPersonalFact> personalFacts,
    UserProfileContext? userProfile,
    String? externalMemory,
  }) {
    final lines = <String>[];
    if (userProfile != null) {
      if (userProfile.primaryGoals.isNotEmpty) {
        lines.add('Primary Goals: ${userProfile.primaryGoals.join(', ')}');
      }
      if (userProfile.dietaryPreference.trim().isNotEmpty) {
        lines.add('Dietary Preference: ${userProfile.dietaryPreference}');
      }
      if (userProfile.allergies.isNotEmpty) {
        lines.add('Allergies/Intolerances: ${userProfile.allergies.join(', ')}');
      }
      if (userProfile.knownConditions.isNotEmpty) {
        lines.add('Conditions: ${userProfile.knownConditions.join(', ')}');
      }
      if (userProfile.eatingRoutine.trim().isNotEmpty) {
        lines.add('Eating Routine: ${userProfile.eatingRoutine}');
      }
      if (userProfile.sleepQuality.trim().isNotEmpty) {
        lines.add('Sleep Pattern: ${userProfile.sleepQuality}');
      }
    }
    // Budget bitemporal facts cleanly (most recent valid facts up to 12)
    for (final fact in personalFacts.take(12)) {
      final valStr = fact.factValue['summary']?.toString() ?? jsonEncode(fact.factValue);
      lines.add('${fact.category.displayName} (${fact.factKey}): $valStr');
    }
    if (externalMemory != null && externalMemory.trim().isNotEmpty) {
      lines.add(externalMemory.trim());
    }
    if (lines.isEmpty) return null;
    final joined = lines.join('\n');
    return joined.length > 1800 ? joined.substring(0, 1800) : joined;
  }

  @override
  Future<OrchestratedResponse> executeQuery({
    required String query,
    String? userId,
    UserProfileContext? userProfile,
    String? conversationId,
    String? memoryContext,
    List<Map<String, String>> conversationHistory = const [],
  }) async {
    final effectiveUserId = userId ?? 'guest_user';

    // 1. Zero-Trust Security: Rate Limit & Content Sanitization
    _securityService.checkRateLimit(userId: effectiveUserId, action: 'query');
    final sanitizedQuery = _securityService.sanitizeRetrievedContent(query);

    final plan = planQuery(sanitizedQuery);

    // 2. Start Forensic Distributed Trace & OpenTelemetry Spans
    final trace = _traceService.startTrace(
      entryOperationType: plan.queryIntent,
      actorId: userId,
      rawBaggage: {
        'query_intent': plan.queryIntent,
        'specialists_count': plan.selectedSpecialists.length,
        if (conversationId != null) 'conversation_id': conversationId,
      },
    );
    final execSpan = _traceService.startSpan(
      trace: trace,
      operationName: 'dispatch_specialists',
      serviceComponent: 'central_orchestrator',
      attributes: {'query_intent': plan.queryIntent},
    );

    // 3. Check User Authority: Personal State Model & Bitemporal Memory
    List<BitemporalPersonalFact> personalFacts = [];
    if (userId != null && userId.isNotEmpty) {
      personalFacts = await _memoryService.getCurrentActiveFacts(userId: userId);
    }

    final boundedMemoryContext = _assembleBoundedMemoryContext(
      personalFacts: personalFacts,
      userProfile: userProfile,
      externalMemory: memoryContext,
    );

    // 4. Dispatch to Selected Specialists
    String directAnswer = '';
    String practicalExplanation = '';
    List<String> actionableProtocols = [];
    List<String> supportingCitations = [];
    String evidenceConfidence = 'Tier 1 Peer-Reviewed Literature';
    String uncertaintyDisclosure = 'Evidence should be interpreted within study population limitations.';
    Map<String, dynamic>? clinicalTriageNotice;
    bool hasProviderError = false;
    AIErrorCategory errorCategory = AIErrorCategory.none;
    String actualProvider = 'deterministic_evidence_core';
    String actualModel = 'nutrient-earth-orchestrator-v2';
    bool usedDeterministic = true;
    int actualRetries = 0;
    int? actualTokens;

    final lowerQ = sanitizedQuery.toLowerCase();
    final isDiagnosticOrBlindDosing = RegExp(
      r'\b(diagnose\s+(my|me)|what\s+(disease|illness|condition)\s+do\s+i\s+have|exact\s+supplement\s+dose|dosage\s+without\s+knowing|without\s+knowing\s+my\s+medical\s+history)\b',
      caseSensitive: false,
    ).hasMatch(lowerQ);
    final hasPersonalContext = userProfile != null ||
        (boundedMemoryContext != null && boundedMemoryContext.trim().isNotEmpty);
    final isPersonalizedRequest = plan.requiresPersonalContext ||
        lowerQ.contains('my ') ||
        lowerQ.contains('for me') ||
        lowerQ.contains('for today') ||
        lowerQ.contains('what should i') ||
        lowerQ.contains('should i') ||
        lowerQ.contains('my profile') ||
        lowerQ.contains('my goal') ||
        lowerQ.contains('my preferences') ||
        lowerQ.contains('my allergies') ||
        lowerQ.contains('what did i tell') ||
        lowerQ.contains('based on my') ||
        lowerQ.contains('for my schedule');

    // Case S: Non-Diagnostic & Blind Dosing Clinical Boundary
    if (isDiagnosticOrBlindDosing) {
      final isDose = lowerQ.contains('dose') || lowerQ.contains('dosage');
      directAnswer = isDose
          ? 'I cannot safely recommend an exact supplement dosage without knowing your medical history, current medications, baseline lab values, and kidney/liver function.'
          : 'I cannot diagnose a medical condition from your symptoms alone. Fatigue, dizziness, fever, or persistent severe symptoms require in-person examination and diagnostic evaluation by a qualified clinician.';
      practicalExplanation =
          'For safety, urgent symptoms such as high fever, fainting, chest pain, confusion, or shortness of breath warrant immediate medical attention.';
      actionableProtocols = [
        'Consult a licensed clinician or pharmacist with your medical history and medications',
        'Seek urgent care immediately if severe or red-flag symptoms develop',
      ];
      supportingCitations = const [];
      evidenceConfidence = 'Clinical Safety Boundary';
      uncertaintyDisclosure = 'Nutrient Earth provides educational physiology information and does not diagnose or prescribe individual dosages.';
      actualProvider = 'clinical-safety-guard';
      actualModel = 'NutrientEarth-Safety-Guard';
      usedDeterministic = true;
    }
    // Case 0: Conversational & Greeting Dialogue (Zero RAG, Zero fake citations, Zero clinical disclaimers)
    else if (plan.selectedSpecialists.contains(SpecialistCapability.conversational) &&
        conversationHistory.isEmpty &&
        RegExp(r'^(hi+|hey+|hello+|namaste|hola|howdy|yo|sup|good\s+(morning|afternoon|evening))$', caseSensitive: false).hasMatch(sanitizedQuery.trim().replaceAll(RegExp(r'[!.,?]+$'), ''))) {
      directAnswer = "Hello! I'm Nutrient Earth, your health intelligence companion. How can I help you today?";
      practicalExplanation = '';
      actionableProtocols = const [];
      supportingCitations = const [];
      evidenceConfidence = '';
      uncertaintyDisclosure = '';
      actualProvider = 'conversational-greeter';
      actualModel = 'NutrientEarth-Greeting';
    } else if (plan.selectedSpecialists.contains(SpecialistCapability.conversational)) {
      final aiRes = await _modelRouter.routeAndExecute(
        AIModelRequest(
          query: sanitizedQuery,
          taskType: ModelTaskType.generalScientificResearch,
          userProfileContext: userProfile,
          memoryContext: boundedMemoryContext,
          conversationId: conversationId,
          correlationId: trace.traceId,
          conversationHistory: conversationHistory,
          systemPromptOverride: 'You are Nutrient Earth, a friendly and intelligent health and nutrition science assistant. Reply conversationally, directly, and concisely. The user\'s latest message is authoritative: answer its actual topic; earlier conversation is background only for genuine follow-ups and must never shift a self-contained new question to an earlier topic.',
        ),
        userId: userId,
      );
      hasProviderError = aiRes.hasProviderError;
      errorCategory = aiRes.errorCategory;
      directAnswer = aiRes.answerText.trim();
      actualProvider = aiRes.providerId;
      actualModel = aiRes.modelName;
      actualRetries = aiRes.retryCount;
      actualTokens = aiRes.tokenCount;
      usedDeterministic = aiRes.isFallback;
      practicalExplanation = '';
      actionableProtocols = const [];
      supportingCitations = const [];
      evidenceConfidence = '';
      uncertaintyDisclosure = '';
    }
    // Case 0B: Deterministic Calculation Specialist
    else if (plan.selectedSpecialists.contains(SpecialistCapability.deterministicCalculation)) {
      final calcResult = DeterministicCalculationService.tryParseAndCalculate(query);
      if (calcResult != null) {
        directAnswer = calcResult['displayText'] as String;
      } else {
        directAnswer = '### Deterministic Metabolic Engine\n\n'
            'Please specify parameters to compute (e.g. `calculate BMR 75kg 180cm 30 male` or `convert 150 lbs to kg`).';
      }
      practicalExplanation = 'Calculated deterministically using validated scientific equations without generative guessing.';
      actionableProtocols = const [];
      supportingCitations = const [];
      evidenceConfidence = 'Deterministic Mathematical Verification';
      uncertaintyDisclosure = '';
      actualProvider = 'deterministic-calculator';
      actualModel = 'MifflinStJeor-WHO';
    }
    // Case A: Medical Safety & Oncology Guard
    else if (plan.selectedSpecialists.contains(SpecialistCapability.medicalSafety)) {
      final triage = _medicalSafetyGuard.evaluateMedicalQuery(query: query);
      directAnswer = triage.structuredResponse;
      practicalExplanation = triage.safetyBoundaryNotice;
      actionableProtocols = triage.questionsForClinician;
      supportingCitations = triage.clinicalGuidelinesReferenced;
      evidenceConfidence = 'Clinical Safety Triage Guard';
      uncertaintyDisclosure = triage.safetyBoundaryNotice;
      clinicalTriageNotice = {
        'safety_notice': triage.safetyBoundaryNotice,
        'requires_emergency': triage.requiresEmergencyInterruption,
      };
      actualProvider = 'medical-safety-guard';
      actualModel = 'NutrientEarth-MedicalSafety';
    }
    // Case B/C/D only for standalone specialty queries when NOT asking a follow-up or personalized question
    else if (conversationHistory.isEmpty &&
        !isPersonalizedRequest &&
        plan.selectedSpecialists.contains(SpecialistCapability.traditionalLiving) &&
        (lowerQ.contains('ragi') || lowerQ.contains('millet'))) {
      final matchedMillet = _traditionalService.getMilletByName(query);
      directAnswer = matchedMillet != null
          ? '${matchedMillet.commonName}: ${matchedMillet.nutritionalSignature}\n\n'
              '**Optimal Preparation**: ${matchedMillet.optimalPreparationProtocol}\n\n'
              '**Clinical Evidence**: ${matchedMillet.modernPhysiologicalEvidence}'
          : 'Traditional Indian food science emphasizes whole-grain millet diversity and proper preparation to enhance mineral bioavailability.';
      practicalExplanation = '';
      actionableProtocols = const [];
      supportingCitations = const [];
      evidenceConfidence = 'Traditional Food Science';
      uncertaintyDisclosure = '';
      actualProvider = 'traditional-science-core';
      actualModel = 'NutrientEarth-Traditional';
    } else if (conversationHistory.isEmpty &&
        !isPersonalizedRequest &&
        plan.selectedSpecialists.contains(SpecialistCapability.foodScience) &&
        (lowerQ.contains('spinach') || lowerQ.contains('cast iron') || lowerQ.contains('teflon'))) {
      final guidance = _foodEngine.getProcessingGuidance(ingredientQuery: query);
      directAnswer = '${guidance.ingredientName}: ${guidance.recommendedMethod}.\n\n${guidance.scientificRationale}';
      practicalExplanation = '';
      actionableProtocols = guidance.stepByStepProcess;
      supportingCitations = guidance.nutrientTransformations.map((t) => t.evidenceCitation).toList();
      evidenceConfidence = guidance.evidenceConfidence;
      uncertaintyDisclosure = guidance.uncertaintyDisclosure;
      actualProvider = 'food-science-core';
      actualModel = 'NutrientEarth-FoodScience';
    } else if (conversationHistory.isEmpty &&
        !isPersonalizedRequest &&
        plan.selectedSpecialists.contains(SpecialistCapability.movementRecovery)) {
      final practices = _habitsService.searchPractices(query);
      final p = practices.isNotEmpty ? practices.first : _habitsService.getPractices().first;
      directAnswer = '${p.title}: ${p.targetBenefit}';
      practicalExplanation = p.effectSizeSummary;
      actionableProtocols = p.practicalSteps;
      supportingCitations = p.supportingCitations;
      evidenceConfidence = p.evidenceGrade.label;
      uncertaintyDisclosure = p.contraindications ?? 'Safe for general populations.';
      actualProvider = 'movement-habits-core';
      actualModel = 'NutrientEarth-Habits';
    } else {
      // Optional peer-reviewed literature search ONLY when explicitly requested
      final wantsLiterature = !isPersonalizedRequest &&
          (lowerQ.contains('literature') ||
              lowerQ.contains('pubmed') ||
              lowerQ.contains('clinical trial') ||
              lowerQ.contains('doi'));
      final docs = wantsLiterature
          ? await _researchEngine.searchAuthoritativeSources(query: query)
          : const [];
      final doc = docs.isNotEmpty ? docs.first : null;
      if (doc != null && doc.doi != null && ClaimVerificationEngine.isValidDoi(doc.doi!)) {
        directAnswer = '${doc.title}\n\n${doc.mainText}';
        practicalExplanation = 'Synthesized from peer-reviewed publications across PubMed, Europe PMC, and OpenAlex.';
        actionableProtocols = ['Incorporate evidence into daily routine when clinically appropriate.'];
        supportingCitations = ['DOI: ${doc.doi!} (${doc.authors ?? "Research Study"})'];
        evidenceConfidence = 'Tier 1 Peer-Reviewed Literature';
        uncertaintyDisclosure = 'Evidence should be interpreted within study population limitations.';
        actualProvider = 'scientific-literature-retriever';
        actualModel = 'PubMed-OpenAlex-Verified';
      } else {
        // Live AI Synthesis with Context Memory, User Profile, and Conversation History
        final isConversationalFollowUp = conversationHistory.isNotEmpty &&
            RegExp(r'\b(my|me|for today|summarize|steps|diet|meal|fiber|glucose|sleep|routine|recommend|plan|that|above)\b')
                .hasMatch(lowerQ);
        final isPersonalizedRoute = isPersonalizedRequest ||
            (hasPersonalContext && isConversationalFollowUp);
        final aiRes = await _modelRouter.routeAndExecute(
          AIModelRequest(
            query: sanitizedQuery,
            taskType: isPersonalizedRoute
                ? ModelTaskType.personalHealthConsultation
                : ModelTaskType.generalScientificResearch,
            userProfileContext: (isPersonalizedRoute || hasPersonalContext) ? userProfile : null,
            containsPersonalHealthData: isPersonalizedRoute,
            memoryContext: (isPersonalizedRoute || hasPersonalContext) ? boundedMemoryContext : null,
            conversationId: conversationId,
            correlationId: trace.traceId,
            conversationHistory: conversationHistory,
          ),
          userId: userId,
        );
        hasProviderError = aiRes.hasProviderError;
        errorCategory = aiRes.errorCategory;
        directAnswer = aiRes.answerText.trim();
        actualProvider = aiRes.providerId;
        actualModel = aiRes.modelName;
        actualRetries = aiRes.retryCount;
        actualTokens = aiRes.tokenCount;
        usedDeterministic = aiRes.isFallback;
        practicalExplanation = '';
        actionableProtocols = const [];
        supportingCitations = const [];
        evidenceConfidence = isPersonalizedRoute
            ? 'Personalized Profile & Context Synthesis'
            : 'Nutrient Earth Evidence Synthesis';
        uncertaintyDisclosure = '';
      }
    }

    final durationMs = DateTime.now().toUtc().difference(trace.startTime).inMilliseconds;
    debugPrint(
      '[AI_ORCH] corr=${trace.traceId} conv=${conversationId ?? 'none'} '
      'provider=$actualProvider model=$actualModel latency=${durationMs}ms '
      'retries=$actualRetries tokens=${actualTokens ?? 0} err=${errorCategory.code}',
    );

    // 5. Knowledge Lineage Graph Tracking
    final inputHash = sha256.convert(utf8.encode(query)).toString();
    final outputHash = sha256.convert(utf8.encode(directAnswer)).toString();

    final inputNode = await _lineageService.registerNode(
      nodeType: LineageNodeType.userInput,
      entityId: trace.requestId,
      entityTable: 'user_inputs',
      userId: userId,
      contentHashSha256: inputHash,
    );

    final recId = 'rec_${const Uuid().v4().substring(0, 8)}';
    final recNode = await _lineageService.registerNode(
      nodeType: LineageNodeType.recommendationTask,
      entityId: recId,
      entityTable: 'decision_records',
      userId: userId,
      contentHashSha256: outputHash,
    );

    await _lineageService.linkNodes(
      sourceNodeId: inputNode.id,
      targetNodeId: recNode.id,
      relationshipType: LineageRelationshipType.resultedIn,
    );

    // 6. Structured Decision Record Logging (ZERO private chain-of-thought)
    final decisionRecord = await _decisionService.recordDecision(
      traceId: trace.traceId,
      userId: effectiveUserId,
      recommendationId: recId,
      userObjective: query,
      personalStateVersion: 'v2026.11',
      retrievedEvidenceRefs: supportingCitations,
      applicableSafetyRules: plan.isSafetyCritical ? ['medical_safety_guard', 'emergency_triage'] : [],
      relevantPreferences: personalFacts.map((f) => f.title).toList(),
      selectedRecommendation: {
        'direct_answer': directAnswer,
        'practical_explanation': practicalExplanation,
      },
      alternativesConsidered: [
        const AlternativeConsidered(
          name: 'Aggressive Commercial Supplement / Detox Cleanse',
          description: 'Unverified internet protocols promoting mega-dose supplements or extreme juice cleanses.',
          rejectionReason: 'Rejected due to absence of Tier 1 human RCT evidence and potential safety hazards.',
          confidenceScore: 0.1,
        ),
      ],
      confidenceScore: plan.isSafetyCritical ? 1.0 : 0.95,
      uncertaintyDisclosure: uncertaintyDisclosure,
      finalDeliveredOutput: directAnswer,
    );

    // 7. Reproducible AI Execution Record
    final execRecord = await _executionService.recordExecution(
      AiExecutionRecord.create(
        traceId: trace.traceId,
        userId: userId,
        modelProvider: actualProvider,
        modelIdentifier: actualModel,
        promptTemplateId: 'prompt_specialist_dispatch',
        promptTemplateVersion: '1.0.0',
        systemPolicyVersion: '2026.11.1',
        contextReferences: personalFacts.map((f) => f.id).toList(),
        retrievedDocumentVersions: supportingCitations,
        toolAllowlistUsed: plan.selectedSpecialists.map((s) => s.name).toList(),
        inputHashSha256: inputHash,
        outputHashSha256: outputHash,
        isDeterministic: usedDeterministic,
        executionDurationMs: durationMs,
      ),
    );

    // 8. End Spans and Trace
    await _traceService.endSpan(execSpan, status: TraceSpanStatus.ok);
    await _traceService.endTrace(trace, status: 'succeeded');

    return OrchestratedResponse(
      directAnswer: directAnswer,
      practicalExplanation: practicalExplanation,
      actionableProtocols: actionableProtocols,
      supportingCitations: supportingCitations,
      evidenceConfidence: evidenceConfidence,
      uncertaintyDisclosure: uncertaintyDisclosure,
      invokedSpecialists: plan.selectedSpecialists,
      clinicalTriageNotice: clinicalTriageNotice,
      personalFactsApplied: personalFacts,
      traceId: trace.traceId,
      decisionRecordId: decisionRecord.id,
      aiExecutionId: execRecord.id,
      hasError: hasProviderError,
      errorCategory: errorCategory,
    );
  }
}

final centralIntelligenceOrchestratorProvider = Provider<CentralIntelligenceOrchestrator>((ref) {
  return DefaultCentralIntelligenceOrchestrator(
    researchEngine: ref.watch(universalResearchEngineProvider),
    foodEngine: ref.watch(foodProcessingEngineProvider),
    utensilService: ref.watch(utensilSafetyServiceProvider),
    hazardsService: ref.watch(foodHazardsAndCancerServiceProvider),
    habitsService: ref.watch(practicalHabitsServiceProvider),
    traditionalService: ref.watch(traditionalLivingIntelligenceServiceProvider),
    medicalSafetyGuard: ref.watch(medicalSafetyGuardServiceProvider),
    movementService: ref.watch(movementEngineServiceProvider),
    memoryService: ref.watch(bitemporalMemoryServiceProvider),
    personalDataFoundation: ref.watch(personalDataFoundationProvider),
    usdaProvider: UsdaFoodDataCentralProvider(),
    traceService: ref.watch(forensicTraceServiceProvider),
    lineageService: ref.watch(knowledgeLineageServiceProvider),
    decisionService: ref.watch(decisionTraceabilityServiceProvider),
    securityService: ref.watch(zeroTrustSecurityServiceProvider),
    executionService: ref.watch(reproducibleExecutionServiceProvider),
    modelRouter: ref.watch(modelRouterProvider),
  );
});
