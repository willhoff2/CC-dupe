# Typing into text boxes off Windows

LLM-generated; not reviewed by a human.

User report: in the save dialog, Backspace deletes the suggested name but letters do not appear.

**Cause.** On Windows a character arrives as `WM_CHAR`, and `IMEManager` sends it to the focused text
entry gadget as `GWM_IME_CHAR`. Off Windows the window seam queued it as `WINDOW_EVENT_TEXT` and
`PlatformWindowHost` had no case for it. Backspace worked because the gadget handles it as a key.
Every text box in both games was affected.

**Fix.** `PlatformWindowHost` delivers `WINDOW_EVENT_TEXT` the way `IMEManager`'s `WM_CHAR` case does.
The Cocoa backend no longer reports two things as text, because the gadget appends whatever it is
sent: the Backspace key, whose AppKit character is 0x7F, and Command combinations. Nor does it report
Ctrl+digit, which AppKit gives a character and Windows does not. The keypad's Enter key arrives as
`\r`, as on Windows, so it submits.

## Measured on 2026-12-27 (M1 Pro, macOS 26.6.1)

`scripts/macos-text-entry-probe.py` posts `NSEvent`s to the running game and reads the skirmish
menu's player name box, which is the same gadget as the save dialog's. It empties the box with
Backspace, then types `C- take 2x`, Backspace and Cmd-V:

| Build | After the Backspaces | After typing |
|---|---|---|
| Zero Hour at `0047fd94f` | empty | empty |
| Zero Hour, this change | empty | `C- take 2` |
| Generals, this change | empty | `C- take 2` |

`scripts/macos-cocoa-key-routing-test.py` has new cases for Backspace and Cmd-C. Before the change
both were reported as text.

**Not verified:** the save dialog itself, and a hand on the keyboard. The screen was locked, so the key-routing test's own run skips; its new cases were run
from a copy without the wait for focus.

**Not covered:** dead keys and input methods, which need `NSTextInputClient`; emoji, which arrive as two
halves; Enter on the SDL2 backend, whose text events never carry it. No CI test covers
`PlatformWindowHost`'s half, which only the probe exercises.
