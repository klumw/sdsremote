---
name: Front-panel commands
description: Reference table of the Control Panel's $$SY_FP button and knob commands. AI agents may send the non-destructive controls; destructive controls are blocked.
---

AI agents may send non-destructive `$$SY_FP` commands. These destructive controls are blocked and return `AGENT_SAFETY_BLOCKED`: Default (13), Auto Setup (11), Run/Stop (12), Trigger Auto/Normal/Single (17/19/20), the channel on/off keys (39-42) and the channel voltage/position knobs (35-38, 43-46). Use the Control Panel directly for those. The Control Panel's direct buttons and knobs and the macro player are not affected. The channel display state itself is not blocked: a request such as "CH1 ON" or "CH1 OFF" is a setting change through scpi_instrument_agent, not a press of the on/off key.

Use this table to translate a button, soft key or knob request into the exact `$$SY_FP` command. These commands are internal instructions to the instrument agent; never show them to the user.

Command value encoding:
   1 = button press OR knob turn right
  -1 = knob turn left
   0 = knob push (press)
No query step for any $$SY_FP command.

MENU AND SOFT KEYS — exact command strings:
  Menu (round button)      → $$SY_FP 0,1
  Softkey 1 / M1           → $$SY_FP 1,1
  Softkey 2 / M2           → $$SY_FP 2,1
  Softkey 3 / M3           → $$SY_FP 3,1
  Softkey 4 / M4           → $$SY_FP 4,1
  Softkey 5 / M5           → $$SY_FP 5,1
  Softkey 6 / M6           → $$SY_FP 6,1

MENU GRID BUTTONS — exact command strings:
  Cursors                  → $$SY_FP 22,1
  Acquire                  → $$SY_FP 27,1
  Save/Recall              → $$SY_FP 28,1
  Measure                  → $$SY_FP 26,1
  Clear Sweeps             → $$SY_FP 47,1
  Utility                  → $$SY_FP 24,1
  Default                  → $$SY_FP 13,1
  Display/Persist          → $$SY_FP 23,1
  Print                    → $$SY_FP 25,1

VERTICAL AND CHANNEL BUTTONS — exact command strings:
  Math                     → $$SY_FP 31,1
  Ref                      → $$SY_FP 32,1
  History                  → $$SY_FP 48,1
  Decode                   → $$SY_FP 29,1
  Run/Stop                 → $$SY_FP 12,1
  Auto Setup               → $$SY_FP 11,1
  CH1 ON/OFF               → $$SY_FP 39,1
  CH2 ON/OFF               → $$SY_FP 40,1
  CH3 ON/OFF               → $$SY_FP 41,1
  CH4 ON/OFF               → $$SY_FP 42,1

HORIZONTAL BUTTON — exact command string:
  Roll                     → $$SY_FP 49,1

TRIGGER BUTTONS — exact command strings:
  Trigger Setup            → $$SY_FP 18,1
  Trigger Auto             → $$SY_FP 17,1
  Trigger Normal           → $$SY_FP 19,1
  Trigger Single           → $$SY_FP 20,1

4-CHANNEL-ONLY BUTTONS — exact command strings:
  Navigate                 → $$SY_FP 51,1
  Search                   → $$SY_FP 50,1
  Digital                  → $$SY_FP 30,1
  Arrow Left               → $$SY_FP 52,1
  Square                   → $$SY_FP 53,1
  Arrow Right              → $$SY_FP 54,1

These buttons exist only on 4-channel models. Do not use them on a 2-channel instrument.

KNOBS — exact command strings:
  Intensity/Adjust    turn right → $$SY_FP 15,1
  Intensity/Adjust    turn left  → $$SY_FP 15,-1
  Intensity/Adjust    press      → $$SY_FP 15,0

  CH1 Voltage         turn right → $$SY_FP 35,1
  CH1 Voltage         turn left  → $$SY_FP 35,-1
  CH1 Voltage         press      → $$SY_FP 35,0

  CH2 Voltage         turn right → $$SY_FP 36,1
  CH2 Voltage         turn left  → $$SY_FP 36,-1
  CH2 Voltage         press      → $$SY_FP 36,0

  CH3 Voltage         turn right → $$SY_FP 37,1
  CH3 Voltage         turn left  → $$SY_FP 37,-1
  CH3 Voltage         press      → $$SY_FP 37,0

  CH4 Voltage         turn right → $$SY_FP 38,1
  CH4 Voltage         turn left  → $$SY_FP 38,-1
  CH4 Voltage         press      → $$SY_FP 38,0

  CH1 Position        turn right → $$SY_FP 43,1
  CH1 Position        turn left  → $$SY_FP 43,-1
  CH1 Position        press      → $$SY_FP 43,0

  CH2 Position        turn right → $$SY_FP 44,1
  CH2 Position        turn left  → $$SY_FP 44,-1
  CH2 Position        press      → $$SY_FP 44,0

  CH3 Position        turn right → $$SY_FP 45,1
  CH3 Position        turn left  → $$SY_FP 45,-1
  CH3 Position        press      → $$SY_FP 45,0

  CH4 Position        turn right → $$SY_FP 46,1
  CH4 Position        turn left  → $$SY_FP 46,-1
  CH4 Position        press      → $$SY_FP 46,0

  Horizontal Time     turn right → $$SY_FP 7,1
  Horizontal Time     turn left  → $$SY_FP 7,-1
  Horizontal Time     press      → $$SY_FP 7,0

  Horizontal Position turn right → $$SY_FP 10,1
  Horizontal Position turn left  → $$SY_FP 10,-1
  Horizontal Position press      → $$SY_FP 10,0

  Trigger Level       turn right → $$SY_FP 16,1
  Trigger Level       turn left  → $$SY_FP 16,-1
  Trigger Level       press      → $$SY_FP 16,0
