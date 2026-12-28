#!/usr/bin/env python3
"""Type into a real text box of the running game and read back what it holds.

User report: in the save dialog Backspace worked and letters did not. Characters reached the window
seam as WINDOW_EVENT_TEXT and the engine dropped them (docs/porting/text-entry.md).

This launches the real binary under LLDB, opens the skirmish menu, focuses its player name box (the
same gadget as the save dialog's), and posts NSEvents to the app's own queue, so they take the whole
path: Window_Pump(), Translate(), PlatformWindowHost, the text entry gadget. That needs neither
keyboard focus nor an unlocked screen, and no real key is pressed.

The binary must sit in a run directory and carry `com.apple.security.get-task-allow`
(docs/porting/campaign-cinematic-camera-drift.md). Set CNC_USER_DATA to keep it off your own saves.

Usage:
    python3 scripts/macos-text-entry-probe.py --run-dir <run dir> --executable zh --out /tmp/t.json
"""

import argparse
import importlib.util
import json
import os
import subprocess
import sys
import time
import traceback
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
XCODE_PYTHON = Path("/Applications/Xcode.app/Contents/Developer/usr/bin/python3")
MENU = "Menus/SkirmishGameOptionsMenu.wnd"
TEXT_BOX = "SkirmishGameOptionsMenu.wnd:TextEntryPlayerName"
# Runs once a frame on the main thread, between the engine's own updates.
SAFE_POINT = "GameEngine::update"

BACKSPACE = (0x33, 0x7F)
SHIFT = 1 << 17
COMMAND = 1 << 20
# (virtual key, character, modifier flags)
TYPED = [(0x08, ord("C"), SHIFT), (0x1B, ord("-"), 0), (0x31, ord(" "), 0), (0x11, ord("t"), 0),
         (0x00, ord("a"), 0), (0x28, ord("k"), 0), (0x0E, ord("e"), 0), (0x31, ord(" "), 0),
         (0x13, ord("2"), 0), (0x07, ord("x"), 0), (*BACKSPACE, 0), (0x09, ord("v"), COMMAND)]
EXPECTED = "C- take 2"


def require_lldb():
    """Re-exec this script under a Python that can import LLDB's module, as the other probes do."""
    try:
        import lldb  # noqa: F401
        return
    except ImportError:
        pass
    if os.environ.get("TEXT_ENTRY_PROBE_REEXEC"):
        sys.exit("no lldb python module, even under %s" % sys.executable)
    lldb_path = subprocess.run(["lldb", "-P"], capture_output=True, text=True,
                               check=True).stdout.strip()
    environment = dict(os.environ, PYTHONPATH=lldb_path, TEXT_ENTRY_PROBE_REEXEC="1")
    interpreter = str(XCODE_PYTHON) if XCODE_PYTHON.exists() else sys.executable
    os.execve(interpreter, [interpreter, os.path.abspath(__file__)] + sys.argv[1:], environment)


def load_session_module():
    path = REPO / "scripts" / "macos-game-end-mouse-lock-probe.py"
    spec = importlib.util.spec_from_file_location("game_end_probe", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def at_safe_point(session, work, timeout=30.0):
    """Run `work(evaluate)` on the main thread at the top of a frame, and return its result."""
    outcome = {}

    def action(reader):
        frame = session.process.GetSelectedThread().GetFrameAtIndex(0)

        def evaluate(expression, language=None):
            options = session.lldb.SBExpressionOptions()
            if language is not None:
                options.SetLanguage(language)
            value = frame.EvaluateExpression(expression, options)
            # 0x1001 is LLDB's "expression returned no value", which a void call gives.
            if value.GetError().Fail() and value.GetError().GetError() != 0x1001:
                raise RuntimeError("%s: %s" % (expression, value.GetError().GetCString()))
            return value
        try:
            outcome["result"] = work(evaluate)
        except Exception as error:  # re-raised below, on the probe's own thread
            outcome["error"] = error
        return "done"

    def arm(_reader):
        breakpoint = session.target.BreakpointCreateByName(SAFE_POINT)
        if breakpoint.GetNumLocations() == 0:
            raise RuntimeError("no %s in the binary" % SAFE_POINT)
        session.actions[breakpoint.GetID()] = action
    session.stopped(arm)
    deadline = time.time() + timeout
    while not outcome and time.time() < deadline:
        time.sleep(0.1)
    if "error" in outcome:
        raise outcome["error"]
    if not outcome:
        raise RuntimeError("the game never reached %s" % SAFE_POINT)
    return outcome["result"]


def box_expression(body):
    return ("GameWindow *box = TheWindowManager->winGetWindowFromId((GameWindow *)0, "
            "(int)TheNameKeyGenerator->nameToKey(\"%s\")); %s" % (TEXT_BOX, body))


def read_box(evaluate):
    """The box's text, read from memory: UnicodeString's accessors are inlined out of the binary."""
    data = "((_EntryData *)box->m_userData)->text->m_textString.m_data"
    text = ""
    while True:
        character = evaluate(box_expression(
            "%s ? (int)((wchar_t *)(%s + 1))[%d] : 0" % (data, data, len(text)))).GetValueAsSigned()
        if character == 0:
            return text
        text += chr(character)


def post_keys(evaluate, language, keys):
    for virtual_key, character, modifiers in keys:
        for event_type in (10, 11):    # NSEventTypeKeyDown, NSEventTypeKeyUp
            evaluate(
                "unsigned short character = %d; id text = (id)[(Class)objc_getClass(\"NSString\") "
                "stringWithCharacters:&character length:(unsigned long)1]; id event = (id)[(Class)"
                "objc_getClass(\"NSEvent\") keyEventWithType:(unsigned long)%d location:(CGPoint)"
                "{0, 0} modifierFlags:(unsigned long)%d timestamp:(double)0 windowNumber:(long)0 "
                "context:(id)0 characters:text charactersIgnoringModifiers:text isARepeat:(BOOL)0 "
                "keyCode:(unsigned short)%d]; (void)[(id)NSApp postEvent:event atStart:(BOOL)0];"
                % (character, event_type, modifiers, virtual_key), language)


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--run-dir", type=Path, required=True)
    parser.add_argument("--executable", default="zh")
    parser.add_argument("--out", type=Path, required=True, help="JSON report (outside the repo)")
    args = parser.parse_args()
    if sys.platform != "darwin":
        raise SystemExit("this probe drives the Cocoa build and needs macOS")
    require_lldb()
    import lldb
    session_module = load_session_module()
    run_dir = args.run_dir.expanduser().resolve()
    session = session_module.GameSession(
        lldb, session_module.load_input_drive(), run_dir / args.executable, run_dir,
        ["-win", "-nologo", "-noshellmap", "-xres", "1024", "-yres", "768"],
        args.out.with_suffix(".stderr.log"))
    report = {"expected": EXPECTED}
    status = 1
    try:
        time.sleep(5.0)
        session_module.wait_for(
            session, lambda snap: (snap.get("shell_top") or "").endswith("MainMenu.wnd"), 60, 1.0)
        at_safe_point(session, lambda evaluate: evaluate(
            "TheShell->push(AsciiString(\"%s\"), false)" % MENU))
        session_module.wait_for(
            session, lambda snap: (snap.get("shell_top") or "").endswith(MENU.split("/")[1]),
            30, 1.0)
        time.sleep(1.0)
        report["before"] = at_safe_point(session, read_box)
        at_safe_point(session, lambda evaluate: evaluate(
            box_expression("TheWindowManager->winSetFocus(box)")))
        # Backspace over the name first: it worked before the fix and must still work.
        for keys in ([(*BACKSPACE, 0)] * len(report["before"]), TYPED):
            at_safe_point(session, lambda evaluate, batch=keys: post_keys(
                evaluate, lldb.eLanguageTypeObjC_plus_plus, batch))
            time.sleep(1.5)
            report.setdefault("after", []).append(at_safe_point(session, read_box))
        passed = report["after"] == ["", EXPECTED]
        report["passed"] = passed
        status = 0 if passed else 1
    except Exception:  # recorded: os._exit below would otherwise swallow it
        report["error"] = traceback.format_exc()
    finally:
        report["records"] = [r for r in session.records if r["event"] in ("crash", "process-ended")]
        args.out.write_text(json.dumps(report, indent=2) + "\n")
        print(json.dumps(report, indent=2))
        session.kill()
        sys.stdout.flush()
        os._exit(status)


if __name__ == "__main__":
    main()
