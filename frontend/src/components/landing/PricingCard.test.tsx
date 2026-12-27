import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { getPlanFeatures, getYearlySavings, groupMembershipPlans, type SubscriptionPlan } from "@/lib/pricing-plans";
import PricingCard from "./PricingCard";

const monthly: SubscriptionPlan = {
  _id: "creator-monthly",
  title: "Creator Studio",
  price: 9.9,
  currency: "USD",
  billingUnit: "PER_MONTH",
  isPopular: false,
  features: ["photo.gallery", "Brand Card"],
  permissions: [{ key: "storage.gb", value: 50 }, { credit: 100 }, { key: "albums.categories", value: 10 }],
};
const yearly: SubscriptionPlan = { ...monthly, _id: "creator-yearly", price: 99, billingUnit: "PER_YEAR" };

afterEach(cleanup);

describe("membership pricing", () => {
  it("pairs matching billing periods and calculates savings using actual discounted prices", () => {
    const [plan] = groupMembershipPlans([monthly, yearly]);
    expect(plan.title).toBe("Creator Studio");
    expect(plan.monthly?._id).toBe(monthly._id);
    expect(plan.yearly?._id).toBe(yearly._id);
    expect(getYearlySavings(plan)).toBe(19.8);
    expect(getYearlySavings(groupMembershipPlans([{ ...monthly, discount_price: 8 }, yearly])[0])).toBe(0);
  });

  it("keeps different currencies, products, and duplicate billing periods separate", () => {
    const plans = groupMembershipPlans([
      monthly,
      { ...yearly, currency: "EUR" },
      { ...yearly, title: "Agency Pro" },
      { ...monthly, _id: "another-monthly" },
    ]);
    expect(plans).toHaveLength(4);
    expect(plans[0].yearly).toBeUndefined();
  });

  it("displays exact admin names without rewriting names or adding membership labels", () => {
    const titles = ["Starter", "Pro+ / Studio", "Agency (Annual)", "Silver", "Gold", "Platinum"];
    const plans = groupMembershipPlans(titles.map((title, index) => ({ ...monthly, _id: `plan-${index}`, title })));
    expect(plans.map(plan => plan.title)).toEqual(titles);
    plans.forEach((plan, index) => {
      const { unmount } = render(<PricingCard plan={plan} colorIndex={index} pendingPlanId={null} onBuyNow={vi.fn()} />);
      expect(screen.getByRole("heading", { level: 3 })).toHaveTextContent(titles[index]);
      unmount();
    });
  });

  it("keeps differently named admin plans separate even when names contain billing words", () => {
    const plans = groupMembershipPlans([
      { ...monthly, title: "Studio Monthly" },
      { ...yearly, title: "Studio Yearly" },
    ]);
    expect(plans.map(plan => plan.title)).toEqual(["Studio Monthly", "Studio Yearly"]);
    expect(plans[0].yearly).toBeUndefined();
    expect(plans[1].monthly).toBeUndefined();
  });

  it("keeps configured limits and feature descriptions without inventing entitlements", () => {
    const features = getPlanFeatures(monthly);
    expect(features.highlights).toEqual([
      { kind: "storage", value: "50GB", label: "PiuCloud Storage" },
      { kind: "credits", value: "100 credits", label: "included monthly" },
    ]);
    expect(features.groups[0].items).toEqual(["Photo Gallery", "Brand Card", "Up to 10 categories per album"]);
    expect(features.groups.some(group => group.kind === "referral")).toBe(false);
    expect(getPlanFeatures({ ...monthly, permissions: [{ "storage.gb": 1024 }, { credit: 0 }] }).highlights.map(item => item.value)).toEqual(["1TB", "0 credits"]);
    expect(getPlanFeatures({ ...monthly, permissions: [{ "storage.gb": -1 }] }).highlights[0].value).toBe("Unlimited");
  });

  it("sends each billing button to its own checkout plan", () => {
    const onBuyNow = vi.fn();
    render(<PricingCard plan={groupMembershipPlans([monthly, yearly])[0]} pendingPlanId={null} onBuyNow={onBuyNow} />);
    expect(screen.getByText(/Save USD 19.80/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Buy Creator Studio yearly plan" }));
    expect(onBuyNow).toHaveBeenLastCalledWith("creator-yearly");
    fireEvent.click(screen.getByRole("button", { name: "Buy Creator Studio monthly subscription" }));
    expect(onBuyNow).toHaveBeenLastCalledWith("creator-monthly");
  });

  it("supports yearly-only plans without offering unpublished monthly checkout", () => {
    render(<PricingCard plan={groupMembershipPlans([yearly])[0]} pendingPlanId={null} onBuyNow={vi.fn()} />);
    expect(screen.getByText("99.00")).toBeInTheDocument();
    expect(screen.getByText("/year")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /monthly subscription/i })).not.toBeInTheDocument();
    expect(screen.queryByText(/Save USD/)).not.toBeInTheDocument();
  });

  it("blocks repeated purchases while checkout is loading", () => {
    const onBuyNow = vi.fn();
    render(<PricingCard plan={groupMembershipPlans([monthly, yearly])[0]} pendingPlanId={yearly._id} onBuyNow={onBuyNow} />);
    screen.getAllByRole("button").forEach(button => {
      expect(button).toBeDisabled();
      fireEvent.click(button);
    });
    expect(onBuyNow).not.toHaveBeenCalled();
  });
});
