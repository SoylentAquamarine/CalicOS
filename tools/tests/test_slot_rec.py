"""Power loss model for two independently writable sectors on C."""
import re
import unittest
from pathlib import Path
from struct import pack, pack_into
from zlib import crc32

from tools.tests import slot_rec as s

SERIAL = 0xfedcba98
OLD = (s.ZERO, s.ZERO)
IDA = bytes(range(16))
IDB = bytes(range(16, 32))
INIT = (s.INIT, s.A, IDA)
WANT = (s.WANT, s.B, IDB)


def write(pair, *args):
    new = s.next_record(pair, SERIAL, *args)
    assert new is not None and s.check(new, SERIAL)
    result = list(pair)
    result[s.overwrite(pair, SERIAL)] = new
    return tuple(result)


def current(pair):
    return pair[s.choose(pair, SERIAL)]


def edit(block, offset, data):
    buf = bytearray(block)
    buf[offset:offset + len(data)] = data
    pack_into("<I", buf, 508, crc32(buf[:508]))
    return bytes(buf)


BASE = write(OLD, *INIT)
PENDING = write(BASE, *WANT)
RUNNING = write(PENDING, s.START)
GOOD = write(RUNNING, s.SUCCESS)
BAD = write(RUNNING, s.FAIL)
BACK = write(GOOD, s.BACK)
EMPTY = write(GOOD, s.DROP)
OTHER = b"y" * 512


class SlotTests(unittest.TestCase):
    def test_constants(self):
        path = Path(__file__).resolve().parents[2] / "src/System/Boot/SlotRec.HC"
        defs = re.findall(r"^#define SR_(\w+) (\w+)$", path.read_text(), re.M)
        expected = {k: v for k, v in vars(s).items() if k.isupper() and isinstance(v, int)}
        self.assertEqual(len(defs), len(expected))
        self.assertEqual({k: int(v, 0) for k, v in defs}, expected)
        for start in range(8):
            self.assertNotEqual((start + s.FIRST) // 8, (start + s.SECOND) // 8)
        self.assertEqual(current(PENDING)[:60],
                         pack("<4sIQIBBBxI16s16s", b"SLOT", 1, 2, SERIAL, 1, 2, 1, 1, IDA, IDB))

    def test_transitions(self):
        want_a = (s.WANT, s.A, IDA)
        actions = [INIT, WANT, want_a, (s.START,), (s.SUCCESS,), (s.FAIL,), (s.BACK,), (s.DROP,), (s.CANCEL,)]
        for pair, plan, allowed in [
                (OLD, s.A, [INIT]), (BASE, s.A, [WANT]),
                (PENDING, s.B | s.MARK, [(s.START,), (s.CANCEL,)]),
                (RUNNING, s.A, [(s.SUCCESS,), (s.FAIL,)]),
                (BAD, s.A, [WANT]), (GOOD, s.B, [(s.BACK,), (s.DROP,)]),
                (BACK, s.A, [(s.BACK,), (s.DROP,)]), (EMPTY, s.B, [want_a])]:
            self.assertEqual(s.boot(pair, SERIAL), plan)
            for args in actions:
                self.assertEqual(s.next_record(pair, SERIAL, *args) is not None, args in allowed)
        for build in (None, b"x", bytes(16), bytes(17)):
            self.assertIsNone(s.next_record(BASE, SERIAL, s.WANT, s.B, build))
        self.assertIsNone(s.next_record(PENDING, SERIAL, s.START, s.B))
        pending = write(EMPTY, *want_a)
        self.assertEqual(current(pending)[24:28], pack("<I", 2))
        self.assertEqual(s.boot(pending, SERIAL), s.A | s.MARK)
        running = write(pending, s.START)
        self.assertEqual(s.boot(running, SERIAL), s.B)
        self.assertEqual(s.boot(write(running, s.SUCCESS), SERIAL), s.A)
        self.assertEqual(s.boot(write(running, s.FAIL), SERIAL), s.B)

    def test_cancel(self):
        """A try that can't start: the active system stays, the other counts as empty, and an update works again."""
        for pair, active, again in ((PENDING, s.A, WANT), (write(EMPTY, s.WANT, s.A, IDA), s.B, (s.WANT, s.A, IDA))):
            done = write(pair, s.CANCEL)
            self.assertEqual(s.boot(done, SERIAL), active)
            self.assertFalse(s.known(current(done), s.A + s.B - active))
            self.assertIsNone(s.next_record(done, SERIAL, s.CANCEL))
            write(done, *again)
            target = s.overwrite(pair, SERIAL)
            for cut in range(513):
                disk = list(pair)
                disk[target] = done[target][:cut] + pair[target][cut:]
                self.assertIn(current(disk), (current(pair), current(done)))

    def test_validation(self):
        rec = current(PENDING)
        for pos, data in [(0, b"?"), (4, b"\x02"), (8, bytes(8)), (20, b"\x03"),
                          (21, b"\x01"), (22, b"\x03"), (22, b"\0"), (23, b"x"),
                          (24, bytes(4)), (28, bytes(16)), (44, bytes(16)),
                          (60, b"x"), (507, b"x")]:
            self.assertFalse(s.check(edit(rec, pos, data), SERIAL), pos)
        self.assertEqual(s.choose(OLD, SERIAL), s.LEGACY)
        self.assertEqual(s.choose((rec, rec), SERIAL), s.LEFT)
        conflict = (rec, edit(rec, 22, bytes([s.STARTED])))
        for pair in (conflict, (b"x" + bytes(511), rec[:-1] + b"?"), (rec[:-1] + b"?", OTHER)):
            self.assertEqual(s.choose(pair, SERIAL), s.DAMAGED)
            self.assertEqual(s.overwrite(pair, SERIAL), s.DAMAGED)
            self.assertEqual(s.boot(pair, SERIAL), s.NONE)
            self.assertIsNone(s.next_record(pair, SERIAL, *INIT))
        self.assertEqual(s.choose(GOOD, SERIAL + 1), s.DAMAGED)

    def test_limits(self):
        def numbered(n):
            return edit(current(BASE), 8, pack("<Q", n))
        high = 1 << 63
        end = (1 << 64) - 1
        self.assertEqual(s.choose((numbered(high - 1), numbered(high)), SERIAL), s.RIGHT)
        for n in range(end - 2, end + 1):
            self.assertIsNone(s.next_record((numbered(n), s.ZERO), SERIAL, *WANT))
        pair = write((numbered(end - 3), s.ZERO), *WANT)
        pair = write(write(pair, s.START), s.SUCCESS)
        self.assertEqual(s.sequence(current(pair)), end)
        self.assertIsNone(s.next_record(pair, SERIAL, s.BACK))
        full = edit(current(BASE), 24, b"\xff" * 4)
        self.assertIsNone(s.next_record((full, s.ZERO), SERIAL, *WANT))

    def test_every_bit(self):
        for index in (0, 1):
            for bit in range(4096):
                pair = list(RUNNING)
                buf = bytearray(pair[index])
                buf[bit // 8] ^= 1 << (bit % 8)
                pair[index] = bytes(buf)
                self.assertEqual(s.choose(pair, SERIAL), 1 - index, (index, bit))

    def test_power_cuts(self):
        # Walk both outcomes, rebooting at each prefix of each write.
        # A durable START without a handoff also consumes the attempt.
        for outcome in (s.SUCCESS, s.FAIL):
            pair = BASE
            launched = False
            steps = [WANT, (s.START,), (outcome,)]
            if outcome == s.SUCCESS:
                steps += [(s.BACK,), (s.DROP,)]
            for args in steps:
                after = write(pair, *args)
                target = s.overwrite(pair, SERIAL)
                self.assertNotEqual(target, s.choose(pair, SERIAL))
                for cut in range(513):
                    disk = list(pair)
                    disk[target] = after[target][:cut] + pair[target][cut:]
                    self.assertIn(s.choose(disk, SERIAL), (s.LEFT, s.RIGHT))
                    self.assertIn(current(disk), (current(pair), current(after)))
                    plan = s.boot(disk, SERIAL)
                    if plan & s.MARK:
                        self.assertFalse(launched)
                        self.assertEqual(plan, s.B | s.MARK)
                        disk = write(disk, s.START)
                        self.assertEqual(s.boot(disk, SERIAL), s.A)
                        disk = write(disk, s.FAIL)
                        self.assertEqual(s.boot(disk, SERIAL), s.A)
                    elif current(disk) == current(GOOD):
                        self.assertEqual(outcome, s.SUCCESS)
                        self.assertEqual(plan, s.B)
                    else:
                        self.assertEqual(plan, s.A)
                pair = after
                if args == (s.START,):
                    launched = True
                    self.assertEqual(s.boot(pair, SERIAL), s.A)
            self.assertEqual(s.boot(pair, SERIAL), s.A)

    def test_first_install(self):
        for cut in range(513):
            disk = (BASE[0][:cut] + s.ZERO[cut:], s.ZERO)
            self.assertEqual(s.boot(disk, SERIAL), s.A)
            if disk != BASE:  # and the first write can be done again
                self.assertEqual(write(disk, *INIT), BASE)


if __name__ == "__main__":
    unittest.main()
