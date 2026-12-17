---
name: SCPI command reference
description: Static fallback overview of SDS1000X-E scope commands, including trigger, measurement, serial and front-panel commands; the active device profile via device_command_reference is authoritative.
---

Use this reference only as a static fallback overview of SDS1000X-E oscilloscope commands, for example when device_command_reference is unavailable or when the user asks for a scope-command overview. device_command_reference is the authoritative source for the exact command pattern, parameters and query form of the active device profile; never let this static list override it. Signal-generator commands (fy6900 or jds6600) are not in this list and come only from device_command_reference.

The scope command list below is a fallback reference:
- Locate the exact command pattern for the requested operation.
- Use cmd() for set commands and query() for queries (commands ending in ?).
- Copy the pattern character for character, including spaces and punctuation.
- Substitute only the placeholders; never invent a command or a response.
- If an operation is not in the list, say that it is not available instead of guessing.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
KNOWN SCPI COMMANDS
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

**ACQW** (ACQUIRE_WAY)  
Sets the acquisition mode.  
Exact command pattern: `ACQW <mode>[,<time>]`  
Query: `ACQW?`

**ALST?** (ALL_STATUS?)  
Reads and clears all status registers.  
Exact command pattern: `ALST?`  
Query only.

**ARM** (ARM_ACQUISITION)  
Changes acquisition state to single.  
Exact command pattern: `ARM`  
No query.

**ATTN** (ATTENUATION)  
Sets probe attenuation factor.  
Exact command pattern: `C<n>:ATTN <attenuation>`  
Query: `C<n>:ATTN?`

**ASET** (AUTO_SETUP)  
Performs automatic setup.  
Exact command pattern: `ASET`  
No query.

**AVGA** (AVERAGE_ACQUIRE)  
Sets number of averages.  
Exact command pattern: `AVGA <time>`  
Query: `AVGA?`

**BWL** (BANDWIDTH_LIMIT)  
Turns bandwidth filter on/off. mode ON = 20 MHz, mode OFF = full bandwidth. 
Exact command pattern: `BWL <channel>,<mode>[,<channel>,<mode>…]`  
Query: `BWL?`

**BUZZ** (BUZZER)  
Enables/disables buzzer.  
Exact command pattern: `BUZZ <state>`  
Query: `BUZZ?`

***CAL?**  
Performs full self‑calibration.  
Exact command pattern: `*CAL?`  
Query only.

**CHDR** (COMM_HEADER)  
Sets response header format.  
Exact command pattern: `CHDR <mode>`  
Query: `CHDR?`

***CLS**  
Clears all status registers.  
Exact command pattern: `*CLS`  
No query.

**CMR?**  
Reads command error register.  
Exact command pattern: `CMR?`  
Query only.

**CONET** (COMM_NET)  
Sets IP address.  
Exact command pattern: `CONET <ip0>,<ip1>,<ip2>,<ip3>`  
Query: `CONET?`

**CPL** (COUPLING)  
Sets channel coupling & impedance. A1M = AC 1M, D1M = DC 1M, GND = GND.  
Exact command pattern: `C<n>:CPL <coupling>`  
Query: `C<n>:CPL?`

**CRMS** (CURSOR_MEASURE)  
Selects cursor/parameter measurement type.  
Exact command pattern: `CRMS <mode>`  
Query: `CRMS?`

**CRST** (CURSOR_SET)  
Positions a cursor.  
Exact command pattern: `C<n>:CRST <cursor>,<position>[,<cursor>,<position>…]`  
Query: `C<n>:CRST? [<cursor>…]`

**CRVA?** (CURSOR_VALUE?)  
Returns cursor measurement values.  
Exact command pattern: `C<n>:CRVA? <mode>`  
Query only.

**CSVS** (CSV_SAVE)  
Sets CSV storage options.  
Exact command pattern: `CSVS SAVE,<state>` or `CSVS DD,<DD>,SAVE,<state>`  
Query: `CSVS?`

**CYMT?** (CYMOMETER?)  
Returns cymometer frequency reading.  
Exact command pattern: `CYMT?`  
Query only.

**DDR?**  
Reads device‑dependent error register.  
Exact command pattern: `DDR?`  
Query only.

**DEF** (DEFINE)  
Defines mathematical expression.  
Exact command pattern: `DEF EQN,'<equation>'`  
Query: `DEF?`

**DTJN** (DOT_JOIN)  
Turns interpolation lines on/off.  
Exact command pattern: `DTJN <state>`  
Query: `DTJN?`

***ESE**  
Sets Standard Event Status Enable register.  
Exact command pattern: `*ESE <value>`  
Query: `*ESE?`

***ESR?**  
Reads and clears Event Status Register.  
Exact command pattern: `*ESR?`  
Query only.

**EXR?**  
Reads execution error register.  
Exact command pattern: `EXR?`  
Query only.

**FPAR?** (FRAME_PARAM?)  
Gets history frame parameters (binary).  
Exact command pattern: `FPAR?`  
Query only.

**FRAM** (FRAME_SET)  
Sets history current frame number.  
Exact command pattern: `FRAM <frame_num>`  
No query.

**FTIM?** (FRAME_TIME)  
Reads the acquisition time of the current history frame (history function must be on).  
Exact command pattern: `FTIM?`  
Query only.

**FFTW** (FFT_WINDOW)  
Selects FFT window type.  
Exact command pattern: `FFTW <window>`  
Query: `FFTW?`

**FFTS** (FFT_SCALE)  
Sets FFT vertical scale.  
Exact command pattern: `FFTS <scale>`  
Query: `FFTS?`

**FFTF** (FFT_FULLSCREEN)  
Toggles FFT full‑screen mode.  
Exact command pattern: `FFTF <state>`  
Query: `FFTF?`

**GRDS** (GRID_DISPLAY)  
Selects grid type.  
Exact command pattern: `GRDS <type>`  
Query: `GRDS?`

***IDN?**  
Returns instrument identification.  
Exact command pattern: `*IDN?`  
Query only.

**INTS** (INTENSITY)  
Sets grid/trace intensity.  
Exact command pattern: `INTS GRID,<value>,TRACE,<value>`  
Query: `INTS?`

**INR?**  
Reads internal state register.  
Exact command pattern: `INR?`  
Query only.

**INVS** (INVERTSET)  
Inverts a waveform.  
Exact command pattern: `<trace>:INVS <state>`   (trace = C1..C4|MATH)  
Query: `<trace>:INVS?`

**MENU**  
Shows/hides menu (non‑SPO).  
Exact command pattern: `MENU <state>`  
Query: `MENU?`

**MTVP** (MATH_VERT_POS)  
Sets math waveform vertical position.  
Exact command pattern: `MTVP <position>`  
Query: `MTVP?`

**MTVD** (MATH_VERT_DIV)  
Sets math waveform vertical scale.  
Exact command pattern: `MTVD <scale>`  
Query: `MTVD?`

**MSIZ** (MEMORY_SIZE)
Sets maximum memory depth (SPO).
Exact command pattern: `MSIZ <size>`
Valid sizes depend on the interleave mode: `7K,70K,700K,7M` when multiple channels are active per ADC (for example CH1+CH2 on a 4-channel model), `14K,140K,1.4M,14M` when only one channel per ADC pair is active. Any other value is rejected with `-108,"Parameter not allowed"` and the previous depth remains; confirm with `MSIZ?`.
Query: `MSIZ?`

**MEAD** (MEASURE_DELAY)  
Sets delay measurement type.  
Exact command pattern: `MEAD <type>,<source>`  
Query: `<source>:MEAD? <type>` (returns value)

**OFST** (OFFSET)  
Sets channel vertical offset.  
Exact command pattern: `C<n>:OFST <offset>`  
Query: `C<n>:OFST?`

***OPC**  
Sets OPC bit when done.  
Exact command pattern: `*OPC`  
Query: `*OPC?` (returns 1)

**PACL** (PARAMETER_CLR)  
Clears pass/fail counter.  
Exact command pattern: `PACL`  
No query.

**PACU** (PARAMETER_CUSTOM)  
Defines custom measurement source.  
Exact command pattern: `PACU <parameter>,<qualifier>`  
Query: not explicitly defined.

**PAVA?** (PARAMETER_VALUE?)  
Returns measurement values.  
Exact command pattern: `C<n>:PAVA? [<parameter>,…]`  
Query only.

**PESU** (PERSIST_SETUP)  
Sets persistence duration.  
Exact command pattern: `PESU <time>`  
Query: `PESU?`

**PNSU** (PANEL_SETUP)  
Returns encoded panel setup.  
Exact command pattern: `PNSU?` (query)  
Command: `PNSU <setup>` to restore.

**PFDS** (PF_DISPLAY)  
Enables pass/fail test and message display.  
Exact command pattern: `PFDS TEST,<state>,DISPLAY,<state>`  
Query: `PFDS TEST?`

**PFST** (PF_SET)  
Sets X and Y mask in divisions.  
Exact command pattern: `PFST XMASK,<div>,YMASK,<div>`  
Query: `PFST?`

**PFCM** (PF_CREATEM)  
Creates pass/fail mask from current waveform.  
Exact command pattern: `PFCM` (no parameters shown)  
No query.

**PFDD?** (PF_DATADIS?)  
Returns pass/fail counts (fail, pass, total).  
Exact command pattern: `PFDD?`  
Query only.

***RCL**  
Recalls a nonvolatile panel setup.  
Exact command pattern: `*RCL <panel_setup>` (0‑20)  
No query.

**RCPN** (RECALL_PANEL)  
Recalls panel setup from USB file.  
Exact command pattern: `RCPN DISK,<device>,FILE,<filename>`  
No query.

***RST**  
Resets to default setup.  
Exact command pattern: `*RST`  
No query.

***SAV**  
Stores the current instrument state in a nonvolatile panel setup.  
Exact command pattern: `*SAV <panel_setup>` (1‑20)  
No query.

**SCDP** (SCREEN_DUMP)
Captures a screenshot to the controller.  
Exact command pattern: `SCDP`  
No query.

**SCSV** (SCREEN_SAVE)  
Turns screen saver on/off.  
Exact command pattern: `SCSV <enabled>` (YES/NO)  
Query: `SCSV?`

***SRE**  
Sets Service Request Enable register.  
Exact command pattern: `*SRE <value>`  
Query: `*SRE?`

***STB?**  
Reads Status Byte register.  
Exact command pattern: `*STB?`  
Query only.

**STOP**  
Stops acquisition.  
Exact command pattern: `STOP`  
No query.

**STPN** (STORE_PANEL)  
Saves panel setup to USB file.  
Exact command pattern: `STPN DISK,<device>,FILE,<filename>`  
No query.

**SAST?** (SAMPLE_STATUS?)  
Returns acquisition status.  
Exact command pattern: `SAST?`  
Query only.

**SARA?** (SAMPLE_RATE?)  
Returns sample rate.  
Exact command pattern: `SARA?`  
Query only.

**SANU?** (SAMPLE_NUM?)
Returns number of sampled points.
Exact command pattern: `SANU? <channel>` (channel = C1..C4, D0..D15)
For a digital channel (`SANU? D0`) the response contains only the point count, without a trigger position.
Query only.

**SET50**  
Centers trigger level.  
Exact command pattern: `SET50`  
No query.

**SKEW**  
Sets channel skew (time offset).  
Exact command pattern: `C<n>:SKEW <skew>`  
Query: `C<n>:SKEW?`

**SXSA** (SINXX_SAMPLE)  
Sets interpolation (ON=sine, OFF=linear).  
Exact command pattern: `SXSA <state>`  
Query: `SXSA?`

**TDIV** (TIME_DIV)
Sets timebase scale.
Exact command pattern: `TDIV <value>`
Only the 1-2-5 sequence is accepted, from `1NS` to `100S` (… `10MS`, `20MS`, `50MS`, `100MS` …). A value such as `25MS` is rejected with `-108,"Parameter not allowed"` and the previous timebase remains; confirm with `TDIV?`.
Query: `TDIV?`

**TMPL?** (TEMPLATE?)  
Returns waveform descriptor template.  
Exact command pattern: `TMPL?`  
Query only.

**TRA** (TRACE)  
Displays/hides a trace. After sending TRA ON, always query if Channel is really on, if not repeat the command.  
Exact command pattern: `<trace>:TRA <mode>`   (trace = C1..C4|TA..TD)  
Query: `<trace>:TRA?`

**TRCP** (TRIG_COUPLING)
Sets trigger coupling.
Exact command pattern: `<trig_source>:TRCP <trig_coupling>`
Sources: `C1`–`C4`, `EX`, `EX5`.
Values: `AC`, `DC`, `LFREJ`, `HFREJ`.
Example: `C2:TRCP AC`
Query: `<trig_source>:TRCP?`

**TRDL** (TRIG_DELAY)
Sets the pre/post trigger delay.
Exact command pattern: `TRDL <value>`
Negative values are pre-trigger delays and must be given in seconds.
Example: `TRDL -4.8US`
Query: `TRDL?`

**TRLV** (TRIG_LEVEL)
Sets the trigger level of a source.
Exact command pattern: `<trig_source>:TRLV <trig_level>`
Sources: `C1`–`C4`, `EX`, `EX5`.
Range: ±4.5 DIV for internal sources, ±3 DIV for external sources; the default unit is V and out-of-range values are clamped.
Example: `C3:TRLV 52mV`
Query: `<trig_source>:TRLV?`

**TRLV2** (TRIG_LEVEL2)
Sets the second (lower) trigger level for dual-level trigger types such as slope and runt.
Exact command pattern: `<trig_source>:TRLV2 <trig_level>`
Sources: `C1`–`C4`.
Range: ±4.5 DIV.
Example: `C2:TRLV 3.5V` then `C2:TRLV2 800mV`
Query: `<trig_source>:TRLV2?`

**TRMD** (TRIG_MODE)
Sets the trigger mode.
Exact command pattern: `TRMD <mode>`
Values: `AUTO`, `NORM`, `SINGLE`, `STOP` (`STOP` is a command option, not a trigger mode of the oscilloscope).
Example: `TRMD NORM`
Query: `TRMD?`

**TRSE** (TRIG_SELECT)
Selects the trigger type, source and holdoff.
Exact command pattern: `TRSE <trig_type>,SR,<source>,HT,<hold_type>,HV,<hold_value1>[,HV2,<hold_value2>]`
Trigger types: `EDGE`, `SLEW` (slope), `GLIT` (pulse/glitch), `INTV` (interval), `RUNT`, `DROP` (dropout), `TV`, `SERIAL`.
Sources: `C1`–`C4`, `EX`, `EX5`, `LINE`; `LINE`, `EX` and `EX5` are only valid with `EDGE`.
Hold types — EDGE: `TI`, `OFF`; DROP: `TI`; GLIT/RUNT: `PS`, `PL`, `P2`, `P1`; SLEW/INTV: `IS`, `IL`, `I2`, `I1`.
Hold range: 80 ns–1.5 s for EDGE; 2 ns–4.2 s for the other types.
TV form: `TRSE TV,SR,<source>,STAN,<standard>,SYNC,<sync_type>[,LINE,<line>[,FLD,<field>]]` with standards `NTSC`, `PAL`, `720P/50`, `720P/60`, `1080P/50`, `1080P/60`, `1080I/50`, `1080I/60`, `CUST`.
Serial: send `TRSE SERIAL`, then configure the bus with `TRIIC`, `TRSPI`, `TRUART`, `TRCAN` or `TRLIN`.
Examples: `TRSE EDGE,SR,C1,HT,TI,HV,1.43uS`; `TRSE GLIT,SR,C2,HT,P2,HV,5nS,HV2,1uS`; `TRSE DROP,SR,C4,HT,TI,HV,2.8mS`; `TRSE TV,SR,C1,STAN,NTSC,SYNC,ANY`.
Short form: `TRSE EDGE,SR,C1`; the HT/HV pairs are optional and may be omitted when the holdoff is not changed.
Recommended order: `TRSE` first, then `TRLV`/`TRSL`/`TRCP`, then `TRMD`.
Query: `TRSE?`

**TRSL** (TRIG_SLOPE)
Sets the trigger slope.
Exact command pattern: `<trig_source>:TRSL <trig_slope>`
Sources: `C1`–`C4`, `EX`, `EX5`.
Values: `NEG`, `POS`, `WINDOW` (WINDOW only for EDGE); for other trigger types only `NEG` and `POS` are valid.
Example: `C2:TRSL NEG`
Query: `<trig_source>:TRSL?`

**TRWI** (TRIG_WINDOW)
Sets the window trigger height.
Exact command pattern: `TRWI <value>`
Range: 0 to 9 DIV when the center level is 0; the default unit is V.
Example: `TRWI 2V`
Query: `TRWI?`

**TRPA** (TRIG_PATTERN)
Sets the pattern trigger.
Exact command pattern: `TRPA <source>,<status>[,<source>,<status>[,<source>,<status>[,<source>,<status>]]],STATE,<condition>`
Sources: `C1`–`C4`.
Statuses: `X` (ignore), `L` (low), `H` (high).
Conditions: `AND`, `OR`, `NAND`.
Example: `TRPA C2,L,C3,L,STATE,AND`
Query: `TRPA?`

**UNIT**  
Sets channel unit (V or A).  
Exact command pattern: `C<n>:UNIT <type>`  
Query: `C<n>:UNIT?`

**VDIV** (VOLT_DIV)  
Sets vertical sensitivity.  
Exact command pattern: `C<n>:VDIV <v_gain>`  
Query: `C<n>:VDIV?`

**WF?** (WAVEFORM?)
Transfers waveform data.
Exact command pattern: `C<n>:WF? [<section>]`
Digital variant: `<digital>:WF? [<section>]` (digital = D0..D15, section = DAT2|DESC)
For a digital transfer the IEEE header declares the point count, not the byte count; the payload packs 8 samples per byte, least-significant bit first. Use `DAT2`.
Query only.

**WFSU** (WAVEFORM_SETUP)
Sets waveform transfer parameters.
Exact command pattern: `WFSU SP,<sp>,NP,<np>,FP,<fp>` or `WFSU TYPE,<len>`
For digital channels (`D0..D15`) the scope ignores `SP`, and `NP` greater than 0 truncates the record to its first NP points. Use `WFSU SP,1,NP,0,FP,0` to receive the complete digital record.
Query: `WFSU?`

**XYDS** (XY_DISPLAY)  
Enables/disables XY mode.  
Exact command pattern: `XYDS <state>`  
Query: `XYDS?`


**CHS?**
  Queries available channels.
  Exact command pattern: CHS?
  Use when: when you want to know how many channels the device has.
  Query only.

───────────────────────────────────────────
ADDITIONAL KNOWN SCPI COMMANDS (from siglent_sds1000xe_qa.md)
───────────────────────────────────────────

**ACQ:CSW** (ACQuire:CSWeep)  
Resets the acquisition; equivalent to the Clear Sweeps button (4-channel models only).  
Exact command pattern: `ACQ:CSW`  
No query.

**ARWV** (ARbWaVe)  
Sets or gets arbitrary-wave parameters of the waveform generator (4-channel models only, SAG1021I).  
Exact command pattern: `<channel>:ARWV INDEX,<index>` or `<channel>:ARbWaVe NAME,<name>`  
Query: `<channel>:ARWV?`

**B<n>:DCCN** (Decode CAN)  
Sets the parameters of the CAN decode bus.  
Exact command pattern: `B<n>:DCCN <param>,<value>[,<param>,<value>[..]]`  
No query.

**B<n>:DCIC** (Decode I2C)  
Sets the parameters of the I2C decode bus.  
Exact command pattern: `B<n>:DCIC <param>,<value>[,<param>,<value>[,..]]`  
No query.

**B<n>:DCLN** (Decode LIN)  
Sets the parameters of the LIN decode bus.  
Exact command pattern: `B<n>:DCLN <param>,<value>[,<param>,<value>[,..]]`  
No query.

**B<n>:DCSP** (Decode SPI)  
Sets the parameters of the SPI decode bus.  
Exact command pattern: `B<n>:DCSP <param>,<value>[,<param>,<value>[,..]]`  
No query.

**B<n>:DCUT** (Decode UART)  
Sets the parameters of the UART decode bus.  
Exact command pattern: `B<n>:DCUT <param>,<value>[,<param>,<value>[,..]]`  
No query.

**BSWV** (BaSic_WaVe)  
Sets or gets basic-wave parameters of the waveform generator (4-channel models only, SAG1021I).  
Exact command pattern: `<channel>:BSWV <parameter>,<value>`  
Query: `<channel>:BSWV?`

**CRTY** (CURSOR_TYPE)  
Selects the cursor type in manual cursor mode (X, Y, X-Y).  
Exact command pattern: `CRTY <type>`  
Query: `CRTY?`

**CUS** (CUSTOM)
Sets the custom threshold for a digital channel group (4-channel models only, group H8 or L8).
Exact command pattern: `<group>:CUS <value>` (group = L8, H8; value = -3 V to +3 V)
Query: `<group>:CUS?`

**DCPA** (Decode common parameters)  
Sets the common parameters of the serial decode bus.  
Exact command pattern: `DCPA <param>,<value>[,<param>,<value>[,..]]`  
No query.

**DCST** (Decode state)  
Turns serial decode on or off.  
Exact command pattern: `DCST <state>` (OFF, ON)  
Query: `DCST?`

**DI:SW** (DI:SWITCH)
Turns the digital channels on or off (4-channel models only).
Exact command pattern: `DI:SW <state>` (OFF, ON)
Query: `DI:SW?`

**DI:SARA?** (SAMPLE_RATE, Digital)
Returns the digital acquisition sample rate (4-channel models in digital mode).
Exact command pattern: `DI:SARA?`
Query only.

**EMOD** (EduMode)  
Sets the education mode that locks Auto Setup, Measure and Cursors.  
Exact command pattern: `EMOD <func>,<lock>` (func = AutoSetup, Measure, Cursors; lock = ON, OFF)  
Query: `EMOD? <func>`

**FFTC** (FFT_CENTER)  
Sets the center frequency of the FFT waveform (value with unit MHz/kHz/Hz).  
Exact command pattern: `FFTC <center>`  
Query: `FFTC?`

**FFTP** (FFT_POSITION)  
Sets the vertical offset of the FFT waveform (-24.4*DIV to 15.6*DIV).  
Exact command pattern: `FFTP <offset>`  
Query: `FFTP?`

**FFTT** (FFT_TDIV)  
Returns the current horizontal scale of the FFT waveform.  
Exact command pattern: `FFTT?`  
Query only.

**FFTU** (FFT_UNIT)  
Sets the vertical scale type of FFT (VRMS, DBM, DBVRMS).  
Exact command pattern: `FFTU <unit>`  
Query: `FFTU?`

**FORM:DATA** (FORMat:DATA)  
Sets the number of significant digits of returned measurement values.  
Exact command pattern: `FORM:DATA <mode>[,<digit>]` (SINGLE, DOUBLE, CUSTOM)  
Query: `FORM:DATA?`

**HSLST** (HISTORY_LIST)  
Turns the history list on or off.  
Exact command pattern: `HSLST <state>` (ON, OFF)  
Query: `HSLST?`

**HSMD** (HISTORY_MODE)  
Turns history mode on or off.  
Exact command pattern: `HSMD <state>` (ON, OFF)  
Query: `HSMD?`

**MEACL** (MEASURE_CLEAR)  
Removes all user-specified measurements.  
Exact command pattern: `MEACL`  
No query.

**MEGA** (MEASURE_GATEA)  
Sets the position of measurement gate A.  
Exact command pattern: `MEGA <value>`  
No query.

**MEGB** (MEASURE_GATEB)  
Sets the position of measurement gate B.  
Exact command pattern: `MEGB <value>`  
No query.

**MTES:MASK:LOAD** (MTESt:MASK:LOAD)  
Recalls the Pass/Fail mask from internal or external storage (4-channel models only).  
Exact command pattern: `MTES:MASK:LOAD <path_type>[,<path_string>]` (INTernal, EXTernal)  
No query.

**MTES:MASK:SAVE** (MTESt:MASK:SAVE)  
Saves the Pass/Fail mask to internal or external storage (4-channel models only).  
Exact command pattern: `MTES:MASK:SAVE <path_type>[,<path_string>]` (INTernal, EXTernal)  
No query.

**OUTP** (OUTPut)  
Enables or disables the waveform generator output (4-channel models only, load 50 ohm or HZ).  
Exact command pattern: `<channel>:OUTP <state>,LOAD,<load>`  
Query: `<channel>:OUTP?`

**PASTAT** (Parameter statistics)  
Controls operation and display of measurement statistics (OFF, ON, RESET).  
Exact command pattern: `PASTAT <state>`  
Query: `PASTAT?`

**PFBF** (PF_BUFFER)  
Sets the Pass/Fail output mode when the test fails.  
Exact command pattern: `PFBF <state>` (ON, OFF)  
Query: `PFBF?`

**PFEN** (PF_ENABLE)  
Enables or disables the Pass/Fail mask test.  
Exact command pattern: `PFEN <state>` (ON, OFF)  
Query: `PFEN?`

**PFFS** (PF_FAIL_STOP)  
Sets the "stop on fail" function of the Pass/Fail test.  
Exact command pattern: `PFFS <state>` (ON, OFF)  
Query: `PFFS?`

**PFOP** (PF_OPERATION)  
Runs or stops the Pass/Fail test.  
Exact command pattern: `PFOP <state>` (ON, OFF)  
Query: `PFOP?`

**PFSC** (PF_SOURCE)  
Sets the measurement source for the Pass/Fail test.  
Exact command pattern: `PFSC <trace>` (C1, C2, C3, C4)  
Query: `PFSC?`

**REFCL** (REF_CLOSE)  
Closes the reference function.  
Exact command pattern: `REFCL`  
No query.

**REFDS** (REF_DISPLAY)  
Turns display of the current reference channel on or off.  
Exact command pattern: `REFDS <state>` (ON, OFF)  
Query: `REFDS?`

**REFLA** (REF_LOCATION)  
Selects the current reference channel.  
Exact command pattern: `REFLA <location>` (REFA, REFB, REFC, REFD)  
Query: `REFLA?`

**REFPO** (REF_POSITION)  
Sets the vertical offset of the current reference channel.  
Exact command pattern: `REFPO <offset>`  
Query: `REFPO?`

**REFSA** (REF_SAVE)  
Saves the waveform of the current source as reference waveform and displays it.  
Exact command pattern: `REFSA`  
No query.

**REFSC** (REF_SCALE)  
Sets the vertical scale of the current reference channel (500uV to 10V).  
Exact command pattern: `REFSC <scale>`  
Query: `REFSC?`

**REFSR** (REF_SOURCE)  
Sets the reference waveform source.  
Exact command pattern: `REFSR <source>` (C1, C2, C3, C4, MATH)  
Query: `REFSR?`

**SYNC** (Waveform generator sync)  
Sets or gets the synchronization signal of the waveform generator (4-channel models only, SAG1021I).  
Exact command pattern: `<channel>:SYNC <state>`  
Query: `<channel>:SYNC?`

**TIM:DEL** (TIMebase:DELay)  
Sets the time interval from the horizontal center to the trigger event.  
Exact command pattern: `TIM:DEL <delay>`  
Query: `TIM:DEL?`

**TRA (Digital)** (TRACE)
Turns the display of a digital channel on or off (4-channel models only, D0-D15).
Exact command pattern: `<digital>:TRA <state>` (digital = D0..D15, state = ON|OFF)
Query: `<digital>:TRA?`

**TRCAN:BAUD** (Serial trigger CAN baud rate)  
Sets the baud rate for the CAN trigger (CUSTOM allows 5000 to 1000000).  
Exact command pattern: `TRCAN:BAUD <value1>[,<value2>]`  
Query: `TRCAN:BAUD?`

**TRCAN:CANH** (Serial trigger CAN source)  
Sets source and threshold for the CANH line of the CAN trigger.  
Exact command pattern: `TRCAN:CANH <source>[,<threshold>]`  
Query: `TRCAN:CANH?`

**TRCAN:CON** (Serial trigger CAN condition)  
Sets the trigger condition of the CAN trigger (START, REMOTE, ID, ID_AND_DATA, ERROR).  
Exact command pattern: `TRCAN:CON <condition>`  
Query: `TRCAN:CON?`

**TRCAN:DAT2** (Serial trigger CAN data2)  
Sets data2 for the CAN trigger when the condition is ID_AND_DATA (0 to 256).  
Exact command pattern: `TRCAN:DAT2 <value>`  
Query: `TRCAN:DAT2?`

**TRCAN:DATA** (Serial trigger CAN data1)  
Sets data1 for the CAN trigger when the condition is ID_AND_DATA (0 to 256).  
Exact command pattern: `TRCAN:DATA <value>`  
Query: `TRCAN:DATA?`

**TRCAN:ID** (Serial trigger CAN ID)  
Sets the ID for the CAN trigger when the condition is ID or ID_AND_DATA.  
Exact command pattern: `TRCAN:ID <value>`  
Query: `TRCAN:ID?`

**TRCAN:IDL** (Serial trigger CAN ID length)  
Sets the ID length for the CAN trigger (11BITS, 29BITS).  
Exact command pattern: `TRCAN:IDL <value>`  
Query: `TRCAN:IDL?`

**TRIIC:ADDR** (Serial trigger I2C address)  
Sets the address value for the I2C trigger when the condition is 7ADDA or 10ADDA.  
Exact command pattern: `TRIIC:ADDR <value>`  
Query: `TRIIC:ADDR?`

**TRIIC:ALEN** (Serial trigger I2C address length)  
Sets the I2C address type (7BIT, 10BIT).  
Exact command pattern: `TRIIC:ALEN <value>`  
Query: `TRIIC:ALEN?`

**TRIIC:CON** (Serial trigger I2C condition)  
Sets the trigger condition of the I2C trigger (START, STOP, RESTART, NOACK, EEPROM, 7ADDA, 10ADDA, DALENTH).  
Exact command pattern: `TRIIC:CON <condition>`  
Query: `TRIIC:CON?`

**TRIIC:DAT2** (Serial trigger I2C data2)  
Sets data2 for the I2C trigger (0 to 256).  
Exact command pattern: `TRIIC:DAT2 <value>`  
Query: `TRIIC:DAT2?`

**TRIIC:DATA** (Serial trigger I2C data1)  
Sets data1 for the I2C trigger (0 to 256).  
Exact command pattern: `TRIIC:DATA <value>`  
Query: `TRIIC:DATA?`

**TRIIC:DLEN** (Serial trigger I2C data length)  
Sets the data length in bytes for the I2C trigger (1 to 12).  
Exact command pattern: `TRIIC:DLEN <value>`  
Query: `TRIIC:DLEN?`

**TRIIC:QUAL** (Serial trigger I2C data qualifier)  
Sets the I2C data qualifier (EQUAL, MORE, LESS).  
Exact command pattern: `TRIIC:QUAL <value>`  
Query: `TRIIC:QUAL?`

**TRIIC:RW** (Serial trigger I2C read/write)  
Sets the I2C trigger condition on the R/W bit (READ, WRITE, DONT_CARE).  
Exact command pattern: `TRIIC:RW <value>`  
Query: `TRIIC:RW?`

**TRIIC:SCL** (Serial trigger I2C clock)  
Sets source and threshold for the serial clock (SCL) of the I2C trigger.  
Exact command pattern: `TRIIC:SCL <source>[,<threshold>]`  
Query: `TRIIC:SCL?`

**TRIIC:SDA** (Serial trigger I2C data)  
Sets source and threshold for the serial data line (SDA) of the I2C trigger.  
Exact command pattern: `TRIIC:SDA <source>[,<threshold>]`  
Query: `TRIIC:SDA?`

**TRLIN:BAUD** (Serial trigger LIN baud rate)  
Sets the baud rate for the LIN trigger (CUSTOM allows 300 to 20000).  
Exact command pattern: `TRLIN:BAUD <value1>[,<value2>]`  
Query: `TRLIN:BAUD?`

**TRLIN:CON** (Serial trigger LIN condition)  
Sets the trigger condition of the LIN trigger (BREAK, ID, ID_AND_DATA, DATA_ERROR).  
Exact command pattern: `TRLIN:CON <condition>`  
Query: `TRLIN:CON?`

**TRLIN:DAT2** (Serial trigger LIN data2)  
Sets data2 for the LIN trigger when the condition is ID_AND_DATA (0 to 256).  
Exact command pattern: `TRLIN:DAT2 <value>`  
Query: `TRLIN:DAT2?`

**TRLIN:DATA** (Serial trigger LIN data1)  
Sets data1 for the LIN trigger when the condition is ID_AND_DATA (0 to 256).  
Exact command pattern: `TRLIN:DATA <value>`  
Query: `TRLIN:DATA?`

**TRLIN:ID** (Serial trigger LIN ID)  
Sets the ID for the LIN trigger when the condition is ID or ID_AND_DATA (0 to 64).  
Exact command pattern: `TRLIN:ID <value>`  
Query: `TRLIN:ID?`

**TRLIN:SRC** (Serial trigger LIN source)  
Sets source and threshold for the source of the LIN trigger.  
Exact command pattern: `TRLIN:SRC <source>[,<threshold>]`  
Query: `TRLIN:SRC?`

**TRSPI:BIT** (Serial trigger SPI bit order)  
Sets the bit order for the SPI trigger (MSB, LSB).  
Exact command pattern: `TRSPI:BIT <order>`  
Query: `TRSPI:BIT?`

**TRSPI:CLK** (Serial trigger SPI clock)  
Sets source and threshold for the serial clock of the SPI trigger.  
Exact command pattern: `TRSPI:CLK <source>[,<threshold>]`  
Query: `TRSPI:CLK?`

**TRSPI:CLK:EDGE** (Serial trigger SPI clock edge)  
Selects the clock edge on which SPI data is latched (RISING, FALLING).  
Exact command pattern: `TRSPI:CLK:EDGE <edge>`  
Query: `TRSPI:CLK:EDGE?`

**TRSPI:CLK:TIM** (Serial trigger SPI clock timeout)  
Sets the clock timeout for the SPI trigger when the CS type is TIMEOUT (100ns to 5ms).  
Exact command pattern: `TRSPI:CLK:TIM <value>`  
Query: `TRSPI:CLK:TIM?`

**TRSPI:CS** (Serial trigger SPI CS)  
Sets source and threshold of the CS signal when the SPI CS type is CS.  
Exact command pattern: `TRSPI:CS <source>[,<threshold>]`  
Query: `TRSPI:CS?`

**TRSPI:CSTP** (Serial trigger SPI CS type)  
Sets the chip-select type of the SPI trigger (CS, NCS, TIMEOUT).  
Exact command pattern: `TRSPI:CSTP <type>`  
Query: `TRSPI:CSTP?`

**TRSPI:DATA** (Serial trigger SPI data)  
Sets the data value of every bit for the SPI trigger (0, 1, X).  
Exact command pattern: `TRSPI:DATA <value1>[,<value2>[,..[,<value>]]]`  
No query.

**TRSPI:DLEN** (Serial trigger SPI data length)  
Sets the length of data for the SPI trigger (4 to 96).  
Exact command pattern: `TRSPI:DLEN <value>`  
Query: `TRSPI:DLEN?`

**TRSPI:MISO** (Serial trigger SPI MISO)  
Sets source and threshold for MISO of the SPI trigger.  
Exact command pattern: `TRSPI:MISO <source>[,<threshold>]`  
Query: `TRSPI:MISO?`

**TRSPI:MOSI** (Serial trigger SPI MOSI)  
Sets source and threshold for MOSI of the SPI trigger.  
Exact command pattern: `TRSPI:MOSI <source>[,<threshold>]`  
Query: `TRSPI:MOSI?`

**TRSPI:NCS** (Serial trigger SPI NCS)  
Sets source and threshold for the ~CS signal when the SPI CS type is NCS.  
Exact command pattern: `TRSPI:NCS <source>[,<threshold>]`  
Query: `TRSPI:NCS?`

**TRSPI:TRTY** (Serial trigger SPI trigger source)  
Sets the trigger source for the SPI trigger (MOSI, MISO).  
Exact command pattern: `TRSPI:TRTY <source>`  
Query: `TRSPI:TRTY?`

**TRUART:BAUD** (Serial trigger UART baud rate)  
Sets the baud rate for the UART trigger (CUSTOM allows 300 to 5000000).  
Exact command pattern: `TRUART:BAUD <value1>[,<value2>]`  
Query: `TRUART:BAUD?`

**TRUART:BIT** (Serial trigger UART bit order)  
Sets the bit order for the UART trigger (LSB, MSB).  
Exact command pattern: `TRUART:BIT <value>`  
Query: `TRUART:BIT?`

**TRUART:CON** (Serial trigger UART condition)  
Sets the trigger condition of the UART trigger (START, STOP, DATA, ERROR).  
Exact command pattern: `TRUART:CON <condition>`  
Query: `TRUART:CON?`

**TRUART:DATA** (Serial trigger UART data)  
Sets the data value for the UART trigger when the condition is DATA (0 to 256).  
Exact command pattern: `TRUART:DATA <value>`  
Query: `TRUART:DATA?`

**TRUART:DLEN** (Serial trigger UART data length)  
Sets the data length for the UART trigger (5 to 8).  
Exact command pattern: `TRUART:DLEN <value>`  
Query: `TRUART:DLEN?`

**TRUART:PAR** (Serial trigger UART parity)  
Sets the parity check for the UART trigger (NONE, ODD, EVEN).  
Exact command pattern: `TRUART:PAR <value>`  
Query: `TRUART:PAR?`

**TRUART:POL** (Serial trigger UART idle polarity)  
Sets the idle level for the UART trigger (LOW, HIGH).  
Exact command pattern: `TRUART:POL <value>`  
Query: `TRUART:POL?`

**TRUART:QUAL** (Serial trigger UART data qualifier)  
Sets the UART data qualifier when the condition is DATA (EQUAL, MORE, LESS).  
Exact command pattern: `TRUART:QUAL <condition>`  
Query: `TRUART:QUAL?`

**TRUART:RX** (Serial trigger UART RX)  
Sets source and threshold for RX of the UART trigger.  
Exact command pattern: `TRUART:RX <source>[,<threshold>]`  
Query: `TRUART:RX?`

**TRUART:STOP** (Serial trigger UART stop bit)  
Sets the length of the stop bit for the UART trigger (1, 1.5, 2).  
Exact command pattern: `TRUART:STOP <value>`  
Query: `TRUART:STOP?`

**TRUART:TRTY** (Serial trigger UART trigger source)  
Sets the trigger source for the UART trigger (RX, TX).  
Exact command pattern: `TRUART:TRTY <source>`  
Query: `TRUART:TRTY?`

**TRUART:TX** (Serial trigger UART TX)  
Sets source and threshold for TX of the UART trigger.  
Exact command pattern: `TRUART:TX <source>[,<threshold>]`  
Query: `TRUART:TX?`

**TSM** (THRESHOLD_MODE)
Sets the threshold type for a digital channel group (4-channel models only, group H8 or L8).
Exact command pattern: `<group>:TSM <type>` (group = L8, H8; type = TTL, CMOS, LVCMOS33, LVCMOS25, CUSTOM)
Query: `<group>:TSM?`

**VOLTPRT** (Over voltage protection)  
Sets or gets the over-voltage protection state of the optional SAG1021I waveform generator (4-channel models with the module); it does not control the separate FY6900/JDS6600 signal generator.  
`VOLTPRT ON` enables protection; `VOLTPRT OFF` disables it.  
Exact command pattern: `VOLTPRT <state>` (ON, OFF)  
Query: `VOLTPRT?`

───────────────────────────────────────────
Special Front-Panel Functions
───────────────────────────────────────────
These commands simulate physical button presses and knob actions via Ethernet.
COPY the exact string from the table below. Do NOT reconstruct the syntax.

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
