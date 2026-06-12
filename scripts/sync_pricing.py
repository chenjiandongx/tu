#!/usr/bin/env python3
"""Sync model pricing from OpenRouter API into Pricing.json (merge mode).

Preserves manually-added models not on OpenRouter, updates existing entries,
and adds new ones. Sorts keys alphabetically for diff-friendly output.
"""
import json
import re
import sys
import urllib.request

OPENROUTER_URL = "https://openrouter.ai/api/v1/models"


def normalize(model_id: str) -> str:
    name = model_id.lower().split("/")[-1]
    name = re.sub(r"-\d{8}$", "", name)
    name = re.sub(r"-latest$", "", name)
    return name


def main(path: str) -> None:
    try:
        with open(path) as f:
            existing = json.load(f)
    except FileNotFoundError:
        existing = {}

    data = json.loads(urllib.request.urlopen(OPENROUTER_URL).read())
    seen = {}
    for m in data.get("data", []):
        mid = m.get("id", "")
        p = m.get("pricing", {})
        prompt = p.get("prompt", "")
        completion = p.get("completion", "")
        try:
            input_price = float(prompt)
            output_price = float(completion)
        except (TypeError, ValueError):
            continue
        if input_price <= 0 or output_price <= 0:
            continue
        norm = normalize(mid)
        if norm in seen:
            canonical = seen[norm]
            entry = existing.get(canonical, {"aliases": [], "pricing": {}})
            if norm != canonical and norm not in entry["aliases"]:
                entry["aliases"].append(norm)
            existing[canonical] = entry
            continue
        seen[norm] = norm
        existing[norm] = {
            "aliases": existing.get(norm, {}).get("aliases", []),
            "pricing": {
                "input": input_price,
                "output": output_price,
                "cacheCreation": float(p.get("input_cache_write") or 0),
                "cacheRead": float(p.get("input_cache_read") or 0),
            },
        }

    result = {k: existing[k] for k in sorted(existing)}
    with open(path, "w") as f:
        json.dump(result, f, indent=2)
        f.write("\n")
    print(f"Synced {len(result)} models to {path}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "Sources/tu/Resources/Pricing.json")
