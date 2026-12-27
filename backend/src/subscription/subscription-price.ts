export function getSubscriptionPlanPrice(plan: { price: number; discount_price?: number }) {
  const discount = Number(plan.discount_price);
  return Number.isFinite(discount) && discount > 0 ? discount : Number(plan.price);
}
