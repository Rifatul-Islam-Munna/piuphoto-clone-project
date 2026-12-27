import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { MemoryRouter } from "react-router-dom";
import { afterEach, describe, expect, it, vi } from "vitest";
import Plans from "./Plans";

const api = vi.hoisted(() => ({ get: vi.fn(), patch: vi.fn(), post: vi.fn(), remove: vi.fn() }));
vi.mock("@/api-hooks/api-hooks", () => ({
  GetRequestNormal: api.get, PatchRequestAxios: api.patch, PostRequestAxios: api.post, DeleteRequestAxios: api.remove,
}));
vi.mock("./AdminLayout", () => ({ default: ({ children }: { children: React.ReactNode }) => <>{children}</> }));
afterEach(cleanup);

describe("admin plan saves", () => {
  it("saves exact names, decimal prices, configured billing, and zero limits to the API", async () => {
    let saved = {
      _id: "saved-plan", title: "Old admin name", description: "Saved description", price: 150,
      discount_price: 0, currency: "EUR", billingUnit: "PER_YEAR", features: ["photo.upload"],
      permissions: [{ key: "credit", value: 400 }], order: 0, isActive: true, isPopular: false,
    };
    api.get.mockImplementation(async () => ({ data: [saved], totalPages: 1 }));
    api.patch.mockImplementation(async (_url, payload) => {
      saved = { ...saved, ...payload };
      return [{ data: saved }, null];
    });
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    const invalidate = vi.spyOn(client, "invalidateQueries");
    render(<QueryClientProvider client={client}><MemoryRouter><Plans /></MemoryRouter></QueryClientProvider>);

    fireEvent.click(await screen.findByRole("button", { name: "Edit" }));
    fireEvent.change(screen.getByLabelText("Plan Name"), { target: { value: "dimaon teb" } });
    fireEvent.change(screen.getByLabelText("Price"), { target: { value: "49.95" } });
    fireEvent.change(screen.getByLabelText("Discount Price"), { target: { value: "39.90" } });
    fireEvent.change(screen.getByLabelText("Plan Credits"), { target: { value: "0" } });
    fireEvent.click(screen.getByRole("button", { name: "Update" }));

    await waitFor(() => expect(api.patch).toHaveBeenCalledWith(
      "/subscription-plan/update?id=saved-plan",
      expect.objectContaining({
        title: "dimaon teb", description: "Saved description", price: 49.95, discount_price: 39.9,
        currency: "EUR", billingUnit: "PER_YEAR", features: ["photo.upload"],
        permissions: [{ key: "credit", value: 0 }],
      }),
      { withToken: true, withCredentials: true },
    ));
    await waitFor(() => expect(invalidate).toHaveBeenCalledWith({ queryKey: ["subscription-plans"] }));
    expect(await screen.findByText("dimaon teb")).toBeInTheDocument();
    client.clear();
  });
});
