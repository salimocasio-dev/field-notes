import type { ReactElement } from "react";
import { CourseText, type CourseLanguage } from "@coqui/ui";
import "./library.css";

/**
 * A local port of the Flutter `NocheCover` (`noche_data.dart`) until `@coqui/ui` has one; see
 * coqui/requests/1785-next-feature-library-needs-next-ui-noche-cover-and-shelf-pieces.md.
 */

export type LibraryCoverSize = "regular" | "small";
export type LibraryCoverTone = "blue" | "plum";

/** Flutter `nocheStableHash`: a 31-bit djb2 of the book id, the same on every platform. */
export function nocheStableHash(bookId: string): number {
  let hash = 5381;
  for (let index = 0; index < bookId.length; index += 1) {
    hash = ((hash << 5) + hash + bookId.charCodeAt(index)) & 0x7fffffff;
  }
  return hash;
}

/** Even hashes are `coverBlue`, odd ones `coverPlum`. */
export function coverToneFor(bookId: string): LibraryCoverTone {
  return nocheStableHash(bookId) % 2 === 0 ? "blue" : "plum";
}

/** The shelf draws a book of an even hash 96 x 132 and the others 90 x 120 (`_BookShelfItem`). */
export function isTallBook(bookId: string): boolean {
  return nocheStableHash(bookId) % 2 === 0;
}

export interface LibraryCoverProps {
  readonly bookId: string;
  readonly title: string;
  readonly course: CourseLanguage;
  readonly size?: LibraryCoverSize;
}

/** A typographic cover. It fills its box: 90 x 120 regular, 60 x 84 small when the caller sets no size. */
export function LibraryCover({ bookId, title, course, size = "regular" }: LibraryCoverProps): ReactElement {
  return (
    <span
      className="library-cover"
      data-size={size}
      data-tone={coverToneFor(bookId)}
      data-testid={`library-cover:${bookId}`}
      aria-hidden="true"
    >
      <span className="library-cover-spine" />
      <span className="library-cover-body">
        <CourseText
          course={course}
          type={size === "small" ? "coverSmall" : "cover"}
          as="span"
          className="library-cover-title"
        >
          {title}
        </CourseText>
        <span className="library-cover-mark" />
      </span>
    </span>
  );
}
