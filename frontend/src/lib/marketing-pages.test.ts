import { describe, expect, it } from "vitest";
import { defaultSiteSettings, mergeSiteSettings } from "./site-settings";
import { defaultMarketingPages, migrateMarketingLinks, marketingHref, safeMediaUrl, marketingText } from "./marketing-pages";

describe("public marketing page content", () => {
  it("migrates legacy navbar and footer links to standalone page routes", () => {
    const legacy = [{label:{en:"AI Magic",gr:"AI Magic"},href:"#ai-magic"}];
    const links = migrateMarketingLinks(legacy, true);
    for (const route of ["/features","/solutions","/ai-magic","/pricing","/book-a-shoot"]) expect(links.some(l => l.href === route)).toBe(true);
    expect(marketingHref("#connect")).toBe("/connect");
    expect(marketingHref("/custom")).toBe("/custom");
    expect(links.filter(l => l.href === "/ai-magic")).toHaveLength(1);
  });
  it("keeps unrelated page settings and admin-defined before/after assets", () => {
    const ai = structuredClone(defaultMarketingPages.aiMagic);
    ai.sections[0].comparisons[0].beforeUrl = "https://storage.example/before.webp";
    ai.sections[0].comparisons[0].afterUrl = "https://storage.example/after.webp";
    const merged = mergeSiteSettings(defaultSiteSettings, { marketingPages: { ...defaultMarketingPages, aiMagic: ai } });
    expect(merged.marketingPages.aiMagic.sections[0].comparisons[0].afterUrl).toBe("https://storage.example/after.webp");
    expect(merged.marketingPages.solutions.sections).toHaveLength(5);
    expect(marketingText({en:"Content",gr:""}, "gr")).toBe("Content");
    expect(safeMediaUrl("javascript:alert(1)")).toBe("");
    expect(safeMediaUrl("/marketing/runway.webp")).toBe("/marketing/runway.webp");
    expect(safeMediaUrl("//unknown.example")).toBe("");
  });
});
