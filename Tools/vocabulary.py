"""Extract scores from the pinned unigram model. No third-party Python modules."""
from pathlib import Path
import struct, sys

def fields(payload):
    stream = iter(payload)
    def integer():
        n = 0
        for shift in range(0, 70, 7):
            b = next(stream)
            n |= (b & 127) << shift
            if b < 128:
                return n
        raise ValueError("invalid protobuf")
    for key in stream:
        if key >= 128:
            key = (key & 127) | (integer() << 7)
        kind = key & 7
        if kind == 0:
            value = integer()
        elif kind in (1, 2, 5):
            size = integer() if kind == 2 else (8 if kind == 1 else 4)
            value = bytes(next(stream) for _ in range(size))
        else:
            raise ValueError("unsupported wire type")
        yield key >> 3, value

root = Path('.build/kws/model')
tokens = (root/'tokens.txt').read_text().splitlines()
rows = []
for number, data in fields((root/'bpe.model').read_bytes()):
    if number == 1:
        item = dict(fields(data))
        text = item[1].decode()
        assert tokens[len(rows)] == f'{text} {len(rows)}'
        rows.append((text, struct.unpack('<f', item[2])[0]))
    if number == 2:
        assert dict(fields(data)).get(3, 1) == 1
assert len(rows) == len(tokens)
Path(sys.argv[1]).write_text(''.join(f'{word} {score}\n' for word, score in rows[3:]))
