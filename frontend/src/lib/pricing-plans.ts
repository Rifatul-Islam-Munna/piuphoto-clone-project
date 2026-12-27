import { getFeatureDescription, getLimitDescription } from "@/lib/constants/features";

export type BillingUnit = "PER_MONTH" | "PER_YEAR";

export type SubscriptionPlan = {
  _id: string;
  title: string;
  description?: string;
  price: number;
  discount_price?: number;
  features: string[];
  permissions?: Record<string, unknown>[];
  isPopular: boolean;
  billingUnit: BillingUnit;
  currency?: string;
};

export type PricingHighlight = {
  kind: "storage" | "credits" | "photographers";
  value: string;
  label: string;
};

export type PricingFeatureGroup = {
  kind: "album" | "branding" | "referral";
  title: string;
  items: string[];
};

export type MembershipPlan = {
  key: string;
  title: string;
  monthly?: SubscriptionPlan;
  yearly?: SubscriptionPlan;
};

export function getPlanPrice(plan: SubscriptionPlan) {
  return Number(plan.discount_price ?? plan.price);
}

export function getYearlySavings(plan: MembershipPlan) {
  if (!plan.monthly || !plan.yearly) return 0;
  return Math.max(0, Math.round((getPlanPrice(plan.monthly) * 12 - getPlanPrice(plan.yearly)) * 100) / 100);
}

export function groupMembershipPlans(plans: SubscriptionPlan[]): MembershipPlan[] {
  const memberships: MembershipPlan[] = [];

  plans.forEach((plan) => {
    const currency = plan.currency || "USD";
    const key = JSON.stringify([plan.title, currency.toUpperCase()]);
    const unit = plan.billingUnit === "PER_YEAR" ? "yearly" : "monthly";
    const existing = memberships.find((membership) => membership.key === key && !membership[unit]);

    if (existing) {
      existing[unit] = plan;
      return;
    }

    memberships.push({
      key,
      title: plan.title,
      [unit]: plan,
    });
  });

  return memberships;
}

export function getPlanFeatures(plan: SubscriptionPlan) {
  const limits = new Map<string, unknown>();
  (plan.permissions || []).forEach((permission) => {
    if (typeof permission.key === "string" && permission.value != null) {
      limits.set(permission.key, permission.value);
      return;
    }
    Object.entries(permission).forEach(([key, value]) => {
      if (key !== "_id" && key !== "id" && value != null) limits.set(key, value);
    });
  });

  const highlights: PricingHighlight[] = [];
  const groups: PricingFeatureGroup[] = [];
  const featureItems = (plan.features || []).map(getFeatureDescription);
  const displayLimit = (value: unknown) => Number(value) === -1 ? "Unlimited" : String(value);
  const storage = limits.get("storage.gb");
  if (storage != null) {
    const gb = Number(storage);
    highlights.push({
      kind: "storage",
      value: gb === -1 ? "Unlimited" : gb >= 1024 ? `${Number((gb / 1024).toFixed(2))}TB` : `${storage}GB`,
      label: "PiuCloud Storage",
    });
    limits.delete("storage.gb");
  }

  const credits = limits.get("credit");
  if (credits != null) {
    highlights.push({
      kind: "credits",
      value: `${displayLimit(credits)} credits`,
      label: plan.billingUnit === "PER_YEAR" ? "included yearly" : "included monthly",
    });
    limits.delete("credit");
  }

  const photographers = limits.get("photographers.perAlbum");
  if (photographers != null) {
    highlights.push({ kind: "photographers", value: displayLimit(photographers), label: "photographers per album" });
    limits.delete("photographers.perAlbum");
  }

  const branding: string[] = [];
  const referrals: string[] = [];
  const album: string[] = [];
  featureItems.forEach((feature) => {
    if (/referral/i.test(feature)) referrals.push(feature);
    else if (/footer ad|sidebar ad|loading page|page title ad|premium branding/i.test(feature)) branding.push(feature);
    else album.push(feature);
  });
  limits.forEach((value, key) => {
    album.push(key === "albums.categories"
      ? Number(value) === -1 ? "Unlimited categories per album" : `Up to ${value} categories per album`
      : `${getLimitDescription(key)}: ${displayLimit(value)}`);
  });

  if (album.length) groups.push({ kind: "album", title: "Included plan features", items: album });
  if (branding.length) groups.push({ kind: "branding", title: "Premium branding features", items: branding });
  if (referrals.length) groups.push({ kind: "referral", title: "Referrals program", items: referrals });

  return { highlights, groups };
}
