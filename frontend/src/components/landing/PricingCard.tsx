import { Blocks, Check, Cloud, Coins, Gauge, Loader2, Users } from "lucide-react";
import { cn } from "@/lib/utils";
import { getPlanBillingPeriod, getPlanFeatures, getPlanPrice, type SubscriptionPlan } from "@/lib/pricing-plans";

interface PricingCardProps {
  plan: SubscriptionPlan;
  colorIndex?: number;
  pendingPlanId: string | null;
  onBuyNow: (planId: string) => void;
}

const cardAccents = ["blue", "amber", "violet"] as const;

export default function PricingCard({ plan, colorIndex = 0, pendingPlanId, onBuyNow }: PricingCardProps) {
  const { features, limits } = getPlanFeatures(plan);
  const price = getPlanPrice(plan);
  const isDiscounted = price < Number(plan.price);
  const isPending = pendingPlanId === plan._id;

  return (
    <article className={cn("membership-card", `membership-card--${cardAccents[colorIndex % cardAccents.length]}`)} aria-label={plan.title}>
      <header className="membership-card__header">
        <h3>{plan.title}</h3>
        {plan.isPopular && <span className="membership-card__badge">Popular</span>}
      </header>

      <div className="membership-card__body">
        <div className="membership-card__pricing">
          <p className="membership-card__price">
            <span className="membership-card__currency">{plan.currency}</span>
            <strong>{price.toFixed(2)}</strong>
            <span className="membership-card__period">{getPlanBillingPeriod(plan.billingUnit)}</span>
          </p>
          {isDiscounted && <p className="membership-card__original-price"><s>{plan.currency} {Number(plan.price).toFixed(2)}</s></p>}
          {plan.description && <p className="membership-card__description">{plan.description}</p>}
        </div>

        <div className="membership-card__actions">
          <button
            type="button"
            className="membership-card__button membership-card__button--purchase"
            disabled={pendingPlanId !== null}
            aria-label={`Buy ${plan.title}`}
            onClick={() => onBuyNow(plan._id)}
          >
            {isPending && <Loader2 className="size-4 animate-spin" aria-hidden="true" />}
            Buy Now
          </button>
        </div>

        <div className="membership-card__features" aria-busy={isPending}>
          {limits.map((limit) => {
            const Icon = limit.key === "credit" ? Coins : limit.key === "storage.gb" ? Cloud : limit.key.startsWith("photographers.") ? Users : Gauge;
            return <div key={limit.key} className={cn("membership-card__highlight", limit.key === "credit" && "membership-card__highlight--credits")}>
              <Icon className="membership-card__icon" aria-hidden="true" strokeWidth={2.5} />
              <p>{limit.label}: <strong>{limit.value}</strong></p>
            </div>;
          })}

          {features.length > 0 && <div className="membership-card__group membership-card__group--album">
            <div className="membership-card__group-title">
              <Blocks className="membership-card__icon" aria-hidden="true" strokeWidth={2.5} />
              <h4>Features</h4>
            </div>
            <ul className="membership-card__list">
              {features.map((feature, index) => <li key={`${feature}-${index}`}>
                <Check aria-hidden="true" strokeWidth={2.5} />
                <span>{feature}</span>
              </li>)}
            </ul>
          </div>}
        </div>
      </div>
    </article>
  );
}
