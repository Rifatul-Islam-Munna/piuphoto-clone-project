import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { MemoryRouter } from "react-router-dom";
import { describe, expect, it, vi } from "vitest";
import AdminMarketingPages from "./AdminMarketingPages";
import { defaultSiteSettings } from "@/lib/site-settings";

const mocks = vi.hoisted(() => ({ upload: vi.fn(), patch: vi.fn(), query: vi.fn() }));
vi.mock("@/lib/direct-upload", () => ({ UploadFileAxios: mocks.upload }));
vi.mock("@/api-hooks/api-hooks", () => ({ PatchRequestAxios: mocks.patch }));
vi.mock("@/api-hooks/react-query-wrapper", () => ({ useQueryWrapper: mocks.query }));
vi.mock("./AdminLayout", () => ({ default: ({children}: {children: React.ReactNode}) => <div>{children}</div> }));

describe("admin website page publishing", () => {
  it("uploads an admin hero video and before/after photos, then patches only the selected page", async () => {
    mocks.query.mockReturnValue({ data: { data: defaultSiteSettings }, isLoading: false, isError: false });
    mocks.upload.mockImplementation(async (file: File) => [{ url: "https://storage.example/" + file.name, key: file.name, message: "ok" }, null]);
    mocks.patch.mockImplementation(async (_url: string, payload: any) => [{data:{...defaultSiteSettings,marketingPages:{...defaultSiteSettings.marketingPages,...payload.marketingPages}}}, null]);
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    const { container } = render(<QueryClientProvider client={client}><MemoryRouter initialEntries={["/admin/website-pages?page=aiMagic"]}><AdminMarketingPages /></MemoryRouter></QueryClientProvider>);
    const fileInputs = Array.from(container.querySelectorAll<HTMLInputElement>('input[type="file"]'));
    // Hero fields: image, video and poster; first AI section: media fields, then the first comparison pair.
    const video = new File(["demo"], "hero.mp4", { type: "video/mp4" });
    fireEvent.change(fileInputs[1], {target:{files:[video]}});
    await waitFor(() => expect(screen.getByDisplayValue("https://storage.example/hero.mp4")).toBeInTheDocument());
    const before = new File(["demo"], "before.webp", { type: "image/webp" });
    const after = new File(["demo"], "after.webp", { type: "image/webp" });
    const comparisonInputs = container.querySelector("details")!.querySelectorAll<HTMLInputElement>('input[type="file"]');
    fireEvent.change(comparisonInputs[3], {target:{files:[before]}});
    await waitFor(() => expect(screen.getByDisplayValue("https://storage.example/before.webp")).toBeInTheDocument());
    fireEvent.change(comparisonInputs[4], {target:{files:[after]}});
    await waitFor(() => expect(screen.getByDisplayValue("https://storage.example/after.webp")).toBeInTheDocument());
    expect(mocks.upload).toHaveBeenCalledWith(video, true);
    expect(mocks.upload).toHaveBeenCalledWith(before, true);
    expect(mocks.upload).toHaveBeenCalledWith(after, true);
    fireEvent.click(screen.getAllByRole("button", {name:"Save & publish"})[0]);
    await waitFor(() => expect(mocks.patch).toHaveBeenCalled());
    const [url,payload,options] = mocks.patch.mock.calls[0];
    expect(url).toBe("/settings/admin");
    expect(options.withToken).toBe(true);
    expect(Object.keys(payload.marketingPages)).toEqual(["aiMagic"]);
    expect(payload.marketingPages.aiMagic.hero.videoUrl).toBe("https://storage.example/hero.mp4");
    expect(payload.marketingPages.aiMagic.sections[0].comparisons[0].beforeUrl).toBe("https://storage.example/before.webp");
    expect(payload.marketingPages.aiMagic.sections[0].comparisons[0].afterUrl).toBe("https://storage.example/after.webp");
    expect(payload.marketingPages.aiMagic.sections[0].comparisons[0].demo).toBe(false);
  });
});
