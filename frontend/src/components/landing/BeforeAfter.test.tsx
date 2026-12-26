import { fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import BeforeAfter from "./BeforeAfter";

describe("before / after comparisons", () => {
  it("drags both images using a keyboard-accessible range input", () => {
    render(<BeforeAfter before="/marketing/runway.webp" after="/marketing/portrait.webp" alt="Retouch example" />);
    const divider = screen.getByRole("slider", { name: "Compare before and after images" });
    const original = screen.getByAltText("Retouch example - before");
    expect(original.style.clipPath).toBe("inset(0 50% 0 0)");
    fireEvent.change(divider, { target: { value: "80" } });
    expect(original.style.clipPath).toBe("inset(0 20% 0 0)");
    expect(divider).toHaveAttribute("aria-valuetext", "80% before");
    expect(screen.getByAltText("Retouch example - after")).toHaveAttribute("src", "/marketing/portrait.webp");
  });
  it("labels illustrative samples and safely handles unpublished comparisons", () => {
    const { rerender } = render(<BeforeAfter before="/sample.webp" after="/sample.webp" alt="Demo" illustrative />);
    expect(screen.getByText(/Illustrative preview/)).toBeInTheDocument();
    rerender(<BeforeAfter before="" after="/sample.webp" alt="Demo" />);
    expect(screen.getByText(/Comparison preview coming soon/)).toBeInTheDocument();
    expect(screen.queryByRole("slider")).not.toBeInTheDocument();
  });
});
