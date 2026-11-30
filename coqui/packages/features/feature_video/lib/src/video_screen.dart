import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:material_ui/material_ui.dart';

/// One YouTube video. To be built (#458): the player and the controls under it.
class VideoScreen extends StatelessWidget {
  const VideoScreen({super.key, required this.services, required this.videoId});

  final Services services;
  final String videoId;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
