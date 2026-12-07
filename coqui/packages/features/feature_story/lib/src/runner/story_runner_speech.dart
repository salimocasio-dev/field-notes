// Voice loading, audio playback, captions, and speech bubbles for StoryRunner.
part of 'story_runner.dart';

extension _StoryRunnerSpeech on StoryRunner {
  // juego.js: loadVoice
  Future<void> _loadVoice() async {
    LINES = Map<String, dynamic>.of(
      (S['clips'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
    try {
      final ahoraTu = course.fixedClip('story_your_turn');
      final info = course.clip(ahoraTu);
      // a story with speaking turns can say "Ahora tú." even when it does not list the clip
      if (info != null &&
          !LINES.containsKey(ahoraTu) &&
          LINES.values.any((c) => c is Map && jsTruthy(c['tu_turno']))) {
        LINES = {
          ...LINES,
          ahoraTu: {'who': info.who, 'text': info.text},
        };
      }
      final ids = LINES.keys.toList();
      final failed = (await clips.preload(ids)).toSet();
      for (final id in ids) {
        if (!failed.contains(id) && course.clip(id) != null) _have.add(id);
      }
      VOICE = ids.every(_have.contains);
      await _refreshSpeech();
    } catch (_) {
      // juego.js: `try{...}catch(e){}`: no voice, the lines are timed
    }
  }

  Future<void> _refreshSpeech() async {
    try {
      _speechOk = await speech.available();
    } catch (_) {
      _speechOk = false;
    }
  }

  // ---------- sound ----------

  // juego.js: tone
  void _tone(num f0, num at, num dur, [String? type, num? vol, num? f1]) {
    obs.tone(['tone', f0, at, dur, type, vol, f1]);
    clips.tone(
      f0.toDouble(),
      at: at.toDouble(),
      dur: dur.toDouble(),
      wave: type == null || type.isEmpty ? 'square' : type,
      vol: vol == null || vol == 0 ? .05 : vol.toDouble(),
      toHz: f1 == null || f1 == 0 ? null : f1.toDouble(),
    );
  }

  void _toggleMute() {
    clips.muted = !clips.muted;
    view.muted = clips.muted;
    view.changed();
  }

  void _toggleTxt() {
    if (_txt == TxtMode.no) {
      _txt = _lastOnTxt;
      if (view.speakingNow &&
          _lastLineClip != null &&
          !SINLETRAS &&
          _txt == TxtMode.con) {
        muestra(_lastLineClip!);
      }
    } else {
      _lastOnTxt = _txt;
      _txt = TxtMode.no;
      timers.clear(_capT);
      if (!MBUB) timers.clear(_bubT);
      view.captionOn = false;
      if (!MBUB) {
        view.bubbleOn = false;
        BUBQ = null;
        view.bubbleWho = null;
      }
    }
    view.txtOn = txtOn;
    view.changed();
  }

  bool _canHearAgain() {
    if (!running || view.speakingNow || _habOcupado() || HAB.est == 'ok') {
      return false;
    }
    return _replayClipId() != null;
  }

  String? _replayClipId() {
    final c = _turnReplayClip;
    if (c != null && c.isNotEmpty) return c;
    final pLine = pendingNow?.line;
    if (pLine != null && pLine.isNotEmpty) return pLine;
    final last = _lastLineClip;
    if (last != null && last.isNotEmpty) return last;
    return null;
  }

  void _hearAgain() {
    if (!canHearAgain) return;
    final id = _replayClipId();
    if (id == null) return;
    view.replayCount++;
    view.micMissed = false;
    view.changed();
    if (VOICE && _has(id)) {
      unawaited(playClip(id));
    } else if (LINES[id] != null) {
      unawaited(say(id, 0).catchError((Object _) {}));
    }
  }

  void _syncSpeakingNow() {
    final nowSpeaking = speaking > 0 || _untimedSpeaking > 0;
    if (view.speakingNow != nowSpeaking) {
      view.speakingNow = nowSpeaking;
      view.changed();
    }
  }

  String? _yourTurnClipId() {
    try {
      return course.fixedClip('story_your_turn');
    } catch (_) {
      return null;
    }
  }

  String _clipText(String id) {
    final cl = LINES[id];
    if (cl is Map && cl['text'] is String) return (cl['text'] as String).trim();
    return course.clip(id)?.text.trim() ?? '';
  }

  ({String speaker, String line}) _speakerAndLine(String id) {
    final cl = LINES[id];
    if (cl is! Map) return (speaker: '', line: '');
    final rawText = cl['text'] is String ? (cl['text'] as String).trim() : '';
    final explicitSpeaker = cl['speaker'] is String
        ? (cl['speaker'] as String).trim()
        : '';
    if (explicitSpeaker.isNotEmpty) {
      return (speaker: explicitSpeaker, line: rawText);
    }
    final habla = cl['habla'];
    if (jsTruthy(habla)) {
      final i = rawText.indexOf(': ');
      if (i > 0) {
        return (
          speaker: rawText.substring(0, i).trim(),
          line: rawText.substring(i + 2).trim(),
        );
      }
    }
    return (speaker: '', line: rawText);
  }

  String _promptPrefixFor(String id) {
    final cl = LINES[id];
    if (cl is Map && cl['prompt'] is String) {
      final p = (cl['prompt'] as String).trim();
      if (p.isNotEmpty) return '$p ';
    }
    final ytId = _yourTurnClipId();
    if (ytId != null) {
      var yt = _clipText(ytId);
      while (yt.endsWith('.') || yt.endsWith(':')) {
        yt = yt.substring(0, yt.length - 1).trimRight();
      }
      if (yt.isNotEmpty) return '$yt: ';
    }
    return '';
  }

  void _recordSpokenClip(String id) {
    if (SINLETRAS) return;
    final sl = _speakerAndLine(id);
    final changed = view.speaker != sl.speaker;
    view.speaker = sl.speaker;
    final ytId = _yourTurnClipId();
    if (id != ytId && (sl.line.isNotEmpty || sl.speaker.isNotEmpty)) {
      _lastLineClip = id;
      _lastSpeaker = sl.speaker;
      _lastLine = sl.line;
    }
    if (changed) view.changed();
  }

  // juego.js: words
  int _words(String id) {
    final cl = LINES[id];
    var t = cl is Map ? cl['text'] : null;
    if (t is! String || t.isEmpty) t = 'x x';
    return t.split(RegExp(r'\s+')).length;
  }

  bool _has(String id) => _have.contains(id);

  // juego.js: dur
  double _dur(String id) {
    if (VOICE && _has(id)) {
      final c = course.clip(id)!;
      return (c.endMs - c.startMs) / 1000;
    }
    return (360 * _words(id) + 300) / 1000;
  }

  // juego.js: playClip
  Future<bool> _playClipPublic(String id) {
    if (_inSay == 0) {
      final cl = LINES[id];
      obs.clip(
        id,
        'clip',
        cl is Map ? cl['who'] as String? : null,
        cl is Map ? partes(id).quien : null,
        !(VOICE && _has(id)),
      );
    }
    return _playClip(id);
  }

  Future<bool> _playClip(String id) {
    if (!VOICE || !_has(id)) return Future<bool>.value(false);
    final token = Object(), c = Completer<bool>();
    speaking++;
    _syncSpeakingNow();
    live.add(token);
    TALK = partes(id).quien;
    _recordSpokenClip(id);
    letras(id);
    var done = false;
    void end(bool v) {
      if (done) return;
      done = true;
      speaking = math.max(0, speaking - 1);
      live.remove(token);
      _ends.remove(token);
      TALK = null;
      _syncSpeakingNow();
      letrasFin(id, v);
      c.complete(v);
    }

    _ends[token] = end;
    // after a speaking turn (iPhone) a clip may never report its end: every clip gets its length + 1 s, so the story
    // cannot hang
    Duration? limit;
    if (HAB.guard) {
      final i = course.clip(id)!;
      limit = Duration(milliseconds: i.endMs - i.startMs + 1000); // non-motion
    }
    clips.play(id, limit: limit).then(end, onError: (Object _) => end(false));
    return c.future;
  }

  // juego.js: hush
  void _hush() {
    final was = live.isNotEmpty;
    for (final t in List.of(live)) {
      _ends[t]?.call(false);
    }
    if (was) unawaited(clips.stop());
  }

  // juego.js: say
  Future<void> _sayPublic(String id, [num? gap]) {
    final cl = LINES[id];
    obs.clip(
      id,
      'say',
      cl is Map ? cl['who'] as String? : null,
      cl is Map ? partes(id).quien : null,
      !(VOICE && _has(id)),
    );
    _inSay++;
    try {
      return _say(id, gap);
    } finally {
      _inSay--;
    }
  }

  Future<void> _say(String id, num? gap) async {
    final my = runId, g = (gap ?? 420) / FAST;
    if (VOICE && _has(id)) {
      final ok = await _playClip(id);
      if (ok) await sleep(g);
    } else {
      TALK = partes(id).quien;
      _untimedSpeaking++;
      _syncSpeakingNow();
      _recordSpokenClip(id);
      letras(id);
      try {
        await sleep(dur(id) * 1000 / FAST);
      } finally {
        _untimedSpeaking = math.max(0, _untimedSpeaking - 1);
        TALK = null;
        _syncSpeakingNow();
      }
      letrasFin(id, true);
      await sleep(g);
    }
    if (my != runId) throw const StopSignal();
  }

  // ---------- the words on screen: speech bubbles and captions ----------

  // juego.js: partes
  Partes _partes(String id) {
    final cl = LINES[id] is Map ? LINES[id] as Map : const {};
    final text = cl['text'];
    final t = text is String ? text : '';
    if (cl['who'] == 'tu') return (cap: null, quien: 'coqui', bub: t, all: t);
    final habla = cl['habla'];
    if (jsTruthy(habla)) {
      final i = t.indexOf(': ');
      if (i > 0) {
        return (
          cap: t.substring(0, i + 1),
          quien: habla as String,
          bub: t.substring(i + 2),
          all: t,
        );
      }
    }
    return (cap: t, quien: null, bub: null, all: t);
  }

  // juego.js: donde
  List<num>? _donde(String? quien) {
    if (quien == null || quien.isEmpty) return null;
    if (quien == 'coqui') {
      final q = W['cq'] as Map<String, dynamic>;
      if (!jsTruthy(q['vis'])) return null;
      final b = frogBox(q);
      return [
        b.x + b.w / 2,
        b.y + jsRound(q['dy'] as num) - (jsTruthy(q['bub']) ? 19 : 1),
      ];
    }
    return E.talkAt(quien, W);
  }

  String? _activeBubbleClipId() {
    if (MBUB && HAB.log.isNotEmpty) {
      final id = HAB.log.last['id'];
      if (id is String && id.isNotEmpty) return id;
    }
    return _shownLine;
  }

  BubblePlacement? _placeBubbleFor({
    required double cw,
    required double ch,
    required double bw,
    required double bh,
    MicAnchor? mic,
    void Function()? onWordsCoverCards,
  }) {
    final who = BUBQ;
    if (who == null) return null;
    final bandTop = bandTopOn(ch);
    if (who == 'mic') {
      return placeAboveMic(mic ?? micAnchor, bw, bandTop: bandTop);
    }
    final q = W['cq'] as Map<String, dynamic>;
    final pl = placeBubble(
      who: who,
      cam: cam,
      cw: cw,
      ch: ch,
      bw: bw,
      bh: bh,
      frog: frogBox(q),
      frogDy: q['dy'] as num,
      at: donde(who),
      bandTop: bandTop,
    );
    // a words bubble that would sit over the answer cards is not drawn: the whole line goes to the caption
    if (pl != null &&
        view.bubbleKind == BubbleKind.words &&
        !MBUB &&
        bw > 0 &&
        bh > 0 &&
        bubbleCoversCards(pl, bw, bh, cw, ch)) {
      (onWordsCoverCards ?? wordsToCaption)();
      return null;
    }
    return pl;
  }

  void _wordsToCaption() {
    if (MBUB ||
        !view.bubbleOn ||
        view.bubbleKind != BubbleKind.words ||
        _shownLine == null) {
      return;
    }
    final p = partes(_shownLine!);
    view.caption = p.all;
    view.captionOn = p.all.isNotEmpty;
    BUBQ = null;
    view.bubbleOn = false;
    view.bubbleWho = null;
    view.bubbleEstate = '';
    view.changed();
  }

  // juego.js: muestra
  void _muestra(String id) {
    _shownLine = id;
    final p = partes(id);
    var cap = p.cap, bub = p.bub;
    if (bub != null && bub.isNotEmpty && donde(p.quien) == null) {
      cap = p.all;
      bub = null;
    }
    timers.clear(_capT);
    if (!MBUB) timers.clear(_bubT);
    view.caption = cap ?? '';
    view.captionOn = cap != null && cap.isNotEmpty;
    if (MBUB) {
      view.changed();
      return;
    }
    // while a speaking turn shows its mic bubble, the caption may change but the bubble stays
    if (bub != null && bub.isNotEmpty) {
      BUBQ = p.quien;
      view.bubbleKind = BubbleKind.words;
      view.bubbleText = bub;
      view.bubbleOn = true;
      view.bubbleWho = BUBQ;
      view.bubbleEstate = '';
    } else {
      BUBQ = null;
      view.bubbleOn = false;
      view.bubbleWho = null;
      view.bubbleEstate = '';
    }
    view.changed();
  }

  // juego.js: borra
  void _borra(num ms) {
    timers.clear(_capT);
    timers.clear(_bubT);
    _capT = timers.setTimeout(() {
      view.captionOn = false;
      view.changed();
    }, ms);
    _bubT = timers.setTimeout(() {
      if (MBUB) return;
      view.bubbleOn = false;
      BUBQ = null;
      view.bubbleWho = null;
      view.changed();
    }, ms * .7);
  }

  // juego.js: letras
  void _letras(String id) {
    if (TXT == TxtMode.con && !SINLETRAS) muestra(id);
  }

  // juego.js: letrasFin
  void _letrasFin(String id, bool done) {
    if (TXT == TxtMode.no || SINLETRAS) return;
    if (TXT == TxtMode.tras) {
      if (!done) return;
      muestra(id);
      final cl = LINES[id] is Map ? LINES[id] as Map : const {};
      final t = cl['text'] is String ? cl['text'] as String : '';
      borra(math.max(1800, t.length * 70) / FAST);
      return;
    }
    borra(1700 / FAST);
  }

  // juego.js: callaLetras
  void _callaLetras() {
    timers.clear(_capT);
    timers.clear(_bubT);
    _shownLine = null;
    view.captionOn = false;
    view.speaker = '';
    view.bubbleOn = false;
    view.bubbleEstate = '';
    BUBQ = null;
    view.bubbleWho = null;
    MBUB = false;
    view.changed();
  }
}
