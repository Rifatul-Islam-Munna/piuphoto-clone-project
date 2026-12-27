import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { MemoryRouter } from "react-router-dom";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { PlanCheckoutForm } from "./PlanCheckout";
import type { SubscriptionPlan } from "@/lib/pricing-plans";

const api = vi.hoisted(() => ({ post: vi.fn() }));
vi.mock("@/api-hooks/api-hooks", () => ({ PostRequestAxios: api.post, GetRequestNormal: vi.fn() }));
const plan: SubscriptionPlan = {_id:"p1", title:"Studio Pro", price:100, discount_price:80, currency:"EUR", billingUnit:"PER_YEAR", features:[], permissions:[], isPopular:false};
function renderCheckout(){ return render(<MemoryRouter><PlanCheckoutForm plan={plan} /></MemoryRouter>); }
beforeEach(()=>{
  localStorage.clear();
  localStorage.setItem("user",JSON.stringify({name:"Personal Name",email:"personal@example.com"}));
  api.post.mockReset();
  api.post.mockResolvedValue([null,{message:"Test checkout error"}]);
});
afterEach(cleanup);
describe("plan billing checkout",()=>{
  it("uses personal information and shows the discounted plan amount before tax",async()=>{
    renderCheckout();
    expect(screen.getByRole("radio",{name:/personal/i})).toBeChecked();
    expect(screen.getByLabelText("Full name")).toHaveValue("Personal Name");
    expect(screen.getAllByText(/€80\.00/)).toHaveLength(2);
    expect(screen.getByText("Calculated by Stripe")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button",{name:/continue to payment/i}));
    await waitFor(()=>expect(api.post).toHaveBeenCalledWith("/subscription-plan/create-checkout-session",{
      id:"p1",billingType:"personal",billingName:"Personal Name",billingEmail:"personal@example.com"
    },{withToken:true,withCredentials:true}));
    expect(await screen.findByRole("alert")).toHaveTextContent("Test checkout error");
  });
  it.each(["registered","unregistered"] as const)("collects business billing address and tax ID status (%s)",async(taxStatus)=>{
    renderCheckout();
    fireEvent.click(screen.getByRole("radio",{name:/business/i}));
    expect(screen.getByLabelText("Legal company name")).toHaveValue("");
    expect(screen.getByText(/Enter the VAT, GST, BIN/i)).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText("Legal company name"),{target:{value:"Studio Ltd"}});
    fireEvent.change(screen.getByLabelText("Billing email"),{target:{value:"studio@example.com"}});
    fireEvent.change(screen.getByLabelText("Billing country"),{target:{value:"GR"}});
    fireEvent.change(screen.getByLabelText("Street address"),{target:{value:"10 Example Street"}});
    fireEvent.change(screen.getByLabelText("City"),{target:{value:"Athens"}});
    fireEvent.change(screen.getByLabelText("Postal / ZIP code (if applicable)"),{target:{value:"10557"}});
    fireEvent.click(screen.getByRole("radio",{name:taxStatus==="registered"?/I have a business tax ID/i:/I do not have a business tax ID/i}));
    fireEvent.click(screen.getByRole("button",{name:/continue to payment/i}));
    await waitFor(()=>expect(api.post).toHaveBeenCalledWith("/subscription-plan/create-checkout-session",{
      id:"p1",billingType:"business",billingName:"Studio Ltd",billingEmail:"studio@example.com",
      businessTaxStatus:taxStatus,billingAddress:{country:"GR",line1:"10 Example Street",line2:"",city:"Athens",state:"",postalCode:"10557"}
    },{withToken:true,withCredentials:true}));
    expect(await screen.findByRole("alert")).toHaveTextContent("Test checkout error");
  });
  it("does not submit an incomplete business billing form",async()=>{
    renderCheckout();
    fireEvent.click(screen.getByRole("radio",{name:/For a company or studio/i}));
    fireEvent.change(screen.getByLabelText("Legal company name"),{target:{value:"Studio Ltd"}});
    fireEvent.click(screen.getByRole("button",{name:/continue to payment/i}));
    expect(api.post).not.toHaveBeenCalled();
  });
  it("does not follow an untrusted payment link",async()=>{
    api.post.mockResolvedValue([{data:{url:"https://example.com/fake",sessionId:"test"}},null]);
    renderCheckout();
    fireEvent.click(screen.getByRole("button",{name:/continue to payment/i}));
    expect(await screen.findByRole("alert")).toHaveTextContent("Invalid secure payment link");
  });
});
