import { ArrowDownRight, ArrowRight, CalendarDays, CreditCard, Image, Package2, Plus, Receipt, Settings, Users, type LucideIcon } from "lucide-react";
import { Link } from "react-router-dom";
import AdminLayout from "./AdminLayout";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { useQueryWrapper } from "@/api-hooks/react-query-wrapper";

type CountResponse<T = unknown> = { totalItems: number; data: T[] };
type EventRow = { _id: string; title: string; image?: { url?: string }; isActive: boolean; isPublished: boolean; userId?: { name?: string }; createdAt: string };
type Purchase = { _id: string; type: "plan" | "addon"; status: string; item?: { title?: string }; user?: { name?: string }; currency: string; price: number; createdAt: string };
const auth = { withToken: true, withCredentials: true, staleTime: 30_000 };

const modules: { title: string; description: string; href: string; icon: LucideIcon; create?: string; createLabel?: string }[] = [
  {title:"Users", description:"Accounts, roles, access and assigned plans.", href:"/admin/users", icon:Users, create:"/admin/users?create=1", createLabel:"Add user"},
  {title:"Events", description:"Event galleries, publication and image caching.", href:"/admin/events", icon:CalendarDays, create:"/admin/events?create=1", createLabel:"Create event"},
  {title:"Subscription plans", description:"Pricing, permissions and plan limits.", href:"/admin/plans", icon:CreditCard, create:"/admin/plans?create=1", createLabel:"Create plan"},
  {title:"Add-ons", description:"Manage purchasable credit packages.", href:"/admin/addons", icon:Package2, create:"/admin/addons?create=1", createLabel:"Create add-on"},
  {title:"Purchase history", description:"Review purchases and invoice details.", href:"/admin/billing", icon:Receipt},
  {title:"Settings", description:"Account security and bilingual site content.", href:"/admin/settings", icon:Settings},
];

export default function Dashboard() {
  const users = useQueryWrapper<CountResponse>(["users","overview"], "/user/get-all-admin?page=1&limit=1&isActive=all", auth);
  const events = useQueryWrapper<CountResponse<EventRow>>(["admin-events","overview"], "/event/get-all?page=1&limit=5&isActive=all&isPublished=all", auth);
  const active = useQueryWrapper<CountResponse>(["admin-events","active-overview"], "/event/get-all?page=1&limit=1&isActive=true&isPublished=all", auth);
  const plans = useQueryWrapper<CountResponse>(["subscription-plans","overview"], "/subscription-plan/get-all?page=1&limit=1&isActive=true", auth);
  const billing = useQueryWrapper<CountResponse<Purchase>>(["purchase-history","overview"], "/subscription-plan/purchase-history?type=all&page=1&limit=5", auth);
  const metrics = [
    {label:"Total users", query:users, to:"/admin/users", icon:Users},
    {label:"Total events", query:events, to:"/admin/events", icon:CalendarDays},
    {label:"Active events", query:active, to:"/admin/events?active=true", icon:Image},
    {label:"Active plans", query:plans, to:"/admin/plans?active=true", icon:CreditCard},
  ];
  return <AdminLayout><div className="space-y-7">
    <div className="flex flex-wrap items-center justify-between gap-3">
      <div><h1 className="text-2xl font-semibold tracking-tight">Admin overview</h1><p className="mt-1 text-sm text-muted-foreground">Manage Airpix from one workspace.</p></div>
      <div className="flex flex-wrap gap-2"><Button variant="outline" asChild><Link to="/admin/users?create=1"><Users className="mr-2 size-4"/> Add user</Link></Button><Button asChild><Link to="/admin/events?create=1"><Plus className="mr-2 size-4"/> Create event</Link></Button></div>
    </div>
    <div className="grid grid-cols-2 gap-3 xl:grid-cols-4">{metrics.map(({label,query,to,icon:Icon})=><Link key={label} to={to} className="group min-w-0 rounded-xl border bg-card p-4 transition-colors hover:border-primary/40 sm:p-5">
      <div className="flex items-center justify-between"><span className="flex size-10 items-center justify-center rounded-lg bg-primary/10 text-primary"><Icon className="size-5"/></span><ArrowDownRight className="size-4 text-muted-foreground group-hover:text-primary"/></div>
      <p className="mt-4 text-sm text-muted-foreground">{label}</p><p className="mt-1 text-2xl font-semibold tabular-nums">{query.isLoading ? "…" : query.isError ? "Unavailable" : query.data?.totalItems?.toLocaleString() ?? "—"}</p>
    </Link>)}</div>
    <section className="space-y-3"><h2 className="text-lg font-semibold">Management</h2>
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">{modules.map(({title,description,href,icon:Icon,create,createLabel})=><article key={title} className="flex min-w-0 flex-col rounded-xl border bg-card">
        <Link to={href} className="group flex flex-1 items-start gap-3 rounded-t-xl p-4 hover:bg-muted/30 sm:p-5"><span className="flex size-11 shrink-0 items-center justify-center rounded-xl bg-primary/10 text-primary"><Icon className="size-5"/></span><div className="min-w-0 flex-1"><h3 className="font-semibold group-hover:text-primary">{title}</h3><p className="mt-1 text-sm leading-relaxed text-muted-foreground">{description}</p></div><ArrowRight className="mt-1 size-4 shrink-0 text-muted-foreground group-hover:text-primary"/></Link>
        {create && <div className="border-t px-4 py-2"><Button variant="ghost" size="sm" className="h-8 px-2 text-primary" asChild><Link to={create}><Plus className="mr-1.5 size-4"/>{createLabel}</Link></Button></div>}
      </article>)}</div>
    </section>
    <div className="grid gap-4 xl:grid-cols-2">
      <section className="rounded-xl border bg-card"><div className="flex items-center justify-between gap-3 border-b p-4"><h2 className="font-semibold">Recent events</h2><Button variant="ghost" size="sm" asChild><Link to="/admin/events">All events <ArrowRight className="ml-1 size-4"/></Link></Button></div>
        {events.isLoading ? <p className="p-5 text-sm text-muted-foreground">Loading events…</p> : events.isError ? <p className="p-5 text-sm text-destructive">Events unavailable.</p> : events.data?.data.length ? <div className="divide-y">{events.data.data.map(row=><Link key={row._id} to={"/admin/events/"+encodeURIComponent(row._id)} className="flex min-w-0 items-center gap-3 p-4 hover:bg-muted/40"><div className="flex size-11 shrink-0 items-center justify-center overflow-hidden rounded-lg bg-muted">{row.image?.url ? <img src={row.image.url} alt="" className="h-full w-full object-cover"/> : <Image className="size-5 text-muted-foreground"/>}</div><div className="min-w-0 flex-1"><p className="truncate text-sm font-medium">{row.title}</p><p className="truncate text-xs text-muted-foreground">{row.userId?.name || "Event owner"} · {new Date(row.createdAt).toLocaleDateString()}</p></div><Badge variant={row.isPublished?"outline":"secondary"}>{row.isPublished?"Published":"Draft"}</Badge></Link>)}</div> : <p className="p-5 text-sm text-muted-foreground">No events yet.</p>}
      </section>
      <section className="rounded-xl border bg-card"><div className="flex items-center justify-between gap-3 border-b p-4"><div><h2 className="font-semibold">Recent purchases</h2><p className="text-xs text-muted-foreground">{billing.data?.totalItems != null ? billing.data.totalItems.toLocaleString()+" purchases recorded" : ""}</p></div><Button variant="ghost" size="sm" asChild><Link to="/admin/billing">History <ArrowRight className="ml-1 size-4"/></Link></Button></div>
        {billing.isLoading ? <p className="p-5 text-sm text-muted-foreground">Loading purchases…</p> : billing.isError ? <p className="p-5 text-sm text-destructive">Purchase history unavailable.</p> : billing.data?.data.length ? <div className="divide-y">{billing.data.data.map(row=><Link key={row._id} to={"/admin/billing?invoice="+encodeURIComponent(row._id)+"&type="+row.type} className="flex items-center gap-3 p-4 hover:bg-muted/40"><span className="flex size-10 shrink-0 items-center justify-center rounded-lg bg-muted"><Receipt className="size-5 text-muted-foreground"/></span><div className="min-w-0 flex-1"><p className="truncate text-sm font-medium">{row.item?.title || (row.type==="plan"?"Subscription plan":"Add-on")}</p><p className="truncate text-xs text-muted-foreground">{row.user?.name || "Customer"} · {row.status}</p></div><span className="text-sm font-semibold tabular-nums">{row.currency} {row.price}</span></Link>)}</div> : <p className="p-5 text-sm text-muted-foreground">No purchases yet.</p>}
      </section>
    </div>
  </div></AdminLayout>;
}
