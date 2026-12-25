"""Run a program on a Windows desktop of its own (nothing shows on the owner's screens, it can't take the mouse) and wait for it.
  python tools/hidden_run.py [--timeout S] -- program args..."""
import ctypes, subprocess, sys
from ctypes import wintypes as W
u, k = ctypes.WinDLL('user32', use_last_error=True), ctypes.WinDLL('kernel32', use_last_error=True)


class SI(ctypes.Structure):
    _fields_ = [('cb', W.DWORD), ('r', W.LPWSTR), ('desk', W.LPWSTR), ('t', W.LPWSTR), ('x', W.DWORD), ('y', W.DWORD), ('w', W.DWORD), ('h', W.DWORD),
                ('cw', W.DWORD), ('ch', W.DWORD), ('fa', W.DWORD), ('fl', W.DWORD), ('sw', W.WORD), ('r2', W.WORD), ('r3', ctypes.c_void_p), ('i', W.HANDLE), ('o', W.HANDLE), ('e', W.HANDLE)]


class PI(ctypes.Structure):
    _fields_ = [('p', W.HANDLE), ('t', W.HANDLE), ('pid', W.DWORD), ('tid', W.DWORD)]


def run(cmd, timeout=300, cwd=None):
    u.CreateDesktopW.restype = W.HANDLE
    if not u.CreateDesktopW('zr_probe', None, None, 0, 0x10000000, None):
        raise OSError(ctypes.get_last_error())
    si, pi = SI(), PI()
    si.cb, si.desk = ctypes.sizeof(SI), 'WinSta0\\zr_probe'
    if not k.CreateProcessW(None, ctypes.create_unicode_buffer(subprocess.list2cmdline(cmd)), None, None, False, 0x08000000, None, cwd, ctypes.byref(si), ctypes.byref(pi)):
        raise OSError(ctypes.get_last_error())
    if k.WaitForSingleObject(pi.p, int(timeout * 1000)):
        k.TerminateProcess(pi.p, 9)                      # only the program started here
        return -9
    c = W.DWORD()
    k.GetExitCodeProcess(pi.p, ctypes.byref(c))
    return c.value


if __name__ == '__main__':
    i = sys.argv.index('--')
    t = float(sys.argv[sys.argv.index('--timeout') + 1]) if '--timeout' in sys.argv[:i] else 300
    print('exit', run(sys.argv[i + 1:], t))
