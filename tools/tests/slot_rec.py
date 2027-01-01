"""C volume boot records. Callers serialize writes and verify durability."""
from struct import pack_into, unpack_from
from zlib import crc32

SIZE = 512
FIRST = 16
SECOND = 24
MAGIC = 0x544F4C53
VERSION = 1
OFF_MAGIC = 0
OFF_VERSION = 4
OFF_SEQ = 8
OFF_SERIAL = 16
OFF_ACTIVE = 20
OFF_TRIAL = 21
OFF_STATE = 22
OFF_PAD = 23
OFF_ATTEMPT = 24
OFF_A = 28
OFF_B = 44
ID_SIZE = 16
OFF_RESERVED = 60
OFF_CRC = 508
NONE = 0
A = 1
B = 2
SETTLED = 0
WANTED = 1
STARTED = 2
LEFT = 0
RIGHT = 1
LEGACY = 2
DAMAGED = 3
MARK = 4
INIT = 1
WANT = 2
START = 3
SUCCESS = 4
FAIL = 5
BACK = 6
DROP = 7
CANCEL = 8

ZERO = bytes(SIZE)


def sequence(block):
    return unpack_from("<Q", block, OFF_SEQ)[0]


def id_offset(slot):
    return OFF_A if slot == A else OFF_B


def known(block, slot):
    pos = id_offset(slot)
    return any(block[pos:pos + ID_SIZE])


def check(block, serial):
    if len(block) != SIZE or unpack_from("<I", block, OFF_CRC)[0] != crc32(block[:OFF_CRC]):
        return False
    if unpack_from("<II", block, OFF_MAGIC) != (MAGIC, VERSION) or not sequence(block):
        return False
    if unpack_from("<I", block, OFF_SERIAL)[0] != serial:
        return False
    active, trial, state, pad = block[OFF_ACTIVE:OFF_ATTEMPT]
    if pad or any(block[OFF_RESERVED:OFF_CRC]) or active not in (A, B) or not known(block, active):
        return False
    if state == SETTLED:
        return trial == NONE
    return (state in (WANTED, STARTED) and trial == A + B - active
            and known(block, trial) and any(block[OFF_ATTEMPT:OFF_A]))


def choose(pair, serial):
    left, right = pair
    if check(left, serial):
        if not check(right, serial) or sequence(left) > sequence(right):
            return LEFT
        if sequence(left) == sequence(right):
            return LEFT if left == right else DAMAGED
        return RIGHT
    if check(right, serial):
        return RIGHT
    # The second copy is first written after a good first one. So with one still
    # empty no update was ever begun, and the other is an INIT the power cut short.
    return LEGACY if ZERO in (left, right) else DAMAGED


def overwrite(pair, serial):
    choice = choose(pair, serial)
    if choice == DAMAGED:
        return DAMAGED
    return RIGHT if choice == LEFT else LEFT


def boot(pair, serial):
    choice = choose(pair, serial)
    if choice == DAMAGED:
        return NONE
    if choice == LEGACY:
        return A
    record = pair[choice]
    if record[OFF_STATE] == WANTED:
        return record[OFF_TRIAL] | MARK
    return record[OFF_ACTIVE]


def next_record(pair, serial, action, slot=NONE, build=None):
    """Return the proposed sector or None for an invalid step."""
    choice = choose(pair, serial)
    if choice == DAMAGED:
        return None
    if action in (INIT, WANT):
        if not build or len(build) != ID_SIZE or not any(build):
            return None
    elif slot != NONE or build is not None:
        return None

    if choice == LEGACY:
        if action != INIT or slot != A:
            return None
        out = bytearray(SIZE)
        pack_into("<IIQI", out, OFF_MAGIC, MAGIC, VERSION, 1, serial)
        out[OFF_ACTIVE] = A
        out[OFF_A:OFF_B] = build
    else:
        out = bytearray(pair[choice])
        seq = sequence(out)
        if seq == (1 << 64) - 1:
            return None
        pack_into("<Q", out, OFF_SEQ, seq + 1)
        active, trial, state = out[OFF_ACTIVE:OFF_PAD]
        other = A + B - active
        pos = id_offset(other)
        if action == WANT and state == SETTLED and slot == other and not known(out, other):
            attempt = unpack_from("<I", out, OFF_ATTEMPT)[0]
            if attempt == 0xffffffff or seq > (1 << 64) - 4:
                return None
            pack_into("<I", out, OFF_ATTEMPT, attempt + 1)
            out[pos:pos + ID_SIZE] = build
            out[OFF_TRIAL] = slot
            out[OFF_STATE] = WANTED
        elif action == START and state == WANTED:
            out[OFF_STATE] = STARTED
        elif action in (SUCCESS, FAIL) and state == STARTED:
            if action == SUCCESS:
                out[OFF_ACTIVE] = trial
            else:
                out[pos:pos + ID_SIZE] = bytes(ID_SIZE)
            out[OFF_TRIAL] = NONE
            out[OFF_STATE] = SETTLED
        elif action == CANCEL and state == WANTED:
            out[pos:pos + ID_SIZE] = bytes(ID_SIZE)
            out[OFF_TRIAL], out[OFF_STATE] = NONE, SETTLED
        elif action in (BACK, DROP) and state == SETTLED and known(out, other):
            if action == BACK:
                out[OFF_ACTIVE] = other
            else:
                out[pos:pos + ID_SIZE] = bytes(ID_SIZE)
        else:
            return None
    pack_into("<I", out, OFF_CRC, crc32(out[:OFF_CRC]))
    return bytes(out)
