/// The seam for subtitles made by Coquí instead of imported by the learner.
library;

/// Off until the provider story lands. Turning it on needs Salim's yes on any
/// cost.
const bool kEnableAutoTranscripts = false;

/// Makes subtitles for one video. There is no real provider yet.
abstract interface class AutoTranscriptProvider {
  /// The raw `.vtt` or `.srt` text for [videoId]. Throws when it cannot.
  Future<String> generate(String videoId);
}
