import 'package:feature_town/src/creator_catalog.dart';

/// Single source of truth for all Town Character Creator & entry screen wording.
abstract final class TownWording {
  static const String tabLabel = 'Town';
  static const String creatorTitle = 'Your character';
  static const String back = 'Back';
  static const String previewLabel = 'Character preview';
  static const String turnLeft = 'Turn left';
  static const String turnRight = 'Turn right';
  static const String poseGroup = 'Pose';
  static const String poseIdle = 'Idle';
  static const String poseWalk = 'Walk';
  static const String skinToneLabel = 'Skin tone';
  static const String hairColorLabel = 'Hair color';
  static const String accentColorLabel = 'Outfit color';
  static const String outfitLabel = 'Outfit';
  static const String hairStyleLabel = 'Hair style';
  static const String gearLabel = 'Gear';
  static const String gearHint = 'Pick any';
  static const String startButton = 'Start';
  static const String saveButton = 'Save';
  static const String homeTitle = 'Home';
  static const String closetButton = 'Mirror & closet';
  static const String closetSubtitle =
      'Change how your character looks anytime.';

  // Outfits
  static const String bodyCasualTee = 'Tee';
  static const String bodyHoodie = 'Hoodie';
  static const String bodyCasualSkirt = 'Skirt';
  static const String bodyWorkShirt = 'Work shirt';
  static const String bodyCardigan = 'Cardigan';

  // Hair styles
  static const String hairShortMessy = 'Short';
  static const String hairSidePart = 'Side part';
  static const String hairFade = 'Fade';
  static const String hairCurlyAfro = 'Curls';
  static const String hairBob = 'Bob';
  static const String hairWavyMid = 'Wavy';
  static const String hairLongStraight = 'Long';
  static const String hairPonytail = 'Ponytail';
  static const String hairBun = 'Bun';
  static const String hairBraids = 'Braids';

  // Starter gear
  static const String gearGlasses = 'Glasses';
  static const String gearCap = 'Cap';
  static const String gearBackpack = 'Backpack';

  /// Semantic description for the live preview stage.
  static String previewDescription(CreatorDirection dir, CreatorPose pose) {
    final facing = switch (dir) {
      CreatorDirection.front => 'facing you',
      CreatorDirection.right => 'facing right',
      CreatorDirection.back => 'facing away',
      CreatorDirection.left => 'facing left',
    };
    final action = switch (pose) {
      CreatorPose.idle => 'standing still',
      CreatorPose.walk => 'walking',
    };
    return 'Your character, $facing, $action.';
  }
}
