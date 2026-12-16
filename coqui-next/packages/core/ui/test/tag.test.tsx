import { act, fireEvent, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { NocheTag } from "../src/tag/NocheTag.tsx";
import type { NocheTagKind } from "../src/tag/NocheTag.tsx";
import { mockReducedMotion } from "./media.ts";
import { arabic, renderScreen, spanish, transitionEnd } from "./render.tsx";

afterEach(() => {
  vi.unstubAllGlobals();
});

const kinds: NocheTagKind[] = ["rest", "named", "next", "here", "locked"];

describe("NocheTag", () => {
  it.each(kinds)("draws the %s kind", (kind) => {
    const { container } = renderScreen(<NocheTag kind={kind} icon="map" name="La cocina" course={spanish} />);
    expect(container.querySelector(".noche-tag")).toHaveAttribute("data-kind", kind);
  });

  it("is a span with no handler and a button with one", () => {
    const onPress = vi.fn();
    const { container, rerender } = renderScreen(<NocheTag kind="named" icon="map" name="La cocina" course={spanish} />);
    expect(container.querySelector(".noche-tag")?.tagName).toBe("SPAN");
    expect(screen.queryByRole("button")).toBeNull();
    rerender(<NocheTag kind="named" icon="map" name="La sala" course={spanish} onPress={onPress} />);
    fireEvent.click(screen.getByRole("button", { name: "La sala" }));
    expect(onPress).toHaveBeenCalledTimes(1);
  });

  it("the accessible name is a hidden span in the course language, and the drawn name is hidden", () => {
    const { container } = renderScreen(<NocheTag kind="named" icon="map" name="المطبخ" course={arabic} />, "rtl");
    const spoken = container.querySelector(".noche-visually-hidden");
    expect(spoken).toHaveTextContent("المطبخ");
    expect(spoken).toHaveAttribute("lang", "ar");
    expect(spoken).toHaveAttribute("dir", "rtl");
    expect(spoken).toHaveAttribute("translate", "no");
    const drawn = container.querySelector(".noche-tag__name");
    expect(drawn).toHaveAttribute("aria-hidden", "true");
    expect(drawn).toHaveAttribute("lang", "ar");
    expect(drawn).toHaveAttribute("data-script", "Arab");
  });

  it("a button is named by the course name", () => {
    renderScreen(<NocheTag kind="named" icon="map" name="La cocina" course={spanish} onPress={vi.fn()} />);
    expect(screen.getByRole("button", { name: "La cocina" })).toBeInTheDocument();
  });

  it("locked always draws the padlock and adds the English word Locked", () => {
    const { container } = renderScreen(<NocheTag kind="locked" icon="map" name="El patio" course={spanish} onPress={vi.fn()} />);
    expect(screen.getByRole("button", { name: "El patio, Locked" })).toBeInTheDocument();
    // The padlock, not the map: its first path is the 14 x 9 rectangle.
    expect(container.querySelector(".noche-tag__chip svg path")).toHaveAttribute("d", expect.stringContaining("M7 11"));
    expect(container.querySelector('[lang="en"]')).toHaveTextContent("Locked");
  });

  it("an icon-less locked tag still draws the padlock", () => {
    const { container } = renderScreen(<NocheTag kind="locked" course={spanish} label="Patio" />);
    expect(container.querySelector(".noche-tag__chip svg")).not.toBeNull();
    expect(container.querySelector(".noche-tag")).toHaveTextContent("Patio");
  });

  it("here is the current location", () => {
    const { container } = renderScreen(<NocheTag kind="here" icon="map" name="La sala" course={spanish} />);
    expect(container.querySelector(".noche-tag")).toHaveAttribute("aria-current", "location");
  });

  it("only here is the current location", () => {
    const { container } = renderScreen(<NocheTag kind="named" icon="map" name="La sala" course={spanish} />);
    expect(container.querySelector(".noche-tag")).not.toHaveAttribute("aria-current");
  });

  it("next claims the orange; a second next draws as named", () => {
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    const { container } = renderScreen(
      <>
        <NocheTag kind="next" icon="map" name="La cocina" course={spanish} />
        <NocheTag kind="next" icon="map" name="El patio" course={spanish} />
      </>,
    );
    const tags = container.querySelectorAll(".noche-tag");
    expect(tags[0]).toHaveAttribute("data-kind", "next");
    expect(tags[1]).toHaveAttribute("data-kind", "named");
  });

  it("rest shows no name, named opens it", () => {
    const { container, rerender } = renderScreen(<NocheTag kind="rest" icon="map" name="La cocina" course={spanish} />);
    expect(container.querySelector(".noche-tag")).toHaveAttribute("data-open", "false");
    expect(container.querySelector(".noche-tag")).toHaveAttribute("data-icon", "true");
    rerender(<NocheTag kind="named" icon="map" name="La cocina" course={spanish} />);
    expect(container.querySelector(".noche-tag")).toHaveAttribute("data-open", "true");
  });

  it("an icon-only tag has no name part and a text-only tag no icon", () => {
    const { container } = renderScreen(
      <>
        <NocheTag kind="rest" icon="map" label="Kitchen" course={spanish} />
        <NocheTag kind="named" name="La sala" course={spanish} />
      </>,
    );
    const [iconOnly, textOnly] = [...container.querySelectorAll(".noche-tag")];
    expect(iconOnly?.querySelector(".noche-tag__reveal")).toBeNull();
    expect(textOnly?.querySelector("svg")).toBeNull();
    expect(textOnly).toHaveAttribute("data-icon", "false");
  });

  it("carries the grow direction", () => {
    const { container } = renderScreen(
      <>
        <NocheTag kind="named" icon="map" name="a" course={spanish} grow="start" />
        <NocheTag kind="named" icon="map" name="b" course={spanish} />
        <NocheTag kind="named" icon="map" name="c" course={spanish} grow="center" />
      </>,
    );
    expect([...container.querySelectorAll(".noche-tag")].map((tag) => tag.getAttribute("data-grow"))).toEqual(["start", "end", "center"]);
  });

  describe("a name that goes away", () => {
    const named = <NocheTag kind="named" icon="map" name="La cocina" course={spanish} />;
    const gone = <NocheTag kind="named" icon="map" course={spanish} label="Kitchen" />;

    it("stays drawn while it closes, is not read, and is removed when the close ends", () => {
      mockReducedMotion(false);
      const view = renderScreen(named);
      expect(screen.getByText("La cocina", { selector: ".noche-visually-hidden" })).toBeInTheDocument();
      view.rerender(gone);
      const drawn = view.container.querySelector(".noche-tag__name");
      expect(drawn).toHaveTextContent("La cocina");
      expect(drawn).toHaveAttribute("aria-hidden", "true");
      expect(screen.queryByText("La cocina", { selector: ".noche-visually-hidden" })).toBeNull();
      expect(view.container.querySelector(".noche-tag")).toHaveAttribute("data-open", "false");
      act(() => {
        transitionEnd(view.container.querySelector(".noche-tag__reveal") ?? view.container, "grid-template-columns");
      });
      expect(view.container.querySelector(".noche-tag__name")).toBeNull();
    });

    it("another property finishing does not remove it", () => {
      mockReducedMotion(false);
      const view = renderScreen(named);
      view.rerender(gone);
      act(() => {
        transitionEnd(view.container.querySelector(".noche-tag__reveal") ?? view.container, "background-color");
      });
      expect(view.container.querySelector(".noche-tag__name")).not.toBeNull();
    });

    it("a new name shows at once, even while one is closing", () => {
      mockReducedMotion(false);
      const view = renderScreen(named);
      view.rerender(gone);
      view.rerender(<NocheTag kind="named" icon="map" name="El patio" course={spanish} />);
      expect(view.container.querySelector(".noche-tag__name")).toHaveTextContent("El patio");
      expect(view.container.querySelector(".noche-tag")).toHaveAttribute("data-open", "true");
    });

    it("the same name coming and going twice still closes over its text", () => {
      mockReducedMotion(false);
      const view = renderScreen(named);
      view.rerender(gone);
      act(() => {
        transitionEnd(view.container.querySelector(".noche-tag__reveal") ?? view.container, "grid-template-columns");
      });
      view.rerender(named);
      view.rerender(gone);
      expect(view.container.querySelector(".noche-tag__name")).toHaveTextContent("La cocina");
    });

    it("under reduced motion it is gone at once", () => {
      mockReducedMotion(true);
      const view = renderScreen(named);
      view.rerender(gone);
      expect(view.container.querySelector(".noche-tag__name")).toBeNull();
    });

    it("a name that stays but goes quiet (rest) closes without leaving the page", () => {
      mockReducedMotion(false);
      const view = renderScreen(named);
      view.rerender(<NocheTag kind="rest" icon="map" name="La cocina" course={spanish} />);
      expect(view.container.querySelector(".noche-tag")).toHaveAttribute("data-open", "false");
      expect(view.container.querySelector(".noche-tag__name")).toHaveTextContent("La cocina");
    });
  });
});
