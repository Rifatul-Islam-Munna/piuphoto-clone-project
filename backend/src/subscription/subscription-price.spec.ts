import { getSubscriptionPlanPrice } from './subscription-price';

describe('subscription plan payable price', () => {
  it.each([undefined, 0])('uses the saved base price for an empty discount (%s)', discount_price => {
    expect(getSubscriptionPlanPrice({ price: 150, discount_price })).toBe(150);
  });

  it('preserves decimal discounts used for checkout and purchase records', () => {
    expect(getSubscriptionPlanPrice({ price: 150, discount_price: 129.95 })).toBe(129.95);
    expect(Math.round(getSubscriptionPlanPrice({ price: 150, discount_price: 129.95 }) * 100)).toBe(12995);
  });

  it('retains zero only when the configured base price is zero', () => {
    expect(getSubscriptionPlanPrice({ price: 0, discount_price: 0 })).toBe(0);
  });
});
