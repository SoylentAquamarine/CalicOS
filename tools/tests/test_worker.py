#!/usr/bin/env python3
"""The test worker's server (tools/worker.py) without a virtual machine: jobs that are deleted while it reads them."""
import json
import os
import shutil
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

TOP = Path(tempfile.mkdtemp(prefix="worker-test-"))
os.environ.update(WORKER_DIR=str(TOP / "worker"), WORKER_LOCKS=str(TOP / "locks"))
from tools import worker  # noqa: E402


def tearDownModule():
    shutil.rmtree(TOP)


class Ear:
    def __init__(self):
        self.sent = b""

    def sendall(self, data):
        self.sent += data


class Deleted(unittest.TestCase):
    def setUp(self):
        self.assertTrue(str(worker.HOME).startswith(str(TOP)))
        for folder in (worker.HOME, worker.LOCKS):
            shutil.rmtree(folder, ignore_errors=True)
            folder.mkdir(parents=True)
        worker.write(worker.HOME / "computers.json", json.dumps({"vm": {"host": "vm", "ip": "127.0.0.1"}}))
        self.numbers = [worker.add([("Run.HC", b"1;\n")], harmless=True) for _ in range(3)]
        self.server = worker.Server("127.0.0.1", 0)
        self.server.say = lambda text: None
        self.addCleanup(self.server.ear.close)
        self.addCleanup(self.server.free, "vm")

    def folder(self, number):
        return worker.HOME / "jobs" / str(number)

    def gone(self, number):
        """This job disappears after the list of folders was made, right before its file is read."""
        real = worker.load

        def load(folder):
            if folder.name == str(number):
                shutil.rmtree(folder, ignore_errors=True)
            return real(folder)
        return mock.patch.object(worker, "load", load)

    def run_job(self, number, given):
        job = worker.load(self.folder(number))
        job.update(state="running", on="vm", given=given)
        worker.save(self.folder(number), job)
        self.server.take("vm", number)

    def test_late_job_is_given_up_though_another_disappears(self):
        self.run_job(self.numbers[0], time.time() - 10000)
        with self.gone(self.numbers[1]):
            self.server.late()
        self.assertEqual(worker.load(self.folder(self.numbers[0]))["how"], "no answer")
        self.assertNotIn("vm", self.server.held)
        self.assertFalse((worker.LOCKS / "box-vm.who").exists())

    def test_next_job_comes_though_the_first_disappears(self):
        ear = Ear()
        with self.gone(self.numbers[0]):
            self.server.next(ear, "vm", "0" * 32, False, "x")
        self.assertTrue(ear.sent.startswith(b"JOB "))
        self.assertEqual(worker.load(self.folder(self.numbers[1]))["state"], "running")

    def test_running_job_itself_disappears(self):
        self.run_job(self.numbers[0], time.time())
        job = worker.load(self.folder(self.numbers[0]))
        shutil.rmtree(self.folder(self.numbers[0]))
        self.server.ended(self.folder(self.numbers[0]), job, "ok")
        self.assertNotIn("vm", self.server.held)

    def test_result_of_a_deleted_job(self):
        ear = Ear()
        shutil.rmtree(self.folder(self.numbers[0]))
        with self.gone(self.numbers[1]):
            self.server.done(ear, lambda n: b"", "vm", self.numbers[1], 1, 0, 0, "x", "ok")
        self.assertEqual(ear.sent, b"OK\n")

    def test_what_a_program_wrote_cannot_steer_a_terminal(self):
        self.run_job(self.numbers[0], time.time())
        self.server.done(Ear(), lambda n: b"", "vm", self.numbers[0], 1, 0, 0, "x", "crashed the system: \x1b[2J\x9b1m")
        self.assertEqual(worker.load(self.folder(self.numbers[0]))["how"], "crashed the system: .[2J.1m")


if __name__ == "__main__":
    unittest.main()
