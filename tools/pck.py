"""Minimal Godot 4 PCK reader/writer (format 2 and 3, unencrypted)."""
import struct, hashlib, os, sys

class Pck:
    def __init__(self, path):
        self.path = path
        self.f = open(path, 'rb')
        f = self.f
        magic, self.ver, a, b, c = struct.unpack('<5I', f.read(20))
        assert magic == 0x43504447, 'not a pck'
        self.engine = (a, b, c)
        self.flags, self.base = struct.unpack('<IQ', f.read(12))
        if self.ver >= 3:
            dir_off, = struct.unpack('<Q', f.read(8))
            f.seek(dir_off)
        else:
            f.seek(16 * 4, 1)
        n, = struct.unpack('<I', f.read(4))
        self.entries = {}
        for _ in range(n):
            ln, = struct.unpack('<I', f.read(4))
            name = f.read(ln).rstrip(b'\0').decode('utf8')
            if name.startswith('res://'):
                name = name[6:]
            off, size = struct.unpack('<QQ', f.read(16))
            md5 = f.read(16).hex()
            fl, = struct.unpack('<I', f.read(4))
            # format 2+ : offsets are relative to file base
            self.entries[name] = (off + self.base, size, md5, fl)

    def get(self, name):
        off, size, _, _ = self.entries[name]
        self.f.seek(off)
        return self.f.read(size)

def write(path, files):
    """files: dict name -> bytes. Writes a v3 (Godot 4.4+) pack with relative offsets."""
    header = bytearray(104)
    struct.pack_into('<6I', header, 0, 0x43504447, 3, 4, 7, 2, 2)
    struct.pack_into('<Q', header, 24, 104)
    chunks, table, offset = [], [], 0
    for name, data in files.items():
        nb = name.encode() + b'\0'
        nb += b'\0' * ((4 - len(nb) % 4) % 4)
        row = struct.pack('<I', len(nb)) + nb + struct.pack('<QQ', offset, len(data)) + hashlib.md5(data).digest() + struct.pack('<I', 0)
        table.append(row)
        pad = b'\0' * ((16 - len(data) % 16) % 16)
        chunks.append(data + pad)
        offset += len(data) + len(pad)
    struct.pack_into('<Q', header, 32, 104 + offset)
    with open(path, 'wb') as f:
        f.write(header)
        for c in chunks: f.write(c)
        f.write(struct.pack('<I', len(files)))
        for r in table: f.write(r)

if __name__ == '__main__':
    p = Pck(sys.argv[1])
    cmd = sys.argv[2]
    if cmd == 'list':
        for n, (o, s, m, fl) in sorted(p.entries.items()):
            print(s, m, n)
    elif cmd == 'extract':
        out = sys.argv[3]
        import fnmatch
        pats = sys.argv[4:]
        k = 0
        for n in p.entries:
            if any(fnmatch.fnmatch(n, pt) for pt in pats):
                d = os.path.join(out, n)
                os.makedirs(os.path.dirname(d), exist_ok=True)
                open(d, 'wb').write(p.get(n)); k += 1
        print('extracted', k)
