import { render, screen, fireEvent } from "@testing-library/react";
import { MemoryRouter } from "react-router-dom";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { describe, expect, it, vi } from "vitest";
import Dashboard from "./Dashboard";
import AdminSettings from "./AdminSettings";
import { defaultSiteSettings } from "@/lib/site-settings";

vi.mock("./AdminLayout",()=>({default:({children}:{children:React.ReactNode})=><>{children}</>}));
vi.mock("@/api-hooks/react-query-wrapper",async()=>{
  const {defaultSiteSettings}=await import("@/lib/site-settings");
  return { useQueryWrapper:(key:unknown[])=> {
    if(key[0]==="admin-site-settings") return {data:{data:defaultSiteSettings},isLoading:false,isError:false};
    if(key[0]==="admin-events"&&key[1]==="overview") return {data:{totalItems:15,data:[{_id:"ev1",title:"Sample Event",isPublished:true,isActive:true,createdAt:"2026-12-12"}]},isLoading:false,isError:false};
    if(key[0]==="purchase-history") return {data:{totalItems:2,data:[{_id:"invoice1",type:"plan",status:"completed",price:10,currency:"USD",item:{title:"Test Plan"}}]},isLoading:false,isError:false};
    return {data:{totalItems:key[0]==="users"?42:7,data:[]},isLoading:false,isError:false};
  }};
});
function renderPage(ui:React.ReactNode,route:string){
  return render(<QueryClientProvider client={new QueryClient()}><MemoryRouter initialEntries={[route]}>{ui}</MemoryRouter></QueryClientProvider>);
}
describe("admin workspace navigation",()=>{
  it("displays API totals and direct create, event, and invoice shortcuts",()=>{
    renderPage(<Dashboard/>,"/admin/dashboard");
    expect(screen.getByText("42")).toBeInTheDocument();
    expect(screen.getByText("15")).toBeInTheDocument();
    expect(screen.getAllByRole("link",{name:"Create event"})[0]).toHaveAttribute("href","/admin/events?create=1");
    expect(screen.getByRole("link",{name:/Sample Event/})).toHaveAttribute("href","/admin/events/ev1");
    expect(screen.getByRole("link",{name:/Test Plan/})).toHaveAttribute("href","/admin/billing?invoice=invoice1&type=plan");
  });
  it("preserves a website draft while switching between settings groups",()=>{
    renderPage(<AdminSettings/>,"/admin/settings?section=brand");
    const title=screen.getAllByDisplayValue(defaultSiteSettings.site.title).find(el=>el.closest("div") && !el.closest(".hidden"))!;
    expect(title).toBeVisible();
    fireEvent.change(title,{target:{value:"Updated title"}});
    fireEvent.click(screen.getByRole("button",{name:"Footer & policies"}));
    expect(screen.getByText("Policy Pages")).toBeVisible();
    fireEvent.click(screen.getByRole("button",{name:"Brand & navbar"}));
    expect(screen.getByDisplayValue("Updated title")).toBeVisible();
  });
});
