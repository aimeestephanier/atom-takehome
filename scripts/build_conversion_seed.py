"""Build seeds/ref_ks2_scaled_score_conversion.csv from the 2025 KS2 scaled score tables.

Source (the only source used):
    https://www.gov.uk/government/publications/key-stage-2-tests-2025-scaled-scores/2025-key-stage-2-scaled-score-conversion-tables
    "Published 8 July 2025"

GOV.UK lists raw scores 0-2 as "No scaled score" ("Pupils need to have a raw score of at
least 3 marks to be awarded the minimum scaled score"). Those rows are written with an
empty scaled_score (NULL in BigQuery) so that every raw score has a row.

Run from the repo root:
    python3 scripts/build_conversion_seed.py
"""

import csv
from pathlib import Path

TEST_YEAR = 2025
FIRST_SCORED_RAW = 3  # raw scores below this have no scaled score
OUTPUT = Path(__file__).resolve().parent.parent / "seeds" / "ref_ks2_scaled_score_conversion.csv"

# Scaled scores in raw-score order, starting at raw score 3 (FIRST_SCORED_RAW).
# Ten values per line: the first line is raw 3-12, the second raw 13-22, and so on.
SCALED_FROM_RAW_3 = {
    "mathematics": [  # raw 3-110
        80, 80, 80, 81, 82, 83, 84, 84, 85, 85,
        86, 86, 87, 87, 88, 88, 89, 89, 89, 90,
        90, 91, 91, 91, 92, 92, 92, 92, 93, 93,
        93, 94, 94, 94, 94, 95, 95, 95, 95, 96,
        96, 96, 96, 97, 97, 97, 97, 98, 98, 98,
        98, 99, 99, 99, 99, 100, 100, 100, 100, 101,
        101, 101, 101, 102, 102, 102, 102, 102, 103, 103,
        103, 103, 104, 104, 104, 105, 105, 105, 105, 106,
        106, 106, 106, 107, 107, 107, 108, 108, 108, 109,
        109, 109, 110, 110, 111, 111, 112, 112, 113, 113,
        114, 115, 116, 117, 118, 119, 120, 120,
    ],
    "reading": [  # raw 3-50
        80, 80, 82, 83, 84, 85, 86, 87, 88, 89,
        89, 90, 91, 92, 92, 93, 94, 95, 95, 96,
        97, 97, 98, 99, 99, 100, 101, 101, 102, 103,
        104, 104, 105, 106, 107, 108, 109, 110, 111, 112,
        113, 114, 116, 117, 119, 120, 120, 120,
    ],
    "gps": [  # grammar, punctuation and spelling; raw 3-70
        80, 80, 82, 83, 84, 85, 86, 86, 87, 88,
        89, 89, 90, 90, 91, 92, 92, 93, 93, 94,
        94, 95, 95, 96, 96, 97, 97, 98, 98, 98,
        99, 99, 100, 100, 101, 101, 102, 102, 103, 103,
        104, 104, 105, 105, 106, 106, 107, 108, 108, 109,
        109, 110, 111, 111, 112, 113, 114, 115, 116, 117,
        118, 119, 120, 120, 120, 120, 120, 120,
    ],
}

EXPECTED_ROW_COUNTS = {"mathematics": 111, "reading": 51, "gps": 71}
EXPECTED_STANDARD_RAW = {"mathematics": 58, "reading": 28, "gps": 35}  # 2025 thresholds


def build_rows():
    rows = []
    for test, scaled in SCALED_FROM_RAW_3.items():
        for raw in range(FIRST_SCORED_RAW):
            rows.append((TEST_YEAR, test, raw, None))
        for offset, score in enumerate(scaled):
            rows.append((TEST_YEAR, test, FIRST_SCORED_RAW + offset, score))
    return rows


def check(rows):
    results = []

    def record(name, ok):
        results.append((name, ok))
        print(f"  [{'PASS' if ok else 'FAIL'}] {name}")

    by_test = {}
    for _, test, raw, scaled in rows:
        by_test.setdefault(test, {})[raw] = scaled

    for test, expected in EXPECTED_ROW_COUNTS.items():
        record(f"{test}: {len(by_test[test])} rows (expected {expected})", len(by_test[test]) == expected)
    total = sum(EXPECTED_ROW_COUNTS.values())
    record(f"total: {len(rows)} rows (expected {total})", len(rows) == total)

    for test, table in by_test.items():
        record(
            f"{test}: raw scores are 0..{max(table)} with no gaps",
            sorted(table) == list(range(max(table) + 1)),
        )
        scored = [table[raw] for raw in sorted(table) if table[raw] is not None]
        record(f"{test}: every scaled score is between 80 and 120", all(80 <= s <= 120 for s in scored))
        record(
            f"{test}: scaled score never goes down as raw score goes up",
            all(a <= b for a, b in zip(scored, scored[1:])),
        )
        record(
            f"{test}: only raw 0-{FIRST_SCORED_RAW - 1} have no scaled score",
            all((table[raw] is None) == (raw < FIRST_SCORED_RAW) for raw in table),
        )

    for test, threshold in EXPECTED_STANDARD_RAW.items():
        table = by_test[test]
        record(
            f"{test}: raw {threshold} -> {table[threshold]} (expected 100); "
            f"raw {threshold - 1} -> {table[threshold - 1]} (expected < 100)",
            table[threshold] == 100 and table[threshold - 1] < 100,
        )

    for test, table in by_test.items():
        top = max(table)
        record(f"{test}: max raw {top} -> {table[top]} (expected 120)", table[top] == 120)

    return all(ok for _, ok in results)


def main():
    rows = build_rows()
    print("Assertions:")
    if not check(rows):
        raise SystemExit("One or more checks failed; CSV not written.")

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    with OUTPUT.open("w", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["test_year", "sats_test", "raw_score", "scaled_score"])
        for year, test, raw, scaled in rows:
            writer.writerow([year, test, raw, "" if scaled is None else scaled])
    print(f"\nWrote {len(rows)} rows to {OUTPUT}")


if __name__ == "__main__":
    main()
