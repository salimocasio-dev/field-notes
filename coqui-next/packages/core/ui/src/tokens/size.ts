/** Noche spatial tokens in CSS px, same names and numbers as the Flutter `NocheSize`. */
export const nocheSize = {
  touch: 48,
  pill: 24,
  pillRadius: 24,
  card: 24,
  cardRadius: 24,
  tile: 16,
  tileRadius: 16,
  chip: 32,
  chipHeight: 32,
  chipRadius: 16,
  tabBar: 64,
  tabBarHeight: 64,
  tabBarRadius: 32,
  tabBarInset: 16,
  primary: 56,
  primaryHeight: 56,
  primaryRadius: 28,
  playBar: 72,
  playBarHeight: 72,
  playBarRadius: 36,
  mic: 96,
  disc: 64,
  aboveTabBar: 104,
  grid: 8,
} as const;

export type NocheSizeName = keyof typeof nocheSize;
