'use client';

import { useEffect, useMemo, useState } from 'react';
import { Loader2 } from 'lucide-react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { toast } from 'sonner';
import PricingCard from './PricingCard';
import { Button } from '@/components/ui/button';
import { getFeatureDescription, getLimitDescription } from '@/lib/constants/features';
import { useQueryWrapper } from '@/api-hooks/react-query-wrapper';
import { GetRequestAxios, PostRequestAxios } from '@/api-hooks/api-hooks';

type PlanPermission =
  | { key?: string; value?: number | string }
  | Record<string, unknown>;

type Plan = {
  _id: string;
  title: string;
  description?: string;
  price: number;
  discount_price?: number;
  features: string[];
  permissions?: PlanPermission[];
  isPopular: boolean;
  billingUnit: 'PER_MONTH' | 'PER_YEAR';
  currency?: string;
};

type PlansResponse = {
  data: Plan[];
};

type Addon = {
  _id: string;
  title: string;
  description?: string;
  credit: number;
  price: number;
  currency: string;
  isActive: boolean;
};

type AddonsResponse = {
  data: Addon[];
};

const tabOptions = [
  { label: 'Monthly', value: 'PER_MONTH' as const },
  { label: 'Yearly', value: 'PER_YEAR' as const },
];

const getTierFromTitle = (title: string) => {
  const normalized = title.toLowerCase();

  if (normalized.includes('platinum')) return 'platinum' as const;
  if (normalized.includes('gold')) return 'gold' as const;
  return 'silver' as const;
};

const normalizePermissions = (permissions: PlanPermission[] = []) => {
  const normalized: string[] = [];

  permissions.forEach((permission) => {
    if (permission?.key && permission.value !== undefined && permission.value !== null) {
      normalized.push(`${getLimitDescription(String(permission.key))}: ${permission.value}`);
      return;
    }

    Object.entries(permission || {}).forEach(([key, value]) => {
      if (key === '_id' || key === 'id' || value === undefined || value === null) {
        return;
      }

      normalized.push(`${getLimitDescription(key)}: ${value}`);
    });
  });

  return normalized;
};

const PricingSection = () => {
  const navigate = useNavigate();
  const [searchParams, setSearchParams] = useSearchParams();
  const [billingUnit, setBillingUnit] = useState<'PER_MONTH' | 'PER_YEAR'>('PER_MONTH');
  const [isVerifying, setIsVerifying] = useState(false);

  const { data: plansData, isLoading, isError: plansError, refetch: refetchPlans } = useQueryWrapper<PlansResponse>(
    ['home-plans'],
    '/subscription-plan/get-all?limit=100&isActive=true',
    { withCredentials: true },
  );

  const { data: addonsData, isLoading: addonsLoading, isError: addonsError, refetch: refetchAddons } = useQueryWrapper<AddonsResponse>(
    ['pricing-addons'],
    '/addon/get-all?limit=100&isActive=true',
    { withCredentials: true },
  );

  useEffect(() => {
    const planStatus = searchParams.get('planPurchase');
    const planSessionId = searchParams.get('planSessionId');
    const status = searchParams.get('addonPurchase');
    const sessionId = searchParams.get('addonSessionId');

    if (planStatus === 'cancel') {
      toast.error('Plan purchase cancelled');
      const nextParams = new URLSearchParams(searchParams);
      nextParams.delete('planPurchase');
      nextParams.delete('planSessionId');
      setSearchParams(nextParams, { replace: true });
      return;
    }

    if (planStatus === 'success' && planSessionId && !isVerifying) {
      setIsVerifying(true);

      GetRequestAxios<{
        message: string;
        data: { creditsAdded: number; totalCredits: number };
      }>(`/subscription-plan/verify-checkout?sessionId=${planSessionId}`, {
        withToken: true,
        withCredentials: true,
      })
        .then(([response, error]) => {
          if (error || !response) {
            throw new Error(error?.message || 'Failed to verify plan purchase');
          }

          toast.success(
            `Plan active. Credits added: ${response.data.creditsAdded}. Total credits: ${response.data.totalCredits}`,
          );

          const userStr = localStorage.getItem('user');
          if (userStr) {
            try {
              const parsedUser = JSON.parse(userStr);
              parsedUser.credits = response.data.totalCredits;
              localStorage.setItem('user', JSON.stringify(parsedUser));
            } catch {}
          }

          const nextParams = new URLSearchParams(searchParams);
          nextParams.delete('planPurchase');
          nextParams.delete('planSessionId');
          setSearchParams(nextParams, { replace: true });
        })
        .catch((error: Error) => {
          toast.error(error.message || 'Failed to verify plan purchase');
        })
        .finally(() => {
          setIsVerifying(false);
        });

      return;
    }

    if (status === 'cancel') {
      toast.error('Addon purchase cancelled');
      const nextParams = new URLSearchParams(searchParams);
      nextParams.delete('addonPurchase');
      nextParams.delete('addonSessionId');
      setSearchParams(nextParams, { replace: true });
      return;
    }

    if (status !== 'success' || !sessionId || isVerifying) {
      return;
    }

    setIsVerifying(true);

    GetRequestAxios<{
      message: string;
      data: { creditsAdded: number; totalCredits: number };
    }>(`/addon/verify-checkout?sessionId=${sessionId}`, {
      withToken: true,
      withCredentials: true,
    })
      .then(([response, error]) => {
        if (error || !response) {
          throw new Error(error?.message || 'Failed to verify purchase');
        }

        toast.success(
          `Credits added: ${response.data.creditsAdded}. Total credits: ${response.data.totalCredits}`,
        );

        const userStr = localStorage.getItem('user');
        if (userStr) {
          try {
            const parsedUser = JSON.parse(userStr);
            parsedUser.credits = response.data.totalCredits;
            localStorage.setItem('user', JSON.stringify(parsedUser));
          } catch {
            // ignore malformed local storage payload
          }
        }

        const nextParams = new URLSearchParams(searchParams);
        nextParams.delete('addonPurchase');
        nextParams.delete('addonSessionId');
        setSearchParams(nextParams, { replace: true });
      })
      .catch((error: Error) => {
        toast.error(error.message || 'Failed to verify purchase');
      })
      .finally(() => {
        setIsVerifying(false);
      });
  }, [isVerifying, searchParams, setSearchParams]);

  const groupedPlans = useMemo(() => {
    const apiPlans = plansData?.data || [];

    const next = {
      PER_MONTH: [] as Array<Record<string, unknown>>,
      PER_YEAR: [] as Array<Record<string, unknown>>,
    };

    apiPlans.forEach((plan) => {
      const mappedPlan = {
        _id: plan._id,
        tier: getTierFromTitle(plan.title),
        badge: plan.title?.toUpperCase() || 'PLAN',
        price: String(plan.discount_price ?? plan.price ?? 0),
        originalPrice:
          plan.discount_price !== undefined &&
          plan.discount_price !== null &&
          Number(plan.discount_price) !== Number(plan.price)
            ? String(plan.price ?? 0)
            : undefined,
        currency: plan.currency === 'USD' ? '$' : `${plan.currency || '$'} `,
        period: plan.billingUnit === 'PER_YEAR' ? '/year' : '/month',
        features: [
          ...((plan.features || []).map((feature) => getFeatureDescription(feature))),
          ...normalizePermissions(plan.permissions || []),
        ],
        highlighted: plan.isPopular,
      };

      next[plan.billingUnit || 'PER_MONTH'].push(mappedPlan);
    });

    return next;
  }, [plansData]);

  const visiblePlans = groupedPlans[billingUnit];

  const handleBuyNow = async (planId: string) => {
    const token = localStorage.getItem('access_token');

    if (!token) {
      toast.error('Please login to continue');
      navigate('/login');
      return;
    }

    const [response, error] = await PostRequestAxios<{
      message: string;
      data: { sessionId: string; url: string };
    }>(
      '/subscription-plan/create-checkout-session',
      { id: planId },
      { withToken: true, withCredentials: true },
    );

    if (error || !response?.data?.url) {
      toast.error(error?.message || 'Failed to start plan checkout');
      return;
    }

    window.location.href = response.data.url;
  };

  const handleBuyAddon = async (addonId: string) => {
    const token = localStorage.getItem('access_token');

    if (!token) {
      toast.error('Please login to continue');
      navigate('/login');
      return;
    }

    const [response, error] = await PostRequestAxios<{
      message: string;
      data: { sessionId: string; url: string };
    }>(
      '/addon/create-checkout-session',
      { addonId },
      { withToken: true, withCredentials: true },
    );

    if (error || !response?.data?.url) {
      toast.error(error?.message || 'Failed to start checkout');
      return;
    }

    window.location.href = response.data.url;
  };

  return (
    <section id="pricing" className="section-padding bg-card">
      <div className="container-custom">
        <div className="mb-16 text-center">
          <h2 className="mb-4 text-3xl font-bold text-foreground md:text-4xl">
            Subscription plans
          </h2>
          <p className="mx-auto max-w-2xl text-lg text-muted-foreground">
            Compare the currently available plans by billing period.
          </p>
        </div>

        <div className="mb-10 flex justify-center">
          <div className="inline-flex rounded-full border border-border bg-muted p-1">
            {tabOptions.map((tab) => (
              <Button
                key={tab.value}
                type="button"
                variant={billingUnit === tab.value ? 'default' : 'ghost'}
                className="rounded-full px-6"
                onClick={() => setBillingUnit(tab.value)}
              >
                {tab.label}
              </Button>
            ))}
          </div>
        </div>

        {isLoading ? (
          <div className="flex h-32 items-center justify-center">
            <Loader2 className="h-8 w-8 animate-spin text-muted-foreground" />
          </div>
        ) : (
          plansError ? <div className="rounded-xl border bg-background p-8 text-center"><p>Plans could not be loaded.</p><Button variant="outline" onClick={() => refetchPlans()} className="mt-3">Retry</Button></div> : visiblePlans.length === 0 ? <div className="rounded-xl border bg-background p-8 text-center text-muted-foreground">No active {billingUnit === 'PER_MONTH' ? 'monthly' : 'yearly'} plans are published yet.</div> : <div className="mx-auto grid max-w-6xl grid-cols-1 gap-8 md:grid-cols-3">
            {visiblePlans.map((plan: any) => (
              <PricingCard
                key={plan._id}
                tier={plan.tier}
                badge={plan.badge}
                price={plan.price}
                originalPrice={plan.originalPrice as string | undefined}
                currency={plan.currency}
                period={plan.period}
                features={plan.features}
                highlighted={plan.highlighted}
                buttonText="Buy Now"
                onBuyNow={() => handleBuyNow(plan._id)}
              />
            ))}
          </div>
        )}

        <div className="mt-20">
          <div className="mb-10 text-center">
            <h3 className="mb-3 text-2xl font-bold text-foreground md:text-3xl">
              Credit Addons
            </h3>
            <p className="mx-auto max-w-2xl text-muted-foreground">
              Purchase optional credits for your Airpix account.
            </p>
          </div>

          {addonsLoading ? (
            <div className="flex h-24 items-center justify-center">
              <Loader2 className="h-8 w-8 animate-spin text-muted-foreground" />
            </div>
          ) : (
            addonsError ? <div className="rounded-xl border bg-background p-6 text-center"><p>Credit add-ons could not be loaded.</p><Button variant="outline" onClick={() => refetchAddons()} className="mt-3">Retry</Button></div> : !addonsData?.data?.length ? <div className="rounded-xl border bg-background p-6 text-center text-muted-foreground">No active credit add-ons are published yet.</div> : <div className="mx-auto grid max-w-5xl grid-cols-1 gap-6 md:grid-cols-2 lg:grid-cols-3">
              {(addonsData?.data || []).map((addon) => (
                <div
                  key={addon._id}
                  className="rounded-2xl border border-border bg-background p-6"
                >
                  <div className="mb-4 flex items-start justify-between gap-4">
                    <div>
                      <h4 className="text-lg font-semibold">{addon.title}</h4>
                      <p className="text-sm text-muted-foreground">
                        {addon.description || 'Extra credits for your account'}
                      </p>
                    </div>
                    <div className="rounded-full bg-primary/10 px-3 py-1 text-sm font-semibold text-primary">
                      {addon.credit} credits
                    </div>
                  </div>

                  <div className="mb-6 flex items-end gap-2">
                    <span className="text-3xl font-bold">
                      {addon.currency} {addon.price}
                    </span>
                    <span className="text-sm text-muted-foreground">one time</span>
                  </div>

                  <Button className="w-full" onClick={() => handleBuyAddon(addon._id)}>
                    Buy Credits
                  </Button>
                </div>
              ))}
            </div>
          )}
        </div>
      </div>
    </section>
  );
};

export default PricingSection;

