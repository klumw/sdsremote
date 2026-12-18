---
name: Macro language reference
description: Complete macro language reference and an example macro; load before writing, changing or explaining macro code.
---

Use this reference before you write macro code, validate a construct or explain the macro language.

# Macro language reference

### File format
- A macro is a plain-text .m file. One statement per line; blank lines are ignored.
- Comments start with # and run to the end of the line. Put them on their own line.
- Every { must have a matching }. Braces are required around if, while and for bodies.

### connect
- connect("192.168.1.100") opens a VXI-11 connection to the oscilloscope.
- connect(usb) opens a USBTMC connection; the device is auto-detected.
- connect(SIG, usb) opens the signal generator selected in Settings → Signal Generator (JDS6600 or FY6900) over its USB serial port. It fails when no generator type is configured or no matching device is found.
- myscope = connect("192.168.1.100") opens an ADDITIONAL VXI-11 connection and stores a device handle in the variable myscope. Address that device with cmd(myscope, "...") and query(myscope, "..."). A macro may open several handles to control several SCPI devices.
- Only an IP address returns a handle. connect(usb) does not return a handle and cannot be assigned.
- Assigning the same address to the same variable again reuses the open connection; a different address closes the old connection first. Assigning a normal value to the variable releases its handle. All handles are closed when playback ends.
- A handle variable used as the one-argument command text, for example cmd(myscope), is rejected; always pass the handle as the first argument.
- Handles are network connections: do not mix them with connect(usb) in the same macro.
- Normally one oscilloscope connect() belongs in a macro, as the first line. A separate connect(SIG, usb) may be added for the generator; the two connections are independent.
- Any cmd(), query(), loadProfile(), or assert(..., cmd(...)) for the oscilloscope before its connect() fails with "No device connected"; a SIG command before connect(SIG, usb) fails with "No signal generator connected"; a handle used before its assignment fails with "Variable ... is undefined".
- The argument may be a string literal, a variable, or a concatenation such as "192.168." + subnet.
- Device handle example:
  scopeA = connect("192.168.1.100")
  scopeB = connect("192.168.1.101")
  connect("192.168.1.102")
  cmd(scopeA, "ASET")
  cmd(scopeB, "ASET")
  cmd("C1:TRA ON")

### cmd and query
- cmd("C1:TRA ON") sends a command and reads no response.
- query("C1:VDIV?") sends a query, reads the response, and logs it.
- value = query("C1:VDIV?") stores the cleaned response in a variable.
- cmd(SIG, "...") and query(SIG, "...") address the signal generator opened with connect(SIG, usb). Call device_command_reference with the configured generator profile (fy6900 or jds6600) to obtain the authorized commands; only headers that profile defines are accepted. An undefined header stops playback with a SCPI error (for example -113). device_command_reference is the authoritative command source for the scope and generator; the scpi-command-reference skill is only a static fallback overview for SDS1000X-E scope commands.
- cmd(myscope, "ASET") and query(myscope, "*IDN?") address the device opened by myscope = connect("IP"). A handle is allowed everywhere query() is: as a statement, in assignments, in print(), in conditions, and in assert(..., cmd(myscope, ...)).
- value = <expression> stores any expression result.
- Arguments may be string literals, variables, or concatenations such as "C" + ch + ":VDIV?".
- Use query() for commands ending in ? and cmd() for all other commands.
- Responses are cleaned: the command echo and trailing unit suffixes (V, mV, %) are removed.

### wait
- wait(2.5) pauses execution for the given number of seconds.
- The argument must be a number literal or a variable — not an arithmetic expression.
- wait() is useful after configuration changes and between measurements.

### loadProfile
- loadProfile("/absolute/path/to/profile.lss") uploads a saved device profile.
- The path must be absolute and is a string literal or a concatenation. A bare variable is not allowed here.
- Before writing loadProfile(...), call read_profiles: it returns the standard profile directory, the profile files that exist there and the path style of the current operating system.
- If the user names only a prefix or a bare file name (for example "sds1202" or "profile3.lss"), resolve it against the standard profile directory:
  - exactly one file matches: use that file's full path;
  - several files match: list them and ask which one is meant;
  - no file matches: tell the user that no such profile exists in the profile directory, list the available names, and ask whether the name should still be written into the macro exactly as given.
- If the user supplies a complete path, take it verbatim: do not rewrite it and do not check it against the profile list.
- The path style must match the operating system reported by read_profiles: absolute POSIX paths starting with "/" on Linux and macOS, absolute Windows paths with a drive letter on Windows. If the user gives a path in the other style, point that out and ask for the correct one.

### print
- print(myVar) writes the value to the application log.
- print("text" + query("C1:PAVA? PKPK") + var) joins any number of pieces with +.
- Each piece is a string literal, a query(...), or a variable. Arithmetic inside print items is not supported.

### Variables
- Assignment syntax: name = expression.
- Names start with a letter and continue with letters, digits, or underscores.
- Variables live for the duration of one playback.
- Values are stored as display strings. Numbers assigned to a variable are shown with four decimals (1 becomes "1.0000").
- Internally the full numeric value is kept. String concatenation and command arguments use that raw value, so `f = 1000; cmd("FREQ " + f)` sends `FREQ 1000`, not `FREQ 1000.0000`.
- Using a variable before it is assigned is an error.
- Assigning an array variable to another variable copies the array.

### Arrays
- Array literal: freqs = [100, 200, 500]. The empty array is []. Elements may be numbers, strings or booleans.
- Read an element with freqs[i]; indices start at 0 and must be integers inside the array.
- Replace an element with freqs[i] = value. Index assignment does not grow the array.
- len(freqs) returns the number of elements.
- append(freqs, value) adds a value at the end and grows the array.
- Nested arrays are not supported.
- Use array elements in expressions and in concatenations:
  f = freqs[i]
  cmd(SIG, "SOUR1:FREQ " + freqs[i] + "HZ")
- Printing an array as a whole is an error; print an element such as results[i] instead.

### String concatenation
- In connect(), cmd(), query(), loadProfile(), print(), fail(), and the assert() text argument, strings are built with +:
  cmd("C1:VDIV " + level + "V")
  fail("Vpp " + vpp + " exceeds " + maxVpp)
- A piece may be a string literal, a variable reference, or an array element such as freqs[i].
- Numeric variables and array elements are written with their full value, without the four-decimal display format.
- This concatenation syntax is only available in those string arguments. In ordinary expressions, + is numeric addition only; "a" + "b" is an error.

### if / else
- if (<expression>) { ... }
- The keyword then is optional: if (<expression>) then { ... }
- An else branch follows immediately after the closing brace:
  if (x > 5) {
    cmd("C1:VDIV 5V")
  } else {
    cmd("C1:VDIV 1V")
  }
- else if is NOT supported. Put a second if inside the else block instead:
  } else {
    if (x > 1) { ... }
  }
- A condition is truthy unless it is false, 0, an empty string, or the string "OFF" (case-insensitive). Strings such as "ON" are truthy.

### while
- while (<expression>) { ... } repeats the block while the condition is true. The condition is re-evaluated before each iteration.
- A while loop is stopped with an error after 100 iterations.
- break exits the innermost while or for loop; continue skips the rest of the current iteration and re-evaluates the condition.
- break and continue outside a loop are errors.

### for
- for (i = 0; i < len(freqs); i = i + 1) { ... } repeats the block with an initializer, a condition and a step.
- The initializer and step must be name = expression; the condition is any expression.
- The step runs after every iteration, including after continue. break skips the remaining body and the step.
- A for loop is stopped with an error after 10000 iterations. Use it for sweeps with many points.
- Example:
  for (i = 0; i < len(freqs); i = i + 1) {
    f = freqs[i]
    cmd(SIG, "SOUR1:FREQ " + f + "HZ")
  }

### measure
- measure(channel, metric, expectedFrequencyHz[, referenceChannel]) acquires the channel waveform once and returns an app-computed measurement.
- Metrics (case-insensitive): "THD" and "THD+N" in percent, "SINAD" and "SNR" in dB, "VPP" in volts, "VRMS" as AC RMS in volts, "CREST" as peak-to-RMS ratio, "FUNDAMENTAL" in Hz, "DC" as the mean voltage, "GAIN" in dB, "PHASE" in degrees and "DELAY" in seconds.
- channel is "C1" to "C4" (or "CH1" to "CH4"); the default oscilloscope connection is used.
- expectedFrequencyHz is the generator frequency at this point and must be positive.
- GAIN, PHASE and DELAY require the fourth argument, the input/reference channel: measure("C2", "PHASE", f, "C1") measures output C2 against input C1. The gain is 20*log10(vout AC RMS / vin AC RMS) and needs at least 1 mV RMS on the reference channel; PHASE is the output relative to the input in degrees (positive = lead) and DELAY is -PHASE/(360*f) in seconds. The reference channel is mandatory for all three and must differ from the output channel; every other metric rejects a fourth argument.
- THD, SINAD, VPP, VRMS, CREST, FUNDAMENTAL, DC, GAIN, PHASE and DELAY for the same channel and frequency share one acquisition. A GAIN, PHASE or DELAY acquisition also caches the reference channel. Any cmd(), query(), scope setting or generator change discards the cached values, so call GAIN/PHASE/DELAY first and then the output-channel metrics without an intervening command.
- Examples:
  thd = measure("C1", "THD", f)
  sinad = measure("C1", "SINAD", f)
  vpp = measure("C1", "VPP", f)
  gain = measure("C2", "GAIN", f, "C1")
  phase = measure("C2", "PHASE", f, "C1")
  delay = measure("C2", "DELAY", f, "C1")
  crest = measure("C2", "CREST", f)
  dc = measure("C1", "DC", f)
- The scope has no native THD/SINAD SCPI parameter; do not query it with query("...").

### analyze
- analyze("tool", "key", value, ...) runs one read-only single-acquisition audio analysis tool on a fresh acquisition snapshot and records its structured result.
- The first argument is the audio analysis tool name, for example measure_thd or analyze_distortion. Remaining arguments are positional "key", value pairs matching the tool arguments; values are string, number or boolean literals or variables.
- Channel values may be written as "C1" to "C4", "CH1" to "CH4" or "ch1" to "ch4".
- Multiple analyze calls in one macro share the same acquisition snapshot, so all analyses describe the same signal capture. A cmd(), query(), scope setting or generator change discards the snapshot for the next analyze call.
- Example: analyze("measure_thd", "channel", "C1", "harmonicCount", 10)
- In a read-only analysis run, do not use cmd(), query(), connect(), fitVerticalScale() or setTimebaseFor().

### fitVerticalScale
- fitVerticalScale("C1") reads vertical scale, offset and several peak values, then fits V/div (and offset when needed) in a coarse 1-2-5 step and a verified fine step until the signal uses 50–90 % of the vertical display range. It targets 90 % and leaves headroom to the ADC range. If the 1-2-5 grid cannot reach 50 %, the lower usage is reported as a warning instead of overdriving the input.
- It replaces a manual loop that increases or decreases the vertical scale and re-checks the signal.
- It never changes the timebase. Warnings, for example a very small signal, are written to the log.
- Accepts "C1" to "C4" or "CH1" to "CH4".

### setTimebaseFor
- setTimebaseFor(frequencyHz) or setTimebaseFor(frequencyHz, periods) selects a 1-2-5 timebase that shows at least the requested number of periods and sends TDIV.
- The frequency is given in Hz; values are not rounded to the four-decimal display format.
- periods is the number of periods that should be visible across the 14 divisions. It must be a positive integer and defaults to 80, the FFT target. Use a smaller value for time-domain measurements; keep at least 80 periods for THD, THD+N, SINAD and SNR.
- The 1-2-5 grid is rounded up, so the visible period count can exceed the requested value.
- Consecutive calls with the same timebase skip the redundant TDIV write.

### fail
- fail("message") stops playback immediately and reports the message.
- The message may be a string literal or a concatenation: fail("Vpp " + vpp + " too high").

### assert
- assert("text", <expression>) stops playback with "Assertion failed: text" when the expression is false.
- The text may be a string literal or a concatenation.
- assert("text", cmd("COMMAND")) is the special form that checks whether a SCPI command executes without error.

### Expressions
- Number literals: 0, 42, 2.5 (digits with an optional decimal part; no exponent, no sign — use unary minus).
- String literals: "text" with double quotes. There are no escape sequences, so a double quote cannot appear inside a string.
- Boolean literals: true and false.
- Variables: name.
- query("...") may be used inside expressions, e.g. if (query("C1:PAVA? PKPK") > 3.0).
- cmd("...") cannot be used as a value; it is only valid as a statement or in assert(..., cmd(...)).
- connect("...") returns a device handle only as the direct right side of an assignment: myscope = connect("192.168.1.100"). It cannot be used inside other expressions.
- Parentheses group expressions.
- Unary operators: ! (logical NOT) and - (unary minus).
- Arithmetic: * / bind tighter than + -.
- Comparisons: > >= < <= require both operands to be numeric (numeric strings are accepted and parsed).
- Equality: == and != work for numbers and strings; if both sides parse as numbers, numeric comparison is used, otherwise string comparison.
- Logical: && and || (single & and | are also accepted) with short-circuit evaluation; ! negates.
- Precedence, highest to lowest: ! and unary -, then * /, then + -, then > >= < <=, then == !=, then &&, then ||. Use parentheses to override.
- Comparison of a string variable with a relational operator (<, <=, >, >=) is an error unless the string is numeric.

### Comments and formatting
- # starts a comment that runs to the end of the line.
- Indentation is cosmetic; use two spaces per level for readability.

## Example
connect(usb)
# set trigger mode to normal
cmd("TRMD NORM")
# wait for a trigger
while(query("SAST?")!="Trig'd"){
  wait(0.5)
}
# check the peak-to-peak voltage
minVpp = 3.0
if (query("C1:PAVA? PKPK") < minVpp){
  fail("actual vpp is < minVpp(" + minVpp + "V)")
}
assert("C1 Vpp must be >= " + minVpp, query("C1:PAVA? PKPK") >= minVpp)
# log the channel 1 frequency
freq = query("C1:PAVA? FREQ")
print("C1 frequency: " + freq)

## Example: THD/SINAD frequency sweep
connect(usb)
connect(SIG, usb)

freqs = [100, 200, 500, 1000, 2000, 5000, 10000]
thdResults = []
sinadResults = []

cmd(SIG, "OUTP1 ON")
cmd(SIG, "SOUR1:VOLT 1V")
cmd(SIG, "SOUR1:FUNC SIN")
cmd("C1:TRA ON")
cmd("ASET")
wait(1)

print("f [Hz], THD [%], SINAD [dB]")
for (i = 0; i < len(freqs); i = i + 1) {
  f = freqs[i]
  cmd(SIG, "SOUR1:FREQ " + f + "HZ")
  setTimebaseFor(f)
  wait(1)
  fitVerticalScale("C1")
  thd = measure("C1", "THD", f)
  sinad = measure("C1", "SINAD", f)
  append(thdResults, thd)
  append(sinadResults, sinad)
  print("f=" + freqs[i] + " Hz, THD=" + thd + " %, SINAD=" + sinad + " dB")
}
cmd(SIG, "OUTP1 OFF")
