import { useRef, useState, type FormEvent } from "react";
import { Link, Navigate, useParams, useSearchParams } from "react-router-dom";
import { ArrowLeft, ArrowRight, Building2, Check, LockKeyhole, ShieldCheck, UserRound, Loader2 } from "lucide-react";
import { useQueryWrapper } from "@/api-hooks/react-query-wrapper";
import { PostRequestAxios } from "@/api-hooks/api-hooks";
import { getPlanFeatures, getPlanPrice, type SubscriptionPlan } from "@/lib/pricing-plans";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import BusinessBillingFields, { emptyBusinessAddress, type BusinessAddress, type BusinessTaxStatus } from "./BusinessBillingFields";

type BillingType = "personal" | "business";
function accountDetails(): { name?: string; email?: string } {
  try { return JSON.parse(localStorage.getItem("user") || "{}") || {}; } catch { return {}; }
}
function money(value: number, currency?: string) {
  try { return new Intl.NumberFormat("en", { style: "currency", currency: currency || "USD" }).format(value); }
  catch { return (currency || "USD") + " " + value.toFixed(2); }
}
export function PlanCheckoutForm({ plan, backPath = "/pricing" }: { plan: SubscriptionPlan; backPath?: string }) {
  const [type, setType] = useState<BillingType>("personal");
  const [personalName, setPersonalName] = useState(() => accountDetails().name || "");
  const [companyName, setCompanyName] = useState("");
  const [businessAddress, setBusinessAddress] = useState<BusinessAddress>(emptyBusinessAddress);
  const [businessTaxStatus, setBusinessTaxStatus] = useState<BusinessTaxStatus | "">("");
  const [email, setEmail] = useState(() => accountDetails().email || "");
  const [pending, setPending] = useState(false);
  const [error, setError] = useState("");
  const submitLock = useRef(false);
  const price = getPlanPrice(plan);
  const { features, limits } = getPlanFeatures(plan);
  const billingName = type === "business" ? companyName : personalName;
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (submitLock.current) return;
    if (!billingName.trim() || !email.trim()) { setError("Enter your billing name and email."); return; }
    if (type === "business" && (!businessAddress.country || !businessAddress.line1.trim() || !businessAddress.city.trim() || !businessTaxStatus)) {
      setError("Complete your business address and select your tax registration status."); return;
    }
    submitLock.current = true;
    setPending(true);
    setError("");
    try {
      const [response, apiError] = await PostRequestAxios<{ data: { url: string; sessionId: string } }>(
        "/subscription-plan/create-checkout-session",
        { id: plan._id, billingType: type, billingName: billingName.trim(), billingEmail: email.trim(),
          ...(type === "business" ? { businessTaxStatus, billingAddress: businessAddress } : {}),
        },
        { withToken: true, withCredentials: true },
      );
      if (apiError || !response?.data?.url) throw new Error(apiError?.message || "Checkout could not be started.");
      const url = new URL(response.data.url);
      if (url.protocol !== "https:" || url.hostname !== "checkout.stripe.com") throw new Error("Invalid secure payment link.");
      window.location.assign(url.href);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Checkout could not be started. Please try again.");
      submitLock.current = false;
      setPending(false);
    }
  }
  return (
    <div className="min-h-screen bg-background text-foreground">
      <header className="border-b border-border">
        <div className="mx-auto flex h-16 max-w-6xl items-center justify-between px-5 sm:px-8">
          <Link to="/" className="flex items-center gap-2.5 font-bold tracking-tight"><img src="/aipix-icon.jpg" alt="" className="h-9 w-9 rounded-lg object-contain" />Airpix</Link>
          <span className="flex items-center gap-2 text-xs font-medium text-muted-foreground sm:text-sm"><LockKeyhole className="h-4 w-4" /> Secure checkout</span>
        </div>
      </header>
      <main className="mx-auto max-w-6xl px-5 py-8 sm:px-8 sm:py-12">
        <Link to={backPath} className="mb-8 inline-flex items-center gap-2 text-sm font-medium text-muted-foreground hover:text-foreground"><ArrowLeft className="h-4 w-4" /> Back to plans</Link>
        <div className="mb-8 flex flex-wrap items-center gap-3 text-sm">
          <span className="flex items-center gap-2 font-semibold text-primary"><span className="flex h-7 w-7 items-center justify-center rounded-full bg-primary text-primary-foreground">1</span> Billing details</span>
          <span className="h-px w-10 bg-border" aria-hidden="true" />
          <span className="flex items-center gap-2 text-muted-foreground"><span className="flex h-7 w-7 items-center justify-center rounded-full border">2</span> Secure payment</span>
        </div>
        <div className="grid items-start gap-8 lg:grid-cols-[minmax(0,1.2fr)_minmax(300px,0.8fr)] lg:gap-12">
          <form onSubmit={submit} className="space-y-7">
            <div>
              <h1 className="text-3xl font-semibold tracking-tight sm:text-4xl">Checkout</h1>
              <p className="mt-2 text-sm leading-6 text-muted-foreground">Choose who this plan is for. Your billing details will be used on your invoice.</p>
            </div>
            <fieldset disabled={pending} className="space-y-3">
              <legend className="mb-3 text-base font-semibold">Purchase as</legend>
              <div className="grid gap-3 sm:grid-cols-2">
                {([["personal", "Personal", "For yourself", UserRound], ["business", "Business", "For a company or studio", Building2]] as const).map(([value, title, description, Icon]) => (
                  <label key={value} className={`relative flex cursor-pointer flex-col gap-3 rounded-xl border p-4 transition-colors focus-within:ring-2 focus-within:ring-primary ${type === value ? "border-primary bg-primary/5" : "border-border hover:border-muted-foreground"}`}>
                    <input className="sr-only" type="radio" name="billingType" value={value} checked={type === value} onChange={() => { setType(value); setError(""); }} />
                    <Icon className="h-6 w-6 text-primary" />
                    <span><span className="block font-semibold">{title}</span><span className="mt-1 block text-xs text-muted-foreground">{description}</span></span>
                    <span className={`absolute right-4 top-4 flex h-5 w-5 items-center justify-center rounded-full border ${type === value ? "border-primary bg-primary text-primary-foreground" : "border-border"}`}>{type === value && <Check className="h-3 w-3" />}</span>
                  </label>
                ))}
              </div>
            </fieldset>
            <div className="space-y-4 border-t border-border pt-6">
              <h2 className="text-base font-semibold">{type === "business" ? "Business details" : "Personal details"}</h2>
              <div className="space-y-2">
                <Label htmlFor="billing-name">{type === "business" ? "Legal company name" : "Full name"}</Label>
                <Input id="billing-name" required maxLength={200} autoComplete={type === "business" ? "organization" : "name"} value={billingName} onChange={(event) => type === "business" ? setCompanyName(event.target.value) : setPersonalName(event.target.value)} disabled={pending} placeholder={type === "business" ? "Your registered business name" : "Your full name"} />
              </div>
              <div className="space-y-2">
                <Label htmlFor="billing-email">Billing email</Label>
                <Input id="billing-email" type="email" required maxLength={254} autoComplete="email" value={email} onChange={(event) => setEmail(event.target.value)} disabled={pending} />
                <p className="text-xs text-muted-foreground">Used for your payment receipt and invoice.</p>
              </div>
              {type === "business" ? (
                <BusinessBillingFields address={businessAddress} onAddress={setBusinessAddress} taxStatus={businessTaxStatus} onTaxStatus={setBusinessTaxStatus} disabled={pending} />
              ) : (
                <div className="rounded-xl border border-border bg-muted/30 p-4 text-sm leading-6">
                  <p className="font-medium">Billing address & taxes</p>
                  <p className="mt-1 text-muted-foreground">On the next secure Stripe page, confirm your billing address. Applicable VAT, GST or sales tax will be calculated before payment.</p>
                </div>
              )}
            </div>
            {error && <p role="alert" className="rounded-lg border border-destructive/30 bg-destructive/5 p-3 text-sm text-destructive">{error}</p>}
            <Button type="submit" disabled={pending} className="h-12 w-full gap-2 text-base font-semibold">
              {pending ? <><Loader2 className="h-4 w-4 animate-spin" /> Opening secure payment…</> : <>Continue to payment <ArrowRight className="h-4 w-4" /></>}
            </Button>
            <p className="flex items-start gap-2 text-xs leading-5 text-muted-foreground"><ShieldCheck className="mt-0.5 h-4 w-4 shrink-0" /> Your card details and tax ID are entered on Stripe, not stored in this form. You can review the final total before paying.</p>
          </form>
          <aside className="rounded-2xl border border-border bg-card p-6 shadow-sm sm:p-7 lg:sticky lg:top-8" aria-label="Order summary">
            <p className="text-xs font-semibold uppercase tracking-widest text-muted-foreground">Order summary</p>
            <h2 className="mt-4 text-2xl font-semibold tracking-tight">{plan.title}</h2>
            <p className="mt-1 text-sm text-muted-foreground">{plan.billingUnit === "PER_YEAR" ? "One year" : plan.billingUnit === "PER_MONTH" ? "One month" : "Plan access"} · one-time payment</p>
            {plan.description && <p className="mt-3 text-sm leading-6 text-muted-foreground">{plan.description}</p>}
            <div className="my-6 border-y border-border py-5">
              <div className="flex items-baseline justify-between gap-3 text-sm"><span>Plan subtotal</span><span className="font-medium">{money(price, plan.currency)}</span></div>
              {price < Number(plan.price) && <p className="mt-1 text-right text-xs text-muted-foreground line-through">{money(plan.price, plan.currency)}</p>}
              <div className="mt-4 flex justify-between gap-3 text-sm text-muted-foreground"><span>VAT / GST / tax</span><span className="text-right">Calculated by Stripe</span></div>
              <div className="mt-4 flex items-baseline justify-between gap-3 border-t border-border pt-4"><span className="font-semibold">Subtotal before tax</span><span className="text-xl font-semibold tabular-nums">{money(price, plan.currency)}</span></div>
              <p className="mt-2 text-xs leading-5 text-muted-foreground">The final payable total is confirmed on the payment page.</p>
            </div>
            <div className="space-y-3">
              {limits.map(limit => <p key={limit.key} className="flex gap-2 text-sm"><Check className="mt-0.5 h-4 w-4 shrink-0 text-primary" />{limit.label}: <strong>{limit.value}</strong></p>)}
              {features.slice(0, 6).map(feature => <p key={feature} className="flex gap-2 text-sm"><Check className="mt-0.5 h-4 w-4 shrink-0 text-primary" />{feature}</p>)}
              {features.length > 6 && <p className="text-xs text-muted-foreground">Plus {features.length - 6} more included features.</p>}
            </div>
          </aside>
        </div>
      </main>
    </div>
  );
}

export default function PlanCheckout() {
  const { planId = "" } = useParams();
  const [search] = useSearchParams();
  const backPath = search.get("from") === "workspace" ? "/photographer/plans" : "/pricing";
  const authenticated = Boolean(localStorage.getItem("access_token"));
  const query = useQueryWrapper<SubscriptionPlan & { isActive?: boolean }>(
    ["subscription-plans", "checkout", planId], "/subscription-plan/get-one?id=" + encodeURIComponent(planId),
    { enabled: authenticated && Boolean(planId), withToken: true, staleTime: 0 },
  );
  if (!authenticated) return <Navigate replace to={"/login?next=" + encodeURIComponent("/checkout/" + planId + (search.toString() ? "?" + search.toString() : ""))} />;
  if (query.isLoading) return <main className="flex min-h-screen items-center justify-center"><Loader2 className="h-7 w-7 animate-spin" aria-label="Loading plan" /></main>;
  if (query.isError || !query.data || query.data.isActive === false) return <main className="mx-auto max-w-md px-6 py-20"><h1 className="text-2xl font-semibold">Plan unavailable</h1><p className="my-4 text-muted-foreground">This plan may no longer be available. Choose another plan or try again.</p><Button variant="outline" onClick={() => query.refetch()}>Retry</Button><Button variant="link" asChild><Link to={backPath}>Back to plans</Link></Button></main>;
  return <PlanCheckoutForm key={planId} plan={query.data} backPath={backPath} />;
}
