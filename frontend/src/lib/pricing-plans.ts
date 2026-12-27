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

export function getPlanPrice(plan: SubscriptionPlan) {
  const discount = Number(plan.discount_price);
  return Number.isFinite(discount) && discount > 0 ? discount : Number(plan.price);
}

export function getPlanBillingPeriod(billingUnit?: string) {
  if (billingUnit === "PER_MONTH") return "/month";
  if (billingUnit === "PER_YEAR") return "/year";
  return "";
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

  const features = new Set(plan.features || []);
  if (features.has("photo.upload") || features.has("photo.gallery")) features.add("photo.editor");
  if (features.has("photo.aiRetouch") || features.has("custom.enhancer")) features.add("photo.editor.ai");
  return {
    features: [...features].map(getFeatureDescription),
    limits: Array.from(limits, ([key, value]) => ({ key, label: getLimitDescription(key), value: String(value) })),
  };
}
