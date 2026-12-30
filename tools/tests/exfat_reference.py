"""Small independent reference reader for whole-volume exFAT test images."""
from struct import unpack_from, pack


def checksum(data, bits=32):
    value = 0
    for byte in data:
        value = (((value & 1) << (bits - 1)) + (value >> 1) + byte) % (1 << bits)
    return value


def require(ok):
    if not ok:
        raise ValueError("invalid exFAT metadata")


def boot_sum(image):
    return checksum(image[:106] + image[108:112] + image[113:11*512])


class Volume:
    def __init__(self, image):
        self.image = image
        require(image[3:11] == b'EXFAT   ' and image[510:512] == b'\x55\xaa')
        require(image[108] == 9 and image[109] <= 16 and image[110] == 1)
        require(image[11*512:12*512] == pack('<I', boot_sum(image))*128)
        total, fat, length, heap, count, self.root = unpack_from('<Q5I', image, 72)
        self.bs = 512 << image[109]
        self.limit = count + 2
        self.heap = heap * 512
        self.fat = fat * 512
        require(24 <= fat and fat+length <= heap and length*128 >= self.limit)
        require(self.heap + count*self.bs <= total*512 <= len(image))
        self.bitmap = None
        entries = list(self.entries(self.chain(self.root)))
        bitmap, = (e for e in entries if e[0] == 0x81 and not e[1])
        upper, = (e for e in entries if e[0] == 0x82)
        self.map_start, size = unpack_from('<IQ', bitmap, 20)
        require(size == (count+7)//8)
        self.bitmap = self.chain(self.map_start, size)
        require(self.used(self.root) and self.used(self.map_start))
        table = self.chain(*unpack_from('<IQ', upper, 20))
        require(checksum(table) == unpack_from('<I', upper, 4)[0])
        self.upper = []
        words = iter(unpack_from(f'<{len(table)//2}H', table))
        for word in words:
            if word == 65535 and len(self.upper) < 65535:
                start = len(self.upper)
                run = next(words, 0)
                require(0 < run <= 65536-start)
                self.upper.extend(range(start, start+run))
            else:
                self.upper.append(word)
        require(len(self.upper) == 65536)

    def offset(self, c):
        require(2 <= c < self.limit)
        return self.heap + (c-2)*self.bs

    def used(self, c):
        return self.bitmap[(c-2)//8] & (1 << ((c-2)%8))

    def chain(self, c, size=None, linear=False):
        data, seen = bytearray(), set()
        while size is None or len(data) < size:
            pos = self.offset(c)
            require(c not in seen and (self.bitmap is None or self.used(c)))
            seen.add(c)
            data.extend(self.image[pos:pos+self.bs])
            c = c+1 if linear else unpack_from('<I', self.image, self.fat+c*4)[0]
            if c == 0xffffffff:
                break
        require(size is None or len(data) >= size)
        return data[:size]

    @staticmethod
    def entries(data):
        for i in range(0, len(data), 32):
            if not data[i]:
                break
            yield data[i:i+32]

    def fold(self, name):
        return b''.join(pack('<H', self.upper[ord(ch)]) for ch in name)

    def read(self, path):
        data = self.chain(self.root)
        parts = path.split('/')
        for level, part in enumerate(parts):
            entries = self.entries(data)
            for primary in entries:
                if primary[0] == 0x85:
                    extra = [next(entries, b'') for _ in range(primary[1])]
                    require(2 <= len(extra) <= 18 and all(extra))
                    stream = extra[0]
                    require(stream[0] == 0xc0 and all(e[0] == 0xc1 for e in extra[1:]))
                    raw = primary[:2] + primary[4:] + b''.join(extra)
                    require(checksum(raw, 16) == unpack_from('<H', primary, 2)[0])
                    name = b''.join(e[2:] for e in extra[1:])[:stream[3]*2].decode('utf-16le')
                    require(checksum(self.fold(name), 16) == unpack_from('<H', stream, 4)[0])
                    if self.fold(name) == self.fold(part):
                        require(bool(primary[4] & 16) == (level+1 < len(parts)))
                        c, size = unpack_from('<IQ', stream, 20)
                        valid, = unpack_from('<Q', stream, 8)
                        require(valid <= size)
                        if size and not stream[1] & 2:
                            require(len(self.chain(c)) == ((size+self.bs-1)//self.bs)*self.bs)
                        data = self.chain(c, size, stream[1] & 2)
                        data[valid:] = bytes(size-valid)
                        break
            else:
                raise FileNotFoundError(part)
        return bytes(data)
