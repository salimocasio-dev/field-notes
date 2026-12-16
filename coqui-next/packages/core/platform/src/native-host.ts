import { Capacitor } from '@capacitor/core';

/** True in the Android and iOS apps, false in a browser. */
export function isNativeHost(
  capacitor: { isNativePlatform(): boolean } = Capacitor,
): boolean {
  return capacitor.isNativePlatform();
}
