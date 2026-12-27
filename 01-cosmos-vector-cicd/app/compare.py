"""Run the same similarity query against both containers and print RU and time.

Usage:
  python compare.py "something light to carry on a hiking trip"
  python compare.py "..." --runs 7                    # median of more runs
  python compare.py "..." --multiplier 10             # DiskANN: more accuracy, more RU
  python compare.py "..." --literal                   # vector pasted into the query text
"""
import argparse
import json
import statistics
import time

from common import containers, embed

SQL = (
    "SELECT TOP @k c.id, c.text, VectorDistance(c.embedding, @v{opts}) AS score "
    "FROM c ORDER BY VectorDistance(c.embedding, @v{opts})"
)


def run_query(container, sql, params):
    """Return rows, total RU across every request the SDK made, and elapsed ms."""
    charge = 0.0

    def hook(headers, _):
        nonlocal charge
        charge += float(headers.get("x-ms-request-charge", 0))

    t0 = time.perf_counter()
    rows = list(container.query_items(sql, parameters=params,
                                      enable_cross_partition_query=True,
                                      response_hook=hook))
    return rows, charge, (time.perf_counter() - t0) * 1000


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("question")
    ap.add_argument("--top", type=int, default=5)
    ap.add_argument("--runs", type=int, default=3, help="timed runs per container, after one warm-up")
    ap.add_argument("--multiplier", type=int, help="searchListSizeMultiplier for DiskANN")
    ap.add_argument("--literal", action="store_true",
                    help="write the vector into the query text instead of passing it as @v")
    args = ap.parse_args()

    opts = f", false, {{'searchListSizeMultiplier': {args.multiplier}}}" if args.multiplier else ""
    sql = SQL.format(opts=opts)
    vector = embed([args.question])[0]
    params = [{"name": "@k", "value": args.top}, {"name": "@v", "value": vector}]
    if args.literal:
        sql = sql.replace("@k", str(args.top)).replace("@v", json.dumps(vector))
        params = []

    print(f'Query: "{args.question}"\n')
    results = {}
    for name, container in containers().items():
        run_query(container, sql, params)  # warm-up run, not timed
        runs = [run_query(container, sql, params) for _ in range(args.runs)]
        rows = runs[-1][0]
        ru = statistics.median(r[1] for r in runs)
        ms = statistics.median(r[2] for r in runs)
        results[name] = (ru, ms, rows)
        print(f"{name:<18} {ru:>9.2f} RU   {ms:>7.0f} ms   (median of {args.runs})")
        for r in rows:
            print(f"    {r['score']:.4f}  {r['text']}")
        print()

    (ru_i, ms_i, rows_i), (ru_n, ms_n, rows_n) = results["products_indexed"], results["products_noindex"]
    if ru_i:
        print(f"Without the vector index the query cost {ru_n / ru_i:.1f}x the RUs.")
    overlap = len({r['id'] for r in rows_i} & {r['id'] for r in rows_n})
    print(f"Top-{args.top} overlap between the two: {overlap}/{args.top} "
          "(the indexed side is approximate, so small differences are normal).")


if __name__ == "__main__":
    main()
