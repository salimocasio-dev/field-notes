#import "GeneratedPluginRegistrant.h"
#import <Foundation/Foundation.h>

/// Runs `block` and returns the Objective-C exception it raised, or nil. AVAudioEngine raises these
/// (for example from installTap with a format the node does not accept); Swift cannot catch them.
static inline NSException * _Nullable CoquiCatchObjC(void (NS_NOESCAPE ^ _Nonnull block)(void)) {
  @try {
    block();
    return nil;
  } @catch (NSException *e) {
    return e;
  }
}
