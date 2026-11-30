import 'package:coqui_contracts/src/course.dart';

/// What happens in a call with Danny (llamada.js: the session's handlers).
sealed class CallEvent {
  const CallEvent();
}

/// onConnect.
final class Connected extends CallEvent {
  const Connected();
}

/// onMessage from the agent: one of Danny's lines.
final class AgentLine extends CallEvent {
  const AgentLine(this.text);
  final String text;
}

/// onMessage from the user: what was heard of the learner.
final class Heard extends CallEvent {
  const Heard(this.text);
  final String text;
}

/// onModeChange.
// DECISION(order 02): the mode stays the string the session gives
// ('speaking' or 'listening'), as llamada.js reads `m.mode`.
final class Mode extends CallEvent {
  const Mode(this.mode);
  final String mode;
}

/// A client tool the agent called, with its arguments (llamada.js: show_picture, {picture}).
final class Tool extends CallEvent {
  const Tool(this.name, this.args);
  final String name;
  final Map<String, dynamic> args;
}

/// onError.
final class CallError extends CallEvent {
  const CallError(this.message);
  final String message;
}

/// onDisconnect, with its reason ('user', 'agent', ...).
final class Ended extends CallEvent {
  const Ended(this.reason);
  final String reason;
}

/// Why a call could not start (llamada.js, inicia, and the line its call screen shows for each).
enum CallStartFailure {
  /// The microphone was refused: startSession's error name and message match
  /// `/NotAllowed|PermissionDenied|NotFound|Permission|microphone|denied/i`.
  /// "The microphone is off. Allow it in your browser to call."
  microphone,

  /// The voice library did not load (precarga gave false).
  /// "The voice part did not load. Check your connection and try again."
  library,

  /// startSession failed in any other way.
  /// "The call did not start. Check your connection and try again."
  failed,

  /// No calls here: a phone build, or a build with calls off (`AppInfo.callsAllowed`). The old page has no
  /// such case; the call screen is never opened there (the card says calls come later).
  unavailable,

  /// The call-token server refused: the caller's daily call cap is reached
  /// (`429 daily_limit_reached`, `docs/proyecto/25-call-token-server.md`).
  dailyLimit,

  /// The call-token server refused the caller's credential: missing, expired,
  /// revoked or invalid (`401 auth_required` / `auth_invalid`).
  authRequired,

  /// The call-token server's global daily circuit breaker is reached
  /// (`503 service_busy`). Any other token-server refusal is [failed].
  serviceBusy,
}

/// What [CallSession.start] throws when the call cannot start (order 19b). Its text is `<name>: <message>`:
/// [name] is the client's own error name where there is one (a refused microphone is "NotAllowedError"),
/// so llamada.js's own test on the error's name and message still works on `'$e'`.
class CallStartError implements Exception {
  const CallStartError(this.kind, this.message, {String? name})
    : name =
          name ??
          (kind == CallStartFailure.microphone
              ? 'NotAllowedError'
              : kind == CallStartFailure.library
              ? 'LibraryError'
              : kind == CallStartFailure.unavailable
              ? 'NotAvailable'
              : kind == CallStartFailure.dailyLimit
              ? 'DailyLimitError'
              : kind == CallStartFailure.authRequired
              ? 'AuthRequiredError'
              : kind == CallStartFailure.serviceBusy
              ? 'ServiceBusyError'
              : 'Error');

  final CallStartFailure kind;
  final String message;

  /// The error's name: the client's own, or one for the kind.
  final String name;

  @override
  String toString() => '$name: $message';
}

/// A short-lived call credential minted by the call-token server
/// (`docs/proyecto/25-call-token-server.md`). Holds either [signedUrl]
/// (WebSocket) or [conversationToken] (WebRTC by default), never both and never
/// neither. The constructors throw [ArgumentError] otherwise.
class CallToken {
  CallToken({
    this.signedUrl,
    this.conversationToken,
    String? connectionType,
    this.expiresAt,
    this.maxDurationSeconds,
    this.dailyLimit,
    this.remainingToday,
  }) : connectionType =
           connectionType ?? (signedUrl != null ? 'websocket' : 'webrtc') {
    if (signedUrl != null && signedUrl!.trim().isEmpty) {
      throw ArgumentError.value(signedUrl, 'signedUrl', 'Must not be empty.');
    }
    if (conversationToken != null && conversationToken!.trim().isEmpty) {
      throw ArgumentError.value(
        conversationToken,
        'conversationToken',
        'Must not be empty.',
      );
    }
    if ((signedUrl == null) == (conversationToken == null)) {
      throw ArgumentError(
        'Provide exactly one of signedUrl or conversationToken.',
      );
    }
    if (this.connectionType.trim().isEmpty) {
      throw ArgumentError.value(
        this.connectionType,
        'connectionType',
        'Must not be empty.',
      );
    }
    if (signedUrl != null && this.connectionType != 'websocket') {
      throw ArgumentError.value(
        this.connectionType,
        'connectionType',
        'signedUrl requires connectionType "websocket".',
      );
    }
  }

  /// Creates a token backed by a signed WebSocket URL.
  CallToken.signedUrl(
    String signedUrl, {
    String connectionType = 'websocket',
    DateTime? expiresAt,
    int? maxDurationSeconds,
    int? dailyLimit,
    int? remainingToday,
  }) : this(
         signedUrl: signedUrl,
         connectionType: connectionType,
         expiresAt: expiresAt,
         maxDurationSeconds: maxDurationSeconds,
         dailyLimit: dailyLimit,
         remainingToday: remainingToday,
       );

  /// Creates a token backed by a WebRTC conversation token.
  CallToken.conversationToken(
    String conversationToken, {
    String connectionType = 'webrtc',
    DateTime? expiresAt,
    int? maxDurationSeconds,
    int? dailyLimit,
    int? remainingToday,
  }) : this(
         conversationToken: conversationToken,
         connectionType: connectionType,
         expiresAt: expiresAt,
         maxDurationSeconds: maxDurationSeconds,
         dailyLimit: dailyLimit,
         remainingToday: remainingToday,
       );

  /// Short-lived signed WebSocket URL (`wss://...`). Mutually exclusive with [conversationToken].
  final String? signedUrl;

  /// Short-lived conversation token (WebRTC). Mutually exclusive with [signedUrl].
  final String? conversationToken;

  /// Connection transport passed to ElevenLabs `startSession` (`'websocket'` or `'webrtc'`).
  final String connectionType;

  /// When the minted token expires, if supplied by the server.
  final DateTime? expiresAt;

  /// Server-enforced hard duration cap for this call, in seconds.
  final int? maxDurationSeconds;

  /// Caller's daily call cap, if reported by the server.
  final int? dailyLimit;

  /// Remaining calls for the caller today, if reported by the server.
  final int? remainingToday;
}

/// Fetches a short-lived [CallToken] for a call from the token server. A
/// refusal is thrown as a [CallStartError] (for the server's own refusals,
/// [CallStartFailure.dailyLimit], [CallStartFailure.authRequired] or
/// [CallStartFailure.serviceBusy]); it never returns a token it did not get.
abstract interface class CallTokenSource {
  Future<CallToken> fetchToken(
    CallBrief brief, {
    List<String> wordsOpen = const [],
    List<String> wordsHeard = const [],
  });
}

/// The call with Danny (llamada.js: startSession and the conversation it returns).
abstract interface class CallSession {
  bool get available; // false in a phone build until there is a token server
  /// Starts the session. Throws [CallStartError], and nothing else, when the call cannot start: the
  /// microphone is refused, the voice library did not load, the call fails, there are no calls here, or the call-token server refuses (daily limit,
  /// credential, busy).
  Future<void> start(CallBrief brief, Map<String, String> variables);
  Stream<CallEvent> get events;
  void send(String text);
  void setVolume(double v);

  /// The learner's level now, 0 to 1 (llamada.js: conv.getInputVolume()).
  double inputVolume();

  /// Danny's level now, 0 to 1 (llamada.js: conv.getOutputVolume()).
  double outputVolume();
  Future<void> end();
}
