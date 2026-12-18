part of 'home_page.dart';

// Markdown lab note of the current waveform measurement.

extension _HomeLabNotes on _OsciHomePageState {
  /// Opens the lab-note editor.
  ///
  /// A running dictation is stopped first, which inserts the collected text.
  /// The note state is updated while the user types so the toolbar icon turns
  /// blue as soon as the note has content.
  Future<void> _openLabNotes() async {
    final service = _voiceInputService;
    final owner = HomePageTopBar.labNotesVoiceOwner;

    // Let a running recognition finish so stopping does not cut the last
    // utterance. Progress updates keep the transcribing phase active, so wait
    // for the phase to change instead of a single notification.
    final transcriptionDeadline = DateTime.now().add(
      const Duration(seconds: 10),
    );
    while (mounted &&
        service.status.value.isActiveFor(owner) &&
        service.status.value.isTranscribing &&
        DateTime.now().isBefore(transcriptionDeadline)) {
      await _waitForVoiceStatusChange();
    }
    if (!mounted) return;

    // A stop that is already running clears the owner before the off status
    // is emitted. Wait for the off status in every case: it inserts the
    // collected text, and opening the editor earlier would show stale content
    // that could overwrite the insertion when the editor closes.
    if (service.status.value.isActiveFor(owner)) {
      final off = _waitForVoiceStatusOff(owner);
      await service.stop(ownerId: owner, finishPendingUtterance: true);
      await off;
      if (!mounted) return;
    }

    final result = await showLabNoteDialog(
      context,
      initialName: _labNoteName,
      initialText: _labNoteText,
      initialSavedText: _labNoteSavedText,
      onChanged: (note) {
        if (!mounted) return;
        _setState(() {
          _labNoteName = note.name;
          _labNoteText = note.text;
        });
      },
      onSaved: (note) {
        if (!mounted) return;
        _setState(() => _labNoteSavedText = note.text);
      },
    );
    if (!mounted || result == null) return;
    _setState(() {
      _labNoteName = result.name;
      _labNoteText = result.text;
    });
  }

  /// Starts or stops the dictation into the active lab note.
  ///
  /// The spoken text is collected while the microphone listens and inserted
  /// into the note once the microphone is switched off again. A session ends
  /// by itself after the transcribed utterance, so a pause of about one
  /// second of silence closes the microphone and inserts the text.
  Future<void> _toggleLabNoteDictation() async {
    final service = _voiceInputService;
    final owner = HomePageTopBar.labNotesVoiceOwner;
    if (service.status.value.isActiveFor(owner)) {
      await service.stop(ownerId: owner, finishPendingUtterance: true);
      // The status listener normally inserts the text; flushing again is a
      // cheap no-op and keeps the button path independent of the listener.
      _flushLabNoteDictation();
      return;
    }

    final startedAt = DateTime.now();
    // Record the start time before the session starts. This keeps the
    // timestamp even when the microphone is switched off again while the
    // service is still preparing or another session is being stopped.
    _labNoteDictationStartedAt = startedAt;
    _labNoteDictationBuffer.clear();
    await service.start(
      ownerId: owner,
      stopAfterUtterance: true,
      onTranscript: (transcript) async {
        final spoken = transcript.trim();
        if (spoken.isEmpty) return;
        if (_labNoteDictationBuffer.isNotEmpty) {
          _labNoteDictationBuffer.write('\n');
        }
        _labNoteDictationBuffer.write(spoken);
      },
    );
    if (!mounted) return;
    if (service.status.value.isActiveFor(owner)) {
      // A stop of another session during start cleared the time again.
      _labNoteDictationStartedAt = startedAt;
    } else {
      // The start failed or the session ended before it was listening.
      _labNoteDictationStartedAt = null;
      _labNoteDictationBuffer.clear();
    }
  }

  /// Resolves with the next change of the shared voice status.
  Future<void> _waitForVoiceStatusChange() {
    final service = _voiceInputService;
    final completer = Completer<void>();
    void listener() {
      service.status.removeListener(listener);
      if (!completer.isCompleted) completer.complete();
    }

    service.status.addListener(listener);
    return completer.future;
  }

  /// Resolves once the microphone of [owner] is off.
  ///
  /// A stop in flight clears the owner before the off status is emitted, so
  /// this also waits for a stop that was started elsewhere.
  Future<void> _waitForVoiceStatusOff(String owner) {
    final service = _voiceInputService;
    if (!service.status.value.isActiveFor(owner)) return Future<void>.value();
    final completer = Completer<void>();
    void listener() {
      if (service.status.value.isActiveFor(owner)) return;
      service.status.removeListener(listener);
      if (!completer.isCompleted) completer.complete();
    }

    service.status.addListener(listener);
    return completer.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () => service.status.removeListener(listener),
    );
  }

  /// Inserts the collected dictation after the microphone was switched off.
  ///
  /// The start time of the dictation heads the inserted block, followed by a
  /// newline and the spoken text. An empty note becomes the new note; existing
  /// content is kept and the dictation is appended as a new paragraph.
  void _flushLabNoteDictation() {
    final startedAt = _labNoteDictationStartedAt;
    if (startedAt == null) return;
    _labNoteDictationStartedAt = null;
    final spoken = _labNoteDictationBuffer.toString().trim();
    _labNoteDictationBuffer.clear();
    if (spoken.isEmpty) return;

    final timestamp = DateFormat('yyyy-MM-dd HH:mm:ss').format(startedAt);
    final addition = '$timestamp\n$spoken';
    _setState(() {
      final existing = _labNoteText.trimRight();
      _labNoteText = existing.isEmpty ? addition : '$existing\n\n$addition';
    });
    unawaited(
      AppLogger(
        agentName: 'LabNote',
        toolName: 'dictation',
      ).log('Inserted ${addition.length} characters into the lab note'),
    );
  }

  /// Whether the lab note holds content that is not saved in a file.
  bool get _hasUnsavedLabNote =>
      _labNoteText.trim().isNotEmpty && _labNoteText != _labNoteSavedText;

  /// Saves the lab note under its current or default name before the app
  /// closes. Returns false when the file could not be written.
  Future<bool> _saveLabNoteForClose() async {
    if (!_hasUnsavedLabNote) return true;
    try {
      final file = await LabNoteStore().save(
        name: _labNoteName,
        text: _labNoteText,
      );
      final name = file.uri.pathSegments.last;
      _setState(() {
        _labNoteName = LabNoteFile(
          path: file.path,
          name: name,
          modified: DateTime.now(),
        ).displayName;
        _labNoteSavedText = _labNoteText;
      });
      return true;
    } catch (error) {
      _showErrorSnackBar('Could not save the lab note: $error');
      return false;
    }
  }

  /// Lab note currently loaded or created, for the Waveform Agent.
  ///
  /// Returns null until the note has text, so the agent never reads an empty
  /// or half-created note.
  ({String name, String text})? _labNoteForAi() {
    if (_labNoteText.trim().isEmpty) return null;
    return (name: _labNoteName.trim(), text: _labNoteText);
  }

  /// Appends [text] to the current lab note for the Waveform Agent.
  ///
  /// The addition is attached as a new paragraph and updates the same text
  /// the Lab Notes editor and the PDF report use. The agent confirms the
  /// result through the returned character counts.
  Map<String, dynamic> _appendLabNoteForAi(String text) {
    final addition = text.trim();
    if (addition.isEmpty) {
      return <String, dynamic>{'error': 'The text to append is empty.'};
    }
    if (_labNoteText.trim().isEmpty) {
      return <String, dynamic>{
        'error':
            'No lab note is loaded or created. Ask the user to open Lab Notes '
            'and create or load a note first.',
      };
    }
    final updated = '${_labNoteText.trimRight()}\n\n$addition';
    _setState(() => _labNoteText = updated);
    return <String, dynamic>{
      'ok': true,
      'name': _labNoteName.trim(),
      'appendedCharacters': addition.length,
      'totalCharacters': updated.length,
    };
  }
}
