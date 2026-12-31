"""The one place where a script of tools/ or of the verify skill makes a temporary folder, and what removes it.

  From Python:  folder = runpy.run_path(f"{ROOT}/tools/scratch.py")["folder"]; made = folder("<word>")
  From a shell, in the repository's root, as tools/tests/test-start.sh does:
                scratch="$(/usr/bin/python3 -I tools/scratch.py <word>)" || exit 1
                trap 'rm -rf "$scratch"' EXIT

The folder is /tmp/qf-run.<word>.<eight letters>, the word in lower-case letters, and it goes when the script ends. With
keep=True, and from a shell, it is the caller's to remove. Each call first removes those of earlier runs whose own date is
more than a day old: what a killed run left, or a caller who did not remove what it was given. The Swift tests have the
same in kit/tests/Scratch.swift and the checks in checks/scratch.mjs: the names begin alike and one pattern knows them
all, the day is the same, and their folders lie in the Mac's temporary folder. checks/scratch-names.json holds the three to
the same names and the same day.

A day, because a folder's date changes only when something is added or removed directly in it: a run that works deeper, or
that the Mac slept through, has a folder older than its last work. Nothing of this project keeps a run's folder for a day
while it is at work. Looked at on 31 December 2026: a test bundle, a check and a tool live minutes. A session of
tools/standin plays a script of minutes. In a terminal it ends at --seconds too, seven minutes at most in the callers here,
and a headless one has no such limit and ends when claude does. A script of the verify skill that asks for a folder waits
for no person, and a lane that a person keeps open has its folders in .build/verify and none of these. Something new that
lives longer renews its folder's date while it lives.

/tmp and not the Mac's temporary folder, because a socket's path holds at most 103 bytes and that folder takes 49.

Why: until 31 December 2026 each session of tools/standin left a folder of 23 MB there.
"""
import atexit, os, re, secrets, shutil, stat, sys, time

HOURS = 24
LETTERS = "BCDFGHJKLMNPQRSTVWXZ"  # no vowel and no digit, so that no word and no date is a run's name


def is_run(name):
    """Whether this whole name is one that this place or one of the other two gives."""
    return re.fullmatch(r"qf-run\.(?:[a-z]+\.)?[BCDFGHJKLMNPQRSTVWXZ]{8}", name) is not None


def sweep(parent):
    """Removes each folder directly in this one whose whole name is a run's and whose own date is more than a day old, and
    never a file or a link. A younger one stays, because it can be a run's that is at work."""
    for name in filter(is_run, os.listdir(parent)):
        path = f"{parent}/{name}"
        try:
            its = os.lstat(path)  # the link's own, when the name is a link's
            if stat.S_ISDIR(its.st_mode) and time.time() - its.st_mtime > HOURS * 3600:
                shutil.rmtree(path, ignore_errors=True)
        except OSError:
            pass  # another run's sweep took it first


def folder(word, keep=False, parent="/tmp"):
    name = f"qf-run.{word}." + "".join(secrets.choice(LETTERS) for _ in range(8))
    if not is_run(name):
        raise ValueError(f"{word!r} is not a word of lower-case letters, so no sweep would know the folder.")
    sweep(parent)
    made = f"{parent}/{name}"
    os.mkdir(made, 0o700)
    if not keep:
        atexit.register(shutil.rmtree, made, ignore_errors=True)
    return made


if __name__ == "__main__":
    print(folder(sys.argv[1], True, *sys.argv[2:]))
