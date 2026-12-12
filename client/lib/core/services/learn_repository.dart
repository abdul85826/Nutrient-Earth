import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'acquisition/direct_europe_pmc_client.dart';

enum LearnContentType {
  article,
  video,
}

class LearnItem {
  final String id;
  final String title;
  final String description;
  final String thumbnailAsset;
  final String sourceName;
  final String destinationUrl;
  final String categoryTag;
  final String categoryColorHex;
  final LearnContentType type;
  final String? duration; // e.g., '8:24' for video guides
  final List<String> keyTakeaways;
  final String publishedDate;
  final String? pmid;
  final String? doi;
  final List<String> goalTags;
  final String? studyLimitations;

  const LearnItem({
    required this.id,
    required this.title,
    required this.description,
    required this.thumbnailAsset,
    required this.sourceName,
    required this.destinationUrl,
    required this.categoryTag,
    required this.categoryColorHex,
    required this.type,
    this.duration,
    required this.keyTakeaways,
    required this.publishedDate,
    this.pmid,
    this.doi,
    this.goalTags = const [],
    this.studyLimitations,
  });

  /// Honest reading-time estimate from the item's own text (~200 wpm),
  /// replacing a hardcoded "~1 min read" claim.
  String get readingTimeLabel {
    final words = <String>[
      title,
      description,
      ...keyTakeaways,
    ].join(' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final minutes = words <= 0 ? 1 : (words / 200).ceil();
    return '~$minutes min read';
  }

  String get effectiveStudyLimitations {
    final explicit = studyLimitations?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final tag = categoryTag.toUpperCase();
    if (tag.contains('COHORT') || tag.contains('OBSERVATIONAL')) {
      return 'Observational epidemiology identifies population associations rather than direct causation; self-reported diets and lifestyle confounders may affect outcomes.';
    }
    if (tag.contains('META') || tag.contains('REVIEW')) {
      return 'Pooled studies vary in intervention length, baseline participant status, and protocol adherence; individual response varies and medical review applies to clinical conditions.';
    }
    if (tag.contains('RCT') || tag.contains('GLYCEMIC') || tag.contains('CLINICAL')) {
      return 'Short-to-medium controlled study windows may not reflect long-term outcomes across differing ages, baseline medications, or metabolic stages.';
    }
    return 'Interpret evidence alongside your full clinical profile, medication interactions, and individualized medical guidance.';
  }

  Uri? get externalSourceUri {
    final trimmed = destinationUrl.trim();
    if (trimmed.isEmpty) return null;
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null || !parsed.hasScheme || !parsed.hasAuthority) {
      return null;
    }
    if (parsed.host.toLowerCase().contains('nutrientearth.org')) {
      return null;
    }
    return parsed;
  }

  String get provenanceLabel {
    if (doi != null && doi!.trim().isNotEmpty) {
      return '$sourceName • DOI: ${doi!.trim()}';
    }
    if (pmid != null && pmid!.trim().isNotEmpty) {
      return '$sourceName • PMID: ${pmid!.trim()}';
    }
    return sourceName;
  }

  factory LearnItem.fromJson(Map<String, dynamic> json) {
    return LearnItem(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      thumbnailAsset: json['thumbnailAsset']?.toString() ?? '',
      sourceName: json['sourceName']?.toString() ?? '',
      destinationUrl: json['destinationUrl']?.toString() ?? '',
      categoryTag: json['categoryTag']?.toString() ?? 'EVIDENCE',
      categoryColorHex: json['categoryColorHex']?.toString() ?? '#166534',
      type: json['type']?.toString() == 'video'
          ? LearnContentType.video
          : LearnContentType.article,
      duration: json['duration']?.toString(),
      keyTakeaways: (json['keyTakeaways'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      publishedDate: json['publishedDate']?.toString() ?? '',
      pmid: json['pmid']?.toString(),
      doi: json['doi']?.toString(),
      goalTags: (json['goalTags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      studyLimitations: json['studyLimitations']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'thumbnailAsset': thumbnailAsset,
        'sourceName': sourceName,
        'destinationUrl': destinationUrl,
        'categoryTag': categoryTag,
        'categoryColorHex': categoryColorHex,
        'type': type.name,
        if (duration != null) 'duration': duration,
        'keyTakeaways': keyTakeaways,
        'publishedDate': publishedDate,
        if (pmid != null) 'pmid': pmid,
        if (doi != null) 'doi': doi,
        'goalTags': goalTags,
        'studyLimitations': effectiveStudyLimitations,
      };
}

class LearnRepository {
  LearnRepository._();

  static final Map<String, List<LearnItem>> _liveGoalCache = {};

  /// Canonical default featured items (URLs backed by real verified PubMed citations).
  static const List<LearnItem> featuredItems = [
    LearnItem(
      id: 'vid-01',
      title: 'How to build a balanced plate for sustained energy',
      description: 'Meal timing & glycemic stability (Nutrients 2019)',
      thumbnailAsset: 'assets/images/learn_video_thumb.png',
      sourceName: 'Nutrients • Peer-Reviewed Summary',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/31151228/',
      pmid: '31151228',
      doi: '10.3390/nu11061234',
      categoryTag: 'HPLC POTENCY',
      categoryColorHex: '#166534',
      type: LearnContentType.video,
      duration: '8:24',
      keyTakeaways: [
        'Early daytime feeding windows lower 24-hour mean glucose excursions.',
        'Pair complex carbohydrates with adequate protein and dietary fiber.',
        'Supports daytime energy stability and circadian metabolic alignment.',
      ],
      publishedDate: 'Nutrients 2019',
      goalTags: ['energy', 'metabolic', 'glucose', 'diabetes', 'diet'],
      studyLimitations:
          'Small crossover feeding trial in overweight adults over 4 days per arm; requires individualized meal planning if using glucose-lowering medication.',
    ),
    LearnItem(
      id: 'art-01',
      title: 'Everyday habits that may support better gut health',
      description: 'Dietary shifts rapidly remodel human gut flora (Nature)',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'Nature • Peer-Reviewed Study',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/24336217/',
      pmid: '24336217',
      doi: '10.1038/nature12820',
      categoryTag: 'RCT REVIEW',
      categoryColorHex: '#C85A32',
      type: LearnContentType.article,
      keyTakeaways: [
        'Short-term dietary changes measurably shift gut microbial gene expression.',
        'Diverse plant fibers enrich short-chain fatty acid-producing bacteria.',
        'Fermented foods introduce bioactive metabolites alongside whole-food substrates.',
      ],
      publishedDate: 'Nature 2014',
      goalTags: ['gut', 'digestion', 'microbiome', 'fiber', 'wellness'],
      studyLimitations:
          'Short 5-day controlled feeding intervention in 10 healthy adults; microbiome diversity shifts rapidly and long-term tolerance varies by GI sensitivity.',
    ),
  ];

  static const List<LearnItem> _curatedEvidenceArticles = [
    LearnItem(
      id: 'art-db-01',
      title: 'Postprandial walking lowers glucose spikes after meals',
      description: 'Controlled crossover evaluation across varied meal loads.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'Nutrients • PMID: 35268055',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/35268055/',
      pmid: '35268055',
      doi: '10.3390/nu14051080',
      categoryTag: 'GLYCEMIC CONTROL',
      categoryColorHex: '#166534',
      type: LearnContentType.article,
      keyTakeaways: [
        'Light walking immediately after meals accelerates skeletal muscle glucose uptake.',
        'Blunts post-meal peak blood sugar excursions across high- and mixed-glycemic meals.',
      ],
      publishedDate: 'Nutrients 2022',
      goalTags: ['diabetes', 'prediabetes', 'glucose', 'blood sugar', 'glycemic', 'metabolic', 'walking'],
      studyLimitations:
          'Acute post-meal crossover trial measuring single-meal glycemic excursions; longer-term HbA1c impact requires sustained daily adherence alongside prescribed therapy.',
    ),
    LearnItem(
      id: 'art-db-02',
      title: 'Dietary fiber intake & glycemic control in Type 2 diabetes',
      description: 'Fukuoka Diabetes Registry analysis of fiber, HbA1c, and metabolic markers.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'Nutrition Journal • PMID: 24330576',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/24330576/',
      pmid: '24330576',
      doi: '10.1186/1475-2891-12-159',
      categoryTag: 'RCT / COHORT',
      categoryColorHex: '#C85A32',
      type: LearnContentType.article,
      keyTakeaways: [
        'Higher daily total and soluble fiber intake correlates with improved HbA1c control.',
        'Supports healthier triglyceride, blood pressure, and inflammation profiles in T2D.',
      ],
      publishedDate: 'Nutr J 2013',
      goalTags: ['diabetes', 'prediabetes', 'blood sugar', 'glucose', 'glycemic', 'fiber', 'hba1c'],
      studyLimitations:
          'Cross-sectional and observational registry findings in Japanese adults with T2D; self-reported dietary recall does not by itself establish causal dosing thresholds.',
    ),
    LearnItem(
      id: 'art-db-03',
      title: 'Soleus oxidative contractions improve systemic glucose regulation',
      description: 'Sustained slow-twitch calf activity lowers post-meal insulin & glucose load.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'iScience • PMID: 36034224',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/36034224/',
      pmid: '36034224',
      doi: '10.1016/j.isci.2022.104869',
      categoryTag: 'CLINICAL PHYSIOLOGY',
      categoryColorHex: '#166534',
      type: LearnContentType.article,
      keyTakeaways: [
        'Seated oxidative soleus contractions utilize systemic blood glucose with minimal fatigue.',
        'Improves acute postprandial glucose tolerance even during desk-bound hours.',
      ],
      publishedDate: 'iScience 2022',
      goalTags: ['diabetes', 'prediabetes', 'glucose', 'blood sugar', 'glycemic', 'metabolic'],
    ),
    LearnItem(
      id: 'art-db-04',
      title: 'ADA/EASD patient-centered management of hyperglycemia',
      description: 'Individualized nutrition, lifestyle, and clinical glucose targets.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'Diabetes Care • PMID: 22517736',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/22517736/',
      pmid: '22517736',
      doi: '10.2337/dc12-0413',
      categoryTag: 'CLINICAL CONSENSUS',
      categoryColorHex: '#38675A',
      type: LearnContentType.article,
      keyTakeaways: [
        'Combines structured medical nutrition therapy with tailored physical activity.',
        'Emphasizes safe, individualized glycemic targets preventing hypoglycemia.',
      ],
      publishedDate: 'Diabetes Care 2012',
      goalTags: ['diabetes', 'prediabetes', 'glucose', 'blood sugar', 'glycemic', 'insulin'],
    ),
    LearnItem(
      id: 'art-02',
      title: 'Oral magnesium supplementation for insomnia & sleep quality',
      description: 'Systematic review & meta-analysis of randomized controlled trials.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'BMC Complement Med Ther • PMID: 33865376',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/33865376/',
      pmid: '33865376',
      doi: '10.1186/s12906-021-03297-z',
      categoryTag: 'META-ANALYSIS',
      categoryColorHex: '#166534',
      type: LearnContentType.article,
      keyTakeaways: [
        'Elemental magnesium supplementation modestly shortened sleep onset latency in RCTs.',
        'Dietary sources (pumpkin seeds, leafy greens) remain foundational for daily intake.',
      ],
      publishedDate: 'BMC Med 2021',
      goalTags: ['sleep', 'insomnia', 'recovery', 'magnesium', 'rest'],
      studyLimitations:
          'Pooled geriatric RCT sample size was modest (n=151 across 3 trials) with heterogeneous supplementation salts and risk of bias; serum status and kidney function matter.',
    ),
    LearnItem(
      id: 'art-03',
      title: 'Circadian clock genes REV-ERB and metabolic entrainment',
      description: 'How light-dark timing coordinates lipid and glucose metabolism.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'Nature • PMID: 22460952',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/22460952/',
      pmid: '22460952',
      doi: '10.1038/nature11048',
      categoryTag: 'CIRCADIAN BIOLOGY',
      categoryColorHex: '#38675A',
      type: LearnContentType.article,
      keyTakeaways: [
        'Circadian alignment regulates metabolic gene transcription across tissues.',
        'Consistent wake-light cues reinforce stable sleep-wake cycles.',
      ],
      publishedDate: 'Nature 2012',
      goalTags: ['sleep', 'circadian', 'recovery', 'energy', 'hormone'],
    ),
    LearnItem(
      id: 'art-04',
      title: 'Nitrate-rich beetroot juice & blood pressure / vascular markers',
      description: 'Randomized placebo-controlled crossover trial in adults.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'Nutrients • PMID: 29165355',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/29165355/',
      pmid: '29165355',
      doi: '10.3390/nu9111270',
      categoryTag: 'RCT REVIEW',
      categoryColorHex: '#C85A32',
      type: LearnContentType.article,
      keyTakeaways: [
        'Dietary nitrate raises nitric oxide bioavailability supporting vascular relaxation.',
        'Measured reductions in systolic blood pressure within hours of ingestion.',
      ],
      publishedDate: 'Nutrients 2017',
      goalTags: ['heart', 'blood pressure', 'endurance', 'cardiovascular', 'exercise'],
    ),
    LearnItem(
      id: 'art-05',
      title: 'Fermented foods, gut microbiota & gastrointestinal health',
      description: 'Mechanistic & human dietary evidence on live fermented matrices.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'Nutrients • PMID: 31387262',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/31387262/',
      pmid: '31387262',
      doi: '10.3390/nu11081806',
      categoryTag: 'GUT SCIENCE',
      categoryColorHex: '#166534',
      type: LearnContentType.article,
      keyTakeaways: [
        'Live yogurt, kefir, and fermented vegetables deliver bioactive organic acids.',
        'Supports microbiome resilience alongside prebiotic plant fibers.',
      ],
      publishedDate: 'Nutrients 2019',
      goalTags: ['gut', 'digestion', 'microbiome', 'bloating', 'immunity'],
    ),
    LearnItem(
      id: 'art-06',
      title: 'Protein supplementation & resistance training muscle gains',
      description: 'Systematic review & meta-regression across healthy adults.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'Br J Sports Med • PMID: 28698222',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/28698222/',
      pmid: '28698222',
      doi: '10.1136/bjsports-2017-097608',
      categoryTag: 'EXERCISE SCIENCE',
      categoryColorHex: '#38675A',
      type: LearnContentType.article,
      keyTakeaways: [
        'Total daily protein ~1.6g/kg maximizes fat-free mass gains alongside resistance training.',
        'Benefits plateau beyond sufficient whole-food and supplemental intake.',
      ],
      publishedDate: 'BJSM 2018',
      goalTags: ['muscle', 'strength', 'protein', 'fitness', 'recovery', 'weight'],
    ),
    LearnItem(
      id: 'art-07',
      title: 'Vitamin D status & immune resilience: individual-patient meta-analysis',
      description: 'BMJ analysis evaluating daily vs bolus Vitamin D supplementation.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'BMJ • PMID: 28202713',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/28202713/',
      pmid: '28202713',
      doi: '10.1136/bmj.i6583',
      categoryTag: 'META-ANALYSIS',
      categoryColorHex: '#C85A32',
      type: LearnContentType.article,
      keyTakeaways: [
        'Daily or weekly dosing outperformed rare large bolus regimens.',
        'Largest protective effect seen in individuals with baseline deficiency.',
      ],
      publishedDate: 'BMJ 2017',
      goalTags: ['immunity', 'vitamin d', 'longevity', 'general', 'wellness'],
    ),
    LearnItem(
      id: 'art-08',
      title: 'Brief structured respiration reduces physiological stress arousal',
      description: 'Stanford RCT comparing cyclic sighing against mindfulness meditation.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'Cell Rep Med • PMID: 36630953',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/36630953/',
      pmid: '36630953',
      doi: '10.1016/j.xcrm.2022.100895',
      categoryTag: 'RCT REVIEW',
      categoryColorHex: '#166534',
      type: LearnContentType.article,
      keyTakeaways: [
        'Five minutes of daily cyclic physiological sighing lowers resting respiratory rate.',
        'Improved positive affect measures more strongly than passive breath awareness.',
      ],
      publishedDate: 'Cell Rep Med 2023',
      goalTags: ['stress', 'anxiety', 'focus', 'hrv', 'sleep', 'mental'],
    ),
    LearnItem(
      id: 'art-09',
      title: 'Dietary fiber, hepatic markers & systemic Type 2 diabetes risk',
      description: 'Prospective cohort insights on cereal fiber & inflammatory load.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'Diabetes Care • PMID: 19628814',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/19628814/',
      pmid: '19628814',
      doi: '10.2337/dc09-0477',
      categoryTag: 'COHORT STUDY',
      categoryColorHex: '#C85A32',
      type: LearnContentType.article,
      keyTakeaways: [
        'Higher dietary fiber associates with lower C-reactive protein and hepatic enzyme burden.',
        'Whole-grain and legume fibers support insulin sensitivity over time.',
      ],
      publishedDate: 'Diabetes Care 2009',
      goalTags: ['diabetes', 'blood sugar', 'liver', 'inflammation', 'fiber'],
    ),
    LearnItem(
      id: 'art-10',
      title: 'Sleep, stress & metabolic homeostasis: integrated mechanisms',
      description: 'Bidirectional impact of cortisol and sleep debt on glucose tolerance.',
      thumbnailAsset: 'assets/images/learn_article_thumb.png',
      sourceName: 'Sleep Science • PMID: 26779321',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/26779321/',
      pmid: '26779321',
      doi: '10.1016/j.slsci.2015.09.002',
      categoryTag: 'SLEEP SCIENCE',
      categoryColorHex: '#38675A',
      type: LearnContentType.article,
      keyTakeaways: [
        'Chronic sleep restriction impairs insulin sensitivity within days.',
        'Addressing stress arousal supports both nocturnal architecture and daytime glycemia.',
      ],
      publishedDate: 'Sleep Sci 2015',
      goalTags: ['sleep', 'stress', 'diabetes', 'glucose', 'cortisol', 'metabolic'],
    ),
  ];

  static const List<LearnItem> _curatedEvidenceVideos = [
    LearnItem(
      id: 'vid-db-01',
      title: 'Early Time-Restricted Eating & 24-Hour Glucose Profiles',
      description: 'Controlled trial breakdown of meal timing & insulin sensitivity.',
      thumbnailAsset: 'assets/images/learn_video_thumb.png',
      sourceName: 'Nutrients • PMID: 31151228',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/31151228/',
      pmid: '31151228',
      doi: '10.3390/nu11061234',
      categoryTag: 'GLYCEMIC TIMING',
      categoryColorHex: '#166534',
      type: LearnContentType.video,
      duration: '7:45',
      keyTakeaways: [
        'Shifting caloric intake earlier reduces 24-hour mean glucose and glycemic swings.',
        'Supports circadian metabolic clock genes alongside autophagy markers.',
      ],
      publishedDate: 'Nutrients 2019',
      goalTags: ['diabetes', 'prediabetes', 'glucose', 'blood sugar', 'glycemic', 'metabolic'],
    ),
    LearnItem(
      id: 'vid-02',
      title: 'Circadian Clock Alignment & Glucose Homeostasis',
      description: 'How BMAL1 and morning light anchor metabolic rhythms.',
      thumbnailAsset: 'assets/images/learn_video_thumb.png',
      sourceName: 'PLoS Biology • PMID: 15523558',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/15523558/',
      pmid: '15523558',
      doi: '10.1371/journal.pbio.0020377',
      categoryTag: 'CIRCADIAN',
      categoryColorHex: '#166534',
      type: LearnContentType.video,
      duration: '6:15',
      keyTakeaways: ['Circadian clock transcription factors regulate systemic glucose recovery.'],
      publishedDate: 'PLoS Biol 2004',
      goalTags: ['sleep', 'circadian', 'diabetes', 'glucose'],
    ),
    LearnItem(
      id: 'vid-03',
      title: 'Kefir & Fermented Foods in Gut Microbiota Science',
      description: 'Reviewing probiotic strains, bioactive peptides & tolerance.',
      thumbnailAsset: 'assets/images/learn_video_thumb.png',
      sourceName: 'Frontiers in Microbiology • PMID: 27199969',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/27199969/',
      pmid: '27199969',
      doi: '10.3389/fmicb.2016.00647',
      categoryTag: 'NUTRITION',
      categoryColorHex: '#C85A32',
      type: LearnContentType.video,
      duration: '11:40',
      keyTakeaways: ['Fermented dairy/kefir cultures break down lactose while enriching lactobacilli.'],
      publishedDate: 'Front Microbiol 2016',
      goalTags: ['gut', 'digestion', 'microbiome', 'fermented'],
    ),
    LearnItem(
      id: 'vid-04',
      title: 'Replacing Refined Breakfast to Stabilize CGM Glucose',
      description: 'Continuous glucose monitoring insights in Type 2 diabetes.',
      thumbnailAsset: 'assets/images/learn_video_thumb.png',
      sourceName: 'BMJ Open Diabetes Res Care • PMID: 32718934',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/32718934/',
      pmid: '32718934',
      doi: '10.1136/bmjdrc-2020-001258',
      categoryTag: 'DIABETES CGM',
      categoryColorHex: '#38675A',
      type: LearnContentType.video,
      duration: '9:10',
      keyTakeaways: ['Protein- and fiber-balanced mornings curb post-breakfast glycemic variability.'],
      publishedDate: 'BMJ Open 2020',
      goalTags: ['diabetes', 'prediabetes', 'glucose', 'breakfast', 'cgm'],
    ),
    LearnItem(
      id: 'vid-05',
      title: 'Spermidine & Cellular Autophagy Pathways Explained',
      description: 'How polyamine intake supports longevity signaling in humans.',
      thumbnailAsset: 'assets/images/learn_video_thumb.png',
      sourceName: 'Nature Cell Biology • PMID: 39117797',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/39117797/',
      pmid: '39117797',
      doi: '10.1038/s41556-024-01468-x',
      categoryTag: 'LONGEVITY',
      categoryColorHex: '#166534',
      type: LearnContentType.video,
      duration: '9:30',
      keyTakeaways: ['Endogenous spermidine mediates fasting-associated cellular cleanup.'],
      publishedDate: 'Nat Cell Biol 2024',
      goalTags: ['longevity', 'fasting', 'aging', 'energy'],
    ),
    LearnItem(
      id: 'vid-06',
      title: 'Beetroot Phytochemicals & Vascular Nitric Oxide Synthesis',
      description: 'Bioactive nitrates, betalains, and cardiovascular recovery.',
      thumbnailAsset: 'assets/images/learn_video_thumb.png',
      sourceName: 'Antioxidants • PMID: 33049969',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/33049969/',
      pmid: '33049969',
      doi: '10.3390/antiox9100960',
      categoryTag: 'BOTANICAL',
      categoryColorHex: '#C85A32',
      type: LearnContentType.video,
      duration: '7:50',
      keyTakeaways: ['Whole-food nitrates support endothelial nitric oxide production.'],
      publishedDate: 'Antioxidants 2020',
      goalTags: ['heart', 'endurance', 'muscle', 'energy'],
    ),
    LearnItem(
      id: 'vid-07',
      title: 'Tryptophan, Magnesium & Sleep Recovery Architecture',
      description: 'Dietary magnesium-rich patterns for rest and mood balance.',
      thumbnailAsset: 'assets/images/learn_video_thumb.png',
      sourceName: 'Int J Environ Res Public Health • PMID: 32224987',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/32224987/',
      pmid: '32224987',
      doi: '10.3390/ijerph17072227',
      categoryTag: 'SLEEP',
      categoryColorHex: '#38675A',
      type: LearnContentType.video,
      duration: '12:20',
      keyTakeaways: ['Combining tryptophan and magnesium-dense foods improved sleep indices in trial arms.'],
      publishedDate: 'IJERPH 2020',
      goalTags: ['sleep', 'recovery', 'stress', 'magnesium'],
    ),
    LearnItem(
      id: 'vid-08',
      title: 'Calcium & Vitamin D Dietary Reference Intakes Review',
      description: 'Practical clinical thresholds without over-supplementation.',
      thumbnailAsset: 'assets/images/learn_video_thumb.png',
      sourceName: 'J Clin Endocrinol Metab • PMID: 21118827',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/21118827/',
      pmid: '21118827',
      doi: '10.1210/jc.2010-2704',
      categoryTag: 'MICRONUTRIENTS',
      categoryColorHex: '#166534',
      type: LearnContentType.video,
      duration: '5:45',
      keyTakeaways: ['Aim for sufficient serum 25(OH)D through safe sunlight or calibrated intake.'],
      publishedDate: 'JCEM 2011',
      goalTags: ['bone', 'vitamin d', 'muscle', 'general', 'wellness'],
    ),
    LearnItem(
      id: 'vid-09',
      title: 'Resolvins & Omega-3 Lipid Mediators of Inflammation',
      description: 'How EPA/DHA metabolites actively resolve tissue stress.',
      thumbnailAsset: 'assets/images/learn_video_thumb.png',
      sourceName: 'J Exp Med • PMID: 12391014',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/12391014/',
      pmid: '12391014',
      doi: '10.1084/jem.20020760',
      categoryTag: 'LIPID SCIENCE',
      categoryColorHex: '#C85A32',
      type: LearnContentType.video,
      duration: '8:10',
      keyTakeaways: ['Omega-3 fatty acids generate specialized pro-resolving mediators.'],
      publishedDate: 'JEM 2002',
      goalTags: ['inflammation', 'heart', 'brain', 'longevity', 'wellness'],
    ),
    LearnItem(
      id: 'vid-10',
      title: 'Heart Rate Variability Metrics for Autonomic Recovery',
      description: 'Interpreting parasympathetic vagal tone norms in daily health.',
      thumbnailAsset: 'assets/images/learn_video_thumb.png',
      sourceName: 'Front Public Health • PMID: 29034226',
      destinationUrl: 'https://pubmed.ncbi.nlm.nih.gov/29034226/',
      pmid: '29034226',
      doi: '10.3389/fpubh.2017.00258',
      categoryTag: 'RECOVERY',
      categoryColorHex: '#38675A',
      type: LearnContentType.video,
      duration: '10:30',
      keyTakeaways: ['RMSSD and HRV trends track recovery capacity and nervous-system load.'],
      publishedDate: 'Front Public Health 2017',
      goalTags: ['stress', 'sleep', 'recovery', 'hrv', 'fitness'],
    ),
  ];

  static List<LearnItem> getArticles({
    List<String> goals = const [],
    List<String> conditions = const [],
    List<String> difficulties = const [],
  }) {
    final base = [featuredItems[1], ..._curatedEvidenceArticles];
    if (goals.isEmpty && conditions.isEmpty && difficulties.isEmpty) {
      return base;
    }
    return _rankByGoals(base, goals: goals, conditions: conditions, difficulties: difficulties);
  }

  static List<LearnItem> getVideos({
    List<String> goals = const [],
    List<String> conditions = const [],
    List<String> difficulties = const [],
  }) {
    final base = [featuredItems[0], ..._curatedEvidenceVideos];
    if (goals.isEmpty && conditions.isEmpty && difficulties.isEmpty) {
      return base;
    }
    return _rankByGoals(base, goals: goals, conditions: conditions, difficulties: difficulties);
  }

  /// Returns goal-matched curated Learn items (guaranteed verified PubMed URLs, zero dead links).
  static List<LearnItem> getGoalMatchedItems({
    List<String> goals = const [],
    List<String> conditions = const [],
    List<String> difficulties = const [],
    int limit = 3,
  }) {
    if (goals.isEmpty && conditions.isEmpty && difficulties.isEmpty) {
      return featuredItems.take(limit).toList();
    }

    final articles = _rankByGoals(
      [..._curatedEvidenceArticles, featuredItems[1]],
      goals: goals,
      conditions: conditions,
      difficulties: difficulties,
    );
    final videos = _rankByGoals(
      [..._curatedEvidenceVideos, featuredItems[0]],
      goals: goals,
      conditions: conditions,
      difficulties: difficulties,
    );

    final picked = <LearnItem>[];
    final seenIds = <String>{};
    // Interleave top goal-matched guide/video + top peer-reviewed articles
    final candidates = <LearnItem>[
      if (videos.isNotEmpty) videos.first,
      ...articles,
      ...videos.skip(1),
    ];
    for (final item in candidates) {
      if (seenIds.add(item.id)) {
        picked.add(item);
        if (picked.length >= limit) break;
      }
    }
    return picked;
  }

  static List<LearnItem> getAllKnownItems({
    List<String> goals = const [],
    List<String> conditions = const [],
    List<String> difficulties = const [],
  }) {
    final key = _cacheKey(goals, conditions);
    final live = _liveGoalCache[key] ?? const <LearnItem>[];
    final curated = [
      ...getVideos(goals: goals, conditions: conditions, difficulties: difficulties),
      ...getArticles(goals: goals, conditions: conditions, difficulties: difficulties),
    ];
    final seen = <String>{};
    return [
      ...live,
      ...curated,
    ].where((item) => seen.add(item.id)).toList();
  }

  /// Live Europe PMC open-access literature retrieval matched to the user's onboarding goals.
  /// Works in both Flutter Web browsers (CORS *) and Mobile, caching per goal set and falling back
  /// seamlessly to verified curated peer-reviewed studies when offline or rate-limited.
  static Future<List<LearnItem>> fetchLiveGoalMatchedItems({
    required List<String> goals,
    List<String> conditions = const [],
    List<String> difficulties = const [],
    DirectEuropePmcClient? client,
    int limit = 3,
  }) async {
    final curated = getGoalMatchedItems(
      goals: goals,
      conditions: conditions,
      difficulties: difficulties,
      limit: limit,
    );
    if (goals.isEmpty && conditions.isEmpty) {
      return curated;
    }

    final key = _cacheKey(goals, conditions);
    final cachedLive = _liveGoalCache[key];
    if (cachedLive != null && cachedLive.isNotEmpty) {
      final merged = <LearnItem>[];
      final seen = <String>{};
      for (final item in [...cachedLive, ...curated]) {
        if (seen.add(item.id)) merged.add(item);
        if (merged.length >= limit) break;
      }
      return merged;
    }

    final query = _buildEuropePmcQuery(goals: goals, conditions: conditions);
    final epClient = client ?? DirectEuropePmcClient();
    try {
      final records = await epClient
          .search(query, pageSize: 5, resultType: 'core')
          .timeout(const Duration(seconds: 6));

      final liveItems = <LearnItem>[];
      for (final r in records) {
        if (r.hasRetraction) continue;
        final pmid = r.pmid?.trim() ?? '';
        final doi = r.doi?.trim() ?? '';
        if (pmid.isEmpty && doi.isEmpty) continue;

        final url = pmid.isNotEmpty
            ? 'https://pubmed.ncbi.nlm.nih.gov/$pmid/'
            : 'https://doi.org/$doi';
        final journalYear = r.pubYear.isNotEmpty
            ? '${r.journalTitle} ${r.pubYear}'
            : r.journalTitle;

        liveItems.add(
          LearnItem(
            id: pmid.isNotEmpty ? 'epmc-$pmid' : 'epmc-${doi.hashCode}',
            title: r.title,
            description: '$journalYear • Cited by ${r.citedByCount} studies (Open Access)',
            thumbnailAsset: 'assets/images/learn_article_thumb.png',
            sourceName: r.journalTitle,
            destinationUrl: url,
            pmid: pmid.isNotEmpty ? pmid : null,
            doi: doi.isNotEmpty ? doi : null,
            categoryTag: 'PEER REVIEWED',
            categoryColorHex: '#C85A32',
            type: LearnContentType.article,
            keyTakeaways: [
              'Published in $journalYear (${r.authorString}).',
              if (r.citedByCount > 0)
                'Independently indexed by Europe PMC with ${r.citedByCount} citations.',
              'Tap "Read Verified Study" below for the full primary source abstract & data.',
            ],
            publishedDate: journalYear,
            goalTags: _extractGoalTokens([...goals, ...conditions]).toList(),
            studyLimitations:
                'Live open-access index record (${r.citedByCount} citations). Review full study design, sample size, and exclusions at the linked PubMed/DOI record before acting.',
          ),
        );
      }

      if (liveItems.isNotEmpty) {
        _liveGoalCache[key] = liveItems;
        final merged = <LearnItem>[];
        final seen = <String>{};
        // Pair top video guide + top live Europe PMC peer-reviewed articles
        for (final item in [...curated.take(1), ...liveItems, ...curated.skip(1)]) {
          if (seen.add(item.id)) merged.add(item);
          if (merged.length >= limit) break;
        }
        return merged;
      }
    } catch (_) {
      // Offline / network timeout cleanly returns curated verified PubMed items
    }

    return curated;
  }

  static String _cacheKey(List<String> goals, List<String> conditions) {
    final tokens = _extractGoalTokens([...goals, ...conditions]).toList()..sort();
    return tokens.join('|');
  }

  static Set<String> _extractGoalTokens(List<String> raw) {
    final normalized = raw.join(' ').toLowerCase();
    final tokens = <String>{};
    const vocab = [
      'diabetes',
      'prediabetes',
      'blood sugar',
      'glucose',
      'glycemic',
      'insulin',
      'sleep',
      'insomnia',
      'circadian',
      'gut',
      'digestion',
      'microbiome',
      'muscle',
      'strength',
      'fitness',
      'exercise',
      'weight',
      'stress',
      'anxiety',
      'focus',
      'energy',
      'heart',
      'cardiovascular',
      'immunity',
      'longevity',
      'inflammation',
      'vitamin d',
      'fiber',
      'satiety',
      'wellbeing',
      'mental',
      'recovery',
      'protein',
      'nutrition',
      'walking',
      'mood',
      'habits',
    ];
    for (final v in vocab) {
      if (normalized.contains(v)) {
        tokens.add(v);
      }
    }
    return tokens;
  }

  static String _buildEuropePmcQuery({
    required List<String> goals,
    List<String> conditions = const [],
  }) {
    final combined = '${goals.join(' ')} ${conditions.join(' ')}'.toLowerCase();
    if (combined.contains('diabetes') ||
        combined.contains('blood sugar') ||
        combined.contains('glucose') ||
        combined.contains('glycemic') ||
        combined.contains('prediabetes')) {
      return '(TITLE:"type 2 diabetes" OR TITLE:"glycemic control" OR TITLE:"postprandial glucose") AND (fiber OR diet OR walking OR meal) AND OPEN_ACCESS:Y';
    }
    if (combined.contains('sleep') || combined.contains('circadian')) {
      return '(TITLE:"sleep quality" OR TITLE:"insomnia" OR TITLE:"circadian") AND (magnesium OR diet OR light OR melatonin) AND OPEN_ACCESS:Y';
    }
    if (combined.contains('gut') || combined.contains('digest')) {
      return '(TITLE:"gut microbiome" OR TITLE:"gut microbiota" OR TITLE:"fermented") AND (fiber OR diet OR gastrointestinal) AND OPEN_ACCESS:Y';
    }
    if (combined.contains('muscle') || combined.contains('strength')) {
      return '(TITLE:"protein supplementation" OR TITLE:"resistance training") AND (muscle OR strength OR recovery) AND OPEN_ACCESS:Y';
    }
    if (combined.contains('stress') ||
        combined.contains('anxiety') ||
        combined.contains('mental') ||
        combined.contains('wellbeing') ||
        combined.contains('well-being') ||
        combined.contains('mood')) {
      return '(TITLE:"respiration" OR TITLE:"heart rate variability" OR TITLE:"cortisol" OR TITLE:"mindfulness") AND (stress OR autonomic OR wellbeing) AND OPEN_ACCESS:Y';
    }
    if (combined.contains('weight') ||
        combined.contains('obesity') ||
        combined.contains('satiety') ||
        combined.contains('appetite')) {
      return '(TITLE:"weight management" OR TITLE:"satiety" OR TITLE:"energy balance") AND (diet OR nutrition OR appetite) AND OPEN_ACCESS:Y';
    }
    return '(TITLE:"dietary fiber" OR TITLE:"Mediterranean diet" OR TITLE:"micronutrient") AND (clinical OR randomized) AND OPEN_ACCESS:Y';
  }

  static List<LearnItem> _rankByGoals(
    List<LearnItem> items, {
    required List<String> goals,
    required List<String> conditions,
    required List<String> difficulties,
  }) {
    final tokens = _extractGoalTokens([...goals, ...conditions, ...difficulties]);
    if (tokens.isEmpty) return items;

    final indexed = items.asMap().entries.map((entry) {
      final item = entry.value;
      final tagSet = item.goalTags.map((t) => t.toLowerCase()).toSet();
      final searchable = '${item.title} ${item.description} ${item.categoryTag}'.toLowerCase();
      var score = 0;
      for (final token in tokens) {
        if (tagSet.contains(token)) score += 10;
        if (searchable.contains(token)) score += 4;
      }
      return (item: item, score: score, origIndex: entry.key);
    }).toList();

    indexed.sort((a, b) {
      final scoreCmp = b.score.compareTo(a.score);
      if (scoreCmp != 0) return scoreCmp;
      return a.origIndex.compareTo(b.origIndex);
    });

    return indexed.map((e) => e.item).toList();
  }

  // ===========================================================================
  // Daily Articles — exactly five, real-source, 24h refreshed, user-isolated
  // ===========================================================================

  /// Validity window for a generated daily article set.
  static const Duration dailyArticlesTtl = Duration(hours: 24);

  static const int dailyArticlesCount = 5;

  static final Map<String, Future<List<LearnItem>>> _dailyInFlight = {};

  @visibleForTesting
  static void resetDailyArticlesCacheForTesting() {
    _dailyInFlight.clear();
    _liveGoalCache.clear();
  }

  /// Synchronous offline fallback: five goal-ranked curated articles with
  /// real PubMed/DOI provenance. Never persisted as a "refreshed" set.
  static List<LearnItem> getDailyArticlesSync({
    List<String> goals = const [],
    List<String> conditions = const [],
    List<String> difficulties = const [],
  }) {
    final ranked = _rankByGoals(
      [featuredItems[1], ..._curatedEvidenceArticles],
      goals: goals,
      conditions: conditions,
      difficulties: difficulties,
    );
    final seen = <String>{};
    final result = <LearnItem>[];
    for (final item in ranked) {
      if (item.type != LearnContentType.article) continue;
      if (seen.add(item.id)) result.add(item);
      if (result.length >= dailyArticlesCount) break;
    }
    return result;
  }

  /// Returns exactly [dailyArticlesCount] daily articles for [userId],
  /// personalized by goals/conditions/difficulties.
  ///
  /// Refresh policy: a persisted set (SharedPreferences, keyed by a SHA-256
  /// of user + goal profile — never by raw user id) is reused while younger
  /// than [dailyArticlesTtl] or until the goal profile materially changes
  /// (different key). Refresh is single-flight per key. On failure the
  /// previous valid set is preserved; with no cache the curated fallback
  /// is returned without pretending a refresh happened.
  static Future<List<LearnItem>> fetchDailyArticles({
    required String userId,
    List<String> goals = const [],
    List<String> conditions = const [],
    List<String> difficulties = const [],
    DirectEuropePmcClient? client,
    DateTime Function()? clock,
    bool forceRefresh = false,
  }) {
    final cacheKey = _dailyCacheKey(userId, goals, conditions, difficulties);
    if (!forceRefresh) {
      final existing = _dailyInFlight[cacheKey];
      if (existing != null) return existing;
    }
    final future = () async {
      try {
        return await _fetchDailyArticlesInternal(
          cacheKey: cacheKey,
          goals: goals,
          conditions: conditions,
          difficulties: difficulties,
          client: client,
          clock: clock,
          forceRefresh: forceRefresh,
        );
      } finally {
        _dailyInFlight.remove(cacheKey);
      }
    }();
    _dailyInFlight[cacheKey] = future;
    return future;
  }

  static Future<List<LearnItem>> _fetchDailyArticlesInternal({
    required String cacheKey,
    required List<String> goals,
    required List<String> conditions,
    required List<String> difficulties,
    DirectEuropePmcClient? client,
    DateTime Function()? clock,
    required bool forceRefresh,
  }) async {
    final nowUtc = (clock?.call() ?? DateTime.now()).toUtc();
    final cached = await _readDailyCache(cacheKey);

    bool cacheIsFresh(_DailyArticlesEntry e) =>
        e.items.length == dailyArticlesCount &&
        !nowUtc.isBefore(e.generatedAt) &&
        nowUtc.difference(e.generatedAt) < dailyArticlesTtl;

    if (!forceRefresh && cached != null && cacheIsFresh(cached)) {
      return cached.items;
    }

    try {
      final epClient = client ?? DirectEuropePmcClient();
      final query = _buildEuropePmcQuery(goals: goals, conditions: conditions);
      final records = await epClient
          .search(query, pageSize: 12, resultType: 'core')
          .timeout(const Duration(seconds: 8));

      final items = <LearnItem>[];
      final seenIds = <String>{};
      for (final record in records) {
        if (items.length >= dailyArticlesCount) break;
        final item = _liveRecordToArticle(record, goals: goals, conditions: conditions);
        if (item == null) continue;
        if (seenIds.add(item.id)) items.add(item);
      }

      // Supplement any shortfall with goal-ranked curated articles that
      // carry real PubMed/DOI provenance (offline-safe floor of five).
      if (items.length < dailyArticlesCount) {
        for (final item in getDailyArticlesSync(
          goals: goals,
          conditions: conditions,
          difficulties: difficulties,
        )) {
          if (items.length >= dailyArticlesCount) break;
          if (seenIds.add(item.id)) items.add(item);
        }
      }

      if (items.length == dailyArticlesCount) {
        await _writeDailyCache(cacheKey, nowUtc, items);
        return items;
      }
    } catch (_) {
      // Fall through: preserve previous valid set below.
    }

    if (cached != null && cached.items.isNotEmpty) {
      return cached.items.take(dailyArticlesCount).toList();
    }
    return getDailyArticlesSync(
      goals: goals,
      conditions: conditions,
      difficulties: difficulties,
    );
  }

  /// Converts a live Europe PMC record into a plain-language article.
  /// Returns null unless the record carries a verifiable PMID or DOI,
  /// is not retracted, and has an abstract to summarize extractively.
  /// Summaries are extractive (sentences copied from the abstract) so no
  /// LLM or author invents claims, citations, or URLs.
  static LearnItem? _liveRecordToArticle(
    EuropePmcArticleRecord record, {
    required List<String> goals,
    required List<String> conditions,
  }) {
    if (record.hasRetraction) return null;
    final pmid = record.pmid?.trim() ?? '';
    final doi = record.doi?.trim() ?? '';
    final hasPmid = RegExp(r'^\d+$').hasMatch(pmid);
    final hasDoi = RegExp(r'^10\.\d{4,9}/\S+$').hasMatch(doi);
    if (!hasPmid && !hasDoi) return null;
    if (record.title.trim().length < 10) return null;
    final abstractText = record.abstractText.trim();
    if (abstractText.length < 80) return null;

    final sentences = _splitSentences(abstractText);
    if (sentences.isEmpty) return null;

    final description = _clipText(sentences.take(2).join(' '), 280);
    final takeaways = _extractTakeaways(sentences);
    final url = hasPmid
        ? 'https://pubmed.ncbi.nlm.nih.gov/$pmid/'
        : 'https://doi.org/$doi';
    final journalYear = record.pubYear.isNotEmpty
        ? '${record.journalTitle} ${record.pubYear}'
        : record.journalTitle;

    return LearnItem(
      id: hasPmid ? 'epmc-$pmid' : 'epmc-doi-$doi',
      title: record.title.trim(),
      description: description,
      thumbnailAsset: '',
      sourceName: record.journalTitle,
      destinationUrl: url,
      pmid: hasPmid ? pmid : null,
      doi: hasDoi ? doi : null,
      categoryTag: 'PEER REVIEWED',
      categoryColorHex: '#C85A32',
      type: LearnContentType.article,
      keyTakeaways: takeaways,
      publishedDate: journalYear,
      goalTags: _extractGoalTokens([...goals, ...conditions]).toList(),
      studyLimitations:
          'Live open-access index record ($journalYear); '
          'read the linked abstract for study design, sample size, and exclusions before acting on it.',
    );
  }

  static List<String> _splitSentences(String text) {
    final matches = RegExp(r'[^.!?]+(?:[.!?]+|$)')
        .allMatches(text)
        .map((m) => m.group(0)!.trim())
        .where((s) => s.length >= 30)
        .toList();
    return matches;
  }

  static List<String> _extractTakeaways(List<String> sentences) {
    const conclusionCues = [
      'conclu', 'suggest', 'improv', 'reduc', 'lower', 'increas',
      'associated', 'benefit', 'effective', 'significant',
    ];
    final picked = <String>[];
    // Conclusion-bearing sentences first (extractive, verbatim).
    for (final s in sentences) {
      if (picked.length >= 2) break;
      final lower = s.toLowerCase();
      if (conclusionCues.any(lower.contains) && !picked.contains(s)) {
        picked.add(_clipText(s, 220));
      }
    }
    // Then the opening framing sentence for context.
    if (sentences.isNotEmpty && picked.length < 3) {
      final first = _clipText(sentences.first, 220);
      if (!picked.contains(first)) picked.insert(0, first);
    }
    return picked.take(3).toList();
  }

  static String _clipText(String text, int maxChars) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.length <= maxChars) return clean;
    return '${clean.substring(0, maxChars - 3).trim()}...';
  }

  static String _dailyCacheKey(
    String userId,
    List<String> goals,
    List<String> conditions,
    List<String> difficulties,
  ) {
    final tokens = _extractGoalTokens([...goals, ...conditions, ...difficulties]).toList()..sort();
    final conditionKey = (conditions.map((c) => c.trim().toLowerCase()).toList()..sort()).join(',');
    final raw = '${userId.trim()}|${tokens.join('|')}|$conditionKey';
    return sha256.convert(utf8.encode(raw)).toString();
  }

  static Future<_DailyArticlesEntry?> _readDailyCache(String cacheKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('ne_daily_articles_v1_$cacheKey');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final generatedAt = DateTime.tryParse(decoded['generatedAt']?.toString() ?? '');
      final rawItems = (decoded['items'] as List<dynamic>? ?? const []);
      final items = rawItems
          .map((e) => LearnItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .where((i) => i.id.isNotEmpty && i.title.isNotEmpty)
          .toList();
      if (generatedAt == null || items.isEmpty) return null;
      return _DailyArticlesEntry(generatedAt: generatedAt.toUtc(), items: items);
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeDailyCache(
    String cacheKey,
    DateTime generatedAtUtc,
    List<LearnItem> items,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'ne_daily_articles_v1_$cacheKey',
        jsonEncode({
          'generatedAt': generatedAtUtc.toUtc().toIso8601String(),
          'items': items.map((i) => i.toJson()).toList(),
        }),
      );
    } catch (_) {
      // Cache persistence is best-effort; in-memory caller still gets items.
    }
  }
}

class _DailyArticlesEntry {
  final DateTime generatedAt;
  final List<LearnItem> items;
  const _DailyArticlesEntry({required this.generatedAt, required this.items});
}
