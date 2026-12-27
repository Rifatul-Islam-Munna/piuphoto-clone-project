import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { getPlanBillingPeriod, getPlanFeatures, getPlanPrice, type SubscriptionPlan } from "@/lib/pricing-plans";
import PricingCard from "./PricingCard";

const plan: SubscriptionPlan = {
  _id: "admin-plan-id",
  title: "Diamond teb",
  description: "Description saved by admin",
  price: 49.95,
  discount_price: 0,
  currency: "EUR",
  billingUnit: "PER_MONTH",
  isPopular: false,
  features: ["photo.gallery", "Brand Card"],
  permissions: [{ key: "credit", value: 400 }, { "photos.monthly": 600 }, { "photographers.max": 5 }],
};

afterEach(cleanup);

describe("API plan cards", () => {
  it.each([
    [undefined, 49.95],
    [0, 49.95],
    [39.9, 39.9],
  ])("uses the admin price when discount is %s", (discount_price, expected) => {
    expect(getPlanPrice({ ...plan, discount_price })).toBe(expected);
  });

  it("preserves names, descriptions, currencies, and decimal prices from API data", () => {
    render(<PricingCard plan={plan} pendingPlanId={null} onBuyNow={vi.fn()} />);
    expect(screen.getByRole("heading", { level: 3 }).textContent).toBe("Diamond teb");
    expect(screen.getByText(plan.description!)).toBeInTheDocument();
    expect(screen.getByText("EUR")).toBeInTheDocument();
    expect(screen.getByText("49.95")).toBeInTheDocument();
    expect(screen.getByText("/month")).toBeInTheDocument();
    expect(screen.queryByText(/year|VIP|Save|included monthly|included yearly/)).not.toBeInTheDocument();
    expect(screen.queryByText("Popular")).not.toBeInTheDocument();
  });

  it("shows a yearly suffix only when the API billing unit is yearly", () => {
    const { rerender } = render(<PricingCard plan={{ ...plan, billingUnit: "PER_YEAR" }} pendingPlanId={null} onBuyNow={vi.fn()} />);
    expect(screen.getByText("/year")).toBeInTheDocument();
    expect(screen.queryByText("/month")).not.toBeInTheDocument();
    rerender(<PricingCard plan={{ ...plan, billingUnit: undefined }} pendingPlanId={null} onBuyNow={vi.fn()} />);
    expect(screen.queryByText("/year")).not.toBeInTheDocument();
    expect(screen.queryByText("/month")).not.toBeInTheDocument();
    expect(getPlanBillingPeriod("UNKNOWN")).toBe("");
  });

  it("includes the editor for gallery plans without inventing recurring credits", () => {
    expect(getPlanFeatures(plan)).toEqual({
      features: ["Photo Gallery", "Brand Card", "Mobile Photo Editor (filters, color, crop & creative tools)"],
      limits: [
        { key: "credit", label: "Plan Credits", value: "400" },
        { key: "photos.monthly", label: "Monthly Photo Upload Limit", value: "600" },
        { key: "photographers.max", label: "Maximum Photographers", value: "5" },
      ],
    });
    expect(getPlanFeatures({ ...plan, features: [], permissions: [{ key: "credit", value: 0 }] })).toEqual({
      features: [], limits: [{ key: "credit", label: "Plan Credits", value: "0" }],
    });
  });

  it("shows an actual discount and popular badge only when configured", () => {
    const { container } = render(<PricingCard plan={{ ...plan, discount_price: 39.9, isPopular: true }} pendingPlanId={null} onBuyNow={vi.fn()} />);
    expect(screen.getByText("39.90")).toBeInTheDocument();
    expect(container.querySelector("s")).toHaveTextContent("EUR 49.95");
    expect(screen.getByText("Popular")).toBeInTheDocument();
  });

  it("checks out the exact API plan ID and blocks repeated requests", () => {
    const onBuyNow = vi.fn();
    const { rerender } = render(<PricingCard plan={plan} pendingPlanId={null} onBuyNow={onBuyNow} />);
    fireEvent.click(screen.getByRole("button", { name: "Buy Diamond teb" }));
    expect(onBuyNow).toHaveBeenCalledWith(plan._id);
    rerender(<PricingCard plan={plan} pendingPlanId={plan._id} onBuyNow={onBuyNow} />);
    expect(screen.getByRole("button")).toBeDisabled();
    fireEvent.click(screen.getByRole("button"));
    expect(onBuyNow).toHaveBeenCalledTimes(1);
  });
});
