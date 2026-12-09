/// <reference path="../deno.d.ts" />
// ==============================================================================
// Nutrient Earth — Authoritative Citation Verification (Phase 1 closure)
//
// Stage model (explicitly separated):
//  1. Provenance (json_extract.ts): identifier literally present in the
//     retrieved grounding material for this request.
//  2. Existence + metadata match (THIS module): the identifier resolves in
//     an authoritative bibliographic source (Europe PMC for PMIDs, Crossref
//     for DOIs), the record is not retracted, and returned title/year are
//     consistent with the citation as emitted.
//  3. Claim-level semantic support: NOT automated. Existence/metadata match
//     never implies the source supports a specific claim; that remains a
//     prompt-level instruction plus handler provenance (documented limit).
//
// Failure semantics (fail-closed): not-found, timeout, provider error,
// malformed response, budget expiry, retraction, or metadata mismatch all
// DROP the citation with a structured reason code. Verification can only
// remove citations; it never invents metadata and never converts an
// unavailable service into a verified result. Lookups are parallel,
// per-lookup timed out, and bounded by an overall budget so normal chat
// latency stays bounded; citations verified before the budget expires are
// kept. Deterministic/safety routes bypass this stage entirely.
// Outcome logs carry only public bibliographic identifiers + reason codes
// (no user content, no PHI, no secrets).
// ==============================================================================

import type { ResearchCitationPayload } from './types.ts';

export interface AuthoritativeRecord {
  title?: string;
  year?: string;
  retracted?: boolean;
}

export type CitationLookup = (
  citation: ResearchCitationPayload,
  signal: AbortSignal,
) => Promise<AuthoritativeRecord | null>;

export type CitationVerificationReason =
  | 'verified'
  | 'not_found'
  | 'retracted'
  | 'title_mismatch'
  | 'year_mismatch'
  | 'lookup_unavailable'
  | 'budget_expired'
  | 'over_cap'
  | 'duplicate'
  | 'no_identifier';

export interface CitationOutcome {
  identifierType: 'pmid' | 'doi' | 'none';
  identifier?: string;
  reason: CitationVerificationReason;
}

export interface CitationVerifierOptions {
  lookup?: CitationLookup;
  timeoutMs?: number;
  budgetMs?: number;
  maxCitations?: number;
  cacheTtlMs?: number;
  now?: () => number;
}

interface OutcomeRecord {
  verified: boolean;
  reason: CitationVerificationReason;
  cacheable: boolean;
}

interface CacheEntry {
  expiresAt: number;
  promise: Promise<OutcomeRecord>;
}

const DEFAULT_TIMEOUT_MS = 2500;
const DEFAULT_BUDGET_MS = 3000;
const DEFAULT_MAX_CITATIONS = 8;
const DEFAULT_CACHE_TTL_MS = 600_000;
const MAX_CACHE_ENTRIES = 256;

function normalizeTitle(value: string): string {
  return value.toLowerCase().replace(/[^a-z0-9\s]/g, ' ').replace(/\s+/g, ' ').trim();
}

export function titlesMatch(citationTitle: string, recordTitle: string): boolean {
  const a = normalizeTitle(citationTitle || '');
  const b = normalizeTitle(recordTitle || '');
  if (!a || !b) return false;
  if (a === b || a.includes(b) || b.includes(a)) return true;
  const aTokens = new Set(a.split(' ').filter(Boolean));
  const bTokens = new Set(b.split(' ').filter(Boolean));
  if (aTokens.size === 0 || bTokens.size === 0) return false;
  let intersection = 0;
  for (const t of aTokens) if (bTokens.has(t)) intersection++;
  const union = new Set([...aTokens, ...bTokens]).size;
  return union > 0 && intersection / union >= 0.5;
}

export function yearsMatch(citationYear: string | undefined, recordYear: string | undefined): boolean {
  const a = Number.parseInt((citationYear || '').trim(), 10);
  const b = Number.parseInt((recordYear || '').trim(), 10);
  if (!Number.isFinite(a) || !Number.isFinite(b)) return true;
  return Math.abs(a - b) <= 1;
}

async function lookupEuropePmcPmid(
  pmid: string,
  signal: AbortSignal,
): Promise<AuthoritativeRecord | null> {
  const url = `https://www.ebi.ac.uk/europepmc/webservices/rest/search?query=${encodeURIComponent(`EXT_ID:${pmid}`)}&format=json&pageSize=1&resultType=core`;
  const res = await fetch(url, {
    signal,
    headers: { 'User-Agent': 'NutrientEarth-CitationVerifier/1.0 (evidence@nutrientearth.org)' },
  });
  if (res.status === 404) return null;
  if (!res.ok) throw new Error(`EuropePMC HTTP ${res.status}`);
  const data = await res.json();
  const results = data?.resultList?.result;
  if (!Array.isArray(results) || results.length === 0) return null;
  const rec = results[0] as Record<string, unknown>;
  const pubTypes: string[] = Array.isArray((rec.pubTypeList as Record<string, unknown> | undefined)?.pubType)
    ? ((rec.pubTypeList as Record<string, unknown>).pubType as unknown[]).map((t) => String(t))
    : [];
  const retracted = rec.hasRetraction === 'Y' ||
    pubTypes.some((t) => t.toLowerCase().includes('retract'));
  return {
    title: typeof rec.title === 'string' ? rec.title : undefined,
    year: rec.pubYear != null ? String(rec.pubYear) : undefined,
    retracted,
  };
}

async function lookupCrossrefDoi(
  doi: string,
  signal: AbortSignal,
): Promise<AuthoritativeRecord | null> {
  const url = `https://api.crossref.org/works/${encodeURIComponent(doi)}`;
  const res = await fetch(url, {
    signal,
    headers: { 'User-Agent': 'NutrientEarth-CitationVerifier/1.0 (mailto:evidence@nutrientearth.org)' },
  });
  if (res.status === 404) return null;
  if (!res.ok) throw new Error(`Crossref HTTP ${res.status}`);
  const data = await res.json();
  const msg = (data?.message ?? {}) as Record<string, unknown>;
  const titles = msg.title as unknown[] | undefined;
  const title = Array.isArray(titles) && titles.length > 0 ? String(titles[0]) : undefined;
  const published = (msg.published ?? msg.issued) as Record<string, unknown> | undefined;
  const dateParts = published?.['date-parts'] as unknown[][] | undefined;
  const yearValue = dateParts?.[0]?.[0];
  const relation = msg.relation as Record<string, unknown> | undefined;
  const retracted = !!relation?.['is-retracted-by'] ||
    (title || '').toLowerCase().startsWith('retraction') ||
    (title || '').toLowerCase().includes('[retracted]');
  return {
    title,
    year: yearValue != null ? String(yearValue) : undefined,
    retracted,
  };
}

export const defaultCitationLookup: CitationLookup = async (citation, signal) => {
  if (citation.pmid) return lookupEuropePmcPmid(citation.pmid, signal);
  if (citation.doi) return lookupCrossrefDoi(citation.doi, signal);
  return null;
};

export function createCitationVerifier(options: CitationVerifierOptions = {}) {
  const lookup = options.lookup ?? defaultCitationLookup;
  const timeoutMs = options.timeoutMs ?? DEFAULT_TIMEOUT_MS;
  const budgetMs = options.budgetMs ?? DEFAULT_BUDGET_MS;
  const maxCitations = options.maxCitations ?? DEFAULT_MAX_CITATIONS;
  const cacheTtlMs = options.cacheTtlMs ?? DEFAULT_CACHE_TTL_MS;
  const now = options.now ?? (() => Date.now());
  const cache = new Map<string, CacheEntry>();

  function cacheKey(citation: ResearchCitationPayload): string | null {
    if (citation.pmid) return `pmid:${citation.pmid.trim()}`;
    if (citation.doi) return `doi:${citation.doi.trim().toLowerCase()}`;
    return null;
  }

  function outcomeFor(citation: ResearchCitationPayload, reason: CitationVerificationReason): CitationOutcome {
    return {
      identifierType: citation.pmid ? 'pmid' : citation.doi ? 'doi' : 'none',
      identifier: citation.pmid || citation.doi || undefined,
      reason,
    };
  }

  async function lookupAndMatch(citation: ResearchCitationPayload): Promise<OutcomeRecord> {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      const record = await lookup(citation, controller.signal);
      if (!record) return { verified: false, reason: 'not_found', cacheable: true };
      if (record.retracted) return { verified: false, reason: 'retracted', cacheable: true };
      if (!titlesMatch(citation.title || '', record.title || '')) {
        return { verified: false, reason: 'title_mismatch', cacheable: true };
      }
      if (!yearsMatch(citation.year, record.year)) {
        return { verified: false, reason: 'year_mismatch', cacheable: true };
      }
      return { verified: true, reason: 'verified', cacheable: true };
    } catch {
      // Network/timeout/malformed: never authoritative, never cacheable.
      return { verified: false, reason: 'lookup_unavailable', cacheable: false };
    } finally {
      clearTimeout(timer);
    }
  }

  function verifyOne(citation: ResearchCitationPayload): Promise<OutcomeRecord> {
    const key = cacheKey(citation);
    if (!key) {
      return Promise.resolve({ verified: false, reason: 'no_identifier', cacheable: false });
    }
    const existing = cache.get(key);
    if (existing && existing.expiresAt > now()) return existing.promise;
    if (cache.size >= MAX_CACHE_ENTRIES) cache.clear();
    const holder: { promise?: Promise<OutcomeRecord> } = {};
    const promise = (async (): Promise<OutcomeRecord> => {
      const outcome = await lookupAndMatch(citation);
      if (!outcome.cacheable && cache.get(key)?.promise === holder.promise) {
        cache.delete(key);
      }
      return outcome;
    })();
    holder.promise = promise;
    cache.set(key, { expiresAt: now() + cacheTtlMs, promise });
    return promise;
  }

  async function verifyDetailed(
    citations: ResearchCitationPayload[],
  ): Promise<{ kept: ResearchCitationPayload[]; outcomes: CitationOutcome[] }> {
    if (!Array.isArray(citations) || citations.length === 0) {
      return { kept: citations ?? [], outcomes: [] };
    }
    const deadline = now() + budgetMs;
    const seen = new Set<string>();
    const outcomes: CitationOutcome[] = [];
    const kept: ResearchCitationPayload[] = [];

    const results = await Promise.all(
      citations.map(async (citation, index) => {
        const key = cacheKey(citation);
        if (index >= maxCitations) return { citation, outcome: outcomeFor(citation, 'over_cap') };
        if (key && seen.has(key)) return { citation, outcome: outcomeFor(citation, 'duplicate') };
        if (key) seen.add(key);
        const remaining = Math.max(0, deadline - now());
        const raced = await Promise.race([
          verifyOne(citation),
          new Promise<OutcomeRecord>((resolve) =>
            setTimeout(() => resolve({ verified: false, reason: 'budget_expired', cacheable: false }), remaining)
          ),
        ]);
        return { citation, outcome: outcomeFor(citation, raced.reason) };
      }),
    );

    for (const r of results) {
      outcomes.push(r.outcome);
      if (r.outcome.reason === 'verified') kept.push(r.citation);
    }
    return { kept, outcomes };
  }

  async function verify(citations: ResearchCitationPayload[]): Promise<ResearchCitationPayload[]> {
    return (await verifyDetailed(citations)).kept;
  }

  return { verify, verifyDetailed };
}

export type CitationVerifier = ReturnType<typeof createCitationVerifier>;
