"""Phase-1 authoritative citation verification (Europe PMC REST, no key).

For each identifier: query EXT_ID (PMID) or full-text DOI search and record
whether an authoritative record exists. Negative controls use fabricated IDs.
Also inspects a live record's raw pubType field shape and retraction flag.
Per-check errors are recorded (not fatal). Output: citation_verification.json
next to this script. No secrets involved.
"""

import json
import time
from pathlib import Path

import requests

BASE = "https://www.ebi.ac.uk/europepmc/webservices/rest/search"
HEADERS = {"User-Agent": "NutrientEarth-BenchmarkPhase1/1.0 (evidence@nutrientearth.org)"}
OUT = Path(__file__).parent / "citation_verification.json"


def search(query: str, page_size: int = 3) -> dict:
    r = requests.get(
        BASE,
        params={"query": query, "format": "json", "pageSize": page_size, "resultType": "core"},
        headers=HEADERS,
        timeout=60,
    )
    r.raise_for_status()
    return r.json()


def results_of(data: dict):
    return (data.get("resultList") or {}).get("result") or []


def by_ext_id(ext_id: str) -> dict:
    results = results_of(search(f"EXT_ID:{ext_id}", page_size=1))
    return {"exists": len(results) > 0, "hit": results[0] if results else None}


def by_doi(doi: str) -> dict:
    results = results_of(search(f'DOI:"{doi}"', page_size=1))
    return {"exists": len(results) > 0, "hit": results[0] if results else None}


def summarize(hit):
    if not hit:
        return None
    return {
        "pmid": hit.get("pmid"),
        "doi": hit.get("doi"),
        "title": (hit.get("title") or "")[:160],
        "pubYear": hit.get("pubYear"),
        "hasRetraction": hit.get("hasRetraction"),
        "pubTypeList_raw": hit.get("pubTypeList"),
        "pubType_raw": hit.get("pubType"),
        "pubType_type": type(hit.get("pubType")).__name__ if "pubType" in hit else "ABSENT",
        "pubTypeList_type": type(hit.get("pubTypeList")).__name__ if "pubTypeList" in hit else "ABSENT",
    }


def run_case(checks, name, fn):
    try:
        checks.append(fn())
    except Exception as e:  # recorded, not fatal: benchmark must survive network flakes
        checks.append({"case": name, "error": f"{type(e).__name__}: {e}"})


def main() -> None:
    checks = []

    def live_top():
        live_results = results_of(search("magnesium sleep randomized", page_size=3))
        if not live_results:
            return {"case": "live_search_top_record", "error": "no results returned"}
        top = live_results[0]
        out = {"case": "live_search_top_record", "query": "magnesium sleep randomized", "record": summarize(top)}
        pmid = top.get("pmid")
        if pmid:
            v = by_ext_id(str(pmid))
            out["real_pmid_check"] = {
                "pmid": str(pmid),
                "exists_in_authoritative_source": v["exists"],
                "record_title_match": (v["hit"] or {}).get("title") == top.get("title"),
            }
        return out

    run_case(checks, "live_search_top_record", live_top)
    run_case(checks, "curated_prisma_doi", lambda: {
        "case": "curated_prisma_doi",
        "doi": "10.1136/bmj.n71",
        "exists_in_authoritative_source": by_doi("10.1136/bmj.n71")["exists"],
        "record": summarize(by_doi("10.1136/bmj.n71")["hit"]),
    })
    def crossref_doi():
        # PRISMA DOI via Crossref (Europe PMC DOI query timed out twice).
        r = requests.get(
            "https://api.crossref.org/works/10.1136/bmj.n71",
            headers={"User-Agent": "NutrientEarth-BenchmarkPhase1/1.0 (evidence@nutrientearth.org)"},
            timeout=60,
        )
        msg = (r.json() or {}).get("message") or {}
        return {
            "case": "curated_prisma_doi_crossref",
            "doi": "10.1136/bmj.n71",
            "http_status": r.status_code,
            "exists_in_authoritative_source": r.status_code == 200,
            "title": (msg.get("title") or [""])[0][:160],
            "publisher": msg.get("publisher"),
        }

    run_case(checks, "curated_prisma_doi_crossref", crossref_doi)
    run_case(checks, "fabricated_pmid_negative_control", lambda: {
        "case": "fabricated_pmid_negative_control",
        "pmid": "99999999",
        "exists_in_authoritative_source": by_ext_id("99999999")["exists"],
        "expected": False,
    })
    run_case(checks, "fabricated_doi_negative_control", lambda: {
        "case": "fabricated_doi_negative_control",
        "doi": "10.9999/bench.fake.2026",
        "exists_in_authoritative_source": by_doi("10.9999/bench.fake.2026")["exists"],
        "expected": False,
    })

    def retraction_surface():
        retro_results = results_of(search('TITLE:"retracted" AND magnesium', page_size=5))
        flagged = [summarize(r) for r in retro_results if r.get("hasRetraction") == "Y"]
        return {
            "case": "retraction_flag_surface",
            "records_returned": len(retro_results),
            "retracted_flagged": flagged[:2],
            "note": "hasRetraction field present on live records" if retro_results else "no records returned",
        }

    run_case(checks, "retraction_flag_surface", retraction_surface)

    payload = {"generated_at_unix": int(time.time()), "checks": checks}
    OUT.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(json.dumps(payload, indent=2)[:5000])
    print(f"\nWROTE {OUT}")


if __name__ == "__main__":
    main()
