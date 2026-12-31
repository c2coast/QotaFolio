"""The one place where a script of tools/ or of the verify skill makes a temporary folder, and what removes it.

  From Python:  folder = runpy.run_path(f"{ROOT}/tools/scratch.py")["folder"]; made = folder("<word>")
  From a shell: scratch="$(/usr/bin/python3 -I tools/scratch.py <word>)" and trap 'rm -rf "$scratch"' EXIT

The folder is /tmp/qf-run.<word>.<eight characters>, and it goes when the script ends. With keep=True, and from a shell, it is
the caller's to remove. Each call first removes those of earlier runs, whose name begins with qf-run. and which nothing
has changed for three hours: what a killed run left, or a caller who did not remove what it was given. It goes by age
alone, because a younger one can be a run's that is at work. The Swift tests have the same in kit/tests/Scratch.swift and
the checks in checks/scratch.mjs, with the same name and the same hours.

/tmp and not the Mac's temporary folder, because a socket's path holds at most 103 bytes and that folder takes 49.

Why: until 31 December 2026 each session of tools/standin left a folder of 23 MB there.
"""
import atexit, os, shutil, sys, tempfile, time

MARK, HOURS = "qf-run.", 3


def sweep(parent):
    for name in os.listdir(parent):
        path = f"{parent}/{name}"
        try:
            if name.startswith(MARK) and time.time() - os.lstat(path).st_mtime > HOURS * 3600:
                shutil.rmtree(path, ignore_errors=True)
        except OSError:
            pass  # another run's sweep took it first


def folder(word, keep=False, parent="/tmp"):
    sweep(parent)
    made = tempfile.mkdtemp(prefix=f"{MARK}{word}.", dir=parent)
    if not keep:
        atexit.register(shutil.rmtree, made, ignore_errors=True)
    return made


if __name__ == "__main__":
    print(folder(sys.argv[1], True, *sys.argv[2:]))
