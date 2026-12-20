# How live/test_launcher_cd.py and live/test_launcher_exe.py run the small program they build with csc: nothing of it
# can show on a screen. No console window (CREATE_NO_WINDOW), no Windows error box (the error mode, inherited), and no
# box from the .NET Framework's start-up shim when it can't start the program: COMPlus_NoGuiFromShim=1 in its
# environment (the shim's own setting; the program then just ends with 0x80131700). Every run has a time limit.
# An antivirus may remove a program it has never seen while it runs: then the test says so in one line, builds it
# again once and retries once, then fails plainly.
# prove(exe): the check of all this, on a private desktop that is never shown; check_retry: the rebuild and its limit.
import ctypes, os, shutil, subprocess, sys, time

SHIM_FAILED = 0x80131700                    # the shim could not start the program (with the setting: no box)
CREATE_NO_WINDOW = 0x08000000
if os.name == 'nt':
    ctypes.windll.kernel32.SetErrorMode(0x8003)   # no error box for this process and its children


def env():
    e = dict(os.environ)
    e['COMPlus_NoGuiFromShim'] = '1'
    return e


class Gone(Exception):
    pass


def run_once(exe, args, timeout, text=True):
    if not os.path.exists(exe):
        raise Gone('it is no longer there')
    try:
        r = subprocess.run([exe] + list(args), capture_output=True, text=text, timeout=timeout, env=env(),
                           stdin=subprocess.DEVNULL, creationflags=CREATE_NO_WINDOW)
    except subprocess.TimeoutExpired:
        raise
    except OSError as e:
        raise Gone('it could not start: %s' % e)
    if not os.path.exists(exe):
        raise Gone('it vanished while it ran')
    if r.returncode == SHIM_FAILED:
        raise Gone('the .NET Framework could not start it')
    return r


class Runner:
    """build() makes the program in a new folder and gives its path (None: the build failed)"""

    def __init__(self, build):
        self.build, self.retried, self.who = build, False, 'an antivirus'
        self.exe = build()

    def __call__(self, args, timeout=600, text=True):
        while True:
            try:
                return run_once(self.exe, args, timeout, text)
            except subprocess.TimeoutExpired:
                print('FAIL  the test program took more than %d s: stopped' % timeout)
                sys.exit(1)
            except Gone as g:
                if self.retried:
                    print(('FAIL  ' if self.who != 'this check' else '(the check) ') + 'the test program was removed again (%s): stopped' % g)
                    sys.exit(1)
                self.retried = True
                print('note  %s removed this test\'s program (%s): building it again and retrying once' % (self.who, g))
                self.exe = self.build()
                if not self.exe:
                    print('FAIL  the test program could not be built again: stopped')
                    sys.exit(1)


def prove(exe):
    """A copy of exe started suspended on a private desktop (never shown), made unreadable (its own ACL denies reading)
    before it runs, so the shim cannot start it. Back: (exit code, its windows) with the setting, then without it
    (killed after a few seconds if it waits on a box). None: not possible here"""
    from ctypes import wintypes as wt
    u32, k32 = ctypes.WinDLL('user32', use_last_error=True), ctypes.WinDLL('kernel32', use_last_error=True)
    u32.CreateDesktopW.restype = wt.HANDLE
    u32.CreateDesktopW.argtypes = [wt.LPCWSTR, wt.LPCWSTR, ctypes.c_void_p, wt.DWORD, wt.DWORD, ctypes.c_void_p]
    u32.EnumDesktopWindows.argtypes = [wt.HANDLE, ctypes.c_void_p, wt.LPARAM]
    u32.CloseDesktop.argtypes = [wt.HANDLE]

    class SI(ctypes.Structure):
        _fields_ = [('cb', wt.DWORD), ('lpReserved', wt.LPWSTR), ('lpDesktop', wt.LPWSTR), ('lpTitle', wt.LPWSTR),
                    ('dwX', wt.DWORD), ('dwY', wt.DWORD), ('dwXSize', wt.DWORD), ('dwYSize', wt.DWORD),
                    ('dwXCountChars', wt.DWORD), ('dwYCountChars', wt.DWORD), ('dwFillAttribute', wt.DWORD),
                    ('dwFlags', wt.DWORD), ('wShowWindow', wt.WORD), ('cbReserved2', wt.WORD),
                    ('lpReserved2', ctypes.c_void_p), ('hStdInput', wt.HANDLE), ('hStdOutput', wt.HANDLE), ('hStdError', wt.HANDLE)]

    class PI(ctypes.Structure):
        _fields_ = [('hProcess', wt.HANDLE), ('hThread', wt.HANDLE), ('dwProcessId', wt.DWORD), ('dwThreadId', wt.DWORD)]
    k32.CreateProcessW.argtypes = [wt.LPCWSTR, wt.LPWSTR, ctypes.c_void_p, ctypes.c_void_p, wt.BOOL, wt.DWORD, ctypes.c_void_p,
                                   wt.LPCWSTR, ctypes.POINTER(SI), ctypes.POINTER(PI)]
    for f in ('WaitForSingleObject', 'ResumeThread', 'CloseHandle', 'TerminateProcess', 'GetExitCodeProcess'):
        getattr(k32, f).argtypes = {'WaitForSingleObject': [wt.HANDLE, wt.DWORD], 'ResumeThread': [wt.HANDLE], 'CloseHandle': [wt.HANDLE],
                                    'TerminateProcess': [wt.HANDLE, wt.UINT], 'GetExitCodeProcess': [wt.HANDLE, ctypes.POINTER(wt.DWORD)]}[f]
    name = 'uplink_test_%d' % os.getpid()
    hd = u32.CreateDesktopW(name, None, None, 0, 0x10000000, None)
    if not hd:
        return None
    Enum = ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)
    user = os.environ.get('USERNAME', '')
    out = []
    try:
        for setting in (True, False):
            copy = os.path.join(os.path.dirname(exe), 'unreadable_%d.exe' % setting)
            shutil.copy(exe, copy)
            e = dict(os.environ)
            e.pop('COMPlus_NoGuiFromShim', None)
            if setting:
                e = env()
            blk = ctypes.create_unicode_buffer(''.join('%s=%s\0' % kv for kv in e.items()) + '\0')
            si = SI(); si.cb = ctypes.sizeof(SI); si.lpDesktop = 'WinSta0\\' + name
            pi = PI()
            # suspended, no window, Unicode environment
            if not k32.CreateProcessW(copy, ctypes.create_unicode_buffer('"%s"' % copy), None, None, False, 0x4 | 0x400 | CREATE_NO_WINDOW,
                                      blk, None, ctypes.byref(si), ctypes.byref(pi)):
                return None
            subprocess.run(['icacls', copy, '/deny', user + ':(RD)'], capture_output=True, creationflags=CREATE_NO_WINDOW)
            k32.ResumeThread(pi.hThread)
            seen, t0 = [], time.time()
            while time.time() - t0 < 6:
                found = []

                def cb(h, _):
                    q = wt.DWORD(); u32.GetWindowThreadProcessId(h, ctypes.byref(q))
                    if q.value == pi.dwProcessId and u32.IsWindowVisible(h):
                        s = ctypes.create_unicode_buffer(300); u32.GetWindowTextW(h, s, 300); found.append(s.value)
                    return True
                u32.EnumDesktopWindows(hd, Enum(cb), 0)
                seen = seen or found
                if k32.WaitForSingleObject(pi.hProcess, 100) == 0 or seen:
                    break
            if k32.WaitForSingleObject(pi.hProcess, 0) != 0:
                k32.TerminateProcess(pi.hProcess, 9); k32.WaitForSingleObject(pi.hProcess, 5000)
                code = None
            else:
                c = wt.DWORD(); k32.GetExitCodeProcess(pi.hProcess, ctypes.byref(c)); code = c.value
            k32.CloseHandle(pi.hThread); k32.CloseHandle(pi.hProcess)
            subprocess.run(['icacls', copy, '/remove:d', user], capture_output=True, creationflags=CREATE_NO_WINDOW)
            try:
                os.remove(copy)
            except OSError:
                pass
            out.append((code, seen))
    finally:
        u32.CloseDesktop(hd)
    return out


def check_prove(check, exe):
    """the unit check: with the setting, a program the shim can't start ends at once and shows nothing"""
    p = prove(exe)
    if p is None:
        print('skip  silent start failure (no private desktop here)')
        return
    (c1, w1), (c2, w2) = p
    check('a program that can\'t be started (made unreadable) ends silently: 0x%08X, no window' % SHIM_FAILED, c1 == SHIM_FAILED and not w1)
    if w2:
        print('ok    ... while without the setting the shim shows its box (seen on a private desktop, closed): %s' % w2[0])
    else:
        print('note  without the setting no box was seen here (exit %s)' % c2)


def check_retry(check, runner, args):
    """the unit check of the retry: the program removed once is built again and the call goes through; removed again,
    the test stops plainly. The runner is left as it was (a new build, its one retry still unused)"""
    runner.who = 'this check'
    os.remove(runner.exe)
    r = runner(args)
    check('the test program removed: said in one line, built again, the call went through', runner.retried and r.returncode == 0)
    os.remove(runner.exe)
    stopped = False
    try:
        runner(args)
    except SystemExit:
        stopped = True
    check('... removed a second time: the test stops plainly', stopped)
    runner.exe, runner.retried, runner.who = runner.build(), False, 'an antivirus'
    check('... (built again for the checks that follow)', runner.exe is not None)
