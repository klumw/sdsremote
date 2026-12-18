#

## 1. Introduction & Overview

Welcome to the SDS-Remote Help Center.

***SDS-Remote*** is a remote control application for the Siglent SDS 1000X-E series.
It combines instrument control and waveform analysis with data logging, macro recording and playback, screen capture and an optional AI-assisted chat interface.

**Highlights**

* **Waveform analysis** — acquire and measure waveforms, compare them with saved references, and analyze them with the
  spectrum, math traces and histograms.
* **Signal generator and Bode plot** — control a JDS6600 or FY6900, create arbitrary waveforms,
  and sweep frequency responses with reports.
* **Digital panel** — display up to 16 logic lines, or the analog lanes on a two-channel instrument, and decode I2C, SPI, I2S,
  UART and CAN 2.0A/B traffic; two-channel instruments decode I2C, UART, CAN and two-wire SPI (clock plus one data line).
* **Automation and reports** — record and replay macros, log measurements, save screenshots, PDF reports and CSV data,
  and use the AI assistant for help and instrument control.

### 1.1 Compatibility

SDS-Remote is designed for the **Siglent SDS 1000X-E** series oscilloscopes (SDS1202X-E, SDS1104X-E, SDS1204X-E).
It communicates with the instrument via VXI-11 over TCP/IP or via USBTMC (USB).

The application may partially work with other Siglent series that share the same SCPI command set.
Only the SDS 1000X-E series is tested and officially supported.

**Minimum Requirements:**

| Requirement | Specification |
|:------------|:--------------|
| Operating System | Linux or Windows |
| Display Resolution | 1100 × 600 minimum |
| Oscilloscope | Siglent SDS 1000X-E series |
| Network | TCP/IP for VXI-11, or USB for USBTMC |
| Internet (AI features) | Required for all AI features |

### 1.2 Safety and General Usage Advice

#### Electrical Safety

Read the electrical safety instructions for the equipment you are using. The information provided below is purely supplementary; the values ​​and procedures specified in the equipment manual take precedence.
The oscilloscope is a mains-powered measuring instrument. Its inputs are not isolated from protective earth, and a probe can connect your circuit to the mains protective conductor. Read this section before you connect a probe to any circuit.

**Input ratings and measurement category**

* The SDS1000X-E channel inputs have a **1 MΩ** input impedance. Check the maximum voltage rating for your exact model in its datasheet and on the front panel.
* The SDS1000X-E is specified for **Measurement Category I** — circuits that are not directly connected to the mains. Siglent's documentation explicitly excludes **CAT II, CAT III and CAT IV** and measurements on **mains circuits**.  
* Never exceed the lowest applicable rating of the oscilloscope input, the probe and the measurement setup.

**Probes and attenuation**

* Every probe has its own voltage rating. It is often lower than the oscilloscope input rating and depends on the probe model, the **1X/10X** setting and the measurement category. Check the marking on the probe and its datasheet. Never exceed the probe rating, even when the oscilloscope input could withstand the voltage.
* A **10X** probe divides the voltage by ten and usually has a higher voltage rating than the same probe in **1X** mode. A 1X probe also loads the circuit more heavily. Use 10X for most measurements and 1X only when the lower loading and higher sensitivity are needed.
* Set the oscilloscope's probe attenuation (1X, 10X, ...) to match the physical probe before measuring — in the oscilloscope's channel menu or with `C<n>:ATTN`. The application cannot detect which physical probe is connected. The Data Logger reads the attenuation with `C<n>:ATTN?` and scales its voltage values; the waveform and measurement views use the oscilloscope's scaled readings. A mismatch makes all voltage readings wrong by the attenuation factor (for example ten times too high), which can hide a hazardous voltage.
* Use only probes that meet the manufacturer's specifications and the applicable safety standard (for example UL 61010-031) for the measurement.

**Grounding and protective earth**

* On a conventional mains-powered oscilloscope, the **probe ground clip is connected to the chassis and to protective earth (PE)** through the mains cord. All channel ground clips are connected to the same chassis ground.
* Connect the ground clip only to the circuit's **0 V reference or protective earth**. Never connect it to a live conductor, to the mains, or to any point that is not at earth potential. Doing so creates a short circuit through the protective earth conductor and can cause injury, fire or equipment damage.
* **Never remove, disconnect, bypass or defeat the oscilloscope's protective earth connection** — for example with a cheater plug, by bending the earth pin, or by "floating" the oscilloscope through an isolation transformer. The protective earth is a safety feature, not an optional reference.
* Do not assume that a battery-powered or isolated circuit is safe: the probe ground still connects the circuit to earth through the oscilloscope.

**Mains and hazardous potentials**

* **Do not use ordinary passive probes for direct mains measurements.** Even when a probe's voltage rating appears sufficient, the probe ground clip and the oscilloscope input are earth-referenced. A standard probe cannot safely measure a live mains conductor.
* Measurements between two live potentials, or on any circuit that is not earth-referenced, require an appropriately rated **differential probe** or an isolated measurement system. Check its differential voltage, common-mode voltage and measurement-category ratings. A differential probe does not automatically make a mains measurement safe.
* Work on de-energized circuits where possible. Discharge capacitors, use insulated tools and do not work alone on hazardous equipment. If you are unsure whether a measurement is safe, do not connect the probe and ask a qualified person.

#### Quick Start

1. Connect the oscilloscope to the network or USB and select the connection in [Settings](#32-connection-mode).
2. Wait until the status bar shows `ONLINE`.
3. Set the probe attenuation on the oscilloscope to match the probe.
4. Open the [Control Panel](#10-control-panel) for interactive operation or [Acquire Waveform](#8-waveform-analysis) for measurements.

**Workflow Recommendations**

* Start by connecting to the oscilloscope using the **Settings** panel. Verify the status bar shows `ONLINE` before proceeding.
* Use the **[Control Panel](#10-control-panel)** for interactive operation — it provides immediate visual feedback through the screen capture.
* Use **[Acquire Waveform](#8-waveform-analysis)** when you need precise measurements,  
  cursor analysis, or [reference waveform](#86-reference-waveforms) comparison.
* Use the **[Data Logger](#6-data-logger)** for long-term monitoring and trend analysis.
* Use the **[Macro Recorder](#7-macro-recorder)** to automate repetitive tasks. Record a sequence once, then replay it as needed.
* Save your oscilloscope configuration as a **Profile** before starting critical measurements so you can restore it later.
* The **AI Chat** is most effective for oscilloscope-related questions and SCPI command assistance.

**Performance Tips**

* Screen captures in the Control Panel update after every command and take approximately 1–3 seconds.
* Waveform acquisition downloads a sparsely sampled record, up to 250,000 points per channel over VXI-11 or USB on Windows and up to 100,000 points per channel over USB on Linux, and may take several seconds.
* The Data Logger queries the oscilloscope at the configured interval. Short intervals with many parameters enabled may cause measurement timing jitter.

**File Storage**

All user data (screenshots, waveforms, profiles, macros, reports) is stored under the application data directory; see [14. Application Directory](#14-application-directory) for the platform paths and subdirectories.

### 1.3 Known Limitations

* **Single Device in the Main Views** — The Control Panel, Acquire Waveform, Data Logger, Bode Plot and AI assistants control one oscilloscope at a time. Macro playback can open additional VXI-11 connections to other SCPI devices through device handles ([7.5.1 Connection](#751-connection)); those connections belong to the macro and are not available to the main views. The signal generator is a separate serial device.
* **No Data Streaming** — The application uses request-response SCPI communication. Continuous high-speed data streaming (e.g., at the full sample rate) is not supported.
* **Macro Playback** — Macro playback uses its own connection object, separate from the main view's connection. Over VXI-11 it opens an independent TCP connection; over USB the application shares one USBTMC device handle per process. A macro can use VXI-11 (`connect("IP")`), USBTMC (`connect(usb)`) or additional VXI-11 device handles. During playback, most UI functions are disabled. The Control Panel, Acquire Waveform, Data Logger, and AI Chat cannot be used concurrently with macro playback.
* **Waveform Transfer and Downsampling** — By default the application transfers a sparsely sampled record, not the full acquisition memory. The transfer is capped at 250,000 points per channel over VXI-11 and USB on Windows, and at 100,000 points per channel over USB on Linux (see [8.1 Acquiring Waveforms](#81-acquiring-waveforms)). Enable the **Full memory** switch in the **Acquire Setup** popup of the Wave Tools panel to read the complete acquisition memory instead. For display, the first 8 transferred samples are removed and every second remaining sample is used. CSV exports contain the full transferred record before this display decimation; the file header states the sparsing factor and warns when the scope sparsed the transfer. Automatic measurements and the spectrum also use the transferred record.

---

#### Connection Requirement

> **Note:** For network connection ensure that the oscilloscope and host system are connected to the same network.

---

## 2. User Interface

### 2.1 Top Bar

* **[Control](#10-control-panel)**  

  * Displays oscilloscope screen
  * Provides a virtual control interface
  * Disabled when offline or during active operations

* **[Waveform](#8-waveform-analysis)**  
  * Captures waveform data from selected channels
  * Displays status during acquisition
  * Supports cursor measurements

* **Profiles**  
  * Save and Load your device configuration

* **[Logger](#6-data-logger)**
  * Log key parameters over time
  * Export PDF reports and, when **Save CSV data** is enabled, CSV data

* **Bode**
  * Opens the [Bode Plot](#11-bode-plot) panel when a supported signal generator is configured and detected
  * Requires the oscilloscope to be online

* **[Macro](#7-macro-recorder)**
  * Record, edit and play back SCPI command sequences
  * Automate repetitive measurement and configuration tasks
  * Supports variables, conditionals and loops for advanced automation
  * Button label changes to **Recording...** during recording and **Playback** during playback

* **AI Chat** (sparkle icon)
  * Shows/hides [AI Chat](#42-ai-chat-interface) interface
  * The button shows only its icon and names the panel in its tooltip

* **Lab Notes** (note and microphone icons in one frame)
  * The note icon opens the Markdown editor; it turns blue while a note with content is loaded and shows an orange dot while the content is unsaved
  * The microphone icon dictates text into the active note; see [Lab notes](#lab-notes) below

* **Help**
  * Opens the [Help panel](#23-help-panel) with this documentation
  
* **News**  
  * Displays application updates

* **Settings**  
  * Opens configuration panel (IP and AI settings, export options, keyboard shortcuts)

* **Save**  
  * Saves the output of the active view: a PDF screenshot report (Control Panel), a PDF report
    (Waveform, Digital Panel, Data Logger, Bode Plot) and CSV data where applicable
    (see [3.5 Export Options](#35-export-options))

* **Assistant microphone** (mic icon in the AI assistants)
  * The main AI Chat and the Control Panel, Waveform, Macro Recorder and Help AI Assistants each have a microphone button next to their input field.
  * The microphone is off when an assistant opens; the crossed-out icon shows the inactive state. Pressing the button switches it on and it listens continuously until it is switched off or the assistant closes.
  * Every spoken utterance is transcribed locally and sent to the open assistant as a chat message.
  * While the microphone is active, animated audio bars appear in the top bar. They turn green while the utterance is transcribed and while the assistant answers.
  * The microphone pauses while the assistant answers and resumes automatically afterwards. Switching panels or closing the assistant switches it off.
  * The AI provider, token and model must be configured in Settings ([4.1 AI Model Configuration](#41-ai-model-configuration)); otherwise the microphone button stays disabled.

---

### 2.2 Status Bar

* **Device IP**: Connected oscilloscope address if network connection is set in the configuration
* **Status Indicator**:
  * `ONLINE` (green)
  * `OFFLINE` (red)
* **Acquisition queue**: While acquisition work runs or waits, the bar shows the active capture with its progress, the job that currently owns the instrument, or the number of queued jobs.
  **Cancel queued** discards the waiting captures without interrupting the running one. See [8.1 Acquiring Waveforms](#81-acquiring-waveforms).

---

### 2.3 Help Panel

The **Help** button in the top bar opens this documentation in a separate help window. The window provides a search field and links to every manual section.
Press Enter to start the search; the **Aa** button next to the field switches between ignoring and matching upper and lower case.
A floating button in the bottom-right corner jumps back to the top of the text; it appears as soon as the manual has been scrolled down.

#### AI Assistant

The **AI Agent** button next to the **SDS-Remote Help** title opens the Help AI assistant.

* The assistant answers questions from this manual and links directly to the matching sections.
* For problems with the application, it reads the recent application log and explains the relevant entries.
* It has the same microphone button as the other AI assistants ([2.1 Top Bar](#21-top-bar)).
* The trash button in the assistant header clears the transcript and the AI session, so the next question starts without the previous turns.

---

## 3. Settings

The **Settings** panel is opened by clicking the gear icon in the top toolbar. All settings except the AI API token  
are persisted to the application preferences file and restored on the next launch.  
The token is stored in the operating system's credential store; see [4.6 Security and Privacy](#46-security-and-privacy).

### 3.1 Opening Settings

Click the **Settings** icon (gear) in the top toolbar. The panel appears as a floating dialog titled "Device Configuration".

### 3.2 Connection Mode

Select the physical connection type used to communicate with the oscilloscope:

* **Network (VXI-11)** — Connects via TCP/IP using the VXI-11 protocol. This is the recommended mode for most setups. Requires the oscilloscope to be on the same network as the host computer.
* **USB (USBTMC)** — Connects via USB using the USBTMC protocol. The device is auto-detected — no IP address is needed. ***USB support is experimental***.

### 3.3 IP Address

*Available only in Network (VXI-11) connection mode.*

Enter the IPv4 address of the oscilloscope. The address must be reachable from the host computer. The application first connects to the RPC portmapper on TCP port 111, asks it for the VXI-11 core-channel port, and then connects to that returned port. Both connections must be permitted by the network and any firewall (see [15. Troubleshooting](#15-troubleshooting-non-ai)).

**Example:** `192.168.1.100`

The current IP address is also displayed in the status bar at the bottom of the main window.  
If the address is incorrect or the device is unreachable, the status bar shows `OFFLINE` in red.

### 3.4 AI Configuration

The **AI CONFIGURATION** button in the Device Configuration panel opens a dialog with the AI settings
([4.1 AI Model Configuration](#41-ai-model-configuration)):

* **AI Provider** — Dropdown list of supported providers.
* **AI API Token** — Your provider API key. The field masks input for privacy and requires at least 8 characters.  
  See [4.6 Security and Privacy](#46-security-and-privacy) for storage, backups and revocation.
* **LLM Model** — The exact model name string as specified by your provider.
* **MCP Server** — Opens the MCP server dialog described in [18. MCP Server](#18-mcp-server).
* **Skills** — Switches all agent skills on or off and opens the skill manager for the skills described in [4.7 Agent Skills](#47-agent-skills).

Click **SAVE** in the dialog to apply the AI settings immediately. **SAVE CONFIGURATION** in the Device Configuration panel
only stores the device connection settings; it does not change the AI settings.

### 3.5 Export Options

Two toggle switches control default export behavior across the application:

* **Save CSV data** — Controls whether the Data Logger and the Bode Plot also write a CSV file when you save their PDF report.  
  It has no effect on the Waveform view: saving a waveform always writes both a PDF report and a CSV file  
  (see [8.7 Saving Waveform Data](#87-saving-waveform-data)).  
  The Data Logger additionally writes its live recording continuously to `logger/csv/` while it runs, independent of this option.
* **Ask for filename on save** — When enabled, a dialog prompts for a custom filename prefix before each save operation, including PDF reports created by the Waveform AI assistant.
  When disabled, default prefixes are used (for example `screenshot_report`, `waveform_report`, `waveform_data`, `data_logging_report`, `data_logger_data`, `bode_plot_report` and `bode_plot_data`).  
  A numeric suffix is always appended to avoid overwriting existing files, regardless of this setting.

The following table shows which files each save action writes:

| Save action | PDF report | CSV file |
|:------------|:-----------|:---------|
| Waveform **Save** | Always | Always |
| Waveform AI report | Always | Never |
| Digital Panel **Save** | Always | Never |
| Data Logger **Save** | Always | Only when **Save CSV data** is on |
| Bode Plot **Save** | Always | Only when **Save CSV data** is on |
| Control Panel **Save** | Always | Never |

The Data Logger always writes its live recording to `logger/csv/` while it runs; the table lists only the files created by an explicit **Save** action.

CSV files contain plain-text numerical values for spreadsheets and analysis tools.  
Waveform CSV files contain every transferred point, not only the display-decimated points, and warn when the scope sparsed the transfer  
([8.7 Saving Waveform Data](#87-saving-waveform-data)).  
Data Logger CSV files contain the recorded measurement samples and identify whether the recording completed.

Both settings take effect immediately and persist across application restarts.

### 3.6 Signal Generator

Select the signal generator used by the [Bode Plot](#11-bode-plot) and the [Signal Generator Window](#13-signal-generator-window):

* **No Signal Generator** — disables generator features (default).
* **JDS6600** — JOY-IT/Juntek JDS6600 and JDS6600-Lite.
* **FY6900** — FeelElec FY6900 series.

The selection is restored on the next launch. When a generator is selected, the application scans the serial ports, identifies the generator and enables the **Bode** button and the Signal Generator Window (default Ctrl+Shift+J, configurable in [3.10 Signal Generator Shortcut](#310-signal-generator-shortcut)).  
Changing the selection while the Signal Generator Window is open keeps that window open and pushes the new device state to it; the window reports the generator as disconnected until the new selection has been detected.
The detected model supplies the frequency, amplitude and offset limits (see [11.2 Signal Generators and Model Limits](#112-signal-generators-and-model-limits)).

The application loads the device profile for the selected generator at startup. The profile contains the supported SCPI commands and the operating knowledge used by the AI assistants. The configured profile and the identity detected from the device are reported separately.

### 3.7 Network Connection

Basic connection setup for network mode. Skip steps 1–3 if USB is selected in **Connection Mode**.

1. Connect the oscilloscope to the same network as the host computer.
2. Obtain the oscilloscope's IP address.
3. In **Settings**, enter the IP address in the **IP Address** field (see [3.3 IP Address](#33-ip-address)).
4. Click **SAVE CONFIGURATION**.
5. Verify that the status bar shows your device as `ONLINE`.

For USB (USBTMC), select that connection mode instead and connect the USB cable; the device is auto-detected.

### 3.8 Saving Configuration

Click the **SAVE CONFIGURATION** button to persist the device settings. The application:

1. Stores the connection mode, IP address and signal generator selection to the preferences file.
2. Reconnects to the oscilloscope using the new connection settings.
3. Closes the Settings panel.

The AI provider, API token and model name are saved separately with **SAVE** in the [AI Configuration dialog](#34-ai-configuration).

The status bar updates to reflect the new connection state. If `ONLINE` is shown, the oscilloscope is reachable and ready for operation.

> **Note:** The API token is kept outside the preferences file in the operating system's secure credential store:  
> Secret Service on Linux and Credential Manager on Windows. If no credential store is available, SDS-Remote  
> keeps the token in an encrypted file that is bound to this computer.  
> See [4.6 Security and Privacy](#46-security-and-privacy) for details and revocation instructions.

### 3.9 Calculator Shortcut

The engineering calculator opens with **Ctrl+R** by default. The shortcut is configured in
**Settings → SHORTCUTS → Calculator Window** ([3.12 Keyboard Shortcuts](#312-keyboard-shortcuts));
any supported key combination can be recorded.

The selection is restored on the next launch.
There is no toolbar button: the calculator is available only through the configured shortcut.

### 3.10 Signal Generator Shortcut

The Signal Generator Window opens with **Ctrl+Shift+J** by default. The shortcut is configured in
**Settings → SHORTCUTS → Signal Generator Window** ([3.12 Keyboard Shortcuts](#312-keyboard-shortcuts));
any supported key combination can be recorded.

The selection is restored on the next launch.
There is no toolbar button: the window is available only through the configured shortcut while a generator is selected and detected.
The shortcut is ignored while a macro is playing.
With **No Signal Generator** selected, the Signal Generator Window row is not shown in the Keyboard Shortcuts dialog and the shortcut cannot fire.

### 3.11 Screenshot Hotkey

The screenshot hotkey captures the diagram of the panel that is currently visible. It is **Ctrl+Shift+S** by default.
The shortcut is configured in **Settings → SHORTCUTS → Screenshot Hotkey**
([3.12 Keyboard Shortcuts](#312-keyboard-shortcuts)); any supported key combination can be recorded.

**Settings → Screenshot Target** selects what happens to the capture:

| Target | Behavior |
|:-------|:---------|
| Save to file | Writes a PNG file under `screenshots/<panel>/` in the application directory |
| Copy to clipboard | Copies the image to the operating-system clipboard, ready to paste into an image editor or document |

The captured content depends on the visible panel:

| Panel | Captured content |
|:------|:-----------------|
| Control Panel | The oscilloscope screenshot only, not the control panel itself |
| Acquire Waveform — Time domain | The waveform chart |
| Acquire Waveform — Spectrum | The currently displayed spectrum plot |
| Digital | The digital channel (data-line) chart |
| Data Logger | The logging chart with its legend |
| Bode Plot | The Bode plot diagram |

Saved files are always named `screenshot.png`, `screenshot(1).png`, `screenshot(2).png` and so on; the application does not ask for a file name and never overwrites an existing file. The panel folders are `control`, `waveform`, `digital`, `logger` and `bode`, for example `screenshots/waveform/screenshot(1).png`.

When no capturable diagram is visible — for example on the welcome screen or in another panel — the hotkey shows a short message and does nothing else. The shortcut and the target are restored on the next launch.

### 3.12 Keyboard Shortcuts

**Settings → SHORTCUTS** opens the central **Keyboard Shortcuts** dialog. It lists every action with an active global shortcut on the left and the
current shortcut as a button on the right. With **No Signal Generator** selected, the Signal Generator Window row is hidden and its combination is
free for the other actions.

1. Click the shortcut button of an action.
2. A small popup opens and shows the keyboard image `assets/icons/keyboard.png`.
3. Press the new key combination, for example `Alt` + `Shift` + `C`. The modifiers are read from the current keyboard state.
4. Once the combination is valid, **Set** becomes available. **Set** applies the shortcut; **Cancel** or `Esc` closes the popup without changing it.

| Action | Default shortcut | Preference key |
|:-------|:-----------------|:---------------|
| Signal Generator Window | `Ctrl` + `Shift` + `J` | `signal_generator_shortcut` |
| Calculator Window | `Ctrl` + `R` | `calculator_shortcut` |
| Screenshot Hotkey | `Ctrl` + `Shift` + `S` | `screenshot_shortcut` |

Validity rules:

* A combination consists of `Ctrl`, `Shift`, `Alt` and/or `Meta` plus one supported key.
* Letters, digits and punctuation require `Ctrl`, `Alt` or `Meta`, so the shortcut does not fire while typing.
* Function keys `F1`–`F12` may be used without a modifier.
* A combination that is already assigned to another action is rejected; the dialog names the action that uses it.
* While the shortcut dialog is open, the global shortcuts are muted so the recorded combination does not trigger an action.

Supported keys: letters `A`–`Z`, digits `0`–`9`, function keys `F1`–`F12`, arrow keys, `Home`, `End`, `Page Up`, `Page Down`, `Insert`, `Delete`, `Space`, `Enter`, `Tab`, `Backspace`, and the common punctuation keys.

Shortcuts are stored in `preferences/preferences.json` in canonical form (for example `ctrl+shift+j`).
The shortcut for each action is restored on the next launch.

---

## 4. AI System

The [AI Chat](#42-ai-chat-interface) feature enables natural-language interaction with the oscilloscope — ask device-related questions,  
send SCPI commands, or get troubleshooting help.  
The AI communicates directly with your chosen provider's API (no intermediate server) and requires an active internet connection.

### 4.1 AI Model Configuration

Configure the AI in the **AI Configuration** dialog ([3.4 AI Configuration](#34-ai-configuration)): open **Settings**, click **AI CONFIGURATION**, select a provider, enter the API token and the model name, and click **SAVE**.

After saving, the **AI Chat** button in the top toolbar becomes enabled and the AI features are initialized immediately; no restart is needed. All AI assistants and microphone buttons use the same configuration.

#### Supported Providers

| Provider | Notes |
|:---------|:------|
| DeepSeek | Recommended default. Good balance of speed and accuracy. |
| OpenAI | Requires an OpenAI API key. |
| Anthropic | Claude models. Requires an Anthropic API key. |
| Google | Gemini models. Requires a Google AI Studio API key. |
| Mistral | Requires a Mistral API key. |
| Cohere | Requires a Cohere API key. |
| EdenAI | Multi-provider gateway. |
| OpenRouter | Multi-provider gateway with unified billing. |
| xAI | Grok models. Requires an xAI API key. |

#### Model Names

The application does not ship a fixed catalog of model names. The string entered in **LLM Model** is combined with the provider prefix and sent to the provider; the provider decides which identifiers are valid.

The built-in agents use `deepseek-flash` as their default DeepSeek model. Enter `deepseek-flash` in the **LLM Model** field for the default configuration (recommended for the best results).

For every other provider, use the exact model identifier from that provider's current model list. Model names are introduced and retired regularly, so an identifier that worked previously may stop working. The `gpt-4o` text in the model field is only an example placeholder, not a recommendation.

### 4.2 AI Chat Interface

#### Opening and Closing

Click the **AI Chat** button in the top toolbar to open or close the chat interface. The chat replaces the main content area ([Control Panel](#10-control-panel), Waveform, etc.) while open.  
Your conversation history is preserved while the panel remains open; closing and reopening the chat clears the history. The trash button in the chat header clears the transcript and the AI session, so the next question starts without the previous turns.

The [Help panel](#23-help-panel), the [Control Panel](#1010-ai-assistant), [Acquire Waveform](#814-ai-assistant-experimental), the [Digital Panel](#97-digital-panel-ai-assistant), [Macro Editor](#77-ai-assistant) and [Engineering Calculator](#128-ai-assistant) have their own AI assistants that work directly in those views without replacing them.  
Every AI assistant can read the current lab note and append text to it on request; see [Lab notes](#lab-notes).

#### Interface Layout

The chat window consists of:

* **Message Area** — A scrollable conversation history. User messages appear right-aligned in cyan bubbles. AI responses appear left-aligned with gray backgrounds. The area auto-scrolls as new content arrives.
* **Streaming Indicator** — While the AI is generating a response, a pulsing cyan cursor (`▊`) might appear at the end of the message, indicating more content is coming.
* **Input Field** — A text field at the bottom for typing messages. Press **Enter** to send the message, **Shift+Enter** to start a new line.
  The field grows with the text up to six lines and then scrolls. Press **Arrow Up** to load the previous input into the field, and **Arrow Down** to move back
  towards newer inputs and finally to the draft that was in the field before browsing. Every AI chat window in the application browses its own input history
  this way; modifier keys keep their normal behavior.
* **Capture Commands** — In the Waveform and Control Panel assistants, the short commands `record`, `update` and `snapshot` request fresh data without a model round trip.
* **Send Button** — A paper-plane icon to the right of the input field. Disabled while the AI is generating a response.
* **Stop Button** — While the AI is generating a response, the send button changes to a square stop button.  
  Pressing it aborts the response immediately and marks it as `terminated by user`.

#### Message History

The chat maintains a multi-turn conversation history within the session. The AI remembers previous exchanges, so you can ask follow-up questions or refine commands without repeating context.

### 4.3 Capabilities and Usage

#### Device Questions (Knowledge Base)

Ask questions about oscilloscope features, specifications, measurements, or troubleshooting. The AI searches the built-in knowledge base and returns the relevant documentation.

**Examples:**
* *"What is the maximum sample rate of the oscilloscope"*
* *"How do I configure the trigger delay?"*
* *"Explain the difference between Auto and Normal trigger mode."*
* *"What SCPI command sets the timebase?"*

The knowledge base is bundled with the application. When it contains a tutorial video on the topic, the assistant appends a clickable **Videos** link that opens in the default browser.

#### SCPI Command Execution

> **⚠️ WARNING — AI-generated SCPI commands**
> The assistant can produce incorrect commands. A command can change oscilloscope settings, start or stop an acquisition, alter the trigger, or change the signal generator output. Verify the target device, channel, parameter and value before you confirm or rely on a command. AI output is not a guaranteed measurement and is not a safety assessment of your circuit or probe setup.

Describe what you want to do in natural language, and the assistant translates it to SCPI commands sent to the connected oscilloscope.

**Examples:**
* *"Set channel 1 vertical scale to 1V/div"* → sends `C1:VDIV 1V`
* *"Get the current timebase setting"* → sends `TDIV?` and returns the value
* *"Switch channel 1 on"* → sends `C1:TRA ON`
* *"What is the device identification?"* → sends `*IDN?` and returns the response
* *"What is the amplification from CH2 to CH1?"*

#### Native SCPI Commands

For precise control, use the **send command** syntax to bypass natural-language interpretation:

```
send command C1:VDIV 500mV
```

This sends the SCPI command directly to the oscilloscope without any translation.  
The device response (for queries) is returned verbatim.

**Examples:**
* `send command C1:TRA ON`
* `send command C1:VDIV?`
* `send command *IDN?`

#### Signal Generator Control

When a JDS6600 or FY6900 is configured and connected, the AI Chat can also control the separate signal generator. A request that names the generator, asks for a generator-only setting (waveform, duty cycle, generator amplitude or offset) or clearly refers to a generator output channel is routed to the generator. If a request such as “frequency on channel 1” could refer to either device, the AI Chat asks which device and channel are meant before changing anything. For example: “Signal Generator frequency channel 1 10 kHz”.

When the request targets the signal generator, the AI Chat treats it as a signal-generator command. The device selection does not grant control.
Before the change is applied, a response panel asks whether the assistant may control the generator for this command only or for the entire chat session.
**Only this command** applies the change once and the next change asks again; **Entire session** lets the assistant apply later generator changes in the same chat session without another panel.
The assistant always states the channel, parameter and new value of every change in its answer.
It supports channel 1/2, frequency, amplitude (Vpp), DC offset, waveform, duty cycle, phase and output on/off, reading the current settings and device limits, resetting both channels to safe defaults and stopping a running modulation or sweep.
The Waveform assistant uses the same consent panel and the same session rule ([8.14 AI Assistant](#814-ai-assistant-experimental)).

Waveform names are validated against the active device profile. A name that the selected generator does not support is rejected with a clear message instead of being guessed. The one documented exception is the FY6900 cross-model mapping: JDS6600-only names map to the closest FY6900 preset, and PULS on channel 2 becomes RECT. The assistant reports the requested and the actual name.

#### SDS-Remote Software Help

When you ask about the SDS-Remote application itself (installation, configuration, features),  
the AI directs you to the built-in Help system rather than attempting to answer from its own knowledge.

### 4.4 Limitations and Best Practices

* **AI Accuracy** — Responses are grounded in the knowledge base or actual device responses, but the language model may still misinterpret queries or produce incorrect SCPI syntax. Always verify critical commands. SDS-Remote is not liable for damage resulting from AI-generated instructions.
* **AI Safety** — AI output is not a safety assessment. The assistant cannot determine whether your circuit, probe, grounding or measurement setup is safe. Follow [Electrical Safety](#electrical-safety) and verify every AI-generated instruction before applying it to your equipment.
* **Blocked AI actions** — AI assistants cannot reset the oscilloscope, change its network settings, save or recall panel setups,
  or use the destructive front-panel controls (Default, Auto Setup, Run/Stop, the trigger mode keys, the channel on/off keys and the
  channel voltage/position knobs). They also cannot enable the waveform-generator output or disable its over-voltage protection.
  Use the instrument controls, the Control Panel or the Macro Editor for these actions. Other buttons, menus and softkeys remain available.
* **Provider Dependency** — Response quality and speed depend on the chosen AI provider and model.
* **API Costs** — AI usage may incur costs according to your provider's pricing. Monitor your API usage.
* **English Recommended** — The knowledge base and system prompts are written in English. Queries in other languages may produce less accurate results.


### 4.5 Troubleshooting

* **AI Chat button appears disabled (gray)**
  * The AI has not been configured or configuration is incomplete.
  * Verify that all three fields in the AI Configuration dialog are populated: Provider, API Token, and Model name.
  * The API token must be at least 8 characters.
  * Save the configuration and check that the button becomes enabled.

* **No response / timeout**
  * Verify your API credentials and account quota.
  * Check internet connectivity.
  * Try a different model — some models may be temporarily unavailable.
  * Check the application logs at `/tmp/sds/logging/sds.log` (Linux) or `%TEMP%\sds\logging\sds.log` (Windows) for detailed error messages.

* **Irrelevant or incorrect SCPI commands**
  * Use the **send command** syntax for precise control: `send command C1:VDIV 1V`.
  * Try rephrasing your request more specifically.
  * Switch to a more capable model.

* **Knowledge base returns no results**
  * The question may be outside the documented scope of the SDS1000X-E series.
  * Try rephrasing with more general terms.
  * Consult the official Siglent documentation for topics not covered in the knowledge base.

* **Provider API errors**
  * Verify the API token is correct and has not expired.
  * Check that your provider account has available quota/credits.
  * Ensure the model name exactly matches your provider's naming convention.
  * Some providers require specific account tiers for API access.

### 4.6 Security and Privacy

#### API Key Storage

The **AI API Token** is stored in the operating system's secure credential store. On Linux, SDS-Remote uses the Secret Service  
through libsecret when available; on Windows, it uses Credential Manager, which protects the entry with your Windows user account.  
`preferences/preferences.json` contains only a reference to the stored token, not the token itself.

* If no secure credential store is available, SDS-Remote keeps the token in an encrypted file that can only be read on this computer.  
  The file is located in the `preferences/secrets` subfolder.
* When you upgrade from an older version, SDS-Remote moves the token out of `preferences.json` automatically on the next start.
* Do not share the `preferences` folder, the credential store entry or the encrypted fallback file in bug reports, chat messages,  
  screenshots or support requests.
* In normal operation the application logs only the token length, not the token itself. Log files can still contain SCPI commands,  
  measurement values and file paths; review them before sharing.
* To replace a key, create a new key in your provider's dashboard, enter it in **Settings → AI CONFIGURATION → AI API Token**, and click **SAVE**.  
  Then revoke the old key at the provider. Clearing the field and saving removes the stored token and disables the AI features in SDS-Remote,  
  but it does not revoke the key at the provider.

#### What Is Sent to the AI Provider

The AI features send requests directly to the API of the provider selected in [4.1 AI Model Configuration](#41-ai-model-configuration). SDS-Remote has no intermediate AI server. The provider's own privacy policy and data-retention rules apply.

| Data | Handling |
|:-----|:---------|
| Chat message text, including speech transcripts | Sent to the provider. |
| Conversation history and system prompts | Sent to the provider. |
| Persistent memory entries | Stored locally as Markdown; the content of the visible memory is sent to the provider with every request. |
| Skill instructions and resources loaded by the assistant | Read locally from the skills folder; the loaded text is sent to the provider. |
| SCPI commands and query responses used by the assistant | Sent to the provider as tool calls and tool results. |
| Measurements, waveform/spectrum summaries, classification and fault-analysis results | Computed locally; the text results are sent to the provider. |
| Raw waveform samples | Analyzed locally; not sent to the provider. |
| Screen captures and chart images | Created locally; not sent to the provider. |
| Application-log excerpts read by the Help or instrument assistant | Read locally; the selected lines are sent to the provider. |
| Microphone audio | Transcribed locally with whisper.cpp; the audio is not sent to the provider. |

The whisper speech-recognition model is downloaded on first use from the whisper.cpp model repository; this download does not contain your recordings. The transcript produced locally is then sent to the selected AI provider as a chat message, like typed text.

#### Local and Remote Processing

Local processing includes speech transcription, screen and chart capture, waveform conversion and decimation, automatic measurements, FFT/spectrum analysis, waveform classification, fault analysis, audio/digital measurement analysis, report generation and file storage.

Remote processing includes natural-language understanding, command generation, reasoning over the tool results and the text of the assistant's answer. The provider receives the data listed above; it does not receive raw audio, raw waveform samples or images.

#### Disabling AI

AI is optional. To disable it, clear the **AI Provider**, **AI API Token** or **LLM Model** field in the AI Configuration dialog and click **SAVE**. The AI Chat button remains disabled, the assistant microphones stay disabled, and no AI requests are sent. All non-AI features — Control Panel, Acquire Waveform, Data Logger, Bode Plot, Macro Recorder, calculator and file operations — continue to work. AI features require an internet connection; the core measurement and control features do not.

#### AI and Measurement Safety

AI-generated commands and interpretations are not a safety assessment. The assistant does not know the ratings of your probe, the common-mode voltage of your circuit, or whether the probe ground is connected safely unless you tell it and it can read the relevant device settings. Do not rely on the AI to decide whether a measurement is safe; follow [Electrical Safety](#electrical-safety).

### 4.7 Agent Skills

Agent skills are optional instruction packs that the AI assistants can load when a task matches them.
A skill is a folder with a `SKILL.md` file: the short description is added to the AI request, and the detailed
instructions are sent only after the assistant decides to load the skill. This keeps the normal request small and
lets you add your own procedures without changing the application. SDS-Remote creates an
[example skill](#example-skill) in your user skills folder that you can use as a template.

#### Skill Folders

Skills live in the application directory ([14. Application Directory](#14-application-directory)):

The folder layout is:

```
skills/
  global/<skill-id>/SKILL.md
  frontend_agent/<skill-id>/SKILL.md
  waveform_agent/<skill-id>/SKILL.md
  digital_agent/<skill-id>/SKILL.md
  ...
```

* `global` skills are available to every AI assistant.
* A folder named after an assistant is only available to that assistant. SDS-Remote creates the folders for all
  assistants automatically; examples are `frontend_agent` (AI Chat), `waveform_agent` (Acquire Waveform),
  `digital_panel_agent` (Digital Panel), `control_panel_agent` (Control Panel) and `help_agent` (Help panel).
* An assistant-specific skill with the same id as a global skill replaces the global skill for that assistant.
  A user skill replaces a bundled skill with the same scope and id.

#### SKILL.md Format

A skill file starts with a small header followed by Markdown instructions:

```markdown
---
name: Signal generator setup
description: Guides a signal generator change with confirmation and read-back.
---

1. Read the current generator state.
2. Propose the change and wait for confirmation.
3. Apply the change and read the state back.
```

* `description` is required and should be one sentence that helps the assistant decide when the skill applies.
* `name` is optional; the folder name is used when it is missing.
* The folder name must be a lower-case slug, for example `signal-generator-setup`.
* Additional text files in the folder (`.md`, `.txt`, `.json`, `.yaml`, `.csv`, `.xml`, `.ini`, `.cfg`, `.log`)
  are resources. The assistant reads them only when the skill refers to them. Binary files and executable
  scripts are not supported.

#### Example Skill

SDS-Remote creates a ready-to-use example skill in your user skills folder:

```
frontend_agent/example-skill/SKILL.md
```

The example belongs to the AI Chat (`frontend_agent`). It shows the complete file format, including the optional
`allowed-tools` entry, and its instructions describe a small task: summarize the current oscilloscope setup in a
compact table. Use it as a starting point for your own skill: copy the folder, rename it, and replace the `name`,
`description` and instructions. Press **RELOAD** in the [skill manager](#managing-skills) after every change. The
example is listed and switched on like any other skill, so you can also switch it off without deleting it.

#### Managing Skills

Open **Settings**, click **AI CONFIGURATION**, then click **MANAGE SKILLS** in the Skills section. The skill manager shows
every loaded skill grouped by scope, including the [example skill](#example-skill) in your user skills folder:

* The source filter lists **All skills**, **Bundled** or **User** skills.
* The scope filter next to it lists **All Skills**, **Global** or one assistant such as **Audio Signal Agent** or **Waveform Agent**.
  The counter shows how many skills match the two filters.
* Each skill has its own switch.
* **RELOAD** re-reads the skill folders after you edit or add files.
* **NEW USER SKILL** asks for the assistant and a folder name, then opens the editor with a template. The skill is created when
  you save; an error appears when the name already exists for that assistant.
* User skills have an edit and a delete icon next to their switch; bundled skills have no such icons.
  The editor shows the whole `SKILL.md` file, lists format problems while you type and keeps **SAVE** disabled until the file is
  valid. The delete icon asks for confirmation and then removes the skill folder with its resources from the user skills folder.

Skill settings are saved in `preferences/preferences.json`. Start a new chat after changing skills so previous
tool results are not replayed without their skill tools. Loading a skill counts as a normal tool call and uses
part of the assistant's tool budget.

The application ships with examples such as oscilloscope safety, a measurement workflow, signal generator setup,
waveform analysis and digital protocol debugging. They are described in the
[README](https://github.com/klumw/sdsremote#ai-agent-skills) of the project. The [example skill](#example-skill) is not
bundled; SDS-Remote creates it in your user skills folder.

#### Privacy

Skill files are read locally. When the assistant loads a skill, its full instructions and any resource it reads
are sent to the selected AI provider, just like other chat and tool content
([4.6 Security and Privacy](#46-security-and-privacy)). Only add skill folders whose content you trust.

---

### 4.8 Persistent Memory

The AI assistants can remember instructions and technical details across sessions. Memory is stored as Markdown
in the application directory ([14. Application Directory](#14-application-directory)):

* **Linux:** `~/.local/share/sdsremote/memory/`
* **Windows:** `%LOCALAPPDATA%\sdsremote\memory\`

The layout mirrors the skill folders ([4.7 Agent Skills](#47-agent-skills)):

```
memory/
  global/<entry-id>/MEMORY.md          available to every assistant
  frontend_agent/<entry-id>/MEMORY.md  local to the Knowledge Agent
  waveform_agent/<entry-id>/MEMORY.md  local to the Waveform Agent
  ...
```

`global` memory is available to every assistant; a folder named after an assistant is local to that assistant.
The assistant chooses the scope from your request: facts about you or the shared setup (for example your name,
preferred language or units, or the device configuration) go to global memory by default; assistant-specific
details go to local memory. When you name a scope, the assistant uses exactly that scope. Memory entries are
always written in English, including the folder names (for example `global/user-name/MEMORY.md`), regardless of
the language you use in the chat. Each `MEMORY.md` contains a short title in its header and the stored Markdown
content.

Manage memory in normal chat, for example:

* **"Remember that ..."** — the assistant saves an entry and tells you what it stored and whether it is local or
  global memory.
* **"Show me your local memory."** or **"Show your global memory."** — the assistant prints the stored entries.
* **"Forget the entry about ..."** — the assistant deletes that entry and tells you what was removed.
* **"Delete all global memory."** — the assistant deletes the whole scope after your explicit request.

There is no memory manager or editor in SDS-Remote; all changes go through the assistant. Memory is injected into
the assistant's system prompt on every request. One entry is limited to 4 KiB and one scope to 16 KiB, because the
content is sent to the AI provider with every request. Memory is plain Markdown and is not encrypted. Do not store
API tokens, passwords or other secrets, and only ask the assistant to remember content you are willing to send to
the configured provider.

---

## 5. Device Profiles

The **Profiles** feature allows you to save the complete oscilloscope configuration and restore it later.  
This is useful for switching between measurement setups, sharing instrument configurations, or restoring a known-good state before critical measurements.
Profile files are stored with the `.lss` extension in the `profiles/` subdirectory of the application working directory.  

### 5.1 Profiles Panel

Click the **Profiles** button in the top toolbar to open the Profiles panel. The panel displays:

**Header**

* Panel title "Profiles" with a save icon.
* **Close** button (X) returns to the main view.

**Save Area**

* A text input field labeled "Create New Profile" for entering a profile name.
* **Name restrictions**: Maximum 100 characters. Only alphanumeric characters (`a–z`, `A–Z`, `0–9`), underscores (`_`), and hyphens (`-`) are allowed.
* A **Save** button that reads the current oscilloscope configuration and stores it as an `.lss` file.
* During the save operation (which can take up to 15 seconds for large configurations),  
  the Save button is disabled and shows a progress indicator.

**File List**

* Lists all saved `.lss` profile files in the `profiles/` directory.
* Each entry shows the file name and last modified date.
* **Sorting**: Sort by **Name** or **Date** in ascending or descending order using the sort controls above the list.
* Per-file actions:
  * **Load** (upload icon) — Sends the stored configuration to the oscilloscope.  
    Only enabled when the device is online. The load operation has a 15-second timeout.
  * **Delete** (trash icon) — Permanently removes the profile file. Deleted profiles cannot be recovered.

> **Note:** After a profile is loaded, the oscilloscope screen automatically refreshes to reflect the restored configuration.

### 5.2 Saving a Profile

1. Configure your oscilloscope as desired (using the physical device, [Control Panel](#10-control-panel), or [AI Chat](#42-ai-chat-interface)).
2. Click the **Profiles** button in the top toolbar.
3. Enter a descriptive name in the "Create New Profile" field.
4. Click **Save**. The application reads the full configuration from the oscilloscope and saves it to the `profiles/` directory.

> **Note:** Saving a profile requires the device to be online.

### 5.3 Loading a Profile

1. Ensure the oscilloscope is connected and online.
2. Open the **Profiles** panel.
3. Click the **Load** icon next to the desired profile.
4. The stored configuration is sent to the oscilloscope in one write operation.

> **Note:** Loading a profile will overwrite the current oscilloscope configuration.  
> The operation cannot be undone on the device, so consider saving the current configuration first if you may need it later.

### 5.4 Using Profiles in Macros

Profile loading is supported in macro scripts via the `loadProfile` command (see [7.5.4 Device Profiles](#754-device-profiles)).  
When macro recording is active, loading a profile through the [Profiles panel](#51-profiles-panel) automatically appends a `loadProfile` command to the macro script,  
making it easy to include profile restoration in automated workflows.

---

## 6. Data Logger

The **Data Logger** records oscilloscope measurement parameters over time, plots them on a real-time chart, and generates PDF reports.  
It is ideal for monitoring signal drift, characterizing component behavior over time, or documenting long-duration measurements.

### 6.1 Opening the Data Logger

Click the **Logger** button in the top toolbar to open the Data Logger panel.  
The panel shows a configuration dialog when first opened.  
The button icon rotates during active recording.

### 6.2 Measurable Parameters

The following parameters can be logged. Vpp, Mean, Rms, Duty and Freq are available per channel (CH1–CH4 on four-channel instruments); Gain (dB) is a single cross-channel measurement.  
Up to **5 parameters** total can be selected simultaneously:

| Parameter | Channels | Description |
|:----------|:---------|:------------|
| **Vpp** | CH1–CH4 | Peak-to-peak voltage |
| **Mean** | CH1–CH4 | Average (mean) voltage |
| **Rms** | CH1–CH4 | Root mean square voltage |
| **Duty** | CH1–CH4 | Duty cycle (percentage) |
| **Freq** | CH1–CH4 | Signal frequency |
| **Gain (dB)** | CH1 vs. CH2 | Voltage gain from the reference channel (CH1) to the signal channel (CH2) |

On startup all voltage values are automatically scaled by the probe attenuation factor.

#### Gain (dB)

Measures the voltage gain between two channels and records it as a decibel value:

`gain = 20 × log10( V_CH2 / V_CH1 )`

* **CH1 (reference)** — the reference signal, typically the DUT input.
* **CH2 (signal)** — the signal under test, typically the DUT output.
* Both channels are measured as **RMS** voltage.
* A positive result means CH2 carries the larger measured voltage; a negative result means it carries the smaller one.

| CH1 (reference) | CH2 (signal) | Gain |
|---:|---:|---:|
| 1.0 V | 1.0 V | 0.00 dB |
| 1.0 V | 2.0 V | +6.02 dB |
| 1.0 V | 0.5 V | -6.02 dB |
| 100 mV | 500 mV | +13.98 dB |
| 100 mV | 10 mV | -20.00 dB |
| 100 mV | 5 mV | no value (below the noise floor) |

Each voltage is scaled by its own probe divider before the ratio is taken, so differing probe attenuation on the two channels is handled correctly rather than biasing the result.  
If either voltage cannot be measured, or it falls below the noise floor described below, no gain value is recorded for that sample.

> **Note — very small signals:** Gain (dB) is only meaningful while both RMS voltages are well above the oscilloscope's noise floor and its 8-bit quantisation.  
> Below an RMS voltage of **10 mV** the calculated gain no longer describes the device under test and can jump by tens of decibels between samples.  
> For that reason **no gain value is recorded when either channel's RMS voltage is below 10 mV**  
> — the sample carries no Gain (dB) entry, which appears as an empty cell in the CSV export and as `Gain: invalid`  
> in the cursor popup, and the chart draws its line straight across it. A reading of exactly 10 mV is still measured.  
> **Note:** Gain (dB) is a **voltage** gain, not a power gain. If the impedance at both measurement points is equal, voltage gain in dB equals power gain in dB.

### 6.3 Configuration

When the Data Logger panel opens in the **configuring** state, a setup dialog is displayed with the following controls:

#### Measurement Selection

* Toggle checkboxes for each parameter on CH1–CH4 independently. CH3 and CH4 are offered only when a four-channel oscilloscope was detected.
* A counter shows the number of selected parameters (maximum 5).
* At least one parameter must be selected before starting.
* **Gain (dB)** has a single toggle rather than one per channel, because it is derived from both channels at once.  
  It counts as one parameter.

#### Measurement Interval

* Slider from **10 to 60 seconds** in 5-second steps.
* Controls how frequently the oscilloscope is queried for new measurements.

#### Recording Duration

* A row of preset buttons: **1 min, 5 min, 10 min, 20 min, 30 min, 1 h, 2 h, 6 h, 12 h, 24 h**.
* The total number of data points is calculated as `(duration × 60) ÷ interval + 1`.

#### Report Name

* An optional text field (up to **150 characters**) for a descriptive report name.
* This name appears at the top of the real-time chart and in the PDF report heading.

#### Alarm Rules

For every selected parameter an optional threshold rule can be configured:

* **Lower** and **Upper** fields accept a numeric value in the parameter's unit. An empty field disables that bound.
* Values **equal** to a bound are still inside the allowed range; only strict crossings raise an alarm.
* A checkbox enables or disables the rule without deleting its bounds.
* Rules are evaluated after every sample. An alarm is raised once when the value leaves the range and re-arms after it returns, so a signal that stays outside does not produce repeated events.
* Invalid samples (missing value, `***` out-of-range response, gain below the noise floor) neither raise nor clear an alarm.

### 6.4 Real-Time Plot

Once recording starts, the Data Logger panel expands to show a real-time XY plot in the main area:

**Chart Display**

* Time axis (X) with automatic unit scaling: seconds (`s`), minutes (`min`), or hours (`h`) depending on total duration.
* Each selected parameter is plotted as a separate colored line.
* Voltage measurements (Vpp, Mean, Rms) share the left Y-axis; frequency uses the right Y-axis; duty cycle and Gain (dB) use their own auto-scaled inner axes on the left,  
  labeled with a `%` and a `dB` suffix respectively.  
  The gain axis always includes the 0 dB (unity gain) reference line.
* The elapsed time counter updates with each new data point.

**Hover Tooltip**

* Hover the mouse over the chart to see exact measurement values at any time position.
* The tooltip shows the time and all enabled parameter values (respecting line visibility toggles).

**Legend Toggle Chips**

* Below the chart, colored legend chips represent each active measurement line.
* Click a chip to **hide** or **show** that line on the chart — useful for focusing on specific parameters in multi-line plots.

**Statistics Strip**

* Once at least two samples are available, a strip below the legend shows per parameter: mean (μ), sample standard deviation (σ), the least-squares trend per minute and the percentage drift from the first to the last valid value.
* Invalid samples are skipped; a parameter without valid values is omitted.

**Alarm Overlay and Events**

* Configured bounds are drawn as dashed red lines on the corresponding axis (voltage, frequency, duty cycle or gain). Hide a line with its legend chip to hide its threshold lines as well.
* Each threshold crossing is marked with a faint vertical line and a red dot at the measured value.
* A red status strip shows currently active alarms and the most recent events with their recording time, parameter and value.

**Running Indicator**

* During recording, a pulsing green indicator is shown in the header area.

**Timing Integrity**

* Every sample is written to a live CSV file in `logger/csv/` as soon as it is measured, so an interrupted recording keeps all samples taken up to that point.
* The status section shows the live file name and warns when a sample is taken noticeably later than planned.  
  The warning appears when the deviation exceeds 10 % of the interval, with a minimum of one second.
* If the live file cannot be written, a red warning appears in the status section; the recording continues in memory and can still be saved with **Save**.

### 6.5 Controls

The bottom control bar adapts to the current state:

| State | Available Controls |
|:------|:-------------------|
| **Configuring** | **Start** — Begins recording with the current configuration |
| **Running** | **Stop** — Stops recording immediately and finalizes data |
| **Stopped** | **New** — Returns to the configuration dialog (clears data). &#10;**Restart** — Starts a new recording with the same configuration (clears previous data, keeps settings). |

A recording that reaches its configured duration is labeled **Recording Complete**; stopping early is labeled **Recording Stopped**  
and the saved CSV and report are marked as incomplete.

Clicking **Close** (X) in the header returns to the main view. The Data Logger state (plot data, configuration, hidden lines) is preserved so you can close and reopen the panel without losing results.

### 6.6 PDF Report

After recording is stopped (and at least 2 data points exist), save a PDF report by clicking the **Save** button in the top toolbar.  
The report includes:

* **Headline** — "Data Logger Report" title.
* **Report Name** — The description entered during configuration.
* **Chart Image** — A PNG capture of the real-time plot.
* **Recording Status** — A warning banner when the recording was stopped early, aborted or interrupted before it could finish.
* **Measurement Values Table** — For each enabled parameter, including Gain (dB):
  * Start value (first data point)
  * End value (last data point)
  * Minimum value
  * Maximum value
* **Statistics Table** — For each enabled parameter: mean, median, sample standard deviation, linear trend per minute and percentage drift.
* **Timing Integrity Table** — When actual sample times are available: planned interval, samples with actual time, mean and maximum timing deviation,  
  warning limit, samples above the limit, actual recording time and initial setup duration.  
  A red note below the table names the timing-jitter warning when samples exceeded the limit.
* **Alarm Events Table** — When a rule fired: recording time, parameter, measured value and the violated bound.
* **Total Recording Time** — The time actually covered by the recording. For an incomplete recording the planned duration is shown as well.

Reports are saved to the `logger/reports/` subdirectory of the application working directory.

The **View Reports** icon button in the Data Logger panel header opens the saved reports of this panel, newest first.  
Click a report to open it in your PDF viewer. Click the trash icon next to a report and confirm with **Delete** to remove it.  
The button is disabled while no Data Logger report exists.

### 6.7 CSV Export

The Data Logger writes a live CSV file to the `logger/csv/` subdirectory while it records,  
so an interrupted recording keeps every sample taken up to that point.  
The file name starts with `data_logger_` followed by the recording date and time.  
These are the samples taken at the configured measurement interval, not oscilloscope waveform samples.

The CSV is written in format version 2 and contains:

* `Time (s)` — the planned sample time.
* `Actual Time (s)` — the actual time at which the sample was taken, measured with a clock that cannot jump backwards.  
  The timing starts after the initial setup.
* One column per measured parameter — `Gain (dB)` among them when gain logging is enabled.

Metadata comments at the top record the format version, start time, device, duration, interval and report name.  
The file ends with a completion marker: `# Recording End: complete` for a full recording, `stopped` for an early stop and `aborted` for an abandoned session.  
A file without this marker means the recording was interrupted and is treated as incomplete whenever it is read.  
Older CSV files without a format version (format version 1) remain readable and count as complete,  
because they were only written on explicit save.  
Alarm events are appended as comment lines (`# Alarm Events: …`), so tools that parse the data table are unaffected.

If the **Save CSV data** option is enabled in Settings, an additional CSV export with the chosen file name is written alongside the PDF report.

### 6.8 Probe Attenuation

The Data Logger automatically queries the oscilloscope's probe attenuation settings before recording begins.

Voltage measurements (Vpp, Mean, Rms), as well as the RMS voltages that Gain (dB) is derived from, are scaled by the probe divider factor.
Reported values therefore match the actual signal levels at the probe tip.

Probe dividers are displayed in the configuration dialog after the initial query completes.
The dividers of all channels with selected measurements are queried and shown.

Gain (dB) always uses the CH1 and CH2 probe dividers, regardless of how many channels the instrument has.

---

## 7. Macro Recorder

The **Macro Recorder** automates repetitive measurement and configuration tasks by recording,  
editing and playing back sequences of SCPI commands.  
Macros support variables, conditionals (`if`/`else`), loops (`while`) and assertions, making them suitable for automated test procedures and batch instrument configuration.

Macro files are stored with the `.m` extension in the `automation/macros/` subdirectory of the application working directory.

Loading, editing, saving and deleting macro files are local operations and work without a connected oscilloscope or signal generator. Only recording capture, playback and debug stepping require a device connection.

### 7.1 Macro Recorder Panel

The Macro Recorder panel is opened by clicking the **Macro** button in the top toolbar.  
The panel is divided into three areas:

**Header**

* Displays the panel title "Macro Recorder" with a movie-clapper icon.
* Shows the currently loaded file name (with a `*` suffix if unsaved changes exist).
* After playback, a status icon appears:
  * Green checkmark — Macro completed successfully.
  * Red error icon — Macro failed with an error.
  * Orange cancel icon — Macro playback was stopped by the user.
* **Close** button (X) closes the panel and returns to the main view.

**Action Buttons**

* **New Record** — Starts recording a new macro. If the editor already contains a macro, a confirmation dialog (Cancel/OK) asks whether to overwrite it.  
  During recording, the button shows a blinking red dot and the label changes to "Recording...".  
  Disabled during playback.
* **Stop** — Stops the current recording or playback. During playback, the label changes to "Stop Playback". Only enabled when recording or playback is active.
* **Play** — Executes the current macro content against the connected oscilloscope.  
  Disabled during recording, playback, or when no macro content has been loaded or recorded.
* **Edit** — Opens the **Macro Editor** (see [7.2 Macro Editor](#72-macro-editor)) with the current macro content for manual editing.  
  Disabled during recording, playback, or when no macro content is available.
* **Save** — Saves the macro to a `.m` file. If a file was previously loaded, it is overwritten silently. Otherwise, a dialog prompts for a file name (up to 30 characters, alphanumeric plus `_` and `-`).  
  Enabled whenever macro content is available, regardless of the device connection.

**File List**

* Lists all saved `.m` macro files in the `automation/macros/` directory.
* Each entry shows the file name (without `.m` extension) and last modified date.
* **Sorting**: Use the controls above the list to order the entries by **Name** or **Date**, ascending or descending.  
  The list starts sorted by date with the newest file first.
* Per-file actions:
  * **Load** (upload icon) — Loads the macro content into the recorder. Always enabled; loading and saving are local file operations  
    and do not require a device connection.
  * **Delete** (trash icon) — Permanently removes the macro file.

**Print Output**

As soon as a `print()` statement produces output during playback, a **Print Output** panel appears on the left of the panel, next to the macro file list.  
It lists the messages of the current playback, scrolls to the newest line, and can be cleared with the icon in its header.  
The panel is hidden while it contains no messages. Starting a new playback, recording a new macro, or loading another macro clears the output.  
While the [Macro Editor](#72-macro-editor) is open, the same messages also appear in the lower half of its left output sidebar.

Printed values are formatted for readability: frequencies use Hz, kHz or MHz, voltages use mV or V, and scientific notation (for example `8.000000E+3`) is never shown.  
The unit is taken from the SCPI query that produced the value when it is known; otherwise the label before the value (such as `Frequency:` or `Vpp:`) selects it.

### 7.2 Macro Editor

Clicking the **Edit** button opens the Macro Editor with the current macro content.  
This is a full text editor with line numbers, designed for writing and modifying macro scripts.

**Features**

* Full keyboard editing support.
* Unsaved changes are indicated by a `*` after the file name in the header.
* When the app closes with unsaved macro or lab-note changes, a single dialog lists every unsaved item and offers
  **Save**, **Exit without saving** and **Cancel**.

#### Keyboard Shortcuts

| Shortcut | Action |
|:---------|:-------|
| `Ctrl` + `S` | Save macro file |
| `Ctrl` + `Z` | Undo last edit |
| `Ctrl` + `D` or `Ctrl` + `X` | Delete current line |
| `Ctrl` + `/` | Toggle line comment (`#`) |
| `Ctrl` + `Backspace` | Delete word left of cursor |
| `Ctrl` + `Delete` | Delete word right of cursor |
| `Tab` | Indent (insert 2 spaces) |
| `Shift` + `Tab` | Outdent (remove up to 2 leading spaces) |
| `Home` | Smart home — first non-whitespace, then column 0 |
| `Shift` + `Home` | Extend selection to start of line |
| `End` | Jump to end of line |
| `Shift` + `End` | Extend selection to end of line |
| `Ctrl` + `Home` | Jump to document start |
| `Ctrl` + `End` | Jump to document end |

#### Debugging

The debug bar below the editor header controls execution:

* **Play** — starts a fresh debug run from the beginning and runs until the first breakpoint (or the end).  
  Without breakpoints it behaves like the Play button in the Macro Recorder panel.
* **Step** — starts a debug session on the first click and executes one statement; each further click executes the next statement.  
  Stepping enters `if`/`while` bodies; comments are skipped.
* **Continue** — enabled only while the macro is paused; runs until the next breakpoint (or to the end).
* **Stop** — cancels a running playback or debug session.

**Breakpoints** — click a line number in the gutter to toggle a breakpoint (red dot).  
Breakpoints bind to executable statement lines; blank lines and comment-only lines are ignored.  
Right-click an existing breakpoint for a context menu: delete it, enable or disable it, enable or disable all breakpoints, or delete all breakpoints.  
Disabled breakpoints are drawn hollow and do not pause execution.

**Current line** — the statement being executed is highlighted in the gutter and in the editor,  
and the editor scrolls it into view.  
The status line names the statement.

**Variables** — after each step a watch panel to the left of the editor lists the current macro variables (`name = value`).  
The values are selectable and can be copied. The sidebar is split into two equal halves: variables in the upper half and the print output below.  
It remains visible until the next session starts or the macro is edited.

A debug session keeps the instrument connection and all macro variables alive between clicks.  
Starting a full playback, editing the macro, closing the editor, or leaving the Macro Recorder panel ends it.  
Stepping works on statements, not physical source lines: a compound statement is followed by the statements in its body.

### 7.3 Recording a Macro

1. Ensure the oscilloscope is connected and online.
2. Open the **Macro Recorder** panel and click **New Record**.
3. A `connect("IP")` line is automatically inserted at the start of the macro (or `connect(usb)` if USB connection mode is active).
4. Perform actions through the AI Chat, Control Panel, or load a device profile — each SCPI command is automatically appended to the macro.
5. Click **Stop** when finished.
6. Review the recorded commands in the editor (click **Edit**).
7. Click **Save** to store the macro as a `.m` file.

> **Note:** Only SCPI commands sent during recording are captured. Manual waveform acquisitions, Data Logger operations, and UI interactions are not recorded.

### 7.4 Playing a Macro

1. Load a macro from the file list, or record/edit one.
2. Ensure the oscilloscope is connected and online.
3. Click **Play** to execute the macro.
4. The top toolbar button changes to **Playback**.
5. Click **Stop** to cancel playback at any time.
6. After completion, a status icon appears in the panel header and a snackbar message confirms the result.

### 7.5 Macro Syntax Reference

Macro files (`.m`) contain one command per line. Blank lines and lines starting with `#` (comments) are ignored.

All brace pairs `{` `}` must be balanced before playback begins; the parser validates this and reports errors with line numbers.

#### 7.5.1 Connection

```
connect("192.168.1.100")
```

Establishes a VXI-11 connection to the oscilloscope at the given IP address. This is always the first command in a recorded macro. A macro can contain one default oscilloscope connection and one `connect(SIG, usb)` connection; every additional device is opened as a named device handle with `name = connect("IP")` (see below).

```
connect(usb)
```
Connects to the oscilloscope via USBTMC (USB) instead of network. The device is auto-detected — no IP address is needed. When recording a macro while the application is in USB connection mode, `connect(usb)` is automatically inserted instead of `connect("IP")`.

```
connect(SIG, usb)
```

Connects to the signal generator selected in **Settings → Signal Generator** (JDS6600 or FY6900).  
Playback stops with an error when no type is configured or no matching generator is reachable.  
A macro may contain one default oscilloscope `connect` and one `connect(SIG, usb)`; both connections are independent.

##### Device Handles

Device handles allow control of multiple SCPI devices.

```
myscope = connect("192.168.1.100")
```

Assigning `connect("IP")` to a variable opens an additional VXI-11 connection and returns a **device handle**.  
The handle addresses that device in `cmd()` and `query()` calls, so one macro can control several SCPI devices:

```
scopeA = connect("192.168.1.100")
scopeB = connect("192.168.1.101")
connect("192.168.1.102")
model = query(scopeA, "*IDN?")
cmd(scopeB, "ASET")
cmd("C1:TRA ON")
```

* `cmd(handle, "CMD")` and `query(handle, "CMD")` work in every position where `query()` is allowed: as a statement,  
  in assignments, in `print()`, in conditions, and in `assert(..., cmd(handle, ...))`.
* Each handle owns an independent connection. Commands without a selector keep addressing the default oscilloscope connection opened by the first `connect(...)` line.
* Handles are network (VXI-11) connections. `connect(usb)` and `connect(SIG, usb)` do not return a handle, and a macro that uses handles should connect the oscilloscope with `connect("IP")` rather than `connect(usb)`.
* Assigning the same address to the same variable again reuses the open connection.  
  Assigning a different address, or any normal value, closes the old connection first.  
  All handles are closed when playback ends.
* A handle stores its device address as the variable value, so `print(myscope)` shows `192.168.1.100`.  
  Use `cmd(myscope, "...")` rather than `cmd(myscope)` — the one-argument form expects command text and rejects handles.
* A variable that merely contains an IP address string is not a handle: `cmd(addr, "...")` fails with "does not hold a device handle".

#### 7.5.2 SCPI Commands

```
cmd("C1:TRA ON")
```

Sends a raw SCPI write command to the device. The command is not queried — no response is read. Use this for configuration commands that do not return a value.

```
query("C1:VDIV?")
```

Sends a SCPI query and reads the response. The response is logged but not stored. Use this for commands that return a value when you do not need to save it.

```
myVar=query("C1:VDIV?")
```

Sends a SCPI query and stores the cleaned response in a variable named `myVar`. Variable names may contain alphanumeric characters and underscores (`[a-zA-Z0-9_]+`).  
Variables persist for the duration of the playback session and can be used in conditions and `print` statements.

```
cmd(SIG, "SOUR1:FREQ 1KHZ")
query(SIG, "SOUR1:FREQ?")
```

The `SIG` selector sends the command to the signal generator connected with `connect(SIG, usb)` instead of the oscilloscope.

These commands use the same SCPI driver as the [Signal Generator Window](#13-signal-generator-window) and the Bode Plot.
Only headers defined by that driver are accepted; an undefined header stops playback with a SCPI error (for example `-113`).
The complete command reference is in [17. SCPI Commands Signal Generator](#17-scpi-commands-signal-generator).

`query(SIG, …)` returns the driver's response and can be used everywhere `query(…)` is allowed: as a statement, in assignments, in `print()`, and in conditions.
Use `cmd(SIG, …)` for set commands and `query(SIG, …)` for queries.

A device handle opened with `myscope = connect("192.168.1.100")` can be used instead of `SIG` as the selector,  
for example `cmd(myscope, "ASET")` or `query(myscope, "*IDN?")`.  
See [7.5.1 Connection](#751-connection).

#### 7.5.3 Timing

```
wait(2.5)
```

Pauses macro execution for the specified number of seconds. Fractional values (e.g. `0.5`) are supported. Use this to allow the oscilloscope time to settle after configuration changes or between measurements.

#### 7.5.4 Device Profiles

```
loadProfile("/home/user/.local/share/sdsremote/profiles/my_setup.lss")
```

Loads a previously saved device profile (`.lss` file) and sends its configuration to the oscilloscope.  
The path must be an absolute file path. This command is automatically recorded when you load a profile during macro recording.

#### 7.5.5 Variables and Output

```
print(myVar)
```

Logs the current value of the variable `myVar` to the application log. If the variable is undefined, playback stops with an error.  
Use this for debugging macro execution or recording measurement values.

Number variables keep their full value internally. Command text built with `+` uses this value, so a frequency of `1000` is sent as `1000`, not `1000.0000`.  
The Variables panel still shows the four-decimal display form.

##### String Concatenation

String arguments in `cmd()`, `connect()`, `query()`, `loadProfile()`, and `print()` can be built from multiple pieces joined by `+`.  
Each piece can be a quoted string literal, a variable reference, or an array element:

```
val = 1
cmd("C1:VDIV " + val + "V")
```

This sends `C1:VDIV 1V` to the oscilloscope after resolving the variable `val`.

```
freqs = [1000, 2000]
cmd("C1:VDIV " + freqs[0] + "V")
```

This sends `C1:VDIV 1000V`. An array as a whole cannot be concatenated; always name an element.

```
ch = "1"
query("C" + ch + ":VDIV?")
```

Sends the query `C1:VDIV?` and reads the response.

```
subnet = "1.100"
connect("192.168." + subnet)
```

Concatenation works with all string-accepting commands, including in `if`/`while` conditions and `assert` expressions:

```
expected = "1.0"
if(query("C" + ch + ":VDIV?") == expected) {
    cmd("C" + ch + ":TRMD SINGLE")
}
```

#### 7.5.6 Conditionals: if / else

```
if(myVar == 1.0) {
    cmd("C1:TRA ON")
}
```

An `else` block can be appended:

```
if(myVar >= 2.5) {
    cmd("C1:VDIV 5V")
} else {
    cmd("C1:VDIV 1V")
}
```

**Supported comparison operators:**

| Operator | Description | Operand Type |
|:---------|:------------|:-------------|
| `==` | Equal to | String or numeric |
| `!=` | Not equal to | String or numeric |
| `<` | Less than | Numeric only |
| `<=` | Less than or equal | Numeric only |
| `>` | Greater than | Numeric only |
| `>=` | Greater than or equal | Numeric only |

**Boolean operators:**

| Operator | Description | Example |
|:---------|:------------|:--------|
| `!` | Logical NOT — negates a condition | `!(v > 5)` |
| `&&` | Logical AND — true if both sides are true | `v > 3 && v < 5` |
| `\|\|` | Logical OR — true if either side is true | `v < 3 \|\| v > 5` |

> **Operator Precedence:** `!` binds first, then comparisons (`>` `>=` `<` `<=`), then `==` / `!=`, then `&&`, then `||`.  
> Use parentheses `()` to override the default order.

**NOT operator examples:**

```
# Negate a comparison
if(!(v > 5)) {
    cmd("C1:TRA OFF")
}

# Negate a compound expression
if(!(freq >= 990 && freq <= 1010)) {
    fail("Frequency out of range")
}

# Negate a variable's truthiness ("ON"→false, "OFF"→true, "0"→true)
if(!flag) {
    cmd("C1:TRA OFF")
}
```

> **Note:** Comparison operators `<`, `<=`, `>`, `>=` require both operands to be valid numbers.  
> An error is reported if either operand cannot be parsed as a number. Boolean operators `&&` and `||` use short-circuit evaluation — the right side is not evaluated if the left side already determines the result.

#### 7.5.7 Loops: while

```
while(query("SAST?")!="Trig'd"){
  wait(4)
}
```

The `while` statement repeats its block as long as the condition is true. In this example the condition compares the acquisition status returned by `SAST?` with the string `Trig'd`; while the status is different, the macro waits and then checks again. The condition is re-evaluated before each iteration. A maximum of **100 iterations** is enforced to prevent infinite loops. If the limit is exceeded, playback stops with an error.

**Loop control:**

* `break` — Immediately exits the innermost `while` or `for` loop. Using `break` outside a loop is an error.
* `continue` — Skips the remaining commands in the current iteration and continues with the next one. In a `for` loop the step still runs.  
  Using `continue` outside a loop is an error.

#### 7.5.8 Arrays and for loops

```
freqs = [100, 200, 500, 1000]
results = []
for (i = 0; i < len(freqs); i = i + 1) {
    append(results, freqs[i] * 2)
}
```

An array collects several values. A literal is written with square brackets; elements may be numbers, text or truth values.  
Read an element with `array[index]` and replace it with `array[index] = value`. Indices start at 0; an index outside the array stops playback with an error.

`len(array)` returns the number of elements. `append(array, value)` adds a value at the end and grows the array. Nested arrays are not supported.

The `for` statement repeats its block with an initializer, a condition and a step. In the example, `i` starts at 0, the loop runs while `i` is smaller than the array length, and `i` increases by one after each iteration.  
The initializer and the step use `name = expression`; the condition may be any expression. A maximum of **10000 iterations** is enforced to prevent endless sweeps.

`break` and `continue` work as in a `while` loop. After `continue`, the step still runs, so the loop counter keeps advancing. `break` skips the rest of the body and the step.

#### 7.5.9 Exit with Error: fail

```
fail("Channel 1 voltage out of range")
```

Immediately stops macro playback with the specified error message. The message is displayed in the status area and logged. Use this to abort execution when an unrecoverable condition is detected.

```
fail("Vpp:" + vpp + " exceeds limit of " + maxVpp)
```

The message can be built from multiple pieces using string concatenation (`"text" + var + "text"`),  
just like `print()` and `cmd()`.

**Example:**

```
vpp=query("C1:PAVA? PKPK")
maxVpp = 3.5
if(vpp > maxVpp) {
    fail("C1 Vpp " + vpp + " exceeds maximum " + maxVpp)
}
```

The `fail` statement is useful inside `if` blocks and `else` branches for early termination when validation fails.

#### 7.5.10 Assertions

```
ch1State = query("C1:TRA?")
assert("Channel 1 should be on", ch1State == "ON")
```

Evaluates a condition and stops playback with an error message if the condition is false.  
The first argument is a descriptive text shown in the error message. The remaining arguments form a condition using the same operators as `if`/`while`.

Assertions are useful for validating oscilloscope state during automated test sequences:

```
ch1State=query("C1:TRA?")
assert("Channel 1 must be enabled", ch1State == "ON")
```

> **Note:** SCPI responses are strings. Quote text values in comparisons: `ch1State == "ON"`, not `ch1State == ON`. An unquoted `ON` is parsed as a variable name and stops playback with `Variable "ON" is undefined`.

#### 7.5.11 Macro Example
```
# connect via network or usb
connect(usb)
# set trigger mode to normal
cmd("TRMD NORM")
# wait for trigger
while(query("SAST?")!="Trig'd"){
  wait(0.5) 
}
# Minimum Peak to Peak voltage
minVpp = 3.0
if (query("C1:PAVA? PKPK") < minVpp){
  fail("actual vpp is < minVpp(" + minVpp + "V)")
}
assert("C1 Vpp must be >= " + minVpp, query("C1:PAVA? PKPK") >= minVpp)
# Get the frequency for channel 1
freq = query("C1:PAVA? FREQ")
# Check that Channel 1 frequency is between 990-1010Hz
assert("C1 frequency must be > 990 Hz and < 1010 but was " + freq, !(freq <= 990) && !(freq >= 1010))
```

Detailed macro playback messages are available in your log file.

#### 7.5.12 Signal measurements

```
thd = measure("C1", "THD", 1000)
sinad = measure("C1", "SINAD", 1000)
print("THD=" + thd + " %, SINAD=" + sinad + " dB")
```

`measure(channel, metric, frequency[, reference])` acquires the channel waveform once and calculates waveform metrics in the application.  
The oscilloscope itself has no native THD or SINAD measurement; both are computed from the same acquired record with an FFT.

Available metrics:

* `THD` — total harmonic distortion in percent.
* `THD+N` — total harmonic distortion plus noise in percent.
* `SINAD` — signal-to-noise and distortion ratio in dB.
* `SNR` — signal-to-noise ratio in dB.
* `VPP` — peak-to-peak voltage in volts.
* `VRMS` — AC RMS voltage in volts, with the DC component removed.
* `CREST` or `CREST_FACTOR` — crest factor, the AC peak divided by the AC RMS value.
* `FUNDAMENTAL` — measured fundamental frequency in Hz near the expected frequency.
* `DC` or `DC_OFFSET` — mean (DC) voltage in volts.
* `GAIN` — gain from the reference channel to the measured channel in dB.
* `PHASE` — phase of the measured channel relative to the reference channel in degrees; positive means it leads the reference.
* `DELAY` — signal delay in seconds, calculated from the phase as `-phase / (360 · frequency)`.

The channel is `"C1"` to `"C4"` (or `"CH1"` to `"CH4"`). The third argument is the expected fundamental frequency in Hz,  
normally the generator frequency for this sweep point. It improves the harmonic analysis and must be positive.

`GAIN`, `PHASE` and `DELAY` need a fourth argument, the input/reference channel. For example,
`gain = measure("C2", "GAIN", 1000, "C1")` measures the output on C2 against the input on C1.
The reference channel is required, must differ from the measured channel and should carry at least 1 mV RMS.
Gain is calculated as `20 · log10(Vout RMS / Vin RMS)`; phase uses the same sign convention as the Bode plot.
All other metrics reject a fourth argument.

```
phase = measure("C2", "PHASE", 1000, "C1")
delay = measure("C2", "DELAY", 1000, "C1")
crest = measure("C2", "CREST", 1000)
dc = measure("C1", "DC", 1000)
```

THD, THD+N, SINAD, SNR, VPP, VRMS, CREST, FUNDAMENTAL and DC for the same channel and frequency share one acquisition.
A `GAIN`, `PHASE` or `DELAY` measurement acquires the output and reference channel together and caches both channels.
Any `cmd()`, `query()`, scope setting or generator change discards the cached values,
so call `GAIN`, `PHASE` or `DELAY` first and then the other output-channel measurements without a command in between.
A measurement stops playback when the waveform cannot be analysed, for example because the signal is too small or the timebase shows too few periods.

#### 7.5.13 Read-only audio analysis

```
analyze("measure_thd", "channel", "C1", "harmonicCount", 10)
analyze("analyze_distortion", "channel", "C1")
```

`analyze("tool", "key", value, ...)` runs one read-only audio analysis of the application on a fresh acquisition and records its structured result.
The first argument is the analysis tool name. The remaining arguments are `"key", value` pairs with the arguments of that tool;
each key may appear only once, and the values must be text, numbers, booleans or variables containing those values.
Channel arguments accept `"C1"` to `"C4"`, `"CH1"` to `"CH4"`, `"ch1"` to `"ch4"` or the number 1 to 4.

The first `analyze` call captures all channels once; further `analyze` calls in the same macro reuse that snapshot,
so all results describe the same signal. A `cmd()` or `query()` discards the snapshot for the next `analyze` call.
The needed channels must already be switched on with a suitable timebase and vertical scale, because the analysis does not configure the oscilloscope.
The call is a statement and does not return a value to a variable; an unknown tool name or a malformed argument list stops playback with an error.

Available tools:

* Level and amplitude — `measure_audio_level`, `detect_clipping`, `measure_dc_offset`, `measure_frequency`, `measure_noise_floor`, `measure_snr`,
  `measure_crest_factor`, `measure_channel_balance`.
* Distortion — `measure_thd`, `measure_thdn`, `measure_sinad`, `analyze_harmonics`, `detect_intermodulation`, `analyze_distortion`.
* Frequency — `detect_hum`, `detect_interference`, `analyze_spectral_peaks`, `measure_bandwidth`.
* Time domain — `measure_rise_fall_time`, `measure_phase_difference`, `measure_delay`, `detect_transients`, `detect_dropout`,
  `measure_signal_stability`.
* Advanced — `measure_crosstalk`, `measure_dynamic_range`, `measure_gain`, `measure_coherence`.

The Audio Signal Agent uses this read-only path when one or more single-acquisition analyses are requested together; all results then refer to the
same capture and no oscilloscope or generator setting is changed. A read-only analysis run rejects `cmd()`, `query()`, `connect()`, `fitVerticalScale()`
and `setTimebaseFor()`, and the host only connects the oscilloscope. See [Audio Measurements](#audio-measurements) for the assistant behaviour.

#### 7.5.14 Vertical scale and timebase helpers

```
setTimebaseFor(1000)
fitVerticalScale("C1")
```

`setTimebaseFor(frequency)` selects a timebase that shows enough periods for a reliable frequency analysis and sends it to the oscilloscope.  
The optional second argument sets how many periods should be visible: `setTimebaseFor(frequency, periods)`.  
`periods` must be a positive integer. Without it, 80 periods are targeted, which is the right value for THD, THD+N, SINAD and SNR.  
Use a smaller value for time-domain measurements; `setTimebaseFor(frequency, 5)` shows at least five periods.  
The timebase uses the next larger 1-2-5 step when necessary, so the visible period count can be higher than requested.  
The frequency is given in Hz and is not rounded to the four-decimal display format.  
Consecutive calls with the same timebase skip the redundant write.

`fitVerticalScale(channel)` reads the current vertical scale, offset and several peak values,  
then adjusts V/div and offset until the signal fills 50–90 % of the screen height.  
A coarse step first moves to a safe scale; a fine step then tries the exact value for the wanted height.  
If the scale grid cannot reach 50 %, the lower height is reported as a warning instead of overdriving the input.  
It replaces the manual "too big / too small" adjustment loop and never changes the timebase.  
Warnings such as a very small signal are written to the log. Use `"C1"` to `"C4"` or `"CH1"` to `"CH4"`.

#### 7.5.15 Frequency sweep example

```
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
```

The generator is switched on and configured once before the loop. `ASET` also runs once: repeating it inside the loop would undo the per-point vertical fit.  
A short wait after `setTimebaseFor` gives the oscilloscope time to produce a frame before the fit reads its values.

### 7.6 Macro Templates

The Macro Recorder panel offers ready-made templates through the **Templates** button in the file-list header. Choosing one loads its commands into the editor as an unsaved macro, which can be reviewed, adjusted and saved like any other macro:

* **5 V power supply check** — measures Vpp, mean and RMS on CH1.
* **UART baud rate** — measures the frequency and duty cycle of a UART line.
* **PWM duty cycle** — measures frequency, duty cycle and pulse width.
* **Clock signal present** — checks for a periodic clock with a 50 % duty cycle.
* **THD/SINAD frequency sweep** — sweeps a generator through a frequency list and logs THD and SINAD for every point.

Templates are a starting point, not a measurement guarantee: channel numbers, trigger settings and thresholds may need to be adapted to the actual setup.

### 7.7 AI Assistant

The **AI Agent** button in the Macro Editor header opens a chat panel to the right of the editor.

The assistant works directly on the macro that is open in the editor:

* It answers questions about the macro language and reads the current macro.
* It knows all [signal measurement](#7512-signal-measurements) metrics, including reference-channel gain, phase and delay, and the
  [read-only audio analysis](#7513-read-only-audio-analysis) statement.
* It creates or changes the complete macro content and validates the result against the macro syntax. Changes are applied immediately and marked as unsaved; `Ctrl` + `Z` in the editor restores the previous state.
* It can inspect the connected oscilloscope, the configured signal generator, the variables and `print()` output of the current run, and the application log to explain errors.
* It can list available profile files, add `loadProfile(...)` statements, and perform calculations and unit conversions for constant values.

The chat stays open, including its complete history, when the editor is closed and reopened later in the same session. An answer that is still streaming when the editor closes continues to update and is visible on reopen. Press the AI Chat button again to close the chat panel. The trash button in the chat header clears the transcript and the AI session, so the next question starts without the previous turns.

---

## 8. Waveform Analysis

The Waveform Acquisition feature captures waveform data from the connected oscilloscope and displays it as an interactive chart.  
The waveform display supports cursor measurements, zoom and pan controls, [reference waveform](#86-reference-waveforms) overlays, and export of a PDF measurement report together with CSV data.

---

### 8.1 Acquiring Waveforms

1. Ensure the oscilloscope is connected and online.
2. Enable the channels you want to capture using the channel toggles in the [Control Panel](#10-control-panel) or the [Wave Tools](#83-wave-tools-panel) sidebar (see [8.2 Channel Selection](#82-channel-selection)).
3. Click the **Waveform** button in the top toolbar. A progress indicator is shown during acquisition.
4. After acquisition completes, the waveform chart is displayed in the main area with the **Wave Tools** panel on the right side.

> **Note:** At least one channel must be enabled for acquisition to succeed. The oscilloscope must have a valid trigger; otherwise the acquisition may time out.

**Waveform transfer limit:** The application transfers a sparsely sampled record, not the full acquisition memory. The maximum number of transferred points per channel depends on the transport and operating system:

| Transport | Maximum transferred &#10;points per channel |
|:----------|--------------------------------------:|
| VXI-11 (network) | 250,000 |
| USB (USBTMC) on Linux | 100,000 |
| USB (USBTMC) on Windows | 250,000 |

The transfer cap does not depend on the oscilloscope model. The 100,000-point cap is applied to USB mode on Linux for every supported model; it exists because the SDS1x04X-E USBTMC firmware only tolerates short read requests, and a deep-memory transfer in small chunks would take minutes. On every transport the application asks the oscilloscope to send every n-th acquisition sample (`WFSU SP`), so the whole display span is covered with the allowed number of points. The transfer is therefore sparse, not truncated. See [8.7 Saving Waveform Data](#87-saving-waveform-data) for the relationship between transferred points, displayed points and CSV data.

**Full memory:** The point limits above keep the regular capture fast.  
Enable **Full memory** in the **Acquire Setup** popup of the [Wave Tools](#83-wave-tools-panel) panel to read the complete acquisition memory instead.  
The switch stays set until you turn it off and it only affects captures started with the **Waveform** button;  
automatic refreshes and the timebase step buttons keep the regular transfer.  
A deep record takes several seconds to arrive.  
The main area shows a progress bar with the transferred point count and the estimated remaining time;  
**Cancel** stops the transfer, discards the partial data and restores the trigger mode.  
After the transfer the chart is decimated to about 200,000 points per channel so it stays responsive,  
while the measurements, the spectrum and the CSV export use the complete record.  
Over USB a full-memory transfer is much slower and **Cancel** takes effect between channels, because a running USB data block cannot be stopped safely.  
A full record makes the CSV export very large; see [8.7 Saving Waveform Data](#87-saving-waveform-data).

**Queued acquisitions:** All captures (Control screenshot, Waveform and Digital) run through one background queue, so only one acquisition drives the oscilloscope at a time.
If you start a capture while another one runs, it waits and starts automatically when the instrument is free.
Repeated refresh requests from the AI assistant, auto capture and the live screen are merged and never stack up.
The queue also keeps captures away from other long-running instrument users: a capture waits until a macro playback or debug session ends, and it stops a running Data Logger recording or Bode sweep before it starts.
A timelapse capture rejects new captures until it ends.
The [status bar](#22-status-bar) shows the running capture with its progress and the queued jobs; **Cancel queued** discards the waiting work.

### 8.2 Channel Selection

Channel visibility can be toggled in two places:

* **Control Panel** — The CH1 and CH2 buttons in the virtual front panel toggle each channel on or off.  
  On four-channel instruments, CH3 and CH4 buttons appear below CH1 and CH2; the single scale (V <-> mV) and Position knobs then act on the selected channel.
* **Wave Tools Panel** — The channel status indicators in the sidebar (CH1, CH2 and, on four-channel instruments, CH3 and CH4) also select which channels are acquired.

Channel colors in the waveform display:

| Channel | Color |
|:--------|:------|
| CH1 | Yellow |
| CH2 | Magenta |
| CH3 | Light blue |
| CH4 | Green |
| Reference | White (dashed) |

Each active channel also shows a colored triangle in a vertical column directly to the left of the chart, outside the graticule. The triangle is aligned with the channel's vertical offset level; the channel number is inside the triangle, and the offset value with unit is shown beside it. For each active channel, the chart draws a white dashed horizontal line through that channel's 0 V level. A yellow dashed horizontal line marks the original 0 V point without channel offset, and a yellow triangle outside the right edge marks that point.

### 8.3 Wave Tools Panel

When a waveform is displayed, a sidebar panel appears on the right side with the waveform tools.

**Per-Channel Parameters**

The per-channel vertical settings (V/div and offset) are shown on each channel card in the [Measurements panel](#88-measurements-difference-and-mask) below the chart, together with the automatic measurements.

**Controls**

* **Time domain** and **Spectrum** — View buttons in a rounded box directly below the channel chips; they switch the chart between the time-domain and the spectrum view (see [8.9 Spectrum Analysis](#89-spectrum-analysis)).
* **Cursors X** — Toggle switch for the vertical cursors of the active view: time in the time-domain chart, frequency in the Spectrum chart.
* **Cursors Y** — Toggle switch for the horizontal cursors of the active view: voltage in the time-domain chart, level in the Spectrum chart.
* **Zoom** — Zoom out, Zoom in and Reset zoom controls for the active view (time domain or spectrum); see [8.5 Zoom and Pan](#85-zoom-and-pan).
* **Math** — **Math Setup** opens the Math popup, and the M1–M4 chips show or hide the computed traces; see [8.10 Math Traces](#810-math-traces).
* **Histogram** — **Show histogram** overlays the amplitude histogram on the right edge of the time-domain chart, with source, bins, window and Gaussian-fit controls; see [8.11 Histogram](#811-histogram).
* **Reference** — **Load Reference**, **Use Current as Reference**, **Reset Offset** and **Difference**; see [8.6 Reference Waveforms](#86-reference-waveforms) and [8.8 Measurements, Difference and Mask](#88-measurements-difference-and-mask).
* **Trigger** — **Trigger Setup** opens the same trigger popup as the Digital Panel; see [9.5 Trigger Setup Panel](#95-trigger-setup-panel).
* **Acquisition** — **Acquire Setup** opens the popup for mode, average count, memory depth, interpolation and the **Full memory** switch; the switch enables the complete-memory transfer (see [8.1 Acquiring Waveforms](#81-acquiring-waveforms)); see [Acquisition settings](#acquisition-settings) below.
* **Markers** — The **Markers** section places up to four named time markers in the time-domain chart; see [Named markers](#named-markers) below.
* **Channel Setup** — opens the native channel settings for coupling, probe, bandwidth limit, invert, unit, skew and fine V/div; see [Channel settings](#channel-settings) below.
* **View Reports** — PDF icon button in the Wave Tools header. It opens the saved waveform PDF reports, newest first;
  the button is disabled while no waveform report exists. Click a report to open it in your PDF viewer, or click the trash
  icon and confirm with **Delete** to remove it.

#### Acquisition settings

Open **Acquire Setup** in the Acquisition section of the Wave Tools panel. The dialog reads the current settings  
from the oscilloscope and shows the effective memory depth and record length of the last acquisition. The mode,  
average count, memory depth and interpolation belong to the oscilloscope; the app does not store a separate copy.  
The **Full memory** switch at the bottom is an app-side setting for explicit Waveform captures and is remembered  
across restarts.

**Mode**

| Mode | Use it for | Keep in mind |
| --- | --- | --- |
| **Normal** | General measurements, unknown signals | Short spikes can be missed |
| **Average** | Clean, repetitive, noisy signals | Stable trigger needed; single events vanish |
| **Peak Detect** | Narrow glitches at slow timebases | Wider, noisier trace; coarser shape |
| **High-Res (Eres)** | Noisy low-frequency signals, single shots | Low-pass effect; reduced bandwidth |

**Average count** is available in Average mode. Higher counts reduce random noise further: 16 averages reduce it  
to about one quarter, 256 averages to about one sixteenth. The trade-off is a slower response to signal changes.

**Memory depth** sets the maximum number of samples per acquisition. With one active channel per ADC pair the  
choices are 14K, 140K, 1.4M and 14M; with two active channels in a pair they are 7K, 70K, 700K and 7M.  
The effective memory depth below the fields follows the current timebase and can be lower than the selected  
maximum: memory depth = sample rate × time window. A long time window at a high sample rate needs a large depth;  
a short window uses only the required samples. More depth means longer transfers and more processing.

**Interpolation** changes only the display, not the acquired samples. **Linear** connects the samples with straight  
lines and is the honest choice for edges and measurements. **Sin(x)/x** draws smooth, band-limited curves and is  
useful when the sample rate is at least three to five times the system bandwidth; it can show ringing or overshoot  
on fast edges.

If the acquisition is stopped, applying the settings briefly starts it and then restores the stopped state.  
A mode that is not the mode selected on the oscilloscope's own front panel can return to that panel mode when the  
acquisition is stopped manually; open **Acquire Setup** again and apply the mode if needed.

#### Channel settings

Open **Channel Setup** below the channel chips in the Wave Tools panel. Select the channel and adjust its input  
settings; the dialog reads the current state from the oscilloscope and verifies every change.

* **Coupling** — DC passes all components, AC blocks the DC component and GND disconnects the input.
* **Probe attenuation** — match the probe (0.1X to 10000X). The setting scales the displayed V/div, the measurements  
  and the trigger level; it does not change the input sensitivity.
* **20 MHz bandwidth limit** — reduces high-frequency noise and shows a B in the scope's channel label.
* **Invert** — flips the displayed waveform and the values of measurements and math functions. The waveform data  
  transferred to the app is inverted as well.
* **Unit** — V or A. Current mode changes the scope's measurement and scale units; the app's analysis and report  
  labels still assume volts, so verify the unit on the oscilloscope display.
* **Skew** — shifts the channel by up to ±100 ns to compensate for different cable or probe delays.
* **V/div** — accepts fine values between 500 µV/div and 10 V/div, not only the 1-2-5 steps.

Apply writes the settings and reads them back. The fields then show the values stored in the oscilloscope, which can  
differ slightly from the requested values because the scope quantizes skew and V/div.

#### Named markers

The **Markers** section of the Wave Tools panel places up to four named time markers in the time-domain chart.
Each marker is an amber dashed vertical line with a small triangle and a label that shows its name and the time.

* **Add** — After a waveform is acquired, **Add Time Marker** places a new marker immediately, without a dialog. With X
  cursors enabled it starts at X cursor 1, otherwise at the centre of the visible time window; it is placed beside nearby
  markers so the lines do not overlap. A marker without a name is shown as `M1`, `M2` and so on.
* **Label** — Right-click a marker line or its triangle and choose **Add label…** or **Edit label…** to name it (up to
  24 characters). **Delete label** removes the name and the marker falls back to `M1`, `M2` and so on.
* **Move** — Grab the marker line anywhere on the chart, or its triangle, and drag it sideways; the marker follows the
  pointer and the `Δ` values update. The pointer shows a grab cursor over the whole line.
* **Delta** — The chart shows the time difference to the previous marker as `Δ`.
* **Delete** — Right-click a marker line or its triangle and choose **Delete marker** to remove it.

Markers keep their absolute time when a new waveform is acquired. A marker outside the visible time range is hidden  
until you pan or zoom to it. The [PDF report](#87-saving-waveform-data) lists all markers with their times and deltas.

#### Lab notes

The **Lab Notes** button in the top bar, directly left of **Help**, attaches a free-form Markdown note to the current
measurement. It shows a note icon and a microphone icon in one frame.

* **Note icon** — Opens the editor. The icon is blue while a note with content is loaded; otherwise it uses the same  
  grey as the other top-bar icons.
* **Microphone icon** — Starts the dictation into the active note. When you finish speaking, about one second of  
  silence ends the utterance: the microphone switches itself off, the crossed-out icon shows the inactive state, and  
  the text is inserted. You can also switch the microphone off manually.
* **Inserting dictated text** — When the microphone switches off, the date and time of the start of the dictation  
  are inserted on their own line, followed by the spoken text. Existing note content is kept and the dictated block is  
  appended as a new paragraph. If no note is active, the dictation creates a new one. Each dictation therefore adds  
  its own timestamped block.
* **Markdown** — Headings (`#`), lists (`-` or `1.`), bold, italic, inline code, code blocks and quotes are supported.  
  The **Preview** switch renders the note while you type.
* **Save and load** — Enter a file name and click **Save** to write the note to `waveform/notes/` as a `.md` file.  
  **Load...** lets you pick and edit a saved note. Saving under an existing name replaces that file. Each entry in the
  load dialog has a delete icon; confirm with **Delete** to remove the file, or **Cancel** to keep it.
* **Unsaved marker** — While the note content differs from the last saved or loaded file, the editor header shows **Unsaved changes** and
  the top-bar note icon carries an orange dot. Saving or loading a note removes the marker.
* **Clear and close** — **Clear** empties the editor; **Close** applies the current text to the measurement.
* **Unsaved note on exit** — If the app is closed while the note contains text that was not saved to a file, the  
  unsaved-changes dialog lists it together with an unsaved macro. **Save** writes the note before closing,  
  **Exit without saving** closes the app and discards it, **Cancel** keeps the app open.
* **AI assistant** — Once a note is loaded or created, ask any AI assistant to read it, summarize it or add a passage.
  Additions are appended to the note text; save the note afterwards to write them to the file.

The note belongs to the current measurement and is written into the [PDF report](#87-saving-waveform-data) when the report
is saved, even if the note was not saved as a file. A new acquisition does not delete the note; clear it or load another one
when you start a new measurement.

#### History

The **History** section in the Wave Tools panel keeps the most recent waveform captures, so you can return to an earlier signal without capturing it again.

* **Open History** — Opens the history browser. It lists the stored captures with their time, source (**Waveform** or **Full memory**), channels,
  transferred points, timebase, a measurement summary, a small waveform preview and the approximate memory use.
* **Show** — The play button displays that capture in the chart and the measurement panel. A playback bar appears above the chart; use it to step to
  older or newer captures, play the history automatically (one capture per second), pause, or return to live with **Back to live**. The **Waveform**
  button also returns to live data.
* **CSV** — The download button writes the complete transferred record of that capture to `waveform/csv/` as a `waveform_history_<timestamp>.csv`
  file. Full-memory captures ask for confirmation first because the file can be several hundred megabytes.
* **Delete and Clear all** — Remove one capture or every capture from the list. Saved CSV files are not deleted. Deleting the capture that is
  currently playing returns to the live waveform.
* **Memory limit** — The history is kept in memory; it starts empty after the app starts. It keeps the newest 20 captures up to about 96 MB;
  when either limit is reached, the oldest captures are dropped first. A single full-memory capture is always kept, even when it exceeds the
  memory limit.

A new live waveform acquisition is also stored in the history. The measurement cards use the same captures for their mean, min and max values and show
the history index while a stored capture is displayed; a separate per-channel measurement history is no longer kept.

### 8.4 Cursor Measurements

The cursor system provides precise time and voltage measurements directly on the waveform display.

#### X Cursors (Time)

* Displayed as two vertical dashed **cyan** lines.
* Toggled via the **Cursors X** switch in the Wave Tools panel.
* Measurements shown in the draggable info panel:
  * Cursor 1 time
  * Cursor 2 time
  * Delta time (Δt)
  * Frequency (1/Δt)

#### Y Cursors (Voltage)

* Displayed as two horizontal dashed **orange** lines.
* Toggled via the **Cursors Y** switch in the Wave Tools panel.
* Measurements shown in the draggable info panel:
  * Cursor 1 voltage
  * Cursor 2 voltage
  * Delta voltage (ΔV)

#### Interaction

* **Drag a cursor line** — Click and drag any cursor line to reposition it. The cursor changes to a resize handle (`↔` for X cursors, `↕` for Y cursors) when hovering over a cursor.
* **Move the info panel** — Click and drag the cursor measurement panel to reposition it anywhere on the waveform display.
* Cursor positions are clamped to the visible waveform area.

### 8.5 Zoom and Pan

The zoom and pan controls allow detailed inspection of specific waveform regions.

#### Zoom

The **Zoom** section of the Wave Tools panel always shows the controls of the active view: in the time-domain view **−** (Zoom out) halves the factor, **+** (Zoom in) doubles it, the middle label shows the current factor, and **Reset zoom** returns to 1.0×; the range is 1.0× to 4.0×. With the Spectrum view active, the same buttons zoom the frequency axis instead. You can also turn the mouse wheel over the time-domain chart to zoom in (scroll up) and out (scroll down); the time under the pointer stays fixed.
While zoomed, the chart uses the full width of the waveform area; at 1.0× it returns to its centered frame.

#### Pan

* **Grab and drag** — While zoomed, grab the chart with the mouse and drag it; the view follows the pointer in both directions. Grabbing a cursor line moves that cursor instead, and with Move Reference armed the drag aligns the reference.

When zoom is returned to 1.0×, the pan position resets to center.

### 8.6 Reference Waveforms

Previously saved waveform data can be loaded as a reference overlay for comparison with live waveforms.

#### Loading a Reference

1. Click the **Load Reference** button in the Wave Tools panel.
2. Select a CSV file from the `waveform/csv/` directory.
3. If the CSV contains more than one channel (CH1–CH4), choose which channel to load.
4. The reference waveform is displayed as a white dashed line over the live waveform.

#### Managing References

* The reference waveform toggle (**REF**) appears in the channel status area of the Wave Tools panel.
* Click the **REF** indicator to show or hide the reference waveform.
* The reference time axis is automatically aligned to the live waveform for accurate comparison.
* **Use Current as Reference** copies the displayed waveform of an enabled channel into the reference without saving a CSV first. If more than one channel has data, a dialog asks which one to use.
* **Difference** overlays `live − reference` as an orange trace. The comparison follows the manual reference offset (see [8.8 Measurements, Difference and Mask](#88-measurements-difference-and-mask)).

### 8.7 Saving Waveform Data

Click the **Save** button in the top toolbar while a waveform is displayed to export the measurement data. **Save** writes a PDF measurement report and a CSV file; no separate image file is created. Unlike the Data Logger and Bode Plot, the waveform CSV is written regardless of the **Save CSV data** setting.

#### PDF Report

The PDF is saved to the `waveform/reports/` subdirectory and contains:

* Title, optional report name (from the filename prefix dialog), date/time and device name.
* An image of the waveform chart as it is currently displayed.
* The automatic measurements described in [8.8 Measurements, Difference and Mask](#88-measurements-difference-and-mask) and the device parameters (timebase, trigger delay, sample rate) included in the report.
* The reference comparison and mask-test result when available.
* The named markers with their times and deltas when any are set.
* The Markdown lab note when one is set; see [Lab notes](#lab-notes).
* Spectrum analysis for each acquired channel; see [8.9 Spectrum Analysis](#89-spectrum-analysis).

Use the **View Reports** icon button in the Wave Tools header to list, open and delete saved waveform reports;  
see [Wave Tools Panel](#83-wave-tools-panel) for the report list details.

#### CSV Export

A CSV file containing **every transferred point** is saved alongside the report to the `waveform/csv/` subdirectory. The file is built from the raw
acquisition bytes before the display decimation, so it also contains the first eight samples that the chart drops and the points that the display
keeps only every second sample.  
To export a stored capture instead of the live waveform, use the **CSV** button in the [History browser](#history); it writes the same format and the
settings that belonged to that capture.
The CSV format is:

```
# SDS-Remote Waveform Data
# Format Version: 3
# Time axis: sample time (all transferred points)
# Source: full transferred record
# Saved: <timestamp>
# Device: <device name or IP>
# Timebase: <value> s/div
# Trigger Delay: <value> s
# Trigger Position: <sample index>
# Sample Rate: <value> Sa/s
# Transfer Sparsing: <factor>
# Effective Sample Rate: <value> Sa/s
# Transferred Points: <count>
# WARNING: ... (only when the transfer was sparsed)
# CH1 V/div: <value> V
# CH1 Offset: <value> V
# CH2 V/div: <value> V
# CH2 Offset: <value> V
# Cursors X Enabled: <true/false>
# Cursors Y Enabled: <true/false>
#
Time (s),CH1 (V),CH2 (V)
<time1>,<ch1_v1>,<ch2_v1>
<time2>,<ch1_v2>,<ch2_v2>
...
```

On four-channel instruments the CSV additionally contains the CH3/CH4 metadata comments and two more columns:

```
# CH3 V/div: <value> V
# CH3 Offset: <value> V
# CH4 V/div: <value> V
# CH4 Offset: <value> V
#
Time (s),CH1 (V),CH2 (V),CH3 (V),CH4 (V)
<time1>,<ch1_v1>,<ch2_v1>,<ch3_v1>,<ch4_v1>
...
```

Time values are the actual timestamps of all transferred points, normalized so the first row starts at 0. The interval is `Transfer Sparsing / Sample Rate`;
when the scope sparsely samples the transfer, `# Effective Sample Rate` is lower than `# Sample Rate` and the header contains a `# WARNING` comment.
The Save message is shown in orange in that case. The same full-record CSV is available as **CSV (full transferred record)** in the Export dialog and is
written to the `waveform/exports/` subdirectory there. Channel columns are empty when a channel was not acquired.

With **Full memory** enabled the CSV contains millions of rows per channel and can reach several hundred megabytes.  
The application asks for confirmation before such a save and the Export dialog shows the expected record size;  
writing the file can take a while and a text editor may not open it comfortably.

> **Tip:** The exported CSV files can be reloaded later as reference waveforms using the **Load Reference** feature ([8.6 Reference Waveforms](#86-reference-waveforms)).

#### Data Path and Resolution

The waveform view uses different representations of one acquisition:

| Stage | What it contains | Used by |
|:------|:-----------------|:--------|
| Acquisition memory | The oscilloscope's full record | Transferred completely with **Full memory**, otherwise sparsed |
| Transferred record | Every n-th acquisition sample, selected by the `WFSU SP` sparsing factor, &#10;up to the transport cap (see [8.1 Acquiring Waveforms](#81-acquiring-waveforms)) | Automatic measurements, spectrum, conversion to display data, CSV export |
| Display data | The first 8 transferred samples are discarded, then every second remaining sample is kept | Waveform chart, cursor measurements, PWL/WAV/VCD exports, clipboard text |
| CSV file | All transferred points from the raw acquisition, with their real timestamps and the sparsing metadata | Save/CSV export, reloading as a reference waveform, spreadsheet analysis |

**Raw acquisition data** is the oscilloscope's full acquisition memory. **Transferred data** is the sparsely sampled record the application requests from it; it is already reduced. **Downsampled data** in this manual means the display data: the transferred record after the leading-sample removal and the 2:1 decimation. The chart uses the downsampled data; the CSV file contains the full transferred record from the raw bytes, including the leading samples and the points that the display skips. Neither contains the raw acquisition memory. With the 250,000-point transfer cap the chart carries at most about 125,000 points and the CSV up to 250,000; with the 100,000-point USB/Linux cap these are about 50,000 and 100,000 points.

Automatic measurements and the spectrum are computed from the transferred record before the display decimation; the chart uses the decimated display points and the CSV the full transferred record.

#### Filename Prefix

If the **Ask for filename on save** option is enabled in Settings, a dialog prompts for a custom filename prefix before each save.  
The default prefix is `waveform_report` (PDF) and `waveform_data` (CSV). A numeric suffix is automatically appended to avoid overwriting existing files.

### 8.8 Measurements, Difference and Mask

After every acquisition the measurement panel below the chart is filled automatically. Values that cannot be determined from the data are shown as `—`; they are never reported as zero. The info icon next to a channel name lists the reason (for example flatline signal, unstable period or unavailable rise/fall transition).

#### Automatic Measurements

The **Measurements** view shows per enabled channel:

* The applied vertical settings **V/div** and **Offset** as metric cells, in the same style as the measurement values.
* Vpp, RMS, frequency, duty cycle, rise time, fall time and overshoot.
* **Details** adds Vmax, Vmin, Vmean, high level (Top), low level (Base), pulse width, number of complete periods, analyzed sample count and the effective sample interval Δt.
* The chevron next to a channel name selects **current**, **mean**, **min** or **max**. The aggregates are computed from the captures stored in
  the [History browser](#history); the list contains no separate history entries. While a stored capture is displayed, the first entry shows its
  history index instead of `current`.
* Numeric values in the cards are limited to two decimal places; insignificant trailing zeros are omitted.

All time-based values use the effective sample interval of the transferred record. When the transfer is sparsely sampled (`WFSU SP` greater than 1), the interval reflects the real spacing of the transferred samples; this can happen over USB and over VXI-11 when the record is deeper than the transfer cap. When the record covers less than two complete periods, the frequency is derived from the available mid-level crossings and marked as a short-record estimate.
* Channels without data or switched off are not shown.

#### PWM and Signal Integrity

The **PWM** toggle switches the cards to the PWM/signal-integrity view:

* Frequency, duty cycle, mean/min/max pulse width and pulse-width standard deviation.
* Period jitter as the standard deviation of the measured periods.
* Rising/falling edge counts, 10–90 % rise/fall times, overshoot and undershoot.

For non-periodic signals (flatline, noise or an unstable period) the PWM values stay empty instead of showing invented numbers.

#### Area, Cycle Metrics and Measurement Gate

* **Area** is the signed integral of the voltage over time in volt-seconds. **Details** adds the positive and negative parts
  (+Area, −Area), the mean voltage, RMS and area of one cycle, and the cycle area averaged over all complete cycles.
* The **Gate** switch in the measurement panel header, next to the **Frequency-Analysis** button, limits the analysis to a
  horizontal slice of the record. The chart shows the active window as a shaded band between two dashed blue lines; drag
  either line directly in the chart to move that edge. The percentage above each line shows the boundary position within the
  record. All values of the current acquisition, including area, cycles and phase, are recalculated for the selected slice.
  The history browser keeps the gate and the measurement values of each capture as they were recorded.
* **Phase / Delay** appears when at least two channels carry a periodic signal. The reference is the trigger source, or the
  first enabled channel when the trigger source is not an analog channel. Each other channel shows its phase in degrees and its
  delay in time; a positive delay means the channel arrives after the reference. Both values follow the measurement gate.
* The measurement CSV export and the PDF report contain the area, cycle, phase and delay columns.

#### Measurement Explanations

Every metric label in the cards has an info icon. Hovering over it shows a short offline explanation of how the value is defined — for example that RMS is the root-mean-square voltage, that frequency is derived from rising mid-level crossings, or that duty cycle is the high time as a share of the period. The texts are bundled with the application.

#### Ripple & Noise Measurement

The wave icon in the **Measurements** header opens the **Ripple & Noise** dialog:

* Choose the channel, V/div and offset, and whether the 20 MHz bandwidth limit should be enabled.
* **Offset (V)** shifts the channel vertically (`C<n>:OFST`) so the AC-coupled ripple stays inside the input range and does not clip. It is a channel offset, not a DC bias on the circuit and not part of the RMS/Vpp calculation; leave it at 0 when the trace is already centered.
* The preset switches the channel to AC coupling (`A1M`), applies the bandwidth limit, V/div and offset, then reads RMS and Vpp.
* With **Restore previous channel settings** enabled (default), the coupling, bandwidth limit, V/div and offset observed before the preset are written back afterwards.
* The result shows the RMS ripple/noise and the peak-to-peak value. Values below a few hundred µV are usually dominated by the probe ground lead and the probe attenuation.

#### Timebase Optimization

* The Measurements header permanently shows **Trigger source CHx: Optimize for** followed by **Time-Domain Analysis** and **Frequency-Analysis**. The buttons are disabled when the trigger channel has no usable period.
* **Time-Domain Analysis** sets a timebase that shows about four periods of the trigger source signal and refreshes the waveform view with a fresh acquisition.
* **Frequency-Analysis** sets a timebase that shows at least 80 periods, giving the spectrum enough cycles for a useful FFT, and refreshes the waveform in the same way.
* Both calculations use only the channel selected as the oscilloscope trigger source; other displayed channels do not influence the result. The timebase is never changed automatically.

#### Difference Trace

A loaded or captured reference can be compared against the live waveform:

* Enable **Difference** in the Reference section of the Wave Tools panel.
* The orange trace shows `live − reference`; the loaded reference is shifted by the current manual alignment offset first.
* The panel shows RMS error, maximum deviation, mean error and coverage (the share of live points covered by the reference). Points outside the reference range are not compared and lower the coverage.

#### Software Mask Test

A reference can define a tolerance band:

* Enable **Mask** in the measurement panel. A reference must be loaded or captured first.
* **Tolerance** is set either as a percentage of the reference Vpp or in volts. **Time** adds an optional horizontal tolerance; `off` disables it.
* The band is drawn as a semi-transparent area; violating live points are marked in red.
* The mask belongs to the reference: switching the reference off with the [**REF** toggle](#86-reference-waveforms) also
  hides the band and the violation markers. The mask settings are kept.
* The result banner shows **PASS**, or **FAIL** with the number of violations, the first and last violation time and the maximum deviation in volts.
* Live points outside the reference range are skipped, so missing reference data does not create false violations.
* The mask test evaluates the current acquisition. Continuous monitoring is not part of this feature.

> **Tip:** The **Measurements** panel can be collapsed with the chevron in its header to gain space for the chart.

### 8.9 Spectrum Analysis

The waveform analysis area is switched with the **Time domain** and **Spectrum** buttons in the Wave Tools panel, in one rounded box directly below the channel chips: **Time domain** shows the waveform chart together with the measurement panel, and **Spectrum** shows the windowed FFT of the last acquisition.

#### Opening the Spectrum

1. Acquire a waveform (see [8.1 Acquiring Waveforms](#81-acquiring-waveforms)). Every channel that carries transferred data is analyzed.
2. Click **Spectrum** in the Wave Tools panel. A progress indicator is shown while the spectrum is computed.
3. A new acquisition invalidates the cached spectrum and recomputes it automatically while the Spectrum view is active. With an averaging or hold mode,
   the new spectrum is combined with the traces accumulated from the previous acquisitions.

If the acquisition contains fewer than 20 usable samples, or every measured periodic channel shows fewer than 20 full periods, the **Spectrum** button is disabled and no FFT values are shown.

#### Controls

| Control | Meaning |
|:--------|:--------|
| **Channel** | **All channels** overlays every acquired trace; selecting CH1–CH4 shows only that channel. &#10;The selection also determines whose peak markers, metric cards and peak table are shown. |
| **Window** | Window function applied before the FFT: Rectangular, Hann (default), Hamming, Blackman-Harris or Flat-top.  &#10;The window fixes the trade-off between frequency resolution and leakage;  &#10;selecting Rectangular shows a leakage warning because it is only suitable for coherently sampled signals. |
| **FFT size** | `Auto` or an explicit upper bound (4096 to 1,048,576 points). The actual size is always the largest power of two that fits the available samples. |
| **Welch** | Averages the power spectra of overlapping segments from the current record (50 % overlap). &#10;With `Auto` FFT size the segment size is a quarter of the record, so several segments fit;  &#10;an explicit FFT size is used unchanged. |
| **Trace** | **Off** replaces the trace on every computation. &#10;**Average**, **Peak hold** and **Min hold** combine repeated computations; the info line shows the number of contributing acquisitions. &#10;The accumulation is cleared by **Reset**, by a settings change and when a screenshot or digital acquisition replaces the waveform. |
| **Reset** | Clears the accumulated average/hold trace and starts it again from the current acquisition. &#10;The button is shown while an averaging mode is active. |
| **Unit** | Level unit of the chart and peaks: **dBFS** (dB relative to the channel full scale derived from V/div), **dBV**, **dBm** into 50 Ω, **dBm/Hz** (power spectral density into 50 Ω) or **dB(V²/Hz)** (power spectral density relative to 1 V²/Hz). PSD levels divide the one-sided bin power by the FFT bin width, so the window's equivalent noise bandwidth is included. |
| **Peak markers** | Number of automatic peak markers (3, 5 or 10). Markers are labeled 1…n; marker 1 is the fundamental. |
| **Logarithmic** | Switches the frequency axis between linear and logarithmic. In logarithmic mode the DC bin is omitted. |
| **Zoom** | The Zoom section of the Wave Tools panel (the same Zoom out, Zoom in and Reset zoom buttons as in the time-domain view): **−** and **+** change the zoom factor, &#10;the center value shows the current factor (1.0x … 1000x) and the reset button returns to the full frequency range. |

#### Horizontal Zoom and Pan

The frequency axis can be stretched horizontally to make closely spaced peaks and sidebands easier to read:

* Turn the mouse wheel over the chart to zoom in or out around the pointer position. Scrolling up zooms in, scrolling down zooms out.
* While zoomed, drag horizontally in the chart to pan across the frequency range. The cursor changes to a grab hand; the visible range is shown below the chart.
* The **Zoom** section of the Wave Tools panel provides the same function with buttons: **−**, **+** and reset. The factor is relative to the full axis (Nyquist on the right).
* The x-axis tick labels automatically use more decimals as the visible span shrinks, so neighboring peaks remain distinguishable.
* Peak markers outside the visible range are hidden in the chart; their entries remain in the peak table below.
* A new acquisition, a changed window, an FFT-size change or switching the linear/log axis resets the zoom to the full range. The zoom applies to the chart image in the PDF report.

#### Chart and Traces

* With **All channels** selected, the chart overlays one color-coded trace per acquired channel; selecting a single channel limits the chart to that trace. In **All channels** mode the peak markers of every displayed channel are drawn; the metric cards and the peak table still describe the channel selected in the **Channel** drop-down.
* The vertical range starts at the highest level rounded up to the next 10 dB and spans up to 120 dB (140 dB for the PSD units); for PSD units the floor extends further down to show low noise densities.
* Peak markers are drawn as vertical lines with a dot and a `n  frequency` label at the peak level.
* The info line below the controls shows channel, FFT size, sample rate, frequency resolution, the assumed full scale and the active window; with a PSD unit it also shows the window's equivalent noise bandwidth (ENBW). With **Welch** it shows the number of averaged segments, and with an averaging mode the number of contributing acquisitions.

#### Cursors

The **Cursors X** and **Cursors Y** switches in the Wave Tools panel follow the active view. In the Spectrum view, X cursors are vertical frequency markers and Y cursors are horizontal level markers. Drag a cursor line to move it; the info panel shows **F1**, **F2** and **ΔF** for the X cursors and **L1**, **L2** and **ΔL** for the Y cursors, in the unit selected under **Unit**. The info panel itself can be dragged.

Cursor positions are kept separately for the time-domain and spectrum views, so switching views restores each view's own cursor state.

#### Metric Cards

The cards describe the selected channel:

| Metric | Definition |
|:-------|:-----------|
| **Fundamental** | Frequency and level of the strongest peak. |
| **THD** | Total harmonic distortion of harmonics 2…n relative to the fundamental, in percent and dB. |
| **THD+N** | All distortion and noise relative to the fundamental, in dB. |
| **SNR** | Signal-to-noise ratio in dB; harmonics are excluded from the noise. |
| **SINAD** | Signal-to-noise-and-distortion ratio in dB. |
| **ENOB** | Effective number of bits derived from SINAD: `(SINAD − 1.76) / 6.02`. |
| **SFDR** | Spurious-free dynamic range: strongest spur relative to the fundamental, in dBc. |
| **Noise floor** | Mean noise power per noise bin, in dBFS. |

Values that cannot be determined are shown as `-`; they are never reported as zero.

#### Peak Table

The table lists the automatic markers of the selected channel with marker number, frequency, peak amplitude in volts, level in dBFS and level relative to the fundamental in dBc.

#### Conventions

* The first 8 samples of the acquisition are skipped to avoid the leading acquisition transient.
* The DC component is removed before windowing by default.
* Amplitude scaling uses the coherent gain of the window, so a sine wave reads its correct peak amplitude; noise and distortion metrics use the noise-power bandwidth of the window.
* When the transfer is sparsely sampled, the spectrum uses the effective sample rate of the transferred record, so the frequency axis, resolution and Nyquist frequency refer to that rate.
* The same spectrum section is included in the PDF measurement report (see [8.7 Saving Waveform Data](#87-saving-waveform-data)).

### 8.10 Math Traces

The Math feature computes up to four synthetic traces (M1–M4) from the acquired channels and the loaded reference. The Math section of the Wave Tools panel shows one color chip per slot and the **Math Setup** button, which opens the Math popup. Clicking a chip shows or hides that trace.

#### Operations

| Operation | Inputs | Result | Unit |
|:----------|:-------|:-------|:-----|
| Add, Subtract, Multiply, Divide | A and B | Point-by-point arithmetic on the common time grid | V |
| Derivative | A | dV/dt with a centered difference inside the record and one-sided differences at the edges; optional smoothing | V/s |
| Integral | A | Cumulative trapezoid over the actual sample intervals; optional DC removal; reset at the record start or at the trigger | V·s |
| Square root | A | Square root of each sample; negative samples break the trace or are clamped to zero | √V |
| Digital filter | A | Butterworth low-pass, high-pass, band-pass or band-stop with order 2…8 (cascaded biquads), cutoff validation and optional zero-phase forward-backward filtering | V |
| Power | A = voltage, B = current | Instantaneous p(t) = v(t)·i(t) plus the average real power, RMS voltage and current, apparent power and power factor | W |
| Equation | expression | Sandboxed per-sample expression over CH1–CH4, REF and t with whitelisted arithmetic and functions | V (inferred) |

Operands A and B are any acquired analog channel (CH1–CH4) or the loaded reference (REF). A channel that was not acquired is marked *(no data)*. The REF operand follows the manual reference alignment, so a Math trace using REF matches the white reference ghost and the orange difference trace.

If the two operands do not share the same sample grid, the denser trace supplies the time axis and the other one is interpolated onto it. Values outside the overlapping range are left undefined.

#### Equations

The equation operation evaluates a sandboxed expression once per sample. Variables are **CH1–CH4**, **REF** and **t** (seconds); constants are **pi**, **π**, **tau** and **e**. Supported arithmetic is `+ - * / ^ mod` with parentheses. Per-sample functions are `abs`, `sqrt`, `cbrt`, `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `sinh`, `cosh`, `tanh`, `exp`, `ln`, `log10`, `log2`, `sign`, `floor`, `ceil`, `round`, `trunc`, `frac`, `min(a,b)`, `max(a,b)`, `clamp(x,low,high)`, `hypot` and `mod(a,b)`. Whole-trace functions accept a channel name: `mean(CH1)` is a scalar, `rms(CH1)` and `min(CH1)`/`max(CH1)` are scalars, and `integral(CH1)`/`derivative(CH1)` produce per-sample arrays. Assignments, lists, indexing, function definitions and unknown names are rejected with an error message. Write `*` between adjacent names, e.g. `CH1 * 2`.

#### Math Popup

**Math Setup** opens a popup with one tab per slot (M1–M4):

* **Trace** — **Visible** switch, **Operation**, **Source A** and, for the binary operations, **Source B**. The equation operation replaces the source pickers with an expression field.
* **Options** — **Invert**; **Smoothing** for the derivative; **Remove DC** and **Reset at** (record start or trigger) for the integral; **Negatives** (break the trace, or clamp to zero) for the square root. The digital filter adds **Type**, **Cutoff** (or **Low**/**High** for band filters), **Order** (2, 4, 6 or 8) and **Zero phase**. Cutoffs must stay below the Nyquist frequency.
* **Scale** — **Auto scale** fits the trace to six of the eight divisions and centers it. Switch it off to enter a manual scale (unit per division) and offset.
* **Result** — Unit, minimum, maximum, mean and the number of finite samples, plus **Reset Slot**. Power analysis adds **P avg**, **V rms**, **I rms**, **Apparent** and **Power factor**. Equation compile errors are shown here.

The Math traces are recomputed automatically after every waveform acquisition, whenever a setting changes and when a reference is loaded, aligned or reset. The settings are not persisted and reset when the application is restarted.

#### Display

* M1–M4 use dedicated colors (teal, purple, pink and lime) that are distinct from the CH1–CH4, REF and difference-trace colors.
* Each Math trace has its own vertical scale and offset. The graticule labels still refer to the first displayed analog channel, exactly as for channels that use a different V/div.
* Undefined results (division by zero, the square root of a negative sample or a range where the operands do not overlap) are left as gaps; the trace is not connected across them and no spikes are drawn.
* Math traces appear in the chart and therefore in the PDF measurement report image. They are not included in the measurement cards or in the CSV export.

### 8.11 Histogram

The Histogram feature draws an amplitude histogram as a panel at the right edge of the time-domain chart. It is vertically aligned with the amplitude axis of the selected channel.

#### Controls

The **Histogram** section of the Wave Tools panel contains:

* **Show histogram** — toggles the overlay.
* **Source** — CH1–CH4; the histogram uses that channel's displayed samples.
* **Bins** — number of amplitude bins (8…512).
* **Window** — **Full record** uses the whole acquisition; **Visible view** follows the current zoom and pan window and updates while zooming or panning.
* **Gaussian fit** — fits a Gaussian to the bin counts and overlays the curve; the fitted μ and σ are shown below the statistics. When the least-squares fit is not valid (for example, for a sine wave, whose amplitude distribution is U-shaped), the curve is drawn **dashed** and falls back to the sample mean and standard deviation.

#### Statistics

The section shows the number of samples, mean, standard deviation, minimum, maximum and peak-to-peak value. With the Gaussian fit enabled, the fitted mean μ and standard deviation σ are added; if no valid fit is possible, the sample mean and standard deviation are used instead and the curve is drawn dashed. The chart panel shows the channel name, the sample count and the maximum bin count.

The histogram is recomputed after every acquisition and whenever the source, bins, window or Gaussian fit changes. It is a display-only analysis: it does not alter the channel data or the measurements, and it is not exported.

### 8.12 Waveform Export

Click the **Export** button in the top toolbar while a waveform is displayed to open the export dialog. Formats and options:

| Format | Content | Options |
|:-------|:--------|:--------|
| **LTspice PWL** | `time value` pairs, one per line | Channel; optional `PWL(...)` wrapper |
| **WAV** | 16-bit PCM mono, uniform grid, normalized to full scale | Channel |
| **VCD** | Digital state changes, 1 ns timescale, all acquired channels | High threshold in volts |
| **Clipboard** | Measurement table as tab-separated text | — |

* All export formats use the displayed (downsampled) points, not the full acquisition memory.
* Files are written to the `waveform/exports/` subdirectory.
* Non-uniform point lists (for example a loaded reference) are linearly resampled onto a uniform grid for WAV.
* VCD timestamps are normalized so the earliest sample starts at 0.
* For external CSV data as a reference, place the file in `waveform/csv/` and use **Load Reference** ([8.6 Reference Waveforms](#86-reference-waveforms)); no separate file picker is required.

### 8.13 Timelapse

The clock icon in the bottom bar of the Control Panel, next to the automatic screen capture toggle, opens **Timelapse**:

* Set the interval as a positive whole number of seconds (2–300), the number of frames (1–1000) and the file-name prefix (max. 40 characters). The dialog shows the resulting total duration; the total recording time is limited to 24 hours. **Start** is disabled while a field is empty or a limit is exceeded.
* **Start** stops auto capture and the live screen and captures the oscilloscope screen at the chosen interval. Frames are written as PNG files into a timestamped run folder under `timelapse/` in the application directory, for example `timelapse/2026-10-31_14-30-05/timelapse_0001.png`.
* A snackbar reports the current frame and offers **Stop**; the clock icon also turns into the rotating arrows indicator that stops the run.
* The clock icon is disabled while no oscilloscope is online; a running timelapse can still be stopped if the connection drops.
* Auto capture and the live screen cannot be started while a timelapse runs.
* The run ends after the planned frame count, on **Stop**, or when a capture fails. The final snackbar names the number of frames and the output folder.
* Below the recording settings, **Saved timelapses** lists every run folder under `timelapse/` with its start date/time, file-name prefix and frame count, newest first.
* The play icon next to a run shows its first frame in the Control Panel display area, surrounded by a white border, and opens a control overlay at the bottom of the image. The overlay offers first frame, previous frame, a timeline slider, next frame, last frame, Play/Pause, a speed slider for the total playback time (2–60 s; the effective frame rate is derived from the frame count and capped at 30 fps) and **Dismiss**. A small chevron handle at the bottom edge slides the controls out of view so the complete screen becomes visible; tap it again to show them. The handle also shows the run's date/time, prefix and frame count, matching the saved-run list, and the label **Timelapse playback** on the right.
* Playback stops on the last frame; pressing Play again restarts at the first frame. **Dismiss**, any Control Panel button or knob, or leaving the Control Panel returns to the normal screenshot.
* The trash icon deletes a saved run after confirmation; the complete run folder is removed and cannot be restored. Runs without frames are listed but cannot be played.
* The dialog still requires an online instrument; playback reads the locally stored PNG frames.

### 8.14 AI Assistant (experimental) ⚠️

The **AI Agent** button in the header of the **Wave Tools** panel opens the Waveform AI assistant.&#10;The trash button in the panel header clears the session, **always clear the session** before you start a new conversation.

#### Questions About the Acquisition

The assistant answers questions about the current acquisition from the available measurements and analysis:

* Time-domain measurements, device parameters, reference comparison and mask result.
* Spectrum analysis, including the metric cards and peak markers ([8.9 Spectrum Analysis](#89-spectrum-analysis)).
* Waveform classification and comparison against reference signal types, comparison of two channels, and waveform features.
* The last four acquisitions for comparison with an earlier capture.

Example questions:  
* “Which channel has the lowest THD?”  
* “What kind of waveform is this?”  
* “Compare this signal with a sine wave”  
* “Does this look like a PWM signal?”  
* “How similar are CH1 and CH2?”  
* “Acquire a new waveform and compare it with the previous one”

#### Audio Measurements

Audio-specific requests are delegated to an Audio Signal Agent sub-agent. This covers level, RMS/peak, clipping, DC offset, THD, THD+N, SINAD, harmonics,
intermodulation, distortion, SNR, noise floor, crest factor, hum, interference, spectral peaks, bandwidth, rise/fall time, phase, delay, transients,
dropout, stability, crosstalk, dynamic range, gain, frequency response, phase response, group delay, frequency and amplitude sweeps and coherence.

A request that names an explicit frequency or amplitude list (1 to 50 values) or a start/stop range with a point count and asks for a non-level value or
more than one value per point is handled by the extended Macro Agent. Linear spacing is the default; logarithmic spacing is used only when requested.
The Audio Signal Agent computes or expands the complete list, asks for a missing input channel or generator settings, and the Macro Agent composes and
runs a macro script for the sequence. Each point can report gain, phase, delay, THD, input THD, THD+N, SINAD, SNR, Vpp, AC RMS, crest factor, fundamental
frequency, output DC or input DC. Gain, phase, delay, input THD and input DC need a separate input channel. The generator either keeps its current waveform,
amplitude and offset or uses an explicitly configured sine, square, triangle, ramp or pulse waveform. The result contains one row per measured point with the
requested values, derived gain ratio, delay or phase counterpart, Vpp/RMS ratio, validity and notes. From the rows the assistant also reports gain peak,
−3 dB frequencies, bandwidth, Q factor and 0 dB crossover, phase start/stop/range and mean/min/max group delay for frequency sequences, gain
start/stop/min/max/variation, the 1 dB compression amplitude and THD start/stop/max for amplitude sequences, and min/max/mean of level values.

Before the sequence the application connects the oscilloscope, enables the needed channels, sets the trigger source to the measured channel, switches the
oscilloscope to its running mode, runs Auto Setup and turns the selected generator output on. It saves the timebase, channel vertical scales and offsets
and the generator waveform, frequency, amplitude and offset, restores them afterwards even if the sequence fails, and switches the generator output off.
Single-value measurements keep the direct audio tools.

For one or more single-acquisition audio analyses, the Audio Signal Agent can route them through the Macro Agent's read-only analysis mode. The application
captures all channels once and runs each requested analysis on that same capture, so all values describe the same signal. This path changes no oscilloscope
or generator setting and needs no separate permission question. It covers the single-acquisition level, distortion, frequency, time-domain and advanced
analyses; sweep and series requests keep their own tools. The needed channels must already be enabled with suitable timebase and vertical scale. See
[7.5.13 Read-only audio analysis](#7513-read-only-audio-analysis) for the macro statement.

A request that states a frequency range (for example “100 Hz to 25 kHz in 10 steps”) is planned as a frequency sweep; the planner form collects the sweep
bounds and the number of points instead of asking for a fixed frequency. A frequency sweep can measure a fixed set of additional values at every point:
THD, THD+N, SNR, SINAD, Vpp, RMS, DC offset, crest factor, phase, delay, gain and the fundamental frequency. The assistant reports every requested value
for every frequency together with the gain values. THD, THD+N, SNR and SINAD are measured in frequency-analysis mode; a pure gain or phase sweep uses the
time domain.

A request that states an amplitude range at a fixed frequency (for example “0.1 Vpp to 10 Vpp at 1 kHz in 10 steps”) is planned as an amplitude sweep.
The planner form collects the fixed frequency, the start and stop generator amplitude and the number of points. The assistant reports the gain and, when
requested, THD for every amplitude, together with the gain variation, the 1 dB compression point and the overall trend. The input is measured on CH1 and
the device output on CH2.

A request with several individual measurements, for example “THD at 22 kHz for 0.1, 0.2 and 0.3 V” or “THD at 10, 12, 15 and 20 kHz”, is planned as a sequence:
the plan lists one step per amplitude or frequency before you approve it. Every plan that uses the signal generator starts with a step that switches the
selected output on and verifies the state before the first measurement. During execution an execution monitor checks that every step actually returned its
measured value. The assistant then merges the individual results into one formatted table and names any value that could not be measured.

Before a measurement the assistant checks the input and output signals for overdrive. If a signal is clipped or uses the full ADC range, it runs Auto Setup
or adjusts the vertical scale so the signal fills about 6 to 8 divisions without clipping, then repeats the measurement.

The Audio Signal Agent runs the measurements the user requested and the necessary oscilloscope/generator setup without a separate permission question; the
measurement request authorizes them. For a planned measurement, the user approves the plan once and the assistant then runs every step and the follow-up
measurements needed to reach the result without asking again. Signal-generator changes still use the consent panel described under
[Signal Generator Commands](#signal-generator-commands). The structured result is returned to the Waveform AI, which presents the summary and measurement
values in the user's language. Canceling the assistant request stops the audio analysis and a running Bode sweep immediately. Several sweep-based measurements
within one request share a single Bode sweep.

#### Acquisition

The assistant can start a new acquisition immediately or after a requested delay of up to 600 seconds. A combined request such as “acquire in 10 seconds and then measure Vpp on CH2” is answered from the measurements returned with the capture. Pressing Stop cancels a pending delayed acquisition. The capture commands `record`, `update` and `snapshot` start an immediate acquisition without a model round trip ([4.2 AI Chat Interface](#42-ai-chat-interface)).

#### Oscilloscope Control

Read-only queries, such as the current volts/div or a live measurement, are executed immediately. A standalone oscilloscope setting change is first proposed with the exact channel, parameter and new value and is applied only after confirmation. The scope changes a measurement needs are applied without a separate confirmation; for a planned measurement the plan approval covers them, and after approval every step and follow-up runs without asking again. Signal-generator changes use the consent panel described under [Signal Generator Commands](#signal-generator-commands) instead of a plain-chat confirmation. After a change the assistant verifies the value with a read-back query and starts a fresh acquisition. A message that starts with **Scope**, **Oscilloscope**, **Oszi** or **Oszilloskop** is routed as an oscilloscope command, but the device name does not replace the confirmation step for a standalone change.

#### Signal Generator Commands

When a JDS6600 or FY6900 is configured and connected, the assistant can control the signal generator under the same routing rule as the AI Chat ([4.3 Signal Generator Control](#signal-generator-control)). The device selection does not grant control. Before a generator change is applied, the same response panel as in the AI Chat asks whether the assistant may control the generator for this command only or for the entire chat session; after **Entire session** later generator changes are applied without another panel and are announced in the answer. If a request such as “frequency on channel 1” could refer to either device, the assistant asks which device and channel are meant.

---

## 9. Digital Panel  

**Available for 2-channel oscilloscopes in analog-only mode and for 4-channel oscilloscopes with Siglent Logic Analyzer**  
The **Digital Panel** turns SDS-Remote into a 16-channel logic analyzer for the digital lines D0–D15 of a supported Siglent MSO oscilloscope.
It captures the digital lines and the analog channels in one acquisition, draws the digital lines as stacked logic traces,
adds the analog channels as compressed waveform lanes above them, measures timing between the digital edges and decodes
I2S, I2C, SPI, UART, CAN 2.0A/B and CAN FD traffic from the captured record. The analog lanes show the signal shape at the same time,
so protocol activity and signal integrity can be correlated directly. On a two-channel oscilloscope the panel works analog-only:
CH1 and CH2 fill the chart, the digital switch, the digital channel groups and the digital thresholds are hidden, and decoding
uses I2C, UART, CAN or two-wire SPI (clock plus MOSI or MISO) on the analog lanes.

### 9.1 Purpose and Compatibility

The Digital Panel is the logic-analyzer view of SDS-Remote. It is used for:

* **Timing analysis** — measure periods, pulse widths, duty cycle and the delay between edges on different data lines.
* **Protocol analysis** — decode I2S, I2C, SPI, UART, CAN 2.0A/B and CAN FD traffic and inspect addresses, identifiers, data words, acknowledgements, bytes, frames and timing relationships.
* **Mixed-signal verification** — check idle levels, edge counts and logic thresholds of the data lines and correlate them with the analog channels of the same acquisition.
* **Documentation** — place up to four labelled time markers and use the decoded values for reports.

**Compatibility**

The panel supports two kinds of instrument:

* **Two-channel oscilloscopes** open the panel in analog-only mode. The **Digital** button is available, but the panel shows
  only the analog channels CH1 and CH2 and offers I2C, UART, CAN and two-wire SPI decoding (clock plus one data line, without
  chip select); digital mode, the digital switch, the digital channel groups and the digital thresholds do not exist there.
* **Four-channel oscilloscopes with the Siglent digital analyzer (MSO) subsystem** — in the tested configuration an SDS 1000X-E
  series instrument (SDS1104X-E, SDS1204X-E) with its 16 digital inputs D0–D15 and the Siglent logic-analyzer probe set.
  The application checks the subsystem when the oscilloscope goes online by querying `DI:SW?`. A four-channel instrument
  whose digital subsystem does not answer keeps the button disabled with the tooltip **Digital mode is not available on this instrument**.

The analog channels remain available in both modes; on four-channel instruments the digital lines share the oscilloscope
timebase and trigger, and the panel uses the scope's sample rate and record depth.

Digital and analog acquisitions use the same SCPI connection (VXI-11 or USBTMC). After changing settings on the oscilloscope itself, press **Refresh** in the Digital Panel; the chart, the measurements and every decode refer to the last acquired record. The digital chart fills the main area and the **Digital** sidebar (300 px) is docked on the right. Opening another panel hides the sidebar; closing that panel returns to the digital view.

### 9.2 Header and Status Information

The header above the chart summarizes the acquisition:

* **Status chips** — digital mode (ON/OFF) on four-channel instruments, the scope sample rate, the record depth and, when it
  differs, the number of transferred points; the current timebase and the time of the last acquisition. The row scrolls
  horizontally when the window is narrow.
* **Decode chip** — appears while a protocol decode is available and shows the protocol and format, the frame, clock, bus, baud or bit rate, the data width and the channel layout. Hover the chip for the assigned lines, the confidence and the detector's evidence.
* **Reset** — clears the lane positions, the visible data lines, the markers and the channel labels. Analog lanes return to visible. Disabled when there is nothing to reset.
* **Refresh** — reads the channels that are switched on and redraws the chart. It is enabled as soon as at least one analog or digital channel is visible; the analog channels are also read while digital mode is off. While the transfer runs, the button shows the progress (`Reading 4/8`), and a progress bar appears below the header.
* **AI Agent** — the AI button at the far right opens the [Digital Panel AI assistant](#97-digital-panel-ai-assistant).
  It is dimmed until an AI provider is configured.
* **Overlays** — when all analog and digital channels are hidden the chart asks you to switch one on; when a capture returned no data on any channel it offers **Refresh**.
  Acquisition errors are shown in a red card at the bottom of the chart.

### 9.3 Chart Controls

* **Lane labels** — the gutter on the left lists CH1–CH4 and D0–D15 on four-channel instruments, or CH1–CH2 on two-channel
  instruments, in the channel colors; hidden channels are dimmed. A custom label appears as a badge next to a digital lane.
* **Analog lanes** — each analog channel the oscilloscope provides is drawn as a compressed waveform in its own lane above the
  digital lines on four-channel instruments; on a two-channel instrument the two lanes fill the chart. Every lane is scaled
  automatically to the voltage range of the complete captured record, so the waveform keeps its size while scrolling and panning;
  a window that contains only noise is not amplified. The analog lanes come from the same acquisition as the digital record and
  therefore line up in time. For the hover measurement, protocol decoding and the analyzer measurements the analog signal is
  converted to logic levels at the middle of its voltage swing.
* **Wheel zoom** — the mouse wheel zooms the time axis between 1× and 16× (scroll up = zoom in, scroll down = zoom out). While zoomed, a horizontal pan slider appears below the chart and dragging the chart horizontally pans the visible time window.
* **Lane drag** — dragging a lane up or down moves that channel to another row inside its group (analog channels among the
  available CH1–CH4 or CH1–CH2 channels, digital lines among D0–D15 on four-channel instruments). The lane positions are
  restored on the next start.
* **Hover measurement** — hovering a channel lane (digital or analog) marks the high and low phase of the period under the pointer with dashed guides and labels their durations; a summary line reports the frequency and the duty cycle. For an analog lane the phases come from its logic-level conversion. When a decode is active, the decoded value at that time is appended.
* **Decode hover** — hovering a decode badge highlights it and shows the decoded value and the bit width in a tooltip.
* **Channel labels** — on four-channel instruments, right-click a D0–D15 label in the gutter to add, edit or delete a
  custom line name (up to 24 characters).
* **Time ruler** — the lower row of the band above the lanes shows the absolute time of every major division plus minor ticks, so any position on the chart can be read as a time. Panning and zooming update the labels.
* **Time markers** — the amber triangles above the lanes mark up to four time positions; drag a triangle or its vertical line to move a marker. With at least two markers, the chart draws a distance row between consecutive markers with the elapsed time; drag the row up or down to reposition it. Right-click a marker to add, edit or delete its label (up to 24 characters) or to delete the marker.
* Marker positions and labels, line labels and lane positions are restored on the next start.

### 9.4 Digital Sidebar

The sidebar contains the instrument settings, in the same order as the controls. Its controls are disabled while the scope is offline or a digital transfer is running; while a macro plays, changes are suppressed.

The top-bar **Save** button writes a PDF report of the current digital capture to `digital/reports/`.  
The **View Reports** icon button in the sidebar header opens the saved digital reports, newest first; the button is
disabled while no digital report exists. Click a report to open it in your PDF viewer, or click the trash icon and
confirm with **Delete** to remove it.

* **Digital Mode** — section with the **Show Digital** switch, styled like the **Bus** switch. It is the master switch for
  the scope's digital mode (`DI:SW`). Switching it on writes the mode, enables the locally selected lines and reads a
  record; switching it off returns the scope to analog-only operation. The analog lanes can still be refreshed while it is
  off. On a two-channel instrument this section is not shown.
* **Analog Channels** — one chip for each analog channel the oscilloscope provides (CH1–CH4, or CH1–CH2 on a two-channel
  instrument), in the waveform colors. A chip shows or hides that lane in the chart; this is an application-only display
  filter, and the scope channel itself must be switched on at the oscilloscope for its lane to carry data. An orange warning
  marker means the lane is visible but the last record contains no analog data for it. **All on** / **All off** toggles every
  analog lane. The analog lanes are read with every Refresh, also while digital mode is off, and are moved with the lane drag
  in the chart. They can be assigned to protocol roles and used for the same timing measurements as the digital lines.
* **Digital Channels** — on four-channel instruments, the groups **L8** (D0–D7) and **H8** (D8–D15). Each line chip toggles
  that line on the scope (`Dn:TRA`): a visible line is drawn in its channel color, and an orange warning marker means the line
  is enabled but the last record contains no data. **All on** / **All off** toggles the whole group. Selections made while
  digital mode is off are remembered and applied when digital mode is switched on; switching a line on while digital mode is
  on reads just that line. Two-channel instruments do not show this group.
* **Trigger** — opens the [Trigger Setup Panel](#95-trigger-setup-panel) with the **Setup** button. The group deliberately shows no trigger state; the popup is the place for it.
* **Bus** — on four-channel instruments, the switch adds a bus strip below the lanes (under the decode strip when decoding is
  active); the format selector renders the combined value of each group as **Binary**, **Decimal** or **Hex**. The strip has
  one row per group with data, labelled **L** and **H** in the gutter, and aligns each value with the traces. This is an
  application-only display setting. Two-channel instruments do not show the bus group.
* **Decode** — controls the protocol decoding described in [9.6 Protocol Decoding](#96-protocol-decoding):
  * **Decode** — shows or hides the decode strip below the lanes.
  * **Auto detect** — lets the detector determine the line assignment and timing settings for the selected protocol. Switch it off to assign the lines manually.
  * **Protocol** — I2S, I2C, SPI, UART or CAN 2.0A/B; on a two-channel instrument I2C, SPI, UART or CAN. SPI then uses the
    clock plus MOSI or MISO and has no chip-select role.
  * **Line assignment** — each protocol role has its own dropdown that lists the lines and analog channels carrying data: BCLK,
    WS and SD for I2S; SCL and SDA for I2C; SCLK, CS, MOSI and MISO for SPI; RX and TX for UART; CAN and CAN L for
    CAN 2.0A/B; in differential mode the first role is shown as CAN H. A line can only be assigned to one role. On a
    two-channel instrument only CH1 and CH2 are listed and SPI has no CS role; assign SCLK plus MOSI or MISO.
  * **Detect now** — runs the detector again on the current record without changing the manual assignment.
  * **Use detection** — copies the detected assignment into the manual configuration.
  * **Details** — expands the detector's evidence and any decode warnings.
  * The protocol-specific settings and the decoded content are described in [9.6 Protocol Decoding](#96-protocol-decoding).
* **Zoom** — the same Zoom section as in the Wave Tools panel: **−** (Zoom out) halves and **+** (Zoom in) doubles the time-axis zoom between 1× and 16×; the middle label shows the current factor and the reset button returns to the full time range.
* **Horizontal** — the two arrow buttons step the timebase through the 1-2-5 sequence from 1 ns/div to 100 s/div (down = smaller, up = larger); the current value is shown between them. A step writes `TDIV` and refreshes the record.
* **Markers** — the **Add Time Marker** action places a time marker near the centre of the visible window, styled like the Markers
  section of the Wave Tools panel. Up to four markers are possible; the action is disabled when the limit is reached. The markers themselves are
  moved, labelled and deleted in the chart (see [9.3 Chart Controls](#93-chart-controls)).
* **Thresholds** — on four-channel instruments, separate settings for **L8 · D0–D7** and **H8 · D8–D15**:
  * **Logic family** — TTL, CMOS, LVCMOS 3.3 V, LVCMOS 2.5 V or Custom (`L8:TSM` / `H8:TSM`). The readback threshold is shown below the selector.
  * **Custom threshold** — for the Custom family, enter the threshold in volts and press the check button or Enter (`L8:CUS` / `H8:CUS`). The value is validated and read back from the scope.
  * Threshold controls require digital mode; line selection and the timebase do not. The Thresholds group is not shown on two-channel instruments.

### 9.5 Trigger Setup Panel

The **Trigger Setup Panel** configures the oscilloscope trigger from SDS-Remote. It is the counterpart of the scope's front-panel *Trigger* menu: instead of navigating the on-screen menu, the trigger type, source, level and condition are edited in a dialog and written over SCPI. **Edge**, **Pattern** and **Serial** triggers are supported, plus the advanced types **Pulse**, **Slope**, **Interval**, **Runt**, **Dropout**, **Video** and **Window**.

Open it from the **Trigger** group in the [Digital sidebar](#94-digital-sidebar) with **Setup**. The controls are available while the
oscilloscope is online and no acquisition is running. On a two-channel instrument only CH1 and CH2 are available as trigger
sources; CH3, CH4 and the digital inputs D0–D15 do not exist there.

**Common controls**

* **Type** — **Edge**, **Pattern** or **Serial**. The group below the selector follows the type; the settings of the other types are kept, so switching back and forth does not lose them.
* **Mode** — **Auto**, **Normal** or **Single** (`TRMD`).
* **Refresh** — re-reads the trigger from the instrument. **Apply** writes the configuration and verifies it with a read-back; **Close** leaves the instrument unchanged.
* Validation problems are listed in red above the buttons and disable **Apply**; non-fatal notes are shown in orange.

**Edge**

* **Source** — CH1–CH4, EX, EX5, LINE or D0–D15; on a two-channel instrument CH1, CH2, EX, EX5 or LINE. Digital lines show the
  label assigned in the digital panel (for example `D0 · CLK`). LINE and the digital lines have no level, slope or coupling;
  those controls are hidden for them.
* **Slope** — Rising, Falling or Either; **Coupling** — DC, AC, LF reject or HF reject.
* **Level** — slider whose range follows the channel scale and offset (±4.5 divisions). If the level read from the scope lies outside that range, the slider widens to show it instead of clamping it. **Set 50 %** centres the level on the source waveform (`SET50`).
* **Hold-off** — switch and logarithmic slider from 80 ns to 1.5 s. The instrument rounds the level and the hold-off to its own grid; the panel accepts the rounded read-back and then shows the value stored in the scope.

**Pattern**

* **CH1–CH4** — state **Don't care**, **Low** or **High** for each analog channel, plus the logic condition **AND**, **OR**,
  **NAND** or **NOR**. On a two-channel instrument only CH1 and CH2 are listed. At least one channel must be Low or High,
  otherwise the oscilloscope never triggers.
* **D0–D15** — on four-channel instruments, the sixteen digital lines are always listed. A label assigned in the digital chart
  appears next to the channel name (for example `D0 · CLK`). When any digital channel takes part in the pattern, all sixteen
  digital states are written, so values set on the front panel cannot mix with the application's values.
* The analog states are read once when the panel opens; **Refresh** re-reads them. The instrument does not report the digital states, so the application keeps the last written values for the session and shows them again on the next open.
* The pattern trigger is selected with `TRSE PA`; the states themselves are written with `TRPA`.

**Serial**

* **Bus** — **I2C**, **SPI**, **UART**, **CAN2.0** or **LIN**. Each bus shows its sources (SCL/SDA, CLK/MOSI/MISO/CS, RX/TX, CAN H, Source), its condition and the timing or data fields that belong to it.
* Each source can be an analog channel C1–C4 (C1–C2 on a two-channel instrument) or, on four-channel instruments, a digital
  line D0–D15; digital lines show the label assigned in the digital panel (for example `D0 · CLK`). **Analog and digital
  sources cannot be mixed within one bus**; the panel warns and blocks **Apply** while a bus mixes them. The comparator
  threshold of an analog source is not editable in the panel; it keeps the value read from the instrument, or 1.65 V for a
  new source.
* Analog channels used by the bus are switched on automatically when **Apply** writes the configuration: the instrument silently ignores serial source writes for channels that are off. The applied sources are read back and a mismatch is reported.
* Digital sources are written with a threshold token because the firmware requires one; for digital lines the value is ignored and the global logic threshold applies.
* **Enable Decode** (in the **Trigger** group, right of the type buttons) — applies the edited trigger first, copies the applied serial trigger configuration to decode bus 1 of the instrument (`DCPA B1`, `DCPA TR_TO_DC`) and switches the scope's native serial decode on (`DCST ON`). The firmware has no working SCPI command for the decode display: switch it on once in the scope's Decode menu (**Display On**), then it persists. This is the oscilloscope's own decode display, separate from the application decode in [9.6 Protocol Decoding](#96-protocol-decoding).
* The instrument cannot report which serial bus is active; check the front panel if the trigger does not fire.

**Advanced triggers**

* **Advanced…** (in the **Trigger** group, right of the type buttons) opens a dialog for the native pulse, slope, interval, runt, dropout,
  video and window triggers. The normal Edge/Pattern/Serial groups cannot represent these types; when one is active they show a note and
  the advanced dialog edits it.
* **Type** — **Slope** (slew rate), **Pulse** (width), **Interval** (time between edges), **Runt** (pulse that crosses only one level),
  **Dropout** (no edge within a time), **Video** (sync pulse) or **Window** (signal stays inside or outside a voltage band).
* **Source** — CH1–CH4, EX or EX5; on a two-channel instrument CH1, CH2, EX or EX5. The video trigger needs an analog channel.
* **Mode** and **Coupling** work like the edge trigger. **Slope / polarity** selects rising or falling edges; for pulse and runt it
  decides whether positive or negative pulses are counted.
* **Condition** — **<**, **>**, **Within** or **Outside**, with one time for the first two and a lower/upper time for the last two.
  Times from 2 ns to 4.2 s are entered with a unit selector (ns, µs, ms or s).
* **Levels** — pulse, interval and dropout use one level; slope and runt use a **High level** and a **Low level**, and the high level
  must be above the low level. A window trigger uses a **Center** level and a **Height**.
* **Video** — choose the standard (NTSC, PAL, 720P/50, 720P/60, 1080I/50, 1080I/60, 1080P/50, 1080P/60 or CUST) and either
  **Any line** or a specific **Line** and **Field**. Level, slope and coupling are not used for video.
* **Apply** writes the settings and reads them back. The scope rounds times and levels to its own grid, so the displayed values can
  differ slightly from the entered ones. **Refresh** reads the current advanced trigger again; **Close** leaves the scope unchanged.
* The advanced trigger is not shown in the Edge/Pattern/Serial groups. Open **Advanced…** again to read or change it; choosing Edge,
  Pattern or Serial in the panel replaces it.

**Limitations**

* **Noise reject** and **Force trigger** have no SCPI command on this instrument and are not offered.
* The pattern's digital states cannot be read back; after **Apply** the panel notes that they were sent but could not be verified.
* The instrument quantises the trigger level (about 1/50 division) and the hold-off, so the read-back differs slightly from the entered value.

### 9.6 Protocol Decoding

The Digital Panel decodes **I2S, I2C, SPI, UART, CAN 2.0A/B and CAN FD** entirely from the captured digital and analog record; the
oscilloscope itself is not asked to decode. Analog channels are available as CH1–CH4 on four-channel instruments and as
CH1–CH2 on two-channel instruments, with logic levels derived from the middle of their voltage swing. The result is drawn as
a decode strip below the data lanes and summarized in the header's decode chip. Every decode refers to the last acquired
record: after a scope change press **Refresh**, and changing a decode setting re-decodes the current record immediately. The
decode settings are application-only, do not change the oscilloscope and are restored on the next start. On a two-channel
instrument I2C, SPI, UART, CAN and CAN FD are available and the analog lanes are the only signal source; SPI runs as a two-wire bus
with the clock plus MOSI or MISO and no chip select.

**Detection and assignment**

* Select the bus under test with the **Protocol** dropdown. I2S is preselected on four-channel instruments; I2C is preselected
  on two-channel instruments.
* With **Auto detect** switched on, the detector examines the captured signals of the selected protocol, proposes the line assignment and derives the timing settings (for example the I2S slot geometry and word length, the SPI mode or the CAN bit rate). The best candidate is shown with a **confidence** value and an **evidence** list covering properties such as clock frequency, chip-select activity and frame structure.
* Switch **Auto detect** off to assign the protocol lines manually. Each role has its own dropdown that lists the lines carrying data, and a line can only be assigned to one role. **Use detection** copies the current detection into the manual configuration; **Detect now** re-runs the detector without changing the manual assignment.
* The **Details** expander shows the detector's evidence and any decode warnings. Warnings also appear for records that are unsuitable for decoding, for example a constant data line, incomplete frames, a missing chip-select line, decimated timing or a truncated capture.

**I2S**

* Roles: **BCLK** (bit clock), **WS** (word select) and **SD** (serial data).
* Decoded items are the sample words of each slot, labelled **L** or **R** and shown in hexadecimal.
* Settings: word length (Auto, 16, 24 or 32 bit), slots (Both slots, Left only, Right only), format (Philips, PCM short, MSB/left justified, Right justified), MSB edge for PCM short (First edge, Second edge), sampling edge (Rising, Falling) and word-select polarity (Low = left, High = left).
* The decode chip reports the format, the sample rate, the data width and the channel layout (`Stereo`, `Mono L`, `Mono R`).

**I2C**

* Roles: **SCL** (clock) and **SDA** (data).
* Decoded items are the address and data bytes of each transfer: the address with its read/write direction (`R`/`W`), the data bytes in hexadecimal and the acknowledge bits. A missing acknowledge is marked with `!`.
* Settings: address width (Auto, 7 bit, 10 bit).
* The decode chip reports the bus rate and the address width. Warnings cover NACKs, incomplete bytes or addresses, transfers without a STOP condition and decimated timing.

**SPI**

* Roles: **SCLK** (clock), **CS** (chip select), **MOSI** and **MISO**. Without a chip-select line the whole capture is decoded as one transfer.
* Two-wire operation — on a two-channel instrument assign SCLK plus MOSI or MISO; CS is not available. The single data
  line uses the role you assign, so choose MOSI for the controller output and MISO for the peripheral output.
* Decoded items are the words shifted on MOSI and MISO, shown in hexadecimal on separate decode rows.
* Settings: word length (Auto, 8, 16, 24 or 32 bit), mode (Mode 0–3), bit order (MSB first, LSB first) and, when CS is
  assigned, chip-select polarity (Active low, Active high).
* The decode chip reports the clock rate and the data width. Warnings cover short chip-select frames, incomplete words, constant data lines and a truncated capture.

**UART**

* Roles: **RX** and **TX**. Both lines are decoded independently. The direction is not visible in the signal, so the roles only name the lines; a detected line is assigned to RX and a second line is assigned to TX manually.
* Decoded items are the received bytes, shown in hexadecimal with the printable ASCII character when it applies. A parity error is marked with `!`.
* Settings: baud rate (Auto, a standard rate from 110 to 115200 bit/s, or Custom with any rate in bit/s), data bits (5–8), parity (None, Even, Odd), stop bits (1, 1.5, 2), idle level (High (1), Low (0)) and bit order (LSB first, MSB first).
* With **Auto** the decoder measures the bit rate from the pulse widths and snaps it to the closest standard rate. The detector additionally derives the data bits, parity and stop bits from the frame structure.
* The decode chip reports the frame format (for example `8N1`), the baud rate and the data width. Warnings cover frames with an invalid stop bit, parity errors, incomplete frames, decimated timing and an undersampled bit rate.
* The decode strip uses one row for RX and one for TX when both lines carry data. Idle time between frames is normal and is not reported as a gap in the decoded timeline.

**CAN 2.0A and CAN 2.0B**

CAN is a differential, multi-master bus for embedded control. Every node hears every frame; the identifier selects the content,
not the receiver address. The bus has two states: **dominant** (logic 0, differential voltage present, wins arbitration) and
**recessive** (logic 1, no differential voltage, the idle state). A frame starts with a dominant start-of-frame bit, followed by the
arbitration and control fields, 0 to 8 data bytes and the CRC field; it ends with the acknowledge field and the end of frame.
Bit stuffing inserts one opposite bit after five equal bits so the receivers stay synchronised with the transmitter.

**Search and export**

* The **Search** field filters the decoded elements without re-decoding. Every word must occur in the label, the decimal or hexadecimal value,
  a printable ASCII rendering or a frame field. Examples: `0x50`, `ack=false`, `crcOk=true`, `transaction=0`, a UART character such as `H`,
  or a CAN identifier such as `0x123`. Matching elements are highlighted in yellow in the decode strip and the number after the field shows the hit count.
* **CSV**, **Hex dump** and **State table** write the decoded data to `<app working dir>/digital/exports/`. While a search is active only the
  matching elements are exported, and the file name contains `matches`.
* The CSV and state table keep one row per element with start, end and duration timestamps, label, decimal and hex value, bit count and all
  protocol frame fields. The hex dump groups elements of one transaction, transfer or frame on a line and shows the payload bytes with their
  printable ASCII. CAN lines print the payload list from the frame metadata.

**Wiring and thresholds**

* **Single line (one digital input):** connect CAN_H, CAN_L or the RX pin of a CAN transceiver to one digital line and assign it to **CAN**.
  One line carries the complete bit stream; the decoder reads it like a serial line.
* **Differential mode (two digital inputs):** connect CAN_H and CAN_L to two digital lines and assign CAN_H to **CAN** and CAN_L to **CAN L**.
  As soon as CAN L is assigned, the first role is shown as **CAN H**, because it is the CAN_H wire and not the whole bus.
  The decoder combines both lines into one differential signal. Common-mode noise and ground shifts on both wires cancel out, which is more
  robust than a single-ended probe. With **Auto** polarity the decoder tries both assignments and keeps the one whose frames pass the CRC check.
* **Thresholds:** the digital inputs compare against the logic threshold of their group (L8 = D0–D7, H8 = D8–D15, −3 V to +3 V).
  For a 5 V CAN transceiver, CAN_H is about 2.5 V recessive and 3.5 V dominant, so use a custom threshold of about 3.0 V.
  CAN_L is about 2.5 V recessive and 1.5 V dominant; use about 2.0 V. A transceiver RX pin is a 3.3 V or 5 V logic signal and works
  with the TTL preset.
* **Ground:** connect the logic-probe ground to the ground of the CAN transceiver. Without a common reference the levels float and the
  decode fails, especially in differential mode.
* Use lines of different threshold groups when CAN_H and CAN_L need different thresholds (for example D0 in L8 and D8 in H8);
  both lines of one group share one threshold.

**Settings**

| Setting | Meaning |
| --- | --- |
| Protocol | **CAN** selects the CAN 2.0A/B decoder |
| CAN / CAN H | Single line: the bus line (CAN_H, CAN_L or a transceiver RX pin). With CAN L assigned, the role is shown as CAN H. |
| CAN L | Optional second line of the differential pair (CAN_L when CAN is CAN_H) |
| Bit rate | **Auto**, a standard rate or **Custom** (see below) |
| Polarity | Auto, Dominant high or Dominant low (level of the **CAN** line during a dominant bit) |
| Detect now | Re-runs the detector on the current record |
| Use detection | Copies the detected lines, bit rate and polarity into the manual configuration |

* **Bit rate:** Auto, 10, 20, 50, 100, 125, 250, 500 or 800 kbit/s, 1 Mbit/s, or Custom from 10 kbit/s to 1 Mbit/s.
  With **Auto** the decoder measures the bit period from the pulse widths of the record, tries candidate rates and keeps the rate with the
  most CRC-valid frames. A measured rate within 4 % of a standard rate is snapped to that standard rate.
* A wrong bit rate produces plausible-looking but CRC-failing frames; the decoder marks them with `!` and reports the CRC problem.
  Set the rate explicitly when the bus rate is known.
* The record must provide enough samples per bit. Under 10 samples per bit the decode is marginal; under 4 samples per bit it is not attempted.
  Increase the sample rate or select a slower timebase and refresh.

**Frame format**

* **CAN 2.0A (standard):** 11-bit identifier, RTR bit, IDE bit, reserved bit, 4-bit data length code, 0–8 data bytes, 15-bit CRC,
  CRC delimiter, acknowledge slot and delimiter, 7-bit end of frame.
* **CAN 2.0B (extended):** 11-bit base identifier, substitute remote request bit, IDE bit, 18-bit extended identifier, RTR bit,
  two reserved bits, 4-bit data length code, 0–8 data bytes, 15-bit CRC and the same fixed fields.
* Both formats are decoded in the same frame stream; the IDE bit selects the format. The decode chip reports `CAN 2.0A`, `CAN 2.0B` or
  `CAN 2.0A/B` when both occur.
* **Remote frames** set RTR and carry no data field; the data length code requests the length of the answer. They are marked with `R`.
* A data length code above 8 is treated as eight data bytes, as in a classic CAN controller.
* Bit stuffing applies from the start of frame through the CRC sequence. The decoder removes the stuff bits and rejects a frame whose
  sixth equal bit is not the expected stuff bit. The fixed fields at the end of the frame are not stuffed.

**Checks and error handling**

* The decoder computes the CRC-15 (polynomial 0x4599) over the start of frame, arbitration, control and data fields and compares it with
  the received CRC sequence. A mismatch marks the frame with `!` and reports a CRC warning.
* It checks that the CRC delimiter, acknowledge delimiter and all seven end-of-frame bits are recessive. A dominant bit in these fields
  means an error or overload frame; the frame is rejected.
* The acknowledge slot is reported as acknowledged or not acknowledged. A capture of a single transmitting node often shows an
  unacknowledged slot because no other node drives the acknowledge bit; this is normal.
* Messages are decoded from the transferred record, not from the visible window. A trigger that cuts off the start or end of a frame,
  a too short record or a decimated transfer can hide or reject frames.

**Display**

* The decode strip shows one **CAN** row. A badge contains the identifier and the data, for example `0x123 [2] 11 22` or
  `0x18DAF110 [3] 01 02 03`; a remote frame is `0x321 R [2]` and a CRC error adds `!`.
* Standard and data frames are green, remote frames orange and CRC errors orange-red. Hover a badge to see the full label and the
  identifier width (11 or 29 bit).
* The header chip shows the frame format and the bit rate, for example `CAN 2.0A/B · 500 kbit/s`. The tooltip lists the lines,
  the polarity, the confidence and the detector evidence.
* The AI assistant receives the same frames with identifier, data bytes, remote flag, CRC result and acknowledge state.

**Report**

* The PDF report lists the CAN settings (bit rate, polarity and single-line or differential), the channels, the number of standard,
  extended and remote frames, and the CRC errors.
* The decoded-element table contains the label, the identifier as value, the identifier width and the frame type
  (`Standard Data`, `Extended Data`, `Standard Remote`, `Extended Remote`, `CRC error`, `no ACK`).
* Idle time between CAN frames is normal and is not reported as a gap in the decoded timeline.

**Troubleshooting**

* **No frame is decoded** — check the threshold between the two bus levels, the probe ground, the selected line, the polarity and the
  bit rate; the record must contain at least one complete frame. A frame cut by the record boundary is truncated, not faulty.
* **Frames are shown with `!`** — the bit rate does not match the bus, the two lines are swapped in differential mode, a threshold lies
  too close to a bus level, or the bus is noisy or not terminated.
* **Only some frames are decoded** — the trigger position cuts frames, the record is too short, or error frames and arbitration losses
  removed frames; increase the record length.
* **Differential mode finds nothing** — CAN L is assigned to the same line as CAN, the two lines are not complementary, or the threshold
  of one group is wrong; check both groups and increase the sample rate.
* **A line looks constant** — the digital threshold is above both CAN_H levels or below both CAN_L levels; set a custom threshold and
  check the levels with an analog channel.

**Limits**

* The CAN 2.0 decoder handles classic CAN 2.0A/B only; use the separate **CAN FD** decoder for FD traffic. CAN XL is not decoded.
* One CAN bus per decoder assignment. For a second bus, use another capture or switch the protocol.
* The decoder requires a complete frame; a record that starts or ends in the middle of a frame loses that frame. Such a frame is truncated by the capture window, not a protocol fault.
* Differential mode needs both lines on digital inputs with a suitable threshold; it does not use the analog channels.

**CAN FD (ISO 11898-1:2015)**

CAN FD keeps the CAN 2.0 arbitration and error behaviour but adds a flexible data phase: the arbitration phase runs at the nominal bit
rate, and a frame can switch to a higher data bit rate for the control, data and CRC fields. The FDF bit marks an FD frame, BRS marks
the switch and ESI reports the error state. FD frames carry up to 64 data bytes, use a stuff count and CRC-17 or CRC-21, and use fixed
stuff bits in the CRC field. Classical and FD frames can be decoded from the same record.

* **Input modes:** connect CAN_H and CAN_L to two analog channels and assign them to **CAN H** and **CAN L** for the differential mode,
  or connect a single wire (CAN_H, CAN_L or the transceiver RX pin) to one channel for the single-ended mode. Digital lines work as
  well. The decoder finds the thresholds automatically from the two signal levels; choose **Level → Manual** to set one yourself.
* **Bit rates:** set the nominal rate (arbitration, default 500 kbit/s), the data rate (default 2 Mbit/s) and both sample points
  (default 80 % and 75 %). BRS frames switch at the BRS sample point and back at the CRC delimiter. With BRS=0 the whole FD frame
  runs at the nominal rate.
* **Settings:** Input (Auto, Single ended, Differential), Nominal and Data bit rate, SP nom (sample point nominal), SP data (sample
  point data), Polarity, Level (Automatic, Manual), Deskew with interpolation and CRC (ISO 11898-1:2015 or the experimental
  Bosch 2012 variant).
* **Deskew:** a differential pair can be skewed by unequal probe cables. Enter the CAN_L delay in samples or nanoseconds;
  interpolation keeps the delay accurate at fractions of a sample.
* **Plausibility:** the decoder warns when the signal hub is too small, when CAN_H and CAN_L appear swapped, when the common-mode level
  deviates strongly from 2.5 V, or when fewer than 10 samples per data bit are available (20 are recommended).
* **Checks:** the decoder checks the FD form rules (dominant RRS and res), dynamic and fixed stuffing, the stuff count and its parity,
  CRC-17/CRC-21, the delimiters, ACK and the end of frame. A frame error aborts the frame and decoding continues at the next bus idle.
* **Display:** the CAN FD row shows the format, BRS and the payload. FD frames are blue, classic frames green, error frames orange-red
  and incomplete frames grey. Hover a badge for the full label and the field boundaries; the header chip shows both bit rates.
* **Limits:** no TDC, CAN XL or live streaming; the decoder is passive. Auto detect is not available for CAN FD; select it manually.
  The analog transfer is limited to 50,000 points per channel, so long records at high data rates can be undersampled. The Non-ISO
  (Bosch 2012) mode is experimental and off by default. CRC-21 and the physical fixed-stuff placement still need real reference frames.

**Reading the decode**

* Badge widths follow the decoded item's time span; hover a badge to highlight it and show the value and bit width. Hovering a data lane also appends the decoded value at the pointer position to the period measurement.
* The decode strip uses one row per protocol; SPI uses a separate row for MOSI and MISO.
* The record is a finite time window. A signal or frame that starts before or ends after the window is truncated; it is not a protocol fault.
  The Digital Panel and the AI assistant mark such lines as truncated at the start or end. Re-acquire with a longer timebase/record or a different
  trigger position to see the complete activity.
* Decoding runs on the transferred record, not only on the visible window. If the bus clock is too fast for the scope's sample rate, the decode can be incomplete or inaccurate; increase the sample rate or timebase and refresh.

**Capturing a single protocol message**
For capturing e.g. SPI data you can use the pattern trigger. For SPI set the CS data line trigger (e.g. D1) to LOW and logic to AND. If CS goes LOW the trigger fires and the data stream is captured. This also works with the 4 analog inputs.

### 9.7 Digital Panel AI Assistant

The **AI Agent** button at the far right of the Digital Panel header (sparkle icon, after **Refresh**) opens the Digital Panel AI assistant. The assistant works on the panel described in [9. Digital Panel](#9-digital-panel). The chat overlay is twice as wide as the digital control sidebar (600 px), is anchored at the right edge of the side panel and slides in from the right over the chart and the side panel; it slides out again with the same animation as the Control Panel assistant. The trash button clears the transcript and the AI session; the close button collapses the chat and keeps the conversation.

The assistant is a protocol and timing specialist for logic-analyzer work. It answers questions about the current acquisition
from the data lines and helps with protocol troubleshooting. For questions about the Digital Panel controls themselves, it
consults the integrated Help agent, which answers from this manual. On a two-channel instrument the assistant works
analog-only: it analyzes CH1 and CH2 and the I2C, SPI, UART, CAN or CAN FD decode, and it does not offer digital mode,
digital line or threshold changes.

* **Line overview and labels** — which lines D0–D15 carry data, the user-assigned label of each line, edge counts, frequency, period, duty cycle and the logic thresholds.
* **Signal relationships** — the level of the data and chip-select lines at every edge of a reference clock, including the distance to the nearest target edge.
* **Protocol decode** — the I2S, I2C, SPI, UART, CAN 2.0A/B or CAN FD decode of the current acquisition with roles,
  settings, frame count, frame rate, decoded values and warnings.
* **Timing measurements** — edge times, the offset between two edges on different lines, signed edge-delay statistics (mean, minimum, maximum, standard deviation, B-before-A/B-after-A) for signal-delay and runtime analysis, pulse widths and periods.

It also helps with test setup: logic family and threshold, probe grounding, sample rate and timebase, and the expected idle levels of each protocol. Address a line by its Dn name, its label or its protocol role (SCLK, CS, MOSI, MISO, BCLK, WS, SD, RX, TX, CAN, CAN H, CAN L); a protocol role is resolved through the current decode assignment. When an edge measurement returns no edges, the assistant reports the line's transition count, the acquisition time range and the lines that carry activity so a wrong line name or an unsuitable time window is visible.

Example questions:
* “Check the I2C traffic on D0 and D1.”
* “Why is the SPI data shifted by one bit?”
* “Measure the BCLK-to-SDATA delay.”
* “Is CS active during the whole transfer?”
* “Which line carries the I2S word clock?”

On a two-channel instrument, name CH1 and CH2 instead of the digital lines in these examples.

Every answer is based on the last digital acquisition. After a scope change the record is stale until **Refresh** is pressed; the assistant asks you to refresh or offers the change. If a clock or data line is constant while the chip select shows activity, the assistant treats the record as possibly incomplete and suggests re-acquiring with the trigger on the CS edge before blaming the line or probe.

The assistant has access to the SCPI instrument agent. Read-only queries are executed immediately. **Every setting change that
exists on the instrument — digital mode, line display, logic family or threshold on four-channel instruments, timebase,
trigger, acquisition mode or autoset — is proposed first and requires an explicit confirmation in the chat.** After a
confirmed change the assistant verifies the value and the Digital Panel refreshes the record. Application-only settings, such
as the protocol assignment, line labels, lane positions, bus display and time markers, cannot be changed by the assistant; it
points you to the corresponding control instead.

---

## 10. Control Panel

The Control Panel provides a virtual representation of the oscilloscope's physical front panel,  
allowing remote operation of the device.  
Click the **Control** button in the top toolbar to open it — the current oscilloscope screen is captured and displayed with interactive control overlays.  
After each command, the screen is automatically refreshed.

The panel is divided into two main areas: the **Screen Display** on the left and the **Control Sidebar** on the right.  
When the device is offline, an "OFFLINE" overlay is shown over the control sidebar; the AI assistant button remains usable.

### 10.1 Screen Display

The left portion shows the live oscilloscope screen as a captured image. Below the screen, a row of soft keys mirrors the physical soft keys on the oscilloscope:

| Soft Key | Function |
|:---------|:---------|
| **M1 – M6** | Context-sensitive soft keys matching the on-screen labels |
| **Menu** | Opens the oscilloscope's main menu (round button, rightmost) |

Click a soft key to activate the corresponding on-screen function. The soft keys update automatically after each screen refresh, reflecting the oscilloscope's current menu state.

On four-channel instruments connected over the network, a **Live** toggle appears next to the automatic screen capture toggle below the screen.
It streams the display from the oscilloscope and updates continuously.
While Live is active, automatic screen capture is disabled and no screenshots are fetched after SCPI commands.

The live screen is not available over USB connections or on two-channel models.

The **Timelapse** button (clock icon) sits in the bottom bar of the Control Sidebar, next to the automatic screen capture toggle, and starts or stops a timelapse run (see [8.13 Timelapse](#813-timelapse)). The same dialog lists saved runs for playback and deletion.

#### Brightness and Contrast

Right-click the displayed screen — the captured image or the live screen — to open the **Display Adjust** panel.
The panel contains two sliders that only affect the display in SDS-Remote; the oscilloscope itself and saved reports are not changed:

| Slider | Range | Default |
|:-------|:------|:--------|
| **Brightness** | −100 % to +100 % | 0 % |
| **Contrast** | 50 % to 200 % | 100 % |

The screen updates immediately while a slider is moved.
**Save** stores the settings in `screen.json` in the `preferences/` subdirectory of the application working directory (see [14. Application Directory](#14-application-directory)) and applies them the next time SDS-Remote starts.
**Cancel**, the close button, the Escape key or a click outside the panel restores the values that were active when the panel was opened. **Reset** returns both sliders to their defaults. Drag the panel header to reposition it.

### 10.2 Control Sidebar

The right side of the panel contains the virtual controls, organized into functional groups.  
All buttons and knobs are disabled when the device is offline or when the application is busy processing a previous command.

#### Intensity Adjust

A rotary knob at the top-left of the control area for adjusting the oscilloscope's display intensity (brightness).

#### Menu Grid

| Button | Action |
|:-------|:-------|
| **Cursors** | Opens the cursor measurement menu |
| **Acquire** | Opens the acquisition mode settings |
| **Save/Recall** | Opens save/recall file operations |
| **Measure** | Opens the automatic measurement menu |
| **Clear Sweeps** | Clears accumulated waveform sweeps |
| **Utility** | Opens the utility/system menu |
| **Default** | Resets the oscilloscope to default settings (cyan) |
| **Display/Persist** | Opens display and persistence settings |
| **Print** | Triggers a print/screenshot action |

On **four-channel instruments**, an additional navigation row appears below the menu grid with **Navigate**, **Arrow Left**, **Square** and **Arrow Right**.  
The Horizontal section also shows **Search**, and the Trigger section shows **Digital**.  

#### Vertical Buttons

A column of four buttons to the right of the menu grid:

| Button | Action |
|:-------|:-------|
| **History** | Opens the waveform history browser |
| **Decode** | Opens the serial decode menu |
| **Run/Stop** | Toggles between running and stopped acquisition |
| **Auto Setup** | Automatically configures the oscilloscope for the input signal (blue) |

### 10.3 Vertical Controls (CH1 / CH2)

Each channel has an independent set of controls in the **Vertical** section:

| Control | Description |
|:--------|:------------|
| **V/div Knob** (top) | Adjusts the vertical scale (volts per division). Labeled "V ↔ mV". |
| **Math / Ref Button** | CH1: Opens the Math (FFT) menu. CH2: Opens the Reference waveform menu. |
| **CH1 / CH2 Button** | Toggles the channel on or off. CH1 is yellow, CH2 is magenta. |
| **Position Knob** (bottom) | Adjusts the vertical position (offset) of the waveform. |

Clicking a channel button while the **[Acquire Waveform](#8-waveform-analysis)** panel is also active toggles channel visibility in both the waveform chart and the Control Panel,  
keeping them synchronized.

### 10.4 Horizontal Controls

The **Horizontal** section contains controls for the time base:

| Control | Description |
|:--------|:------------|
| **Time/div Knob** | Adjusts the horizontal scale (seconds per division). Labeled "s ↔ ns". |
| **Roll Button** | Toggles Roll mode for slow timebase settings. |
| **Position Knob** | Adjusts the horizontal trigger position. |

### 10.5 Trigger Controls

The **Trigger** section provides four trigger mode buttons and a level knob:

| Control | Description |
|:--------|:------------|
| **Setup** | Opens the trigger configuration menu. |
| **Auto** | Sets the trigger mode to Auto (free-running when no trigger). |
| **Normal** | Sets the trigger mode to Normal (waits for trigger event). |
| **Single** | Arms a single acquisition on the next trigger event. |
| **Level Knob** | Adjusts the trigger threshold level. |

### 10.6 Knob Interaction

Virtual knobs support these interaction modes:

* **Zone drag** — Press the left mouse button on or near a knob and move the mouse. The drag area is divided into three zones of half the knob size each. Moving into the first, second or third zone previews a 30°, 60° or 90° rotation; releasing the button sends exactly one, two or three knob commands. Dragging left or up turns the knob clockwise, dragging right or down turns it counter-clockwise; a horizontal drag started above the knob center or a vertical drag started right of the center is inverted. The rotation stays after release.
* **Arrow buttons** — The up and down buttons next to a knob send one knob step per click.
* **Tap** — Click a knob without dragging to set a specific value. This executes the knob specific tap function.

### 10.7 Event Processing

To prevent command collisions, the Control Panel enforces a single-command-at-a-time lock:

* When a button or knob action is triggered, all controls are temporarily disabled.
* The command is processed, the screen is refreshed, and a brief cooldown period elapses before controls are re-enabled.
* This ensures reliable operation even during rapid interaction.

### 10.8 Macro Recording Integration

While the **[Macro Recorder](#7-macro-recorder)** is recording, every button press and knob adjustment in the Control Panel is automatically captured as a SCPI command line in the macro script.  
This allows you to build automation sequences by simply operating the virtual front panel normally.

### 10.9 Saving Screenshots

Press the **Save** button in the top toolbar while the Control Panel is active to save the current oscilloscope screen as a PDF report.  
The report contains the screenshot, the capture time, the device (name, serial number, firmware, connection), the acquisition settings (timebase, trigger delay) and the channel settings (state, coupling, bandwidth limit, probe attenuation, V/div, offset).  
The PDF is stored in the `screenshots/reports/` subdirectory of the application working directory.

The **View Reports** icon button at the top right of the Control Panel opens the saved screenshot reports, newest first.  
Click a report to open it in your PDF viewer. Click the trash icon next to a report and confirm with **Delete** to remove it.  
The button is disabled while no screenshot report exists and stays usable while the oscilloscope is offline.

### 10.10 AI Assistant

The Control Panel has its own AI assistant. The **AI Agent** button at the bottom-left of the control sidebar — at the same height as the automatic screenshot toggle — opens a chat overlay that covers the control sidebar. The close button in the overlay header collapses it again; the conversation is kept while the Control Panel remains open. The trash button in the overlay header clears the transcript and the AI session, so the next question starts without the previous turns.

Describe the desired setup in plain language, for example:

* "Set channel 1 to 200 mV per division with an offset of 0.2 V, then do an autoset."
* "Give me the frequency on channel 3 and the RMS voltage."
* "Why is the signal on CH1 so noisy? Suggest better settings."

The assistant can set channel, timebase and trigger values, run Auto Setup, and read live measurements. It can also use the Control Panel's
non-destructive buttons, menus and softkeys. The destructive front-panel controls — Default, Auto Setup, Run/Stop, the trigger mode keys, the
channel on/off keys and the channel voltage/position knobs — are not available through the assistant; use the Control Panel directly for those.
The assistant asks a clarifying question when a channel, value or unit is missing, and reports results in plain language without SCPI commands
or raw device responses.

The capture commands `record`, `update` and `snapshot` fetch a fresh screenshot of the current oscilloscope display without a model round trip ([4.2 AI Chat Interface](#42-ai-chat-interface)). The assistant can also read the current waveform summary to explain measurement values and suggest better settings.

---

## 11. Bode Plot

The **Bode Plot** measures the frequency response of a device under test (DUT).
The configured signal generator sweeps the frequency.
The oscilloscope measures the RMS voltages at the DUT input and output and, optionally, the phase.
The application plots the gain in dB and the phase in degrees against a shared frequency axis.

### 11.1 Prerequisites

* The oscilloscope is connected and the status bar shows `ONLINE`.
* A supported signal generator is selected in **Settings → Signal Generator** (see [3.6 Signal Generator](#36-signal-generator)):
  * **JDS6600** — JOY-IT/Juntek JDS6600 and JDS6600-Lite
  * **FY6900** — FeelElec FY6900 series
  * **No Signal Generator** disables the Bode function.
* The generator is detected.
* Wiring:
  * Generator output → DUT input.
  * DUT output → oscilloscope **CH2** (Vout).
  * Oscilloscope **CH1** → generator output / DUT input (Vin).
  * Generator and oscilloscope share a common ground.
* The generator's serial port is accessible:
  * Linux: the user is a member of the `dialout` group.
  * Windows: the CH340 USB-serial driver is installed.
* The desired frequency range and amplitude are within the limits of the detected model (see [11.2 Signal Generators and Model Limits](#112-signal-generators-and-model-limits)).  
  The configuration form shows the active limits.

> **Note:** The Bode button is unavailable while a macro is playing or a waveform acquisition is running.

### 11.2 Signal Generators and Model Limits

| Model | Sine | Square | Triangle / pulse / other |
|:------|-----:|-------:|-------------------------:|
| JDS6600-LITE | 15 MHz | 15 MHz | 6 MHz |
| JDS6600 | 60 MHz | 15 MHz | 6 MHz |
| FY6900-20M | 20 MHz | 15 MHz | 10 MHz |
| FY6900-30M | 30 MHz | 25 MHz | 10 MHz |
| FY6900-50M | 50 MHz | 25 MHz | 10 MHz |
| FY6900-60M | 60 MHz | 25 MHz | 10 MHz |
| FY6900-100M | 100 MHz | 25 MHz | 10 MHz |

Amplitude and DC-offset limits:

| Generator | Amplitude | DC offset |
|:----------|:----------|:----------|
| JDS6600 / JDS6600-LITE | 20 Vpp below 10 MHz, 10 Vpp at/above 10 MHz | ±9.99 V |
| FY6900 | 24 Vpp up to 5 MHz, 20 Vpp up to 10 MHz, 10 Vpp up to 20 MHz, 5 Vpp above 20 MHz | ±12 V up to 20 MHz, ±2.5 V above 20 MHz |

Generator-specific notes:

* Arbitrary waveforms cannot be used for a Bode sweep.

The phase and duty-cycle behavior of both generator families is described in [17.6 Family-Specific Behavior](#176-family-specific-behavior).

### 11.3 Opening the Bode Plot

1. Connect the oscilloscope and wait for `ONLINE`.
2. Select the generator in **Settings → Signal Generator** and save the configuration.
3. Wait until the generator is detected.
4. Click **Bode** in the top toolbar. The Bode Plot panel opens with the configuration form.

The Bode panel is not available when no generator is configured or no generator is detected.

### 11.4 Configuring a Sweep

| Field | Description |
|:------|:------------|
| Report Name | Optional name (max. 150 characters) for the saved report. |
| Analysis mode | **Auto** (default), **Time domain** or **Frequency analysis**. &#10;**Auto** selects frequency analysis when THD, THD+N, SNR or SINAD is measured; otherwise the time domain is used. &#10;Frequency analysis records at least 80 signal periods per point, like the Frequency-Analysis button in the Wave Tools panel; the time domain uses about four periods. |
| Start / Stop | Frequency range; choose Hz, kHz or MHz per field. |
| Points | Number of sweep points (2–50). |
| Amplitude | Generator output in Vpp; limited by the model and frequency. |
| Offset | Generator DC offset; limited by the model and frequency. |
| Settle (ms) | Extra settling time per point; the application enforces at least three periods and 800 ms and caps the value at 5 s. |
| Spacing | Logarithmic (default) or linear frequency spacing. |
| Generator output | Signal generator output used by the sweep: **CH1** (default) or **CH2**. Only the selected output is configured and switched on; the other output keeps its state. On the FY6900, CH2 does not offer Adj-Pulse; switching to CH2 falls back to a waveform the auxiliary output supports. |
| Waveform | Sweep waveform (sine, square, triangle, pulse, …). |
| Vin channel | Oscilloscope channel connected to the DUT input (default CH1). |
| Vout channel | Oscilloscope channel connected to the DUT output (default CH2). |
| Measure phase | Enables phase measurement in addition to gain. |
| Outputs off after sweep | When enabled (default), both generator outputs are switched off after completion, failure or cancellation. &#10;Turn it off to leave the generator output running at the last sweep frequency. |

The form shows the active model limits below the waveform field, for example:

`Model FY6900-60M: Sine up to 60 MHz · amplitude up to 24 Vpp · offset ±12 V`

**START SWEEP** is disabled while the configuration is invalid. The reason is displayed above the button, for example when the stop frequency exceeds the limit for the detected model and selected waveform.

At the bottom of the form, a short note summarizes what a Bode frequency sweep is used for: it measures how a circuit responds across frequency (gain, bandwidth, resonance and phase) and helps to verify filters, amplifiers, speakers and control loops.

### 11.5 Running a Sweep

1. Verify the wiring and the DUT.
2. Configure the frequency range, waveform, amplitude, offset and channels.
3. Click **START SWEEP**.
4. The generator output is enabled. The oscilloscope is prepared (including automatic vertical scaling) and each point is measured after the settling time.
5. The gain and, when enabled, the phase are calculated for each point; the plots update as the sweep progresses.
6. **STOP** cancels the sweep.

During the sweep, generator detection is paused and the Signal Generator Window cannot change settings.  
Points with no usable measurement (Vin/Vout below 5 mV RMS, out-of-range values or an unstable input) are retried and, if they remain invalid, left out of the plot instead of appearing as spikes.

**Amplitude sweep note:** Depending on the oscilloscope model and firmware, an amplitude sweep may be faulty. Check the measured input values in the plot and in the report.

### 11.6 Reading the Results

* The **gain plot** shows `20 · log10(Vout / Vin)` in dB.
* The **phase plot** shows the phase in degrees. The oscilloscope measures the input relative to the output, so the displayed sign is corrected for the usual generator → DUT → scope wiring.
* Both plots share the same logarithmic frequency axis.
* The sweep progress and the current/last point are shown above the plots. After a sweep, **NEW** returns to the configuration form.

**Automatic Analysis**

When valid gain points are available, the panel below the plots and the gain chart show:

* **Peak** — highest gain and its frequency.
* **−3 dB** — upper roll-off frequency (interpolated on the logarithmic frequency axis, relative to the peak gain).
* **Bandwidth** and **Q factor** — when the curve also has a lower −3 dB crossing (resonant/band-pass response). `Q = peak frequency / bandwidth`.
* **0 dB** — first frequency where the gain crosses 0 dB.
* Dashed markers with labels in the gain plot at the peak, −3 dB and 0 dB frequencies.
* Notes explain values that cannot be determined (for example no −3 dB crossing or a gain that never reaches 0 dB).

### 11.7 Reports and CSV

The **Save** action in the top toolbar captures the Bode Plot and writes a PDF report to `bode/reports/`.  
The report contains the plot, the report name, the sweep configuration, a **Measurement Results** summary and a **Measurement Points** table with one row per measured point. Each row shows the point's values, whether it is valid and its diagnostic note; a frequency sweep includes the frequency, Vin/Vout RMS, gain and, when enabled, phase, while an amplitude sweep includes the generator amplitude, gain, Vin/Vout Vpp and Vrms, and Vpp/Vrms. In every numeric column the maximum value is shown in green and the minimum value in red; cells of invalid points stay uncoloured. Frequency sweeps additionally contain an **Analysis** table with peak, −3 dB, bandwidth, Q factor and 0 dB crossover. When **Save CSV data** is enabled in the Settings, the sweep points are additionally written as CSV to `bode/csv/`.  
The generator identity (for example `FeelElec,FY6900-60M`) and the oscilloscope name are included.

The **View Reports** icon button in the Bode Plot header opens the saved Bode reports, newest first.  
Click a report to open it in your PDF viewer. Click the trash icon next to a report and confirm with **Delete** to remove it.  
The button is disabled while no Bode report exists.

### 11.8 Troubleshooting

* **Bode button is missing** — the oscilloscope is offline, no generator is configured, the generator was not detected, or a macro is playing.
* **START SWEEP is disabled** — the configuration is invalid; read the message below the fields.  
  A common cause is a stop frequency above the limit of the detected model and selected waveform.
* **Frequency write failed** — the generator did not confirm the frequency. Check the serial (USB) connection and the model limits.
* **No or unstable gain/phase** — increase the amplitude or settling time, reduce the frequency range, and verify that the oscilloscope inputs are not clipped.  
  Below about 5 mV RMS the point is omitted; below 1 mV Vin the gain is not valid.
* **Generator output stays on** — if the application was interrupted, switch the outputs off in the Signal Generator Window (default Ctrl+Shift+J) or on the device.
* **Serial (USB) port cannot be opened** — see the serial port prerequisites in [11.1 Prerequisites](#111-prerequisites).

---

## 12. Engineering Calculator (Ctrl+R)

The Engineering Calculator is a separate window for electronics, measurement, audio, DSP, embedded and RF calculations.

Open it with **Ctrl+R** or the shortcut configured in [3.9 Calculator Shortcut](#39-calculator-shortcut).
There is no toolbar button.
The window opens in the center of the main SDS-Remote window.
Pressing the shortcut again re-centers and focuses the existing calculator window.
The calculator is independent of the oscilloscope connection.

All calculator functions work without AI.
The **Component value codes** button (book icon) in the title bar opens reference charts for resistor and capacitor color codes, inductor value codes and inductor color-dot markings. The dialog has one tab per chart; scroll to zoom into a chart and drag to pan.

### 12.1 Display and Keypad

**Entering a calculation**

1. Click the expression field or press a keypad key.
2. Type an expression such as `2 mA * 10 kΩ`.
3. Press `Enter` or click `=`.

The large line shows the result, for example `20 V`.
The line below shows the normalized expression, stored or used variables and the physical dimension when applicable.

The small icons above the expression field provide undo, redo, previous/next calculation, paste and copy result.
Deleting the complete expression removes a displayed error message.

The top keypad row controls the operating modes:

| Key | Action |
|:----|:-------|
| `SHIFT` | Applies the amber secondary function printed above the keys |
| `INV` | Applies the inverse or hyperbolic alternative; mutually exclusive with SHIFT |
| `DEG` / `RAD` / `GRAD` | Cycles the angle unit for plain numbers: degrees → radians → gradians |
| `AUTO` / `ENG` / `FIXED` / `SCI` | Cycles the number format: Auto → Engineering → Fixed-point → Scientific. &#10;Fixed-point uses the decimal places from the calculator settings |
| `DEC` / `HEX` / `OCT` / `BIN` | Cycles the integer display base; the extra row provides `0x`, `0b`, `0o` and `A`–`F` |
| `CLR` | Clears the expression and the result |

Common keys:

| Key | Primary | SHIFT | INV |
|:----|:--------|:------|:----|
| `sin` / `cos` / `tan` | `sin(`, … | `asin(`, … | `sinh(`, … |
| `ln` | `ln(` | `exp(` | `log2(` |
| `log` | `log10(` | `10^(` | `log(` |
| `exp` | `exp(` | `e^(` | `pi` |
| `xʸ` | `^` | `^(1/` | `^2` |
| `√` | `sqrt(` | `cbrt(` | `√(` |
| `x²` | `^2` | `^3` | `^(1/2)` |
| `1/x` | `1/(` | `%` | `ppm` |
| `n!` | `!` | `gamma(` | `comb(` |
| `ABS` | `abs(` | `mag(` | `arg(` |
| `mod`, `∠`, `j`, `°`, `%` | Insert the corresponding operator or unit | — | — |
| `STO` / `RCL` | Store the current result in a variable / recall a variable | — | — |
| `UNIT` / `CONV` | Unit picker with Greek unit symbols (`µ`, `μ`, `Ω`, `°`, `Å`) / unit conversion dialog | — | — |
| `HIST` / `VAR` / `FORM` / `PROG` | Switch the side panel to history, variables, formulas or programs | — | — |
| `FAV` | List favorites | — | — |
| `ANS` | Insert the previous result | — | — |
| `±` | Toggle the sign of the selection or insert a minus | — | — |
| `=` | Evaluate | — | — |
| `⌫` | Delete the selection or the character before the cursor | — | — |

### 12.2 Expression Syntax

Expressions are parsed by the calculator and never executed as code.
Spaces are optional: `2mA*10kΩ` and `2 mA * 10 kΩ` produce the same result.
Use a decimal point for fractional values; `1.5` is valid, while `1,5` is rejected.
Commas separate the arguments of a function or the elements of a vector.

| Form | Example | Result |
|:-----|:--------|:-------|
| Multiplication and division before addition and subtraction | `2 + 3 * 4` | `14` |
| Parentheses | `(2 + 3) * 4` | `20` |
| Power is right-associative and binds before unary minus | `2^3^2`, `-2^2` | `512`, `-4` |
| Implicit multiplication | `2(3 + 4)`, `2π` | `14`, `6.2831853072` |
| Implicit multiplication binds tighter than `/` | `x = 3; 1/2x` | `0.1666666667` |
| Factorial | `5!` | `120` |
| Percent | `200 * 50%` | `100` |
| Vector and matrix | `[1, 2, 3]`, `[[1, 2], [3, 4]]` | `[1, 2, 3]` |
| Index (1-based) | `[10, 20, 30][2]` | `20` |
| Assignment | `R1 = 10 kΩ` | `10 kΩ`; stores `R1` |
| Function definition | `f(x) = x^2 + 1`, then `f(3)` | `10` |
| Several statements | `R1 = 10 kΩ; C1 = 100 nF; 1/(2*pi*R1*C1)` | `159.1549430919 Hz` |
| Conversion | `230 mV to V`, `to(20 dBm, W)` | `0.23 V`, `0.1 W` |

Use a semicolon to separate statements in the expression field.
Programs may also use one statement per line.

The selected angle mode applies to plain numbers:

* In `DEG`, `sin(30)` returns `0.5`.
* In `RAD`, `sin(30)` returns `-0.9880316241`; use `sin(30°)` for an angle that is explicitly in degrees.
* In `GRAD`, `sin(30)` returns `0.4539904997`.

### 12.3 Units, Prefixes and Levels

Values carry an SI dimension.
Adding or comparing incompatible dimensions produces a dimension error; multiplication and division combine units.

| Task | Input | Result |
|:-----|:------|:-------|
| Current from voltage and resistance | `230 mV / 10 kΩ` | `23 µA` |
| RC time constant | `4.7 kΩ * 2.2 µF` | `10.34 ms` |
| Ohm's law | `3.3 V / 220 Ω` | `15 mA` |
| RC cutoff frequency | `1/(2*pi*10 kΩ*100 nF)` | `159.1549430919 Hz` |
| Temperature conversion | `25 °C to °F` | `77 °F` |
| Energy conversion | `1 kWh to J` | `3600000 J` |

Write prefixes directly before the unit: `mV`, `µF`, `kΩ`, `MHz`.
Prefixes are case-sensitive: `m` means milli and `M` means mega; `s` means seconds and `S` means siemens.

A bare `k` after a number means 1000, so `10k` is `10000`.
A bare `m` means meters, so `10m` is ten meters; write `10 mm` for millimeters.

The `UNIT` key opens the unit picker, including the Greek symbols `µ`, `μ`, `Ω`, `°` and `Å`.
The `CONV` key opens the conversion dialog.

Logarithmic units use fixed references:

* `dBm` (1 mW power), `dBW` (1 W power), `dBV` (1 V RMS), `dBu` (0.775 V RMS), `dBµV` (1 µV RMS), `dBSPL` (20 µPa).
* `dBFS` is an amplitude ratio relative to digital full scale. Converting it to volts requires a full-scale reference: `dbfs_to_vrms(level, full_scale)`.
* `dBi` and `dBd` are antenna gains; `0 dBd = 2.15 dBi`.

Level arithmetic follows physical rules:

```text
20 dBm + 3 dB      = 23 dBm    level plus gain
20 dBm - 3 dB      = 17 dBm    level minus gain
20 dBm - 5 dBm     = 15 dB     ratio of two levels
3 dB + 3 dB        = 6 dB      cascaded logarithmic gains
20 dBm + 20 dBm    → dimension error (two absolute levels)
```

### 12.4 Complex Numbers

Use `j` for the imaginary unit.
`∠` enters a polar angle; the angle uses the current DEG/RAD/GRAD mode unless it carries a unit.

| Input | Result |
|:------|:-------|
| `(50 + j25) Ω` | `(50 + j25) Ω` |
| `75∠30° Ω` | `75∠30° Ω` |
| `polar(50 + j25)` | `55.9016994375∠26.5650511771°` |
| `rect(polar(3 + j4))` | `3 + j4` |
| `abs(3 + j4)` | `5` |
| `arg(3 + j4)` | `53.1301023542` |

The functions `conj(z)`, `re(z)` and `im(z)` return the conjugate, real part and imaginary part.
Complex trigonometric functions use radians.
Impedance, reflection coefficient, VSWR, return loss and mismatch loss are also available through the formula library.

### 12.5 Variables, Functions and Programs

#### Variables

Store a value in one of three ways:

* Type an assignment such as `R1 = 10 kΩ` and press `Enter`.
* Evaluate a value, press `STO` and enter a name in the **Store variable** dialog.
* Open the **Variables** tab, click **Add** and enter a name and expression.

Use `RCL` to insert a stored variable into the expression.
The **Variables** tab lists all stored variables.
**Clear** removes all stored variables after confirmation; user functions and the calculation history are kept.

```text
R1 = 10 kΩ
C1 = 100 nF
FC = 1 / (2*pi*R1*C1)
FC
```

The result is `159.1549430919 Hz`.

#### User Functions

Define a function with an assignment and call it in later expressions:

```text
f(x) = x^2 + 1
f(3)
```

The result is `10`.
Functions can be defined only at the top level of a program.
Delete a function in the **Variables** tab.

#### Programs

Open the **Programs** tab and enter a multi-line program.
Press **Run** to execute it.
The result of the last statement is shown in the display, and assignments remain available as variables.

```text
R1 = 10 kΩ
C1 = 100 nF
fc = 1/(2*pi*R1*C1)
fc
```

The result is `159.1549430919 Hz`.

Values can be supplied in the program itself, as above, or stored before **Run** in the expression field.
For example, store `vin = 12 V`, then run:

```text
r1 = 10 kΩ
r2 = 4.7 kΩ
vin * r2 / (r1 + r2)
```

The result is `3.8367346939 V`.

The **Ω** button next to the **PROGRAM** label opens the unit picker and inserts the selected unit or Greek symbol at the caret.
**Clear** (left of **Run**) empties the program editor.
**Save** stores the program under a name; the saved-program list provides **Load** and **Delete**.

The editor has a line-number gutter.
When **Run** fails, the error message in the main display names the 1-based line and column, for example `Line 2, column 5`.
The failing line number turns red and the faulty token gets a wavy red underline; editing clears the underline.
Deleting the complete program (or pressing **Clear**) also removes the error message from the display.

Programs support these control forms:

| Form | Example |
|:-----|:--------|
| Conditional | `if(condition, then, else)` |
| Counting loop | `for(i, from, to, expression)` |
| Conditional loop | `while(condition, expression)` |
| Sum | `sum(n^2, n, 1, 10)` → `385` |
| Product | `product(expression, variable, from, to)` |
| Integral | `integrate(expression, variable, from, to)` |
| Derivative | `derivative(expression, variable, at)` |
| Root finding | `solve(x^2 - 4, x, 1)` |

Loop and call limits prevent runaway programs.

### 12.6 Formula Library

The **Formulas** tab provides a searchable library grouped into these categories:

* Basic Electrical
* Filters and Analog
* Measurement and Uncertainty
* Audio and DSP
* Digital and Embedded
* RF and Antennas
* Math and Numerical

Every formula has named inputs with runnable defaults.
The dialog shows the formula, its assumptions and the result.
Formulas with an illustration show the matching circuit diagram above the
formula expression; the images are bundled from `assets/formulas/`.
The **Inverting Amplifier** (`Av = rf / ri`) and **Non-Inverting Amplifier**
(`Av = (1 + rf / ri)`) formulas are examples; their results are labeled
`Av (voltage gain)`. The **Differential Amplifier** formula
(`V0 = -(rf / r1)(v1 - v2)`) also shows its schematic.

**Example: RC cutoff frequency**

1. Open **Formulas** and search for `RC cutoff frequency`.
2. Keep the default inputs: resistance `10 kΩ`, capacitance `100 nF`.
3. Click **Run**.

The result is `159.1549430919 Hz`.

The **Unit** button opens the same unit picker as the program editor.
It inserts the selected unit or Greek symbol at the caret of the last active input field.
Formula results are recorded in the history with the formula name.

### 12.7 History, Favorites and Persistence

Every successful evaluation records its expression, normalized form, result, unit, timestamp, variables used and formula name when applicable.

**Example: reuse a calculation**

1. Calculate `2 mA * 10 kΩ`.
2. Open the **History** tab.
3. Click `2 mA * 10 kΩ` to load the expression again.
4. Click the result to copy it.
5. Click the star to add the calculation to favorites.

The arrow icons above the expression field move through previous and next calculations.
The history can also be exported as CSV, JSON or a Markdown report.
The **Programs** tab exports named workspace snapshots and imports them again.

**Export workspace** asks for a name and saves the complete workspace as `<name>.json` in the calculator directory.
The name `workspace` is reserved for the automatic default workspace; invalid file-name characters are rejected.
If a named workspace already exists, the export asks before it is overwritten.

**Import** lists the automatically saved **Default workspace** and all named workspace files.
Select an entry and click **Import workspace** to replace the current workspace.
Named workspaces can be deleted from the same dialog; a confirmation is required.

The workspace contains variables, functions, settings, history, favorites and programs.
The default workspace is saved automatically to `calculator/workspace.json` in the application working directory and loaded at startup:

* Linux: `~/.local/share/sdsremote/calculator/workspace.json`
* Windows: `%LocalAppData%\sdsremote\calculator\workspace.json`

Named workspaces are stored next to it:

* Linux: `~/.local/share/sdsremote/calculator/<name>.json`
* Windows: `%LocalAppData%\sdsremote\calculator\<name>.json`

### 12.8 AI Assistant

The **AI Agent** button in the title bar opens the **Calculator AI** panel.

The assistant can:

* answer calculation questions and run engineering formulas;
* check units and dimensions with the deterministic calculator engine;
* distinguish linear gain from logarithmic gain and state level references;
* read the current expression, program, variables and display settings read-only.

The trash button in the panel header clears the transcript and the AI session, so the next question starts without the previous turns.

**Example prompts**

* `What is the cutoff frequency of a 10 kΩ and 100 nF RC low-pass filter?`
* `Convert 20 dBm to mW and add a 3 dB cable loss.`
* `Design a voltage divider for 12 V to 3.3 V with a 10 kΩ upper resistor.`
* `Check the program in the editor and explain the error.`

#### Results and footnote actions

The assistant never changes the calculator state on its own.
Each calculator result is cited in the answer as a numbered footnote marker `[1]`, `[2]`, ….
Hovering a marker shows the result and the calculation that produced it.
Right-clicking a marker opens these actions:

| Action | Effect |
|:-------|:-------|
| **Copy** | Copies the result |
| **Insert result** | Inserts the result value and unit into the expression field; the expression is not evaluated until you press `=` |
| **Use in program** | Inserts the last code block from the answer into the Programs editor without running it. &#10;Existing code requires confirmation before replacement |
| **Use as variable** | Opens the normal **Store variable** dialog with the result prefilled |

If the answer has no code block, **Use in program** inserts the cited calculation instead.
Results appear only as footnote markers; the assistant does not append a separate result card.
The **Copy** button below an answer copies the complete answer.

The panel header also provides **Insert calculator variable** for inserting a variable name into the prompt.

#### Operation

While a response is running, the send button becomes a stop button.
Closing the panel keeps the transcript for the current calculator window; closing the calculator window discards it.

### 12.9 Keyboard Shortcuts

| Shortcut | Action |
|:---------|:-------|
| `Enter` | Evaluate the expression |
| `Esc` | Close the Calculator AI panel when it is open; otherwise clear the expression and result |
| `Ctrl` + `Z` / `Ctrl` + `Y` | Undo / redo in the expression field |
| `Ctrl` + `R` (configurable) | Open or focus the calculator window from the main application |
| `Ctrl` + `C` / `Ctrl` + `V` | Copy / paste text in the expression field |

### 12.10 Limits and Conventions

* Absolute temperatures are stored internally in kelvin.
  `°C` and `°F` conversions use their affine offsets.
  Do not multiply absolute temperatures as if they were temperature differences.
* `dBFS` has no fixed full-scale voltage.
  Use `dbfs_to_vrms` or `vrms_to_dbfs` with an explicit reference.
* Matrix indexes start at 1; a negative index counts from the end.
* Function, variable and unit names share one namespace.
  Unit symbols and built-in function names are reserved; use `R1`, `C1` and `L1` rather than `R`, `C` and `L`.
* Adding incompatible dimensions fails.
  For example, `230 mV + 10 kΩ` reports a dimension error; convert one operand or choose a compatible quantity.
* Adding two absolute levels fails.
  For example, `20 dBm + 20 dBm` is rejected; add a gain such as `20 dBm + 3 dB` or subtract two levels to obtain a ratio.
* Results use IEEE-754 double precision.
  Very large or undefined results are reported as overflow or domain errors instead of `NaN` or infinity.

### 12.11 Sensor Calibration

The linear-scale button in the calculator title bar opens **Sensor Calibration**.
The dialog fits a straight line through measured sensor values and known reference values and turns that line into firmware constants.

**What it is for**

Use it when a sensor output is approximately linear but its gain and offset are unknown, differ from the datasheet, or are shifted by the circuit around the sensor. The dialog computes the least-squares fit

`reference = slope * measured + intercept`

and reports how well the line matches the points (R²). Typical applications:

* Bench-calibrating a current shunt and its amplifier against a reference ammeter.
* Pressure, force, temperature or Hall sensors with an analog output (for example 0.5–4.5 V for 0–10 bar).
* Calibrating an ADC input chain, a programmable gain stage or a complete measurement channel.
* Deriving gain and offset constants for the firmware of the sensor's own microcontroller.

The dialog works offline; the oscilloscope connection is not required.

**How to use it**

1. Pick at least two, preferably three to five, calibration points spread over the working range.
2. For each point, measure the sensor output with the oscilloscope — typically the **Mean** measurement of the sensor's channel — and enter it under **Measured**. Enter the known physical value under **Reference**.
3. Press **Add point** for additional pairs; empty rows are ignored.
4. The fit and its quality update as you type. R² close to 1 means the points follow a straight line well.
5. Press **Copy snippet** to put the generated correction code on the clipboard.

Example: a current sensor outputs 2.50 V at 0 A and 4.50 V at 10 A. The fit gives a slope of 5 A/V and an intercept of −12.5 A, so 4.50 V maps to 10 A.

The **Mean** value of a Data Logger recording in the main window can be read there and entered manually. The automatic **From Data Logger** prefill is not available in the calculator window.

**What is generated**

The dialog shows the slope, the intercept, R² and the number of points. **Copy snippet** additionally produces an Arduino/ESP32-ready C++ function:

```cpp
// Sensor calibration generated by SDS-Remote
// Fit quality: R^2 = 0.9998 (3 points)
const float CAL_SLOPE = 5.000000f;
const float CAL_INTERCEPT = -12.500000f;

float calibrate(float rawValue) {
  return CAL_SLOPE * rawValue + CAL_INTERCEPT;
}
```

`rawValue` must be in the same unit as the **Measured** column (for example volts). `calibrate` returns the value in the unit of the **Reference** column (for example amperes). The constants are plain C++ and can be copied into any sketch or adapted to another language.

**Limits and pitfalls**

* At least two complete points are required; an error is shown when fewer exist or when all measured values are identical.
* With exactly two points R² is always 1.0. Use three or more points to check whether the sensor is actually linear.
* The model is a straight line. Sensors with strong nonlinearity, saturation, hysteresis or temperature dependence need a lookup table, a polynomial or temperature compensation that this dialog does not provide.
* Place the points over the range you will actually use. Extrapolating far beyond the calibrated span is unreliable.
* A high R² describes the fit, not the absolute accuracy. Keep the reference instrument's accuracy and the oscilloscope's measurement accuracy in mind.

---

## 13. Signal Generator Window

The **Signal Generator Window** is a separate OS window that controls the configured signal generator (JDS6600 or
FY6900) through its serial port. It works independently of the oscilloscope connection: the generator can be configured
while the oscilloscope is used in another main view.

When **Settings → Signal Generator** is set to **JDS6600** or **FY6900** and the generator was detected,
press the configured shortcut (default **Ctrl+Shift+J**, changeable in **Settings → SHORTCUTS**) to open the window.
There is no toolbar button. Pressing the shortcut while the window is open brings it to the front;
closing the window hides it and keeps its state, so the next shortcut press reopens it.

The window provides:
* **Two-channel control** — CH1 and CH2 are edited independently, each with its own output switch.
* **All generator settings** — waveform, frequency, amplitude, DC offset, duty cycle and phase, with unit selection,
  step buttons and live range hints.
* **Staged editing** — edits stay in a draft until **APPLY CHANGES** sends the modified values.
  The confirmed device state and the pending draft are shown separately.
* **Immediate output switching** — the output switches take effect at once and do not require Apply.
* **Live preview** — the selected preset waveform is drawn in the channel color; arbitrary slots show a placeholder
  because their contents cannot be read back.
* **Device synchronization** — changes made elsewhere (AI Chat, macro, Bode sweep) are pushed into the window,
  which also polls the generator every two seconds. **REFRESH FROM DEVICE** re-reads all registers on demand.
* **Arbitrary waveform generation** — one period can be designed with a formula, a hand drawing or the
  **WAVEFORM ASSISTANT**, previewed and uploaded to a slot.
* **AI support** — the arbitrary-waveform dialog gains the **WAVEFORM ASSISTANT** tab while AI is configured in
  **Settings → AI**.

### 13.1 Window Layout and Status

The window has four areas:

* **Header** — the title **SIGNAL GENERATOR**, the detected model and serial port, and the connection state
  **CONNECTED** or **OFFLINE** with a link icon. An animated sync icon appears while a command is running.
* **Channel selector** — the **CH1** (yellow) and **CH2** (magenta) chips select the channel shown in the editor and
  preview. The **CH1 OUT** and **CH2 OUT** chips at the right show whether each output is currently on.
* **Editor** — the settings of the selected channel, its output switch, the action buttons and the waveform preview.
* **Status bar** — command results. While edits are pending it shows *Press APPLY CHANGES when finished* in orange;
  after an action it shows a green confirmation or a red error message.

At the top of the editor a summary line shows the confirmed device state (*Device:* after a successful read,
otherwise *Last known:*): waveform, frequency, amplitude, DC offset and, where applicable, duty cycle and phase.
The editable fields below contain the draft; they are not sent until **APPLY CHANGES** is pressed.
When the generator is offline the controls are disabled and a red banner is shown. While a Bode sweep is running a
banner explains that settings cannot be changed.

The preview at the bottom of the editor draws two periods of the selected preset waveform in the channel color on a
scope-style grid and repeats the waveform name, frequency and amplitude. Arbitrary slots show **No preview available**
because the generator does not allow their contents to be read back.

### 13.2 Channel Settings

All controls apply to the channel selected in the channel selector.

* **Waveform** — preset waveform or arbitrary slot. The list contains the presets of the connected generator family and
  channel, followed by a separate arbitrary-slot section. The FY6900 uses its own names (for example `TRGL`,
  `Adj-Pulse`, `Random-Noi`) and does not offer Adj-Pulse on CH2; the JDS6600 lists its preset names.
  Slots are labeled *per channel* on the FY6900 and *shared between channels* on the JDS6600. Selecting an arbitrary
  slot only selects it; its contents must be uploaded first in the arbitrary-waveform editor
  ([13.4 Arbitrary Waveform Generation](#134-arbitrary-waveform-generation)).
* **Frequency** — numeric field with a unit drop-down (**Hz**, **kHz**, **MHz**) and step buttons.
  One step changes the value by 1 of the selected unit. The allowed range depends on the model and the selected waveform
  and is shown below the field.
* **Amplitude** — peak-to-peak amplitude in **Vpp** with 0.1 V step buttons. The maximum depends on the frequency and is
  shown below the field.
* **DC Offset** — DC offset in **V** with a signed input and 0.1 V step buttons. The allowed range depends on the
  frequency and is shown below the field.
* **Duty Cycle** — duty cycle in **%** with 1 % step buttons. It is effective for the square and pulse shapes on the
  JDS6600 and for the square/rectangle shapes on the FY6900; other presets ignore it. The field is disabled for
  arbitrary waveforms.
* **Phase** — phase in degrees with 1° step buttons. On the FY6900 the phase is stored per channel.
  On the JDS6600 a single global CH2-vs-CH1 phase register is used, so both channels address the same value.
* **Output** — switch for the selected channel output. It takes effect immediately and is independent of Apply.
  The **CHn OUT** chips repeat the state.

The numeric fields accept a decimal point or comma. The step buttons clamp at the model limits.
Values are validated against the detected model, the selected waveform and the frequency; an invalid or out-of-range
value blocks **APPLY CHANGES** and is reported above the buttons. The frequency, amplitude and offset hints update while
editing, so the effect of a waveform or frequency change on the allowed range is visible immediately.

### 13.3 Buttons

* **APPLY CHANGES** — sends every value of the selected channel that differs from the confirmed device state,
  in the fixed order waveform (including the arbitrary slot), frequency, amplitude, DC offset, duty cycle and phase.
  Only the modified values are sent. If a command fails, the sequence stops, the error is shown in the status bar and
  the window re-reads the device state. The button is disabled while there are no pending edits,
  while the generator is offline or busy with a Bode sweep, or while a value is invalid. A successful apply shows
  *Settings applied*.
* **REFRESH FROM DEVICE** — re-reads all generator registers and replaces the draft with the confirmed state.
  Pending edits that were not applied are discarded. A successful refresh shows *Device state refreshed*;
  the button is disabled while the generator is offline or busy.
* **ARBITRARY WAVEFORM** — opens the arbitrary-waveform dialog on its **FORMULA** tab for the selected channel (see
  [13.4 Arbitrary Waveform Generation](#134-arbitrary-waveform-generation)).
* **Output switch** — switches the selected channel output on or off immediately; see
  [13.2 Channel Settings](#132-channel-settings).

### 13.4 Arbitrary Waveform Generation

The arbitrary-waveform editor designs one period, previews it, and uploads it to a slot of the selected generator
channel. It is an application feature: the SCPI command layer does not upload arbitrary waveforms and rejects
`SOUR:FUNC ARB` (see [17.5 Waveform Names](#175-waveform-names)). The editor is opened with **ARBITRARY WAVEFORM**
(FORMULA tab). Its header shows the selected channel, the model, the points per slot and the number of slots.

Two tabs are available:
* **FORMULA** — always shown. The shape is defined by a mathematical expression
  ([13.4.1 Formula Editor](#1341-formula-editor)).
* **WAVEFORM ASSISTANT** — shown only while AI is configured ([13.4.3 WAVEFORM ASSISTANT](#1343-waveform-assistant)).
  Configuring AI in SDS-Remote Settings adds the tab without closing the dialog; removing the configuration removes it
  again.

**UPLOAD & APPLY** writes the designed table to the selected slot, applies the frequency, amplitude,
DC offset and phase of the design, and selects the arbitrary waveform on the generator. Uploading overwrites the slot;
the generator provides no readback of slot contents or occupancy. If the channel output is on, a confirmation warns that
the upload can produce a short glitch. From the FORMULA tab the dialog closes after a successful upload;
the new waveform and values are reflected in the main window through the normal state synchronization.
From a design card in the assistant the dialog stays open and the card is marked **APPLIED**.

#### 13.4.1 Formula Editor

The **FORMULA** tab describes one period as a normalized shape. The formula field accepts one expression; statements,
assignments, lists, indexing, loops and function definitions are rejected. The expression must return a real,
dimensionless, finite number. The source is limited to 512 characters, 128 syntax nodes and a nesting depth of 32.

Variables and constants:
* `x` — normalized phase inside one period, 0 to 1.
* `t` — time in seconds inside one period, `t = x / f`.
* `f` — fundamental frequency in Hz.
* `pi`, `π` and `tau` — constants.

Operators are `+`, `-`, `*`, `/`, `^` and `mod`. Angles are in radians. Supported functions are `sin`, `cos`, `tan`,
`asin`, `acos`, `atan`, `atan2`, `sinh`, `cosh`, `tanh`, `exp`, `ln`, `log`, `log10`, `log2`, `sqrt`, `cbrt`, `abs`,
`sign`, `floor`, `ceil`, `round`, `trunc`, `frac`, `min`, `max`, `mod`, `clamp` and `hypot`.

The field tolerates textbook notation: a leading `y =` or `y(t) =` is removed, light LaTeX such as `\sin`, `\pi`,
`\cdot` and `^{...}` is normalized, and common single-letter products such as `ft` are split into `f*t`.

Example chips below the formula load a complete formula into the field:

| Chip | Formula |
|:-----|:--------|
| Sine | `sin(2*pi*f*t)` |
| Sine + 3rd | `sin(2*pi*f*t) + 0.2*sin(6*pi*f*t)` |
| Square | `sign(sin(2*pi*f*t))` |
| Triangle | `sin(2*pi*f*t) - 1/9*sin(6*pi*f*t) + 1/25*sin(10*pi*f*t)` |
| Sawtooth | `2*x - 1` |
| AM | `(1 + 0.5*sin(2*pi*f*t)) * sin(20*pi*f*t)` |

The **Slot** drop-down next to the formula field selects the target slot (1 to the slot count of the device).
The line below it shows the table resolution and the maximum arbitrary-waveform frequency of the device.

The fields **Frequency (Hz)**, **Amplitude (Vpp)**, **Offset (V)** and **Phase (°)** set the generator values that are
applied together with the waveform. The frequency also enters the formula through `t` and `f`.

**Remove DC** subtracts the mean before normalization (default on). **Normalize to peak** scales the shape so its
largest absolute value reaches the device range (default on). With normalization on, the generator amplitude is the
total waveform Vpp, not the fundamental alone. With normalization off, the raw shape is clipped at the normalized range
and the amplitude is not the total Vpp; the editor warns when samples are clipped.

**COPY FORMULA** copies the current formula to the clipboard.

The preview updates while typing and shows the normalized result. Below it the editor reports **Peak**, **RMS**,
**Crest factor**, **Fundamental Vpp** and **THD**. Peak, RMS and crest factor are normalized values;
Fundamental Vpp is in volts. Warnings are listed when:
* the formula uses `t` but not `f`, so the shape depends on the frequency setting;
* the formula depends on neither `t` nor `x`, so the output is constant;
* the frequency is above the table repetition limit, so the generator skips points;
* samples were clipped because normalization is off;
* the waveform is discontinuous at the period boundary; integer harmonic multipliers give a seamless period.

**UPLOAD & APPLY** checks the values, asks for confirmation if the output is on, and uploads the table.
It is disabled while the generator is offline or busy, while a value is invalid, or while another upload is running.
A progress bar is shown during the upload. **CLOSE** dismisses the dialog without uploading.

#### 13.4.2 Drawing

The **WAVEFORM ASSISTANT** tab can attach a hand-drawn period to a request. **DRAW** shows a square drawing pad that
fills the height of the response area, so the shape is not stretched. Sketch one period with the mouse;
the pad stores the shape normalized to ±1.

* **CLEAR** removes the sketch.
* The close button hides the pad; **DRAW** again hides it as well.
* Sending a message hides the pad automatically and keeps the sketch attached.
* Enter the technical values such as Vpp, frequency, offset and phase in the normal message line below the pad.
  The assistant applies the drawing and those values together. A drawn design ignores the formula;
  only the drawing and the generator values define the uploaded waveform.
* **SMOOTH DRAWING** in the assistant header cleans the sketch before it is used. A circular three-point median removes
  stray samples and a periodic seven-point cubic Savitzky-Golay filter removes hand jitter while keeping peaks;
  the period boundary is joined so the uploaded waveform is one continuous curve. The design card labels the result as a
  smoothed hand-drawn waveform and previews the cleaned shape.
* A design card for a drawing shows the sketch in a square preview instead of a formula. The sketch remains attached
  until **CLEAR** or a new drawing replaces it.

#### 13.4.3 WAVEFORM ASSISTANT

The **WAVEFORM ASSISTANT** tab is available only while AI is configured. The header shows the assistant state: *Ready*,
*Working…* or *AI not configured*. In the unconfigured case a banner points to SDS-Remote Settings and offers **Reload**
to re-read the provider settings.

Describe the desired waveform in the message line, for example:
* "Generate a sine with 1 kHz, 3 Vpp and 20 % third harmonic, offset 0 V."
* "Design a 2 kHz asymmetric triangle with 5 % second harmonic."
* "Show me a formula for a pulse with 10 % duty cycle."

The assistant receives the current generator state, the draft values, the device limits, the formula capabilities and
the drawing state as context. It designs a formula or uses the attached drawing, previews the result and submits a
design card. The card appears only after the answer text has finished streaming, so it does not shift while the response
is still growing.

The design card shows:
* a summary and, for a formula, the formula in monospace text; for a drawing, a square preview and the
  *Hand-drawn waveform* or *Smoothed hand-drawn waveform* label;
* channel, slot, frequency, amplitude and offset;
* the waveform statistics, when available, and any warnings.

**LOAD INTO FORMULA** (formula designs only) switches to the FORMULA tab and loads the formula and values for editing;
it does not upload anything. **UPLOAD & APPLY** performs the same upload as
[13.4 Arbitrary Waveform Generation](#134-arbitrary-waveform-generation) and marks the card **APPLIED**.
If the output is on, the glitch confirmation is shown first.

**UPLOAD & APPLY** always requires a user action. The assistant uploads directly only when the request explicitly says
generate, output, apply or upload (German variants such as *erzeuge*, *ausgeben*, *anwenden* or *hochladen* are
recognized too). Phrases such as *do not apply* or *only design* suppress the direct upload. Without an explicit request
the assistant only presents the design card.

The header also contains **SMOOTH DRAWING**, **DRAW**, a trash button that clears the transcript,
the AI session and the drawing, and a close button that returns to the FORMULA tab. The conversation is kept while the
dialog remains open. Changes to the AI provider, token or model are pushed to an open dialog automatically;
the **Reload** button in the configuration banner re-reads them manually.

#### 13.4.4 Device Limits and Upload Behavior

| Generator | Arbitrary slots | Points per slot | Resolution | Max ARB frequency | Table repetition |
|:----------|:----------------|----------------:|-----------:|------------------:|-----------------:|
| FY6900 | 64 per channel | 8192 | 14 bit | 10 MHz | ≈ 30.5 kHz |
| JDS6600 | 60 shared between channels | 2048 | 12 bit | 6 MHz | ≈ 130 kHz |

Above the table repetition frequency the generator skips points from the uploaded table, so the effective shape
resolution drops; the editor warns when the frequency exceeds the limit. Frequency, amplitude and offset limits of the
device are described in [11.2 Signal Generators and Model Limits](#112-signal-generators-and-model-limits).

The arbitrary-waveform editor is not available over SCPI (see [17.5 Waveform Names](#175-waveform-names)).
Uploading overwrites the selected slot; there is no readback of slot contents or occupancy, and the editor cannot verify
which slots already contain data. Selecting an arbitrary slot in the main window only selects it;
the waveform it contains must have been uploaded in the editor.

---

## 14. Application Directory

The application directory stores captured images, CSV exports, profiles and the calculator workspace.
The directory is OS specific:

* **Linux:** `~/.local/share/sdsremote/`
* **Windows:** `%LocalAppData%\sdsremote`

| Subfolder | Description |
| :-------- | :-------- |
| `preferences` | Application settings; AI token reference |
| `preferences/secrets` | Encrypted AI API token fallback (no OS credential store) |
| `screenshots/reports` | Control Panel screenshot PDF reports |
| `screenshots/<panel>` | PNG screenshots taken with the screenshot hotkey (`control`, `waveform`, `digital`, `logger`, `bode`) |
| `digital/reports` | Digital Panel PDF reports |
| `waveform/csv` | Waveform CSV data |
| `waveform/reports` | Waveform PDF measurement reports |
| `waveform/notes` | Saved Markdown lab notes of waveform measurements |
| `waveform/exports` | Waveform export files (PWL, WAV, VCD) |
| `logger/reports` | Data Logger reports |
| `logger/csv` | Data Logger CSV data |
| `timelapse` | Timelapse run folders with PNG frames; listed, played back and deleted in the Timelapse dialog |
| `bode/reports` | Bode Plot PDF reports |
| `bode/csv` | Bode Plot CSV data |
| `profiles` | Device profiles |
| `automation/macros` | Macro `.m` files |
| `calculator` | Calculator workspace and exported history |

---

## 15. Troubleshooting (Non-AI)

### Connection Issues

* **Offline Status**
  * Verify device power and network connection
  * Ensure oscilloscope is not in standby
  * If in network mode, validate the IP address. VXI-11 first connects to the RPC portmapper on TCP port 111 and then to the VXI-11 core-channel port returned by the portmapper. A firewall must allow both connections; a rule limited to port 111 is not sufficient.

* **USB connection lost / `libusb bulk write error` / `libusb bulk read error: -1 (IO_ERROR)`**
  * `IO_ERROR` on a four-channel model (SDS1104X-E/SDS1204X-E) means the instrument's USBTMC firmware stopped responding. The oscilloscope is still listed on the bus but no longer answers any transfer. Unplug and replug the USB cable, or power-cycle the oscilloscope; no application restart is required.
  * Waveform transfers are capped at 100,000 points per channel for USB on Linux and at 250,000 points per channel over VXI-11 or USB on Windows. This is a transfer limit, not the oscilloscope's acquisition memory depth: the application requests every n-th sample so the full display span is covered. See [8.1 Acquiring Waveforms](#81-acquiring-waveforms).
  * If the device has disappeared from the bus (`lsusb` no longer lists it), unplug and replug the USB cable, or power-cycle the oscilloscope.  
    After a replug no application restart is required.
  * USB is less reliable than VXI-11; use the network connection for long-running macros and profile uploads.

* **Waveform Acquisition Failure**
  * Ensure at least one channel is enabled
  * Verify trigger configuration
  * Confirm valid acquisition state

---

### Display Issues

* Minimum display resolution: **1100 × 600**
* Update graphics drivers if needed
* Large displays may affect UI scaling

---

## 16. Technical Details

### Communication

* Protocol: VXI-11 over TCP/IP or USBTMC over USB
* Network: VXI-11 uses the RPC portmapper on TCP port 111, then the VXI-11 core-channel port returned by the portmapper
* Command Interface: SCPI

### Data Formats

* **Screen Capture**: BMP (device) → PNG (application) → PDF report (Control Panel save)
* **Waveform Data**: Binary → voltage/time values
* **[Device Profiles](#5-device-profiles)**: SCPI XML → .lss files
* **Other Export Formats**: PNG (Timelapse), CSV (Waveform — all transferred points; [Data Logger](#6-data-logger) — recorded samples;
  Bode Plot — sweep points), PDF (Waveform, [Digital Panel](#9-digital-panel), [Data Logger](#6-data-logger), Bode Plot,
  [Control Panel](#10-control-panel)), PWL/WAV/VCD (Waveform Export)
* **Macro Files**: Plain text `.m` files with one command per line

### SCPI Console

The terminal icon in the top bar opens the **SCPI Console**. It is available while the oscilloscope is online and no macro is playing. The console is
an expert tool: commands go directly to the instrument and can change settings, stop an acquisition or interfere with a running measurement.

* **Expert mode** must be switched on before the input accepts a command. The amber banner explains the risk and states that commands from AI answers are
  never executed automatically.
* A command ending in `?` is sent as a query and its response is shown below the input; every other command is written to the instrument.
  **Enter** sends the current command.
* **Traffic** captures every low-level SCPI write, read, binary transfer and error of the application, not only the console commands. Entries carry a
  timestamp, direction (`>>` sent, `<<` received, `!!` error), duration and a shortened payload. The capture keeps the last 2000 entries.
* **History** lists the last 50 commands entered in the console; selecting one fills the input.
* **Read errors** drains the instrument error queue by querying `SYST:ERR?` until it reports no error and shows all returned entries.
* **Save log** writes the current traffic capture to `scpi/` as a text file. **Clear** empties the capture.
* The console does not record its commands into the Macro Recorder and does not refresh the waveform view automatically. Use **Refresh** or acquire again
  after commands that change the acquisition or display settings.

---

## 17. SCPI Commands Signal Generator

Macros using `connect(SIG, usb)` share one SCPI layer.
The JOY-IT/Juntek JDS6600 and the FeelElec FY6900 therefore accept the same command set.
Only the waveform names and the phase and duty handling differ; see [17.5 Waveform Names](#175-waveform-names) and [17.6 Family-Specific Behavior](#176-family-specific-behavior).

This is a SCPI emulation subset, not a complete implementation:

* One command per line. Command chaining with `;` is rejected.
* `<n>` is the channel number: `1` or `2`.
* Header segments and units are case-insensitive; whole segments may be abbreviated with the aliases in [17.4 Units and Header Aliases](#174-units-and-header-aliases).
* Commands are sent to the generator from a macro with the `SIG` selector — `cmd(SIG, "…")` for set commands and `query(SIG, "…")` for queries; see [7.5.2 SCPI Commands](#752-scpi-commands).

> **Note:** The generator must be selected in **Settings → Signal Generator** (see [3.6 Signal Generator](#36-signal-generator)) and connected with `connect(SIG, usb)` before a command is accepted.  
> An undefined header stops macro playback with a SCPI error.

### 17.1 Common Commands

| SCPI cmd/query | Documentation | Example |
|:---------------|:--------------|:--------|
| `*IDN?` | Device identity as `manufacturer,model,serial,N/A`. Requires a detected generator. | `JOY-IT,JDS6600-LITE,12345,N/A` |
| `*RST` | Safe reset of both channels: outputs off, sine, 1 kHz, 1 Vpp, 0 V offset, 50 % duty, 0° phase. | `*RST` |
| `*CLS` | Clears the error queue. | `*CLS` |
| `*OPC?` | Operation complete; always returns `1`. | `1` |
| `SYST:ERR?` | Oldest queued error as `code,"message"` and removes it from the queue. An empty queue returns `0,"No error"`. | `0,"No error"` |
| `SYST:ERR:COUN?` | Number of queued errors. | `0` |
| `SYST:VERS?` | SCPI version. | `1999.0` |
| `SYST:COMM:BAUD?` | Serial port baud rate. | `115200` |
| `SYST:LOC` | Accepted without effect. | `SYST:LOC` |
| `SYST:REM` | Accepted without effect. | `SYST:REM` |

### 17.2 Source Commands

| SCPI cmd/query | Documentation | Example |
|:---------------|:--------------|:--------|
| `SOUR<n>:FUNC <shape>` | Sets the waveform; accepted shapes in [17.5 Waveform Names](#175-waveform-names). SCPI `ARB` is rejected with -113; use the Signal Generator window's arbitrary-waveform editor instead. | `SOUR1:FUNC SIN` |
| `SOUR<n>:FUNC?` | Returns the waveform mnemonic. | `SIN` |
| `SOUR<n>:FREQ <value>[unit]` | Sets the frequency, no unit means Hz. The value must be positive and within the model and waveform limit&#10;(see [11.2 Signal Generators and Model Limits](#112-signal-generators-and-model-limits)). | `SOUR1:FREQ 1KHZ` |
| `SOUR<n>:FREQ?` | Returns the frequency in Hz with two decimals. | `1000.00` |
| `SOUR<n>:VOLT <value>[unit]` | Sets the amplitude in Vpp; no unit means V. | `SOUR1:VOLT 3.3VPP` |
| `SOUR<n>:VOLT?` | Returns the amplitude in Vpp with three decimals. | `3.300` |
| `SOUR<n>:VOLT:OFFS <value>[unit]` | Sets the DC offset; no unit means V. | `SOUR1:VOLT:OFFS -1.5V` |
| `SOUR<n>:VOLT:OFFS?` | Returns the DC offset in V with two decimals. | `-1.50` |
| `SOUR<n>:PHAS <value>[unit]` | Sets the phase; no unit means degrees. | `SOUR1:PHAS 90DEG` |
| `SOUR<n>:PHAS?` | Returns the phase in degrees with one decimal. | `90.0` |
| `SOUR<n>:PULS:DCYC <value>[unit]` | Sets the pulse duty cycle; no unit means %. | `SOUR1:PULS:DCYC 25` |
| `SOUR<n>:PULS:DCYC?` | Returns the pulse duty cycle with one decimal. | `25.0` |
| `SOUR<n>:FUNC:SQU:DCYC <value>[unit]` | Sets the square duty cycle; no unit means %. | `SOUR1:FUNC:SQU:DCYC 50` |
| `SOUR<n>:FUNC:SQU:DCYC?` | Returns the square duty cycle with one decimal. | `50.0` |

Set commands return no response.

### 17.3 Output Commands

| SCPI cmd/query | Documentation | Example |
|:---------------|:--------------|:--------|
| `OUTP<n>:STAT <state>` | Switches the channel output on or off. Accepts `ON`, `OFF`, `1` and `0`. | `OUTP1:STAT ON` |
| `OUTP<n>:STAT?` | Returns `1` when the channel output is on, otherwise `0`. | `1` |
| `OUTP<n> <state>` | Short form without the `STAT` node; equivalent to `OUTP<n>:STAT`. | `OUTP1 ON` |
| `OUTP<n>?` | Short form; equivalent to `OUTP<n>:STAT?`. | `1` |
| `OUTP:ALL <state>` | Switches both outputs together. | `OUTP:ALL OFF` |
| `OUTP:ALL?` | Returns `1` only when both outputs are on, otherwise `0`. | `0` |

### 17.4 Units and Header Aliases

Units are optional and case-insensitive; the default applies when the unit is omitted.  
Units are accepted as a suffix of the value (`1KHZ`, `3.3VPP`) or separated by a space (`1 KHZ`).

| Parameter | Units | Default |
|:----------|:------|:--------|
| `FREQ` | `HZ`, `KHZ`, `MHZ` | Hz |
| `VOLT` | `V`, `VPP`, `MV` | V |
| `VOLT:OFFS` | `V`, `VPP`, `MV` | V |
| `PULS:DCYC`, `FUNC:SQU:DCYC` | `%`, `PCT` | % |
| `PHAS` | `DEG`, `DEGREE` | Degrees |

A whole header segment may be replaced by one of these aliases: `SOURCE` = `SOUR`,  
`OUTPUT` = `OUTP`, `VOLTAGE` = `VOLT`, `OFFSET` = `OFFS`, `FUNCTION` = `FUNC`, `DCYCLE` = `DCYC`, `PHASE` = `PHAS`, `STATE` = `STAT`, `FREQUENCY` = `FREQ`.  
`SQUARE` and `PULSE` are not header aliases — use `SQU` and `PULS`.

### 17.5 Waveform Names

| Generator | Waveform names |
|:----------|:---------------|
| JDS6600 | `SIN`, `SQU`, `PULS`, `TRI`, `PSIN`, `CMOS`, `DC`, `HALF`, `FULL`, `POSL`, `NEGL`, `NOIS`, `ERIS`, `EDEC`, `MTON`, `SINC`, `LOR` |
| FY6900 | `SIN`, `SQU`, `RECT`, `TRAP`, `CMOS`, `PULS`, `DC`, `TRI`, `RAMP`, `NRMP`, `STRG`, `STPS`, `NSTP`, `PEXP`, `NEXP`, `PFEX`, `NFEX`, `PLOG`, `NLOG`, `PFLO`, `NFLO`, `PFUL`, `NFUL`, `PHAL`, `NHAL`, `LOR`, `MTON`, `NOIS`, `ECG`, `SINC`, `IMPU`, `AWGN`, `AM`, `FM`, `CHIR` |

* Both families also accept the long spellings `SINE`, `SQUARE`, `PULSE`, `TRIANGLE` and `NOISE`; the FY6900 additionally accepts `RECTANGLE`, `TRAPEZOID` and `RAMP`.
* FY6900-only names (`RECT`, `TRAP`, `RAMP`, …) are rejected with -222 on the JDS6600.  
  On the FY6900, JDS6600-only names are mapped to the closest preset (for example `PSIN` to sine); `PULS` on channel 2 becomes `RECT`.
* `ARB` is not available over SCPI on either family: `SOUR<n>:FUNC ARB` and `SOUR<n>:FUNC:ARB` return -113.  
  The Signal Generator window provides an application-only formula editor and Waveform Assistant for uploading arbitrary waveforms. After such an upload, `SOUR<n>:FUNC?` reports `ARB`, but selecting or uploading ARB over SCPI remains rejected.

### 17.6 Family-Specific Behavior

* **Phase** — the JDS6600 has one global CH2-vs-CH1 phase register, so `SOUR1:PHAS` and `SOUR2:PHAS` address the same value and both queries return it.  
  The FY6900 stores the phase per channel.
* **Duty cycle** — on the JDS6600 the duty cycle applies to the pulse and square shape.  
  On the FY6900 the square shape is fixed at 50 %; a duty command switches the channel to Rectangle (`RECT`) so the value takes effect.
* **Limits** — values are checked against the detected model and the active waveform; the limits are listed in [11.2 Signal Generators and Model Limits](#112-signal-generators-and-model-limits).  
  Duty cycle is 0–100 % on the JDS6600 and 0.1–99.9 % on the FY6900; phase is 0–360° on both.

### 17.7 Errors and Unsupported Commands

| Error code | Meaning |
|:-----------|:--------|
| -100 | Device error |
| -113 | Undefined header |
| -114 | Invalid channel suffix |
| -222 | Value out of range |
| -224 | Invalid parameter |

During macro playback an error stops the playback.

The following are not supported and return -113:

* Command chaining with `;`
* `MEAS`, `READ` and `CALC` subsystems
* Sweep (`SOUR:SWE`), burst (`SOUR:BURS`) and SCPI arbitrary-waveform selection (`SOUR:FUNC:ARB`); the Signal Generator window's ARB editor is application-only
* Pulse parameters other than `SOUR<n>:PULS:DCYC`
* Channel suffixes other than `1` or `2` (returns -114)

---

---

## 18. MCP Server

The **MCP Server** lets external AI agents and MCP-capable tools operate SDS-Remote's oscilloscope functions. The agent uses the same device
connection, settings, captures and analysis results as the user interface. Open the [Settings](#3-settings) panel, click **AI CONFIGURATION**
and click **MCP SERVER** to configure it.

The server is switched off by default. SDS-Remote works normally without it. By default the server accepts connections only
from the same computer. LAN access from other computers on your private network can be enabled explicitly with TLS encryption.

### 18.1 Configuration

The **MCP Configuration** dialog contains all settings and shows the current server state:

| Setting | Description |
|:--------|:------------|
| **MCP Server** | Switches the server on or off; the setting is saved. |
| **Port** / **Apply port** | Local port 1024–65535 (default 47820); restarts the server. |
| **Rate limit** / **Apply limit** | Maximum requests per minute for each token (default 120). |
| **Allow LAN access** | Off by default; enables TLS and lets you pick a private interface. |
| **Network interface** | Private network address the server binds to when LAN access is on. |
| **Status** | Shows **Running**, **Stopped** or **Error** and the address. |
| **Start** / **Stop** | Starts or stops the server and saves the matching switch state. |
| **Transport** | Streamable HTTP on localhost or HTTPS with TLS for LAN access. |
| **Bind address** | `127.0.0.1` (localhost) unless a private LAN interface is selected. |

* If the server cannot start, the dialog shows **Error** with a message. A common cause is that another program is using the port;
  choose a different port and click **Apply port**.
* Closing the dialog does not stop the server. Closing the main SDS-Remote window stops it and disconnects all clients.
* The server starts independently of the oscilloscope. Device information and status remain available while the oscilloscope is offline.

### 18.2 Access Tokens

Every MCP client needs an access token. Click **CREATE TOKEN** under **Authentication**, enter a label (for example the client name)
and select at least one permission:

* **Read-only** — for agents that only observe. Every valid token can read device information, status and configuration.
* **Device control** — change channel visibility, vertical scale, channel offset, timebase and trigger settings.
* **Acquisition** — capture waveforms or digital signals, read waveform samples and manage stored acquisitions.
* **Analysis** — read measurements, compute spectra and decode digital protocols or analyze timing.

The new token is shown once after creation. Copy it immediately into the MCP client; it cannot be displayed again.
Tokens are stored only as salted hashes, so a lost token must be revoked and replaced with a new one.

Use one token per client and grant only the permissions it needs. **Revoke** removes a token immediately and disconnects its
active clients. The dialog lists **Connected clients** and records recent MCP activity under **Activity** without showing tokens.
Each token is also limited to the configured number of requests per minute; excess requests are refused temporarily and logged.

### 18.3 Connecting an MCP Client

1. Start SDS-Remote, open [Settings](#3-settings), click **AI CONFIGURATION** and click **MCP SERVER**.
2. Switch **MCP Server** on (or click **Start**) and confirm that the status shows **Running** with an address such as
   `http://127.0.0.1:47820/mcp`.
3. Create an access token with the required permissions; see [18.2 Access Tokens](#182-access-tokens).
4. In your MCP client choose **Streamable HTTP** as the connection type and enter the displayed address.
5. Configure the token as a bearer token. In clients that ask for request headers, use the header
   `Authorization` with the value `Bearer <your token>` (replace `<your token>` with the copied token).
6. Some clients call this field an API key or bearer token. It must be sent as an `Authorization` header, not as a URL parameter.

By default the client can run only on the same computer as SDS-Remote. To connect from another computer on your private network,
switch **Allow LAN access** on and pick the interface under **Network interface**. The address then starts with `https://` and uses
an automatically created, self-signed TLS certificate. Compare the displayed certificate fingerprint with the one your client shows
and trust or pin it in the client; the operating system may also ask once to allow incoming connections for SDS-Remote.

Several clients may connect at the same time; each client keeps the permissions of its own token. If the port, the rate limit or
the network interface is changed while a client is connected, the server restarts and the client must reconnect to the new address.

#### Example prompt for an AI agent

If your AI agent can edit its own MCP configuration (for example Claude Code, Codex or another MCP-capable coding agent), you can
send it the following prompt after starting the server and creating a token. Replace the two placeholders with the address shown
in the **MCP Configuration** dialog and the copied token. Keep the token private; do not paste it into shared chats or logs.

```text
Configure SDS-Remote as an MCP server in your own MCP client configuration so that it is available in this and future
sessions. Use these values:
- Server name: sdsremote
- Transport: Streamable HTTP
- URL: <MCP address shown in the SDS-Remote dialog, for example http://127.0.0.1:47820/mcp>
- HTTP header: Authorization: Bearer <your token>

Update your MCP configuration file (or configuration command) using these values. Do not print or log the token, and store
it only in the MCP client configuration. Reload or restart the MCP connection if your client requires it, then verify the
connection by listing the available tools and calling get_device_status. Report the configured server name, the URL without
the token and whether the connection works. Do not change any oscilloscope settings while verifying.
```

### 18.4 Available Capabilities

The agent sees a fixed set of operations; it cannot send arbitrary commands to the oscilloscope. The operations mirror the
corresponding functions of the user interface:

| Capability | What the agent can do |
|:-----------|:----------------------|
| Device information | Read manufacturer, model, serial number, firmware and connection type. |
| Device status | Read online state, active operations, sessions and recent errors. |
| Configuration | Read channels, timebase, trigger and acquisition settings. |
| Device control | Enable a channel; change scale, offset, timebase and trigger. |
| Waveform capture | Capture selected analog channels and read the result in portions. |
| Measurements | Read frequency, period, Vpp, RMS, mean, rise/fall time and more. |
| Cursor measurements | Compute cursor times, voltages, deltas and frequency for a stored capture. |
| Reference waveform | Load a reference from a capture or CSV text, read it in portions and compare captures. |
| Spectrum | Compute an FFT; read peaks, metrics and bounded spectrum bins, with averaging. |
| Digital analyzer | Capture digital lines, decode protocols and analyze timing. |
| Prompts | Ready-made instructions for inspecting, capturing, measuring and spectrum or digital work. |

Values come from the same capture, measurement, FFT and decoding functions as the user interface, so an agent sees the same
results as the corresponding panel. See [8. Waveform Analysis](#8-waveform-analysis) and [9. Digital Panel](#9-digital-panel)
for the underlying displays and settings.

* Digital capture and decoding require a four-channel instrument with working digital inputs and connected probes. An instrument
  without a usable digital subsystem returns a clear “not supported” message.
* The agent can read device information and status while offline. Reading the configuration, capturing waveforms or changing
  settings requires an online oscilloscope.
* Macros cannot be started, files cannot be read or written, and the signal generator cannot be controlled through MCP.

### 18.5 Working with Measurement Data

* Every successful waveform or digital capture receives an acquisition ID. Large sample arrays are never returned in one
  response: the agent first receives the metadata and then reads the samples in bounded portions (at most 4096 analog samples
  or spectrum bins per request).
* A full-memory waveform transfer happens only when the agent explicitly asks for it; its data is still read in portions.
* Captures are kept in memory for the latest few acquisitions only. Older records are discarded automatically, and all records
  are lost when SDS-Remote is closed. A request for an old ID then reports that the acquisition is no longer available; capture again
  or use the latest acquisition.
* Measurements, spectrum results and decoded data always refer to a stored acquisition ID, so the agent can analyze the same
  capture repeatedly without touching the instrument.
* A reference waveform is kept in memory only. It can be loaded from a stored capture or from CSV text supplied by the agent;
  the agent cannot read files from your computer. Comparison with a live capture returns deviation metrics and optional mask
  results, matching the reference view of the waveform window.

### 18.6 Safe Operation and Limits

* The UI and MCP share one oscilloscope connection. The agent never opens a second connection, and its changes are visible in the
  user interface.
* Device operations from the UI and MCP are coordinated. If a [Macro Recorder](#7-macro-recorder) playback, [Data Logger](#6-data-logger),
  [Bode Plot](#11-bode-plot) sweep or Timelapse capture owns the instrument, MCP device operations are rejected with a busy message.
  The running operation is not interrupted; simply try again when it has finished.
* Write operations are checked against the instrument's limits before they are sent, and every change is read back from the
  oscilloscope. An agent cannot bypass electrical safety limits, change arbitrary settings or read files.
* By default the server listens only on the local computer. Only enable **Allow LAN access** on a trusted private network; the
  connection is encrypted with TLS, and only the explicitly selected private interface address is used. Do not expose the port or
  copy tokens into untrusted clients. Revoke tokens you no longer use; see also [4.6 Security and Privacy](#46-security-and-privacy).

### 18.7 Troubleshooting

| Problem | Solution |
|:--------|:---------|
| Status shows **Error** | Pick another port and click **Apply port**; it may be in use. |
| Client reports unauthorized | Token wrong, revoked or incomplete; create a new token. |
| Client cannot connect | Use the displayed address, network and Streamable HTTP. |
| TLS certificate warning | Compare the fingerprint with the dialog and trust or pin the certificate. |
| “Too many requests” | Wait for the retry interval or raise the token rate limit. |
| Token field rejected | Use bearer token or `Authorization: Bearer <token>`, not the URL. |
| Oscilloscope offline | Connect it in [Settings](#3-settings); status works offline. |
| “Busy” or macro message | Wait for the macro, recording, sweep or timelapse, then retry. |
| Digital function not supported | Need a four-channel scope with working digital mode and probes. |
| Acquisition not found | The record was discarded or the app restarted; capture again. |

Further general connection problems are covered in [15. Troubleshooting](#15-troubleshooting-non-ai) and the
[Support and Feedback](#19-support-and-feedback) section.

## 19. Support and Feedback

### Logging Directory

The log directory is at `/tmp/sds/logging/sds.log` (Linux) or `%TEMP%\sds\logging\sds.log` (Windows).

* Review the troubleshooting section
* Check logs at the given log directory  
* Submit issues or feature requests via the [sdsremote](https://github.com/klumw/sdsremote) GitHub repository Issues section

> **Note:** This application is not affiliated with Siglent or any other commercial entity.

---

## 20. License

This software is released under the terms and conditions of the [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0.html).

