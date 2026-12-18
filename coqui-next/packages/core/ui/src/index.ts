/// <reference types="vite/client" />
// The only public surface of @coqui/ui. Import styles come along with the pieces that use them.

export { nocheColors, nocheCoverColors } from "./tokens/colors.ts";
export type { NocheColorName, NocheCoverColors, NocheCoverName } from "./tokens/colors.ts";
export { nocheSize } from "./tokens/size.ts";
export type { NocheSizeName } from "./tokens/size.ts";
export { forScript, fontStack, kebab, nocheDerivedType, nocheFont, nocheType, typeClass } from "./tokens/type.ts";
export type { NocheDerivedTypeName, NocheFontFamily, NocheTypeName, NocheTypeStyle } from "./tokens/type.ts";

export { nocheCubics, nocheCurves, nocheLoops, nocheMotion } from "./motion/motion.ts";
export type { NocheMotionData } from "./motion/motion.ts";
export { prefersReducedMotion, useNocheMotion, useReducedMotion } from "./motion/useReducedMotion.ts";

export { courseAttributes, resolveCourseLanguage } from "./language/course.ts";
export type { CourseAttributes, CourseLanguage, ResolvedCourseLanguage, TextDirection } from "./language/course.ts";
export { CourseText } from "./language/CourseText.tsx";
export type { CourseTextProps, CourseTextTag } from "./language/CourseText.tsx";

export { a11yLabel, nocheA11y, nocheA11yEnglish } from "./a11y/labels.ts";
export type { A11yLabelOptions, NocheA11yRole } from "./a11y/labels.ts";

export { nocheIcons, nocheTouchApp, svgCircle, svgRect } from "./icons/icons.ts";
export type { NocheIconData, NocheIconName, NocheIconShape } from "./icons/icons.ts";
export { NocheIcon } from "./icons/NocheIcon.tsx";
export type { NocheIconProps } from "./icons/NocheIcon.tsx";

export { NocheRoot } from "./screen/NocheRoot.tsx";
export type { NocheRootProps } from "./screen/NocheRoot.tsx";
export { NocheScreen } from "./screen/NocheScreen.tsx";
export type { NocheScreenProps } from "./screen/NocheScreen.tsx";
export { useNextAction } from "./screen/nextAction.ts";

export { NocheNextButton } from "./controls/NocheNextButton.tsx";
export type { NocheNextButtonProps } from "./controls/NocheNextButton.tsx";
export { NocheTextButton } from "./controls/NocheTextButton.tsx";
export type { NocheTextButtonProps } from "./controls/NocheTextButton.tsx";
export { NocheOutlineButton } from "./controls/NocheOutlineButton.tsx";
export type { NocheOutlineButtonProps } from "./controls/NocheOutlineButton.tsx";
export { NocheIconButton } from "./controls/NocheIconButton.tsx";
export type { NocheIconButtonProps } from "./controls/NocheIconButton.tsx";
export { NochePill } from "./controls/NochePill.tsx";
export type { NochePillProps } from "./controls/NochePill.tsx";
export { NocheMapDisc } from "./controls/NocheMapDisc.tsx";
export type { NocheMapDiscProps } from "./controls/NocheMapDisc.tsx";

export { NocheCard } from "./card/NocheCard.tsx";
export type { NocheCardProps, NocheCardVariant } from "./card/NocheCard.tsx";
export { NocheChip } from "./card/NocheChip.tsx";
export type { NocheChipProps } from "./card/NocheChip.tsx";
export { NocheSectionLabel } from "./rows/NocheSectionLabel.tsx";
export type { NocheSectionLabelProps } from "./rows/NocheSectionLabel.tsx";
export { NocheSwitchRow } from "./rows/NocheSwitchRow.tsx";
export type { NocheSwitchRowProps } from "./rows/NocheSwitchRow.tsx";
export { NocheSegmented } from "./segmented/NocheSegmented.tsx";
export type { NocheSegmentedProps, NocheSegmentOption } from "./segmented/NocheSegmented.tsx";
export { NocheProgressBar } from "./progress/NocheProgressBar.tsx";
export type { NocheProgressBarProps, NocheProgressTone } from "./progress/NocheProgressBar.tsx";
export { NocheTabBar, nocheTabs } from "./tabbar/NocheTabBar.tsx";
export type { NocheTabBarProps, NocheTabId } from "./tabbar/NocheTabBar.tsx";

export { NocheTag, nocheTagIconSize, nocheTagMaxChipWidth, nocheTagTouchInset } from "./tag/NocheTag.tsx";
export type { NocheTagGrow, NocheTagKind, NocheTagProps } from "./tag/NocheTag.tsx";

export { NocheMic, nocheMicStates } from "./mic/NocheMic.tsx";
export type { NocheMicProps, NocheMicState } from "./mic/NocheMic.tsx";
export { barHeightsForLevel, barMotion, micBars } from "./mic/bars.ts";
export type { BarMotion } from "./mic/bars.ts";

export { NocheSheet, nocheSheetDragToClose } from "./sheet/NocheSheet.tsx";
export type { NocheSheetProps } from "./sheet/NocheSheet.tsx";

export { NocheCaption } from "./caption/NocheCaption.tsx";
export type { CaptionWord, NocheCaptionProps } from "./caption/NocheCaption.tsx";
export { captionFitSteps, captionMaxRows } from "./caption/fit.ts";
export type { CaptionSize } from "./caption/fit.ts";
export { popoverPlacementFor } from "./caption/placement.ts";
export type { Box, PlacementInput, PopoverPlacement, Size } from "./caption/placement.ts";
