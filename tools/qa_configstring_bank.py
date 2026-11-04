"""Convert a QA gamestate JSON dump into the native bank file format.

Input: the same document shape the Qt/Python sandbox used, e.g.
r1-mod's data/server/gamestate_qa.json:
    {"map_name": ..., "game_type": ..., "cs_checksum": N,
     "configstrings": [[index, "value"], ...]}

Output: one "index<TAB>value" line per non-empty slot, ascending index. The
native loader rejects empty values, duplicate indices, out-of-range indices and
typed slots that cannot hold a full string, and fails the whole bank closed.

Usage: python tools/qa_configstring_bank.py <gamestate.json> <bank.txt>
"""
import json
import sys
from pathlib import Path


def convert(document):
    entries = {}
    for index, value in document['configstrings']:
        index = int(index)
        if not 0 <= index < 7058:
            raise SystemExit(f'index {index} outside the QA table')
        if index in entries:
            raise SystemExit(f'duplicate index {index}')
        if value:
            if '\t' in value or '\n' in value or '\r' in value:
                raise SystemExit(f'index {index} value contains a separator')
            entries[index] = value
    return ''.join(f'{i}\t{entries[i]}\n' for i in sorted(entries))


def main():
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    document = json.loads(Path(sys.argv[1]).read_text(encoding='utf-8'))
    text = convert(document)
    Path(sys.argv[2]).write_text(text, encoding='utf-8')
    print(f'wrote {sys.argv[2]}: {text.count(chr(10))} slots, '
          f'{sum(len(v) + 1 for v in document["configstrings"] and [v for _, v in document["configstrings"] if v])} value bytes, '
          f'checksum {document.get("cs_checksum")}')


if __name__ == '__main__':
    main()
