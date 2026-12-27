"""Shared setup for load.py and compare.py.

Signs in with Microsoft Entra ID (DefaultAzureCredential), so no keys are needed.
Run `az login` first.

Environment variables:
  COSMOS_ENDPOINT        https://<account>.documents.azure.com:443/
  AOAI_ENDPOINT          https://<account_name>-aoai.openai.azure.com/ (terraform output openai_endpoint)
  AOAI_EMBED_DEPLOYMENT  name of your embedding deployment (e.g. text-embedding-3-small)
  AOAI_API_VERSION       optional, defaults to 2024-10-21
  EMBED_DIMENSIONS       optional, defaults to 1536 (must match infra/variables.tf)
"""
from __future__ import annotations

import json
import os
import random
from pathlib import Path

from azure.cosmos import CosmosClient
from azure.identity import DefaultAzureCredential, get_bearer_token_provider

DATABASE = "vectordemo"
CONTAINERS = ["products_indexed", "products_noindex"]
DIMENSIONS = int(os.environ.get("EMBED_DIMENSIONS", "1536"))
CACHE = Path(__file__).with_name("embeddings_cache.jsonl")

_credential = DefaultAzureCredential()


def containers():
    client = CosmosClient(os.environ["COSMOS_ENDPOINT"], credential=_credential)
    db = client.get_database_client(DATABASE)
    return {name: db.get_container_client(name) for name in CONTAINERS}


# Made-up product catalog. Each category has its own products, features and uses,
# so descriptions read naturally, e.g. "Waterproof, packable tent for weekend camping".
# The fixed seed means everyone gets the same 2,000 products.

CATALOG = {
    "outdoor": {
        "products": ["tent", "sleeping bag", "hiking backpack", "trekking poles", "camping stove", "rain jacket", "headlamp"],
        "features": ["waterproof", "ultralight", "insulated", "packable", "windproof", "quick-drying"],
        "uses": ["for overnight hikes", "for weekend camping", "for cold-weather trekking", "for trail running", "for backcountry trips"],
    },
    "kitchen": {
        "products": ["chef's knife", "cast iron skillet", "blender", "coffee grinder", "mixing bowl set", "rice cooker", "kettle"],
        "features": ["stainless steel", "non-stick", "dishwasher-safe", "quiet", "heavy-duty", "compact"],
        "uses": ["for family meals", "for small apartments", "for weekly meal prep", "for home baristas", "for weeknight cooking"],
    },
    "office": {
        "products": ["desk lamp", "ergonomic chair", "standing desk", "notebook", "monitor arm", "keyboard", "document shredder"],
        "features": ["adjustable", "ergonomic", "quiet", "compact", "padded", "wireless"],
        "uses": ["for long workdays", "for home offices", "for small desks", "for video calls", "for focused study"],
    },
    "fitness": {
        "products": ["yoga mat", "dumbbell set", "resistance bands", "foam roller", "jump rope", "running shoes", "water bottle"],
        "features": ["non-slip", "adjustable", "lightweight", "sweat-resistant", "cushioned", "durable"],
        "uses": ["for home workouts", "for beginners", "for marathon training", "for yoga classes", "for recovery days"],
    },
    "travel": {
        "products": ["carry-on suitcase", "packing cubes", "neck pillow", "travel adapter", "passport wallet", "toiletry bag", "daypack"],
        "features": ["lightweight", "compact", "TSA-friendly", "expandable", "water-resistant", "foldable"],
        "uses": ["for frequent flyers", "for weekend city breaks", "for long-haul flights", "for backpacking abroad", "for business travel"],
    },
}


def products(n: int = 2000, seed: int = 42) -> list[dict]:
    rng = random.Random(seed)
    items = []
    for i in range(n):
        category = rng.choice(list(CATALOG))
        c = CATALOG[category]
        thing = rng.choice(c["products"])
        f1, f2 = rng.sample(c["features"], 2)
        text = f"{f1[0].upper() + f1[1:]}, {f2} {thing} {rng.choice(c['uses'])}."
        items.append({"id": f"p{i:05d}", "category": category, "name": thing, "text": text})
    return items


# Embeddings, cached locally so reruns don't call Azure OpenAI again.

def _aoai():
    from openai import AzureOpenAI

    return AzureOpenAI(
        azure_endpoint=os.environ["AOAI_ENDPOINT"],
        azure_ad_token_provider=get_bearer_token_provider(
            _credential, "https://cognitiveservices.azure.com/.default"
        ),
        api_version=os.environ.get("AOAI_API_VERSION", "2024-10-21"),
    )


def _load_cache() -> dict[str, list[float]]:
    if not CACHE.exists():
        return {}
    with CACHE.open() as f:
        return {row["text"]: row["embedding"] for row in map(json.loads, f)}


def embed(texts: list[str], batch_size: int = 100) -> list[list[float]]:
    cache = _load_cache()
    missing = [t for t in dict.fromkeys(texts) if t not in cache]
    if missing:
        client, model = _aoai(), os.environ["AOAI_EMBED_DEPLOYMENT"]
        with CACHE.open("a") as f:
            for start in range(0, len(missing), batch_size):
                batch = missing[start:start + batch_size]
                resp = client.embeddings.create(model=model, input=batch)
                for text, d in zip(batch, resp.data):
                    cache[text] = d.embedding
                    f.write(json.dumps({"text": text, "embedding": d.embedding}) + "\n")
    vectors = [cache[t] for t in texts]
    bad = {len(v) for v in vectors} - {DIMENSIONS}
    if bad:
        raise SystemExit(f"Embedding has {bad} dimensions but the vector policy expects {DIMENSIONS}.")
    return vectors
