"""Export a copied WeCruise test-results journal to portable JSONL."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import sys

NAME = re.compile(r"[0-9]{6}\.json")
COMMIT = re.compile(r"[0-9a-f]{40}")


def journal_rows(directory: Path):
    seen = set()
    for path in sorted(directory.iterdir()):
        if not NAME.fullmatch(path.name):
            continue  # interrupted staging and filesystem entries aren't results
        if not path.is_file() or path.is_symlink() or path.stat().st_size > 8192:
            raise ValueError(f"{path.name}: invalid journal file")
        row = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(row, dict) or type(row.get("schema")) is not int or row["schema"] != 1:
            raise ValueError(f"{path.name}: invalid or unsupported journal schema")
        key = row.get("id")
        commit = row.get("gitCommit")
        if (
            not isinstance(key, str)
            or not key
            or not isinstance(row.get("flightId"), str)
            or not isinstance(commit, str)
            or (commit != "unknown" and not COMMIT.fullmatch(commit))
            or row.get("outcome") not in {"completed", "interrupted"}
        ):
            raise ValueError(f"{path.name}: invalid journal identity or outcome")
        if key in seen:
            raise ValueError(f"{path.name}: duplicate result ID")
        seen.add(key)
        yield row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("journal", type=Path, help="copy of /data/test_results")
    args = parser.parse_args()
    try:
        # Validate all bounded summaries before writing any partially valid export.
        rows = list(journal_rows(args.journal))
        for row in rows:
            print(json.dumps(row, ensure_ascii=False, sort_keys=True, allow_nan=False))
    except (OSError, ValueError) as error:
        print(f"Test journal: {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
