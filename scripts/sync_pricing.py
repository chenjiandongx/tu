#!/usr/bin/env python3
"""Sync model pricing from OpenRouter API into Pricing.json (full overwrite).

Fetches all models from OpenRouter, normalizes their IDs, skips entries with
non-positive pricing, and writes the result sorted by key.
"""
import json
import sys
import urllib.request

OPENROUTER_URL = "https://openrouter.ai/api/v1/models"


def normalize(model_id: str) -> str:
    return model_id.lower()


def build_table(models: list) -> dict:
    result = {}
    conflicts = set()
    for m in models:
        p = m.get("pricing", {})
        try:
            input_price = float(p.get("prompt", ""))
            output_price = float(p.get("completion", ""))
        except (TypeError, ValueError):
            continue
        if input_price <= 0 or output_price <= 0:
            continue
        key = normalize(m.get("id", ""))
        if not key:
            continue
        price = {
            "input": input_price,
            "output": output_price,
            "cacheCreation": float(p.get("input_cache_write") or 0),
            "cacheRead": float(p.get("input_cache_read") or 0),
        }
        if key in result and result[key] != price:
            conflicts.add(key)
        result[key] = price
    if conflicts:
        raise ValueError("Conflicting catalog prices for: " + ", ".join(sorted(conflicts)))
    return {key: result[key] for key in sorted(result)}


def main(path: str) -> None:
    data = json.loads(urllib.request.urlopen(OPENROUTER_URL).read())
    result = build_table(data.get("data", []))
    with open(path, "w") as f:
        json.dump(result, f, indent=2)
        f.write("\n")
    print(f"Synced {len(result)} models to {path}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "Sources/tu/Resources/Pricing.json")
