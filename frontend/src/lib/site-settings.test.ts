import { describe, expect, it } from "vitest";
import { defaultSiteSettings, mergeSiteSettings, normalizeAirpixBrand } from "./site-settings";

describe("Airpix display branding", () => {
  it("normalizes legacy spellings without modifying URLs or email addresses", () => {
    expect(normalizeAirpixBrand("airpix, airplex and AiPix.")).toBe("Airpix, Airpix and Airpix.");
    expect(normalizeAirpixBrand("support@airpix.app https://airpix.app/airpix")).toBe("support@airpix.app https://airpix.app/airpix");
  });

  it("normalizes legacy CMS title and localized content while preserving contact addresses", () => {
    const oldSettings = {
      ...defaultSiteSettings,
      site: { ...defaultSiteSettings.site, title: "airpix" },
      footer: { ...defaultSiteSettings.footer, copyrightText: { en: "Powered by airpix.", gr: "airpix" } },
    };
    const settings = mergeSiteSettings(defaultSiteSettings, oldSettings);
    expect(settings.site.title).toBe("Airpix");
    expect(settings.footer.copyrightText.en).toBe("Powered by Airpix.");
    expect(settings.footer.contactLinks).toEqual(oldSettings.footer.contactLinks);
  });
});
