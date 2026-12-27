jest.mock('uuid', () => ({ v4: () => 'test-uuid' }));
import { BadRequestException } from '@nestjs/common';
import axios from 'axios';
import { Types } from 'mongoose';
import { applyCheckoutBilling, normalizeCheckoutBilling, stripePlanAmount, stripeBillingSnapshot } from './checkout-billing';
import { SubscriptionPlanService } from './subscription.service';

describe('plan checkout billing', () => {
  const billing = { billingType: 'business' as const, billingName: 'Studio Ltd', billingEmail: 'billing@example.com',
    businessTaxStatus: 'registered' as const, billingAddress: { country: 'GR', line1: '10 Example Street', city: 'Athens', postalCode: '10557' } };
  it.each(['personal','business'] as const)('collects tax and invoices for %s checkout', billingType => {
    const params = new URLSearchParams();
    applyCheckoutBilling(params, { ...billing, billingType }, 'cus_test', 'txcd_10103000');
    expect(params.get('automatic_tax[enabled]')).toBe('true');
    expect(params.get('billing_address_collection')).toBe('required');
    expect(params.get('customer_update[address]')).toBe('auto');
    expect(params.get('tax_id_collection[enabled]')).toBe(String(billingType === 'business'));
    expect(params.get('tax_id_collection[required]')).toBe(billingType === 'business' ? 'if_supported' : null);
    expect(params.get('invoice_creation[enabled]')).toBe('true');
    expect(params.get('line_items[0][price_data][tax_behavior]')).toBe('exclusive');
    expect(params.get('line_items[0][price_data][product_data][tax_code]')).toBe('txcd_10103000');
  });
  it('rejects missing or invalid billing and preserves currency units', () => {
    expect(() => normalizeCheckoutBilling()).toThrow(BadRequestException);
    expect(() => normalizeCheckoutBilling({...billing,billingName:' '})).toThrow(BadRequestException);
    expect(() => normalizeCheckoutBilling({...billing,billingEmail:'bad'})).toThrow(BadRequestException);
    expect(normalizeCheckoutBilling({...billing,billingName:' Studio Ltd '}).billingName).toBe('Studio Ltd');
    expect(stripePlanAmount(129.95,'EUR')).toBe(12995);
    expect(stripePlanAmount(1000,'JPY')).toBe(1000);
  });

  it('allows a business without a tax ID but keeps automatic tax enabled', () => {
    const normalized = normalizeCheckoutBilling({...billing, businessTaxStatus:'unregistered'});
    const params = new URLSearchParams();
    applyCheckoutBilling(params, normalized, 'cus_test');
    expect(params.get('automatic_tax[enabled]')).toBe('true');
    expect(params.get('tax_id_collection[enabled]')).toBe('true');
    expect(params.has('tax_id_collection[required]')).toBe(false);
    expect(params.has('tax_exempt')).toBe(false);
  });
  it('requires the business address and tax status and discards business details for personal buyers', () => {
    expect(() => normalizeCheckoutBilling({...billing, billingAddress:undefined})).toThrow(BadRequestException);
    expect(() => normalizeCheckoutBilling({...billing, businessTaxStatus:undefined})).toThrow(BadRequestException);
    expect(() => normalizeCheckoutBilling({...billing, billingAddress:{...billing.billingAddress,line1:' '}})).toThrow(BadRequestException);
    expect(normalizeCheckoutBilling({...billing,billingType:'personal'})).not.toHaveProperty('billingAddress');
    expect(normalizeCheckoutBilling({...billing,billingType:'personal'})).not.toHaveProperty('businessTaxStatus');
  });
  it('stores only a masked tax ID and final Stripe address, without inferring tax exemption', () => {
    const result = stripeBillingSnapshot({address:{country:'GR',line1:'10 Example Street',city:'Athens',postal_code:'10557'},
      tax_ids:[{type:'eu_vat',value:'EL123456789'}],tax_exempt:'none'});
    expect(result).toEqual({billingAddressText:'10 Example Street, Athens 10557, GR',billingTaxIds:[{type:'eu_vat',maskedValue:'****6789'}],billingTaxTreatment:'none'});
    expect(JSON.stringify(result)).not.toContain('EL123456789');
  });

  const planId = new Types.ObjectId(), userId = new Types.ObjectId();
  const plan = { _id:planId,title:'Pro',price:50,discount_price:39.95,currency:'EUR',billingUnit:'PER_MONTH',isActive:true,permissions:[{key:'credit',value:100}] };
  function fixture(){
    const plans = {findById:jest.fn().mockReturnValue({select:jest.fn().mockReturnValue({lean:jest.fn().mockResolvedValue(plan)})})};
    const purchases = {findOneAndUpdate:jest.fn().mockResolvedValue({}),findOne:jest.fn().mockReturnValue({lean:jest.fn().mockResolvedValue({
      _id:new Types.ObjectId(),planId,userId,price:39.95,currency:'EUR',credit:100,status:'pending',billingType:'business',billingName:'Studio Ltd',billingEmail:'billing@example.com'
    })}),findByIdAndUpdate:jest.fn().mockResolvedValue({})};
    const users = {assignPlan:jest.fn().mockResolvedValue({data:{credits:100}}),finMyProfile:jest.fn().mockResolvedValue({credits:100})};
    const config = {get:jest.fn((key:string)=>({STRIPE_SECRET_KEY:'test-secret',CORS_ORIGIN:'https://example.com'}[key]))};
    const service = new SubscriptionPlanService(plans as never,purchases as never,{} as never,{} as never,{} as never,users as never,config as never);
    return {service,plans,purchases,users};
  }
  afterEach(()=>jest.restoreAllMocks());
  it('creates an isolated Stripe customer and a tax-enabled session using server price', async()=>{
    const f=fixture();
    const post=jest.spyOn(axios,'post').mockResolvedValueOnce({data:{id:'cus_test'}}).mockResolvedValueOnce({data:{id:'cs_test',url:'https://checkout.stripe.com/c/pay/cs_test',customer:'cus_test'}});
    await f.service.createCheckoutSession(String(planId),String(userId),billing);
    const customer = new URLSearchParams(post.mock.calls[0][1] as string);
    expect(customer.get('name')).toBe('Studio Ltd');
    expect(customer.get('address[country]')).toBe('GR');
    expect(customer.get('address[line1]')).toBe('10 Example Street');
    expect(customer.get('address[postal_code]')).toBe('10557');
    const session = new URLSearchParams(post.mock.calls[1][1] as string);
    expect(session.get('mode')).toBe('payment');
    expect(session.get('line_items[0][price_data][unit_amount]')).toBe('3995');
    expect(session.get('customer')).toBe('cus_test');
    expect(session.get('tax_id_collection[enabled]')).toBe('true');
    expect(session.get('tax_id_collection[required]')).toBe('if_supported');
    expect(session.get('metadata[businessTaxStatus]')).toBe('registered');
    expect(f.purchases.findOneAndUpdate).toHaveBeenCalledWith({stripeSessionId:'cs_test'},expect.objectContaining({$set:expect.objectContaining({billingType:'business',price:39.95})}),expect.any(Object));
  });
  const paid = {id:'cs_test',payment_status:'paid',client_reference_id:String(userId),metadata:{planId:String(planId),billingType:'business'},currency:'eur',
    automatic_tax:{enabled:true,status:'complete'},amount_subtotal:3995,amount_total:4794,total_details:{amount_tax:799},customer:'cus_test',invoice:'in_test',
    customer_details:{name:'Studio Ltd',email:'billing@example.com',address:{country:'GR',line1:'10 Example Street',city:'Athens'},tax_ids:[{type:'eu_vat',value:'EL123456789'}],tax_exempt:'none'}};
  it('records the actual Stripe tax and total, not a client-supplied number',async()=>{
    const f=fixture();
    jest.spyOn(axios,'get').mockResolvedValue({data:paid});
    const result=await f.service.verifyCheckout('cs_test',String(userId));
    expect(f.users.assignPlan).toHaveBeenCalledTimes(1);
    expect(result.data).toMatchObject({taxAmount:7.99,totalAmount:47.94,billingCountry:'GR',stripeInvoiceId:'in_test',billingTaxIds:[{type:'eu_vat',maskedValue:'****6789'}]});
    expect(f.purchases.findByIdAndUpdate).toHaveBeenCalledWith(expect.anything(),{$set:expect.objectContaining({taxAmount:7.99,totalAmount:47.94,status:'completed'})});
  });
  it.each([{amount_total:3995},{automatic_tax:{status:'failed'}},{currency:'usd'},{amount_subtotal:1},{payment_status:'unpaid'}])('does not grant plan for invalid Stripe payment: %j',async patch=>{
    const f=fixture();
    jest.spyOn(axios,'get').mockResolvedValue({data:{...paid,...patch}});
    await expect(f.service.verifyCheckout('cs_test',String(userId))).rejects.toBeDefined();
    expect(f.users.assignPlan).not.toHaveBeenCalled();
  });
});
