import { BadgePlus, Blocks, Check, Cloud, Coins, Loader2, Monitor, ThumbsUp, Users } from "lucide-react";
import { cn } from "@/lib/utils";
import { getPlanFeatures, getPlanPrice, getYearlySavings, type MembershipPlan } from "@/lib/pricing-plans";

interface PricingCardProps {
  plan: MembershipPlan;
  colorIndex?: number;
  pendingPlanId: string | null;
  onBuyNow: (planId: string) => void;
}

const highlightIcons = { storage: Cloud, credits: Coins, photographers: Users };
const groupIcons = { album: Blocks, branding: Monitor, referral: ThumbsUp };
const cardAccents = ["blue", "amber", "violet"] as const;

export default function PricingCard({ plan, colorIndex = 0, pendingPlanId, onBuyNow }: PricingCardProps) {
  const selected = plan.monthly || plan.yearly;
  if (!selected) return null;

  const { highlights, groups } = getPlanFeatures(selected);
  const savings = getYearlySavings(plan);
  const currency = selected.currency || "USD";
  const monthlyPrice = plan.monthly && getPlanPrice(plan.monthly);
  const yearlyPrice = plan.yearly && getPlanPrice(plan.yearly);
  const displayPrice = monthlyPrice ?? getPlanPrice(selected);
  const popular = plan.monthly?.isPopular || plan.yearly?.isPopular;
  const isPending = pendingPlanId !== null && (pendingPlanId === plan.monthly?._id || pendingPlanId === plan.yearly?._id);

  return (
    <article className={cn("membership-card", `membership-card--${cardAccents[colorIndex % cardAccents.length]}`)} aria-label={plan.title}>
      <header className="membership-card__header">
        <h3>{plan.title}</h3>
        <span className="membership-card__watermark" aria-hidden="true">VIP</span>
        {popular && <span className="sr-only">Popular plan</span>}
      </header>

      <div className="membership-card__body">
        <div className="membership-card__pricing">
          <p className="membership-card__price">
            <span className="membership-card__currency">{currency}</span>
            <strong>{displayPrice.toFixed(2)}</strong>
            <span className="membership-card__period">/{plan.monthly ? "month" : "year"}</span>
          </p>
          <p className="membership-card__annual">
            {plan.monthly && yearlyPrice != null ? <>
              Or {currency} <strong>{yearlyPrice.toFixed(2)}</strong>/year
              {savings > 0 && <span className="membership-card__savings"> (Save {currency} {savings.toFixed(2)})</span>}
            </> : selected.description || (plan.monthly ? "Billed monthly" : "Billed yearly")}
          </p>
        </div>

        <div className="membership-card__actions">
          {plan.yearly && <button
            type="button"
            className="membership-card__button membership-card__button--yearly"
            disabled={pendingPlanId !== null}
            aria-label={`Buy ${plan.title} yearly plan`}
            onClick={() => onBuyNow(plan.yearly!._id)}
          >
            {pendingPlanId === plan.yearly._id && <Loader2 className="size-4 animate-spin" aria-hidden="true" />}
            Yearly Plan
          </button>}
          {plan.monthly && <button
            type="button"
            className="membership-card__button membership-card__button--monthly"
            disabled={pendingPlanId !== null}
            aria-label={`Buy ${plan.title} monthly subscription`}
            onClick={() => onBuyNow(plan.monthly!._id)}
          >
            {pendingPlanId === plan.monthly._id && <Loader2 className="size-4 animate-spin" aria-hidden="true" />}
            Monthly Subscription
          </button>}
        </div>

        <div className="membership-card__features" aria-busy={isPending}>
          {highlights.map((highlight) => {
            const Icon = highlightIcons[highlight.kind];
            return <div key={highlight.kind} className={cn("membership-card__highlight", `membership-card__highlight--${highlight.kind}`)}>
              <Icon className="membership-card__icon" aria-hidden="true" strokeWidth={2.5} />
              <p>{highlight.kind === "credits" && "Receive "}<strong>{highlight.value}</strong> {highlight.label}</p>
            </div>;
          })}

          {groups.map((group) => {
            const Icon = groupIcons[group.kind];
            return <div key={group.kind} className={cn("membership-card__group", `membership-card__group--${group.kind}`)}>
              <div className="membership-card__group-title">
                <Icon className="membership-card__icon" aria-hidden="true" strokeWidth={2.5} />
                <h4>{group.title}</h4>
              </div>
              <ul className="membership-card__list">
                {group.items.map((feature, index) => <li key={`${feature}-${index}`}>
                  <Check aria-hidden="true" strokeWidth={2.5} />
                  <span>{feature}</span>
                </li>)}
              </ul>
            </div>;
          })}

          {!highlights.length && !groups.length && <div className="membership-card__highlight">
            <BadgePlus className="membership-card__icon" aria-hidden="true" />
            <p>{selected.description || "Plan details coming soon."}</p>
          </div>}
        </div>
      </div>
    </article>
  );
}
