"""Write the same 2,000 products, with embeddings, into both containers.

Why 2,000: quantizedFlat and DiskANN indexes are only used once a container
holds at least 1,000 vectors. Below that, queries scan every item.

Each run empties both containers first, so they hold exactly these products and
every write is a fresh insert. (Upserting by id isn't enough, because the
partition key is part of an item's identity.)

Usage:
  python load.py          # empty both containers, then load
  python load.py --keep   # skip the clean-up and upsert over what's there
"""
import argparse
import time

from common import containers, embed, products


def empty(container) -> int:
    """Delete every item. Returns how many were removed."""
    rows = list(container.query_items("SELECT c.id, c.category FROM c",
                                      enable_cross_partition_query=True))
    for r in rows:
        container.delete_item(r["id"], partition_key=r["category"])
    return len(rows)


def count(container) -> int:
    return list(container.query_items("SELECT VALUE COUNT(1) FROM c",
                                      enable_cross_partition_query=True))[0]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("-n", type=int, default=2000)
    ap.add_argument("--keep", action="store_true", help="don't empty the containers first")
    args = ap.parse_args()

    items = products(args.n)
    print(f"Embedding {len(items)} product descriptions...")
    for item, vec in zip(items, embed([i["text"] for i in items])):
        item["embedding"] = vec

    for name, container in containers().items():
        if not args.keep:
            removed = empty(container)
            if removed:
                print(f"{name}: removed {removed} existing items")

        charge = 0.0

        def hook(headers, _):
            nonlocal charge
            charge += float(headers.get("x-ms-request-charge", 0))

        t0 = time.perf_counter()
        print(f"{name}: writing {len(items)} items (takes a few minutes)...")
        for n, item in enumerate(items, 1):
            container.upsert_item(item, response_hook=hook)
            if n % 250 == 0 and n < len(items):
                print(f"  {n}/{len(items)}", flush=True)
        print(f"{name}: wrote {len(items)} items in {time.perf_counter() - t0:.0f}s, "
              f"{charge:,.0f} RU total ({charge / len(items):.1f} RU per item), "
              f"container now holds {count(container)} items")


if __name__ == "__main__":
    main()
