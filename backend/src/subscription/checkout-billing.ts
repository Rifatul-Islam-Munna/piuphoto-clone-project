import { BadRequestException } from '@nestjs/common';

export type BillingCustomerType = 'personal' | 'business';
export type BusinessTaxStatus = 'registered' | 'unregistered';
export type BillingAddress = {
  country: string;
  line1: string;
  line2?: string;
  city: string;
  state?: string;
  postalCode?: string;
};
export type CheckoutBilling = {
  billingType: BillingCustomerType;
  billingName: string;
  billingEmail: string;
  businessTaxStatus?: BusinessTaxStatus;
  billingAddress?: BillingAddress;
};

export function normalizeCheckoutBilling(billing?: CheckoutBilling): CheckoutBilling {
  if (!billing || !['personal', 'business'].includes(billing.billingType) ||
      typeof billing.billingName !== 'string' || !billing.billingName.trim() ||
      billing.billingName.length > 200 ||
      typeof billing.billingEmail !== 'string' || billing.billingEmail.length > 254 ||
      !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(billing.billingEmail.trim())) {
    throw new BadRequestException('Choose Personal or Business and enter a valid billing name and email');
  }
  const base = { billingType: billing.billingType, billingName: billing.billingName.trim(), billingEmail: billing.billingEmail.trim() };
  if (billing.billingType === 'personal') return base;
  const address = billing.billingAddress;
  const clean = (value: unknown, max: number, required = false) => {
    if (value == null && !required) return '';
    if (typeof value !== 'string' || value.length > max || (required && !value.trim())) {
      throw new BadRequestException('Enter a valid business billing address');
    }
    return value.trim();
  };
  if (!billing.businessTaxStatus || !['registered', 'unregistered'].includes(billing.businessTaxStatus)) {
    throw new BadRequestException('Select your business tax registration status');
  }
  if (!address || typeof address !== 'object' || !/^[A-Z]{2}$/.test(address.country || '')) {
    throw new BadRequestException('Choose your business billing country');
  }
  return {
    ...base,
    businessTaxStatus: billing.businessTaxStatus,
    billingAddress: {
      country: address.country, line1: clean(address.line1, 200, true),
      line2: clean(address.line2, 200), city: clean(address.city, 100, true),
      state: clean(address.state, 100), postalCode: clean(address.postalCode, 30),
    },
  };
}

const ZERO_DECIMAL = new Set(['bif','clp','djf','gnf','jpy','kmf','krw','mga','pyg','rwf','vnd','vuv','xaf','xof','xpf']);
export function stripeCurrencyFactor(currency: string): number {
  return ZERO_DECIMAL.has(currency.toLowerCase()) ? 1 : 100;
}
export function stripePlanAmount(price: number, currency: string): number {
  const amount = Math.round(price * stripeCurrencyFactor(currency));
  if (!Number.isSafeInteger(amount) || amount < 0) throw new BadRequestException('Invalid plan price');
  return amount;
}

export function stripeBillingCustomerParams(billing: CheckoutBilling, userId: string) {
  const params = new URLSearchParams({
    name: billing.billingName, email: billing.billingEmail,
    'metadata[userId]': userId, 'metadata[billingType]': billing.billingType,
  });
  if (billing.billingType === 'business' && billing.billingAddress) {
    const a = billing.billingAddress;
    for (const [key, value] of Object.entries({
      country: a.country, line1: a.line1, line2: a.line2, city: a.city,
      state: a.state, postal_code: a.postalCode,
    })) {
      if (value) params.set('address[' + key + ']', value);
    }
  }
  return params;
}

export function applyCheckoutBilling(params: URLSearchParams, billing: CheckoutBilling, customerId: string, taxCode?: string) {
  params.set('customer', customerId);
  params.set('customer_update[address]', 'auto');
  params.set('customer_update[name]', 'auto');
  params.set('billing_address_collection', 'required');
  params.set('automatic_tax[enabled]', 'true');
  params.set('adaptive_pricing[enabled]', 'false');
  params.set(billing.billingType === 'business' ? 'name_collection[business][enabled]' : 'name_collection[individual][enabled]', 'true');
  params.set('line_items[0][price_data][tax_behavior]', 'exclusive');
  if (taxCode) params.set('line_items[0][price_data][product_data][tax_code]', taxCode);
  // Stripe supplies country-specific tax ID fields and handles tax calculations.
  // Registration is not an assertion of tax exemption.
  params.set('tax_id_collection[enabled]', billing.billingType === 'business' ? 'true' : 'false');
  if (billing.billingType === 'business') {
    if (billing.businessTaxStatus === 'registered') {
      params.set('tax_id_collection[required]', 'if_supported');
    }
    if (billing.businessTaxStatus) params.set('metadata[businessTaxStatus]', billing.businessTaxStatus);
  }
  params.set('invoice_creation[enabled]', 'true');
  params.set('metadata[billingType]', billing.billingType);
}

export type StripeBillingDetails = {
  name?: string | null;
  business_name?: string | null;
  email?: string | null;
  address?: { country?: string | null; line1?: string | null; line2?: string | null; city?: string | null; state?: string | null; postal_code?: string | null } | null;
  tax_ids?: { type?: string | null; value?: string | null }[] | null;
  tax_exempt?: string | null;
};

/** Only the masked ID is stored in our application. Stripe holds the full ID. */
export function stripeBillingSnapshot(details?: StripeBillingDetails | null) {
  const a = details?.address;
  const taxIds = Array.isArray(details?.tax_ids) ? details.tax_ids : [];
  const masked = taxIds.filter(id => typeof id?.value === 'string' && id.value.trim() && typeof id.type === 'string')
    .map(id => ({ type: id.type!, maskedValue: '****' + (id.value!.length > 4 ? id.value!.slice(-4) : '') }));
  return {
    billingAddressText: a ? [a.line1, a.line2, [a.city, a.state, a.postal_code].filter(Boolean).join(' '), a.country].filter(Boolean).join(', ') : undefined,
    billingTaxIds: masked,
    billingTaxTreatment: ['none', 'exempt', 'reverse'].includes(details?.tax_exempt || '') ? details!.tax_exempt : undefined,
  };
}
