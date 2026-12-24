"""The most memory each of the simulator's processes held in every phase of ViewerTests.testMeasure.
usage: watch.py <simulator udid> <log>   (stop it with SIGTERM; phases come from /tmp/viewer/phase)"""
import collections, ctypes, pathlib, signal, subprocess, sys, time

udid, log = sys.argv[1], open(sys.argv[2], 'w', buffering=1)
lib = ctypes.CDLL('/usr/lib/libproc.dylib')
NAMES = ('user system pkg_idle interrupt pageins wired resident footprint start exit c_user c_system c_pkg c_int c_pageins c_elapsed read written '
         'q1 q2 q3 q4 q5 q6 q7 billed serviced logical lifetime_max instructions cycles b_energy s_energy interval_max runnable').split()


class Usage(ctypes.Structure):   # rusage_info_v4
    _fields_ = [('uuid', ctypes.c_uint8 * 16)] + [(n, ctypes.c_uint64) for n in NAMES]


def usage(pid):
    u = Usage()
    return u if lib.proc_pid_rusage(pid, 4, ctypes.byref(u)) == 0 else None


def processes():
    out = subprocess.run(['ps', '-axo', 'pid=,comm='], capture_output=True, text=True).stdout
    for line in out.splitlines():
        pid, _, path = line.strip().partition(' ')
        if 'CoreSimulator' in path or 'SimRender' in path or 'SimMetal' in path or 'Simulator' in path:
            yield int(pid), path.rsplit('/', 1)[-1]


phase_file, recorder = pathlib.Path('/tmp/viewer/phase'), None
most, now_phase, listed, procs = collections.defaultdict(int), '', 0, []


def table(*_):
    if recorder: recorder.send_signal(signal.SIGINT)
    phases = list(dict.fromkeys(p for p, _ in most)); names = sorted({n for _, n in most})
    for n in names:
        row = [most.get((p, n), 0) / 2**20 for p in phases]
        if max(row) - min(row) > 15 or 'backboard' in n or 'SimRender' in n or 'PocketArchive' in n:
            print(f'FOOTPRINT {n}: ' + ', '.join(f'{p}={v:.0f}' for p, v in zip(phases, row)), file=log)
    print('FOOTPRINT end', file=log); sys.exit(0)


signal.signal(signal.SIGTERM, table)
while True:
    try: phase = phase_file.read_text().strip()
    except OSError: phase = ''
    if time.time() - listed > 1: procs, listed = list(processes()), time.time()
    if phase != now_phase:
        now_phase = phase
        for pid, _ in procs: lib.proc_reset_footprint_interval(pid)
        rec = 'rec-' in phase
        if rec and not recorder:
            recorder = subprocess.Popen(['xcrun', 'simctl', 'io', udid, 'recordVideo', '--force', f'/tmp/viewer/{phase}.mov'], stdout=log, stderr=log)
        if not rec and recorder: recorder.send_signal(signal.SIGINT); recorder = None
    if phase:
        for pid, name in procs:
            u = usage(pid)
            if u: most[phase, name] = max(most[phase, name], u.footprint, u.interval_max)
    time.sleep(0.1)
