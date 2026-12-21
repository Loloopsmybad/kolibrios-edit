r"""Run every automated 32-bit self-test and report a combined result.

Usage:  py 32\selftest_all.py
No human feedback, screenshots or manual key presses are required.
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SUITES = ("selftest.py", "selftest_mouse.py", "selftest_overlap.py",
          "selftest_scroll.py", "selftest_scroll_edge.py",
          "selftest_keyring.py", "selftest_syscall.py", "selftest_desktop.py",
          "selftest_camera.py", "selftest_usb.py", "selftest_smp.py")


def main():
    results = []
    for suite in SUITES:
        print("\n" + "=" * 64)
        print("RUNNING " + suite)
        print("=" * 64)
        subprocess.call(["taskkill", "/F", "/IM", "qemu-system-x86_64.exe"],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        code = subprocess.call([sys.executable, os.path.join(HERE, suite)])
        results.append((suite, code == 0))
        # Each suite kills its own QEMU instance; make sure none linger.
    print("\n" + "=" * 64)
    for suite, ok in results:
        print(("PASS" if ok else "FAIL") + "  " + suite)
    ok = all(ok for _, ok in results)
    print("\nALL SUITES PASSED" if ok else "\nSOME SUITES FAILED")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
