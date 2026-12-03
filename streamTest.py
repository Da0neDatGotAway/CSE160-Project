"""Project 4 stream-socket scenarios on the star topology (links 1-2, 2-3, 2-4).

    python streamTest.py A|B|C|pause|close|api     (no argument: runs SCENARIO below)

Every client/server pair is two hops apart (via node 2). Output is the
node=... lines from the Project4App and transport channels, in time order.
"""
import sys
import tempfile

from TestSim import TestSim
from run import (cmdStreamServer, cmdStreamClient, cmdStreamStart,
                 pauseReceiver, resumeReceiver, cmdSockRead)

SEED = 16022          # fixed so runs are reproducible
CONNECT_WAIT = 200    # both connections established before either starts
TRANSFER_WAIT = 4000  # 256 bytes each way plus close, including retransmission gaps


def make_sim():
    s = TestSim()
    s.moteids = []  # TestSim keeps this at class level; reset for a fresh sim
    s.t.randomSeed(SEED)
    s.loadTopo("star.topo")
    s.loadNoise("no_noise.txt")
    s.bootAll()
    log = tempfile.TemporaryFile(mode="w+")
    for channel in (s.P4_APP_CHANNEL, s.TRANSPORT_CHANNEL, s.GENERAL_CHANNEL):
        s.addChannel(channel, log)
    s.runTime(100)  # neighbor discovery + distance-vector convergence
    s.ping(1, 3, "p4")
    s.runTime(20)
    s.ping(1, 4, "p4")
    s.runTime(20)
    s.notes = []
    return s, log


def note(s, text):
    s.notes.append("=== %s %s" % (s.t.timeStr(), text))


def finish(name, s, log, expected):
    log.flush()
    log.seek(0)
    lines = [l for l in log if "node=" in l or "Ping Reply" in l]
    print "\n######## Scenario %s ########" % name
    for n in s.notes:
        print n
    for l in lines:
        sys.stdout.write(l)
    ok = sum(1 for l in lines if " SUCCESS " in l)
    print "%s scenario %s: %d/%d connections SUCCESS" % (
        "PASS" if ok == expected else "FAIL", name, ok, expected)


def connect_and_start(s, servers, clients, hold=()):
    for node, port in servers:
        cmdStreamServer(s, node, port)
    for c in clients:
        cmdStreamClient(s, *c)
    s.runTime(CONNECT_WAIT)
    for c in clients:
        cmdStreamStart(s, c[0], c[1], 1 if c[1] in hold else 0)


def basic(name, servers, clients):
    s, log = make_sim()
    connect_and_start(s, servers, clients)
    s.runTime(TRANSFER_WAIT)
    finish(name, s, log, len(clients))


def scenario_A():
    # One client node, one server: one listener, accepted twice
    basic("A", [(3, 41)], [(1, 10, 3, 41, "A"), (1, 11, 3, 41, "B")])


def scenario_B():
    # One client node, two servers
    basic("B", [(3, 41), (4, 41)], [(1, 10, 3, 41, "A"), (1, 11, 4, 41, "B")])


def scenario_C():
    # Two client nodes reusing local port 10, one server
    basic("C", [(3, 41)], [(1, 10, 3, 41, "A"), (4, 10, 3, 41, "C")])


def scenario_pause():
    # Scenario A with reads paused on node 3 fd 1 (first accepted connection):
    # its receive buffer fills, the other connection still completes.
    s, log = make_sim()
    cmdStreamServer(s, 3, 41)
    cmdStreamClient(s, 1, 10, 3, 41, "A")
    cmdStreamClient(s, 1, 11, 3, 41, "B")
    s.runTime(CONNECT_WAIT)
    note(s, "pausing reads on node 3 fd 1")
    pauseReceiver(s, 3, 1)  # run.py helper: also runs the sim so the command is delivered
    cmdStreamStart(s, 1, 10)
    cmdStreamStart(s, 1, 11)
    s.runTime(TRANSFER_WAIT)
    note(s, "resuming reads on node 3 fd 1")
    resumeReceiver(s, 3, 1)
    s.runTime(TRANSFER_WAIT)
    finish("pause", s, log, 2)


def scenario_close():
    # Scenario A where port 10 stays open after its echo, port 11 closes,
    # then port 10 exchanges a short extra message. Finally a new client
    # shows the listener and the freed descriptors are reusable.
    s, log = make_sim()
    connect_and_start(s, [(3, 41)],
                      [(1, 10, 3, 41, "A"), (1, 11, 3, 41, "B")], hold=(10,))
    s.runTime(TRANSFER_WAIT)
    note(s, "port 11 closed, port 10 held open; sending extra message on port 10")
    cmdStreamStart(s, 1, 10)
    s.runTime(TRANSFER_WAIT)
    note(s, "new client on port 12 to the same listener")
    cmdStreamClient(s, 1, 12, 3, 41, "D")
    s.runTime(CONNECT_WAIT)
    cmdStreamStart(s, 1, 12)
    s.runTime(TRANSFER_WAIT)
    finish("close", s, log, 3)


MAX_NUM_OF_SOCKETS = 10  # includes/socket.h


def log_text(log):
    log.flush()
    log.seek(0)
    text = log.read()
    log.seek(0, 2)  # back to the end so TOSSIM keeps appending
    return text


def scenario_api():
    # API checks. Result codes (includes/socket.h): -1 EBADF, -2 EINVAL,
    # -3 EADDRINUSE, -6 EWOULDBLOCK; read() returning 0 with capacity > 0 is EOF.
    s, log = make_sim()
    cmdStreamServer(s, 3, 41)               # node 3: listener is fd 0
    cmdSockRead(s, 3, 99)                   # invalid descriptor
    cmdSockRead(s, 3, 0)                    # listener can't be read: invalid state
    cmdStreamClient(s, 3, 41, 1, 10, "X")   # bind to node 3's occupied port 41
    cmdStreamClient(s, 1, 10, 3, 41, "A")   # real connection, accepted as node 3 fd 1
    s.runTime(CONNECT_WAIT)
    cmdSockRead(s, 1, 0)                    # connected, nothing sent yet: would-block
    cmdStreamStart(s, 1, 10)
    # Client closes after its echo; the server's read() then returns 0 (EOF)
    for unused in range(400):
        s.runTime(10)
        if "EOF on socket 1" in log_text(log):
            break
    cmdSockRead(s, 3, 1)                    # still EOF (0), not would-block
    # Descriptor exhaustion on node 2 (no sockets yet): one listener per slot, plus one
    for port in range(50, 51 + MAX_NUM_OF_SOCKETS):
        s.testServer(2, port)
        s.runTime(5)
    s.closeTCP(2, 0)                        # free one slot...
    s.runTime(5)
    s.testServer(2, 70)                     # ...and it can be reused
    s.runTime(5)

    text = log_text(log)
    checks = [
        ("invalid descriptor -> EBADF", "node=3 fd=99 API read(capacity=7) = -1"),
        ("listener read -> EINVAL", "node=3 fd=0 API read(capacity=7) = -2"),
        ("occupied-port bind -> EADDRINUSE", "CLIENT_FAILED local port 41 err=-3"),
        ("empty open socket -> would-block", "node=1 fd=0 API read(capacity=7) = -6"),
        ("peer closed + drained -> EOF (server)", "EOF on socket 1"),
        ("peer closed + drained -> EOF (direct read)", "node=3 fd=1 API read(capacity=7) = 0"),
        ("descriptor table exhaustion", "Test server: descriptor table full"),
        ("slot reusable after close", "Test server listening on node 2 port 70 socket 0"),
    ]
    print "\n######## Scenario api ########"
    for l in text.splitlines():
        if " API " in l or "CLIENT_FAILED" in l or "EOF on" in l or "Test server" in l:
            print l
    passed = 0
    for name, expected in checks:
        ok = expected in text
        passed += ok
        print "%s %s" % ("PASS" if ok else "FAIL", name)
    print "%s scenario api: %d/%d checks" % (
        "PASS" if passed == len(checks) else "FAIL", passed, len(checks))


SCENARIOS = [("A", scenario_A), ("B", scenario_B), ("C", scenario_C),
             ("pause", scenario_pause), ("close", scenario_close), ("api", scenario_api)]

# Scenario run when no argument is given (e.g. from the VS Code launch config).
# One scenario per run: node state lives in TOSSIM's C globals for the whole process.
SCENARIO = "A"

if __name__ == "__main__":
    name = sys.argv[1] if len(sys.argv) > 1 else SCENARIO
    dict(SCENARIOS)[name]()
