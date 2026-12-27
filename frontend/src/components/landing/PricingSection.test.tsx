import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { MemoryRouter, Route, Routes, useLocation } from "react-router-dom";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { SubscriptionPlan } from "@/lib/pricing-plans";
import PricingSection from "./PricingSection";

const api = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), verify: vi.fn() }));
vi.mock("@/api-hooks/api-hooks", () => ({
  GetRequestNormal: api.get, PostRequestAxios: api.post, GetRequestAxios: api.verify,
}));

const originalPlan: SubscriptionPlan = {
  _id: "plan-from-api", title: "Diamond teb", description: "Saved description", price: 150,
  discount_price: 0, currency: "EUR", billingUnit: "PER_MONTH", isPopular: false,
  features: ["photo.download"], permissions: [{ key: "credit", value: 400 }],
};
let plans: SubscriptionPlan[];
let addon: { _id: string; title: string; description: string; price: number; currency: string; credit: number };
const clients: QueryClient[] = [];

function renderPricing() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  clients.push(client);
  render(<QueryClientProvider client={client}><MemoryRouter><PricingSection /></MemoryRouter></QueryClientProvider>);
  return client;
}

beforeEach(() => {
  vi.clearAllMocks();
  plans = [{ ...originalPlan }];
  addon = { _id: "addon-from-api", title: "Extra", description: "get extra token", price: 500, currency: "EUR", credit: 1200 };
  api.get.mockImplementation(async (url: string) => ({ data: url.startsWith("/subscription-plan/") ? plans : [addon] }));
});
afterEach(() => { cleanup(); clients.splice(0).forEach(client => client.clear()); });

describe("public pricing API data", () => {
  it("renders API products and add-ons with their saved data", async () => {
    renderPricing();
    expect(await screen.findByRole("heading", { name: "Diamond teb" })).toBeInTheDocument();
    expect(screen.getByText("150.00")).toBeInTheDocument();
    expect(screen.getByText("/month")).toBeInTheDocument();
    expect(screen.getByText("Photo Download")).toBeInTheDocument();
    expect(await screen.findByRole("heading", { name: "Extra" })).toBeInTheDocument();
    expect(screen.getByText("get extra token")).toBeInTheDocument();
    expect(screen.getByText("1200 credits")).toBeInTheDocument();
    expect(screen.getByText("EUR 500")).toBeInTheDocument();
    expect(api.get).toHaveBeenCalledWith(expect.stringContaining("/subscription-plan/get-all?"), undefined, undefined, expect.any(Object));
    expect(api.get).toHaveBeenCalledWith(expect.stringContaining("/addon/get-all?"), undefined, undefined, expect.any(Object));
  });

  it("keeps every API record separate, including products with identical names", async () => {
    plans = [originalPlan, { ...originalPlan, _id: "yearly-record", billingUnit: "PER_YEAR", price: 900, features: ["photo.upload"] }];
    renderPricing();
    await waitFor(() => expect(screen.getAllByRole("article")).toHaveLength(2));
    expect(screen.getByText("150.00")).toBeInTheDocument();
    expect(screen.getByText("900.00")).toBeInTheDocument();
    expect(screen.getByText("Photo Download")).toBeInTheDocument();
    expect(screen.getByText("Photo Upload")).toBeInTheDocument();
  });

  it("refetches public products when admin invalidates plans or add-ons", async () => {
    const client = renderPricing();
    await screen.findByRole("heading", { name: "Diamond teb" });
    plans = [{ ...originalPlan, title: "Admin renamed this plan", price: 249.95, billingUnit: "PER_YEAR" }];
    addon = { ...addon, title: "Admin renamed addon", credit: 2000, price: 650 };
    await client.invalidateQueries({ queryKey: ["subscription-plans"] });
    await client.invalidateQueries({ queryKey: ["addons"] });
    expect(await screen.findByRole("heading", { name: "Admin renamed this plan" })).toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: "Diamond teb" })).not.toBeInTheDocument();
    expect(screen.getByText("249.95")).toBeInTheDocument();
    expect(screen.getByText("/year")).toBeInTheDocument();
    expect(await screen.findByRole("heading", { name: "Admin renamed addon" })).toBeInTheDocument();
    expect(screen.getByText("2000 credits")).toBeInTheDocument();
    expect(screen.getByText("EUR 650")).toBeInTheDocument();
  });
  it.each([true,false])("sends buyers through checkout or login without starting Stripe directly (authenticated=%s)", async (authenticated) => {
    if(authenticated) localStorage.setItem("access_token","test-token");
    else localStorage.removeItem("access_token");
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    clients.push(client);
    const Destination = () => { const location = useLocation(); return <div data-testid="destination">{location.pathname + location.search}</div>; };
    render(<QueryClientProvider client={client}><MemoryRouter><Routes><Route path="/" element={<PricingSection />} /><Route path="/checkout/:planId" element={<Destination />} /><Route path="/login" element={<Destination />} /></Routes></MemoryRouter></QueryClientProvider>);
    fireEvent.click(await screen.findByRole("button",{name:"Buy Diamond teb"}));
    expect(await screen.findByTestId("destination")).toHaveTextContent(authenticated ? "/checkout/plan-from-api" : "/login?next=%2Fcheckout%2Fplan-from-api");
    expect(api.post).not.toHaveBeenCalled();
    localStorage.removeItem("access_token");
  });
});