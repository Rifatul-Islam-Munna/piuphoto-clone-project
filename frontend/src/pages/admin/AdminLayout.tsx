import { type ReactNode } from "react";
import { LayoutDashboard, Users, CalendarDays, Settings, CreditCard, Package2, Receipt, ArrowLeft, FileText } from "lucide-react";
import { Link, useLocation } from "react-router-dom";
import DashboardShell, { type DashboardNavGroup } from "@/components/DashboardShell";
import { cn } from "@/lib/utils";

const groups: DashboardNavGroup[] = [
  { label: "Administration", items: [
    { icon: LayoutDashboard, label: "Overview", href: "/admin/dashboard" },
    { icon: Users, label: "Users & events", href: "/admin/users", aliases: ["/admin/events"] },
    { icon: CreditCard, label: "Subscriptions & billing", href: "/admin/plans", aliases: ["/admin/addons", "/admin/billing"] },
    { icon: FileText, label: "Website pages", href: "/admin/website-pages" },
    { icon: Settings, label: "Settings", href: "/admin/settings" },
  ] },
];
const operations = [
  { label: "Users", href: "/admin/users", icon: Users },
  { label: "Events", href: "/admin/events", icon: CalendarDays },
];
const commerce = [
  { label: "Subscription plans", href: "/admin/plans", icon: CreditCard },
  { label: "Add-ons", href: "/admin/addons", icon: Package2 },
  { label: "Purchase history", href: "/admin/billing", icon: Receipt },
];

export function AdminSectionNav() {
  const { pathname } = useLocation();
  const match = (href: string) => pathname === href || pathname.startsWith(href + "/");
  const items = operations.some(item => match(item.href)) ? operations : commerce.some(item => match(item.href)) ? commerce : null;
  if (!items) return null;
  return <nav aria-label="Admin section" className="mb-5 flex flex-wrap items-center gap-1.5 rounded-xl border bg-card p-2">
    <Link to="/admin/dashboard" className="flex items-center gap-2 rounded-lg px-3 py-2 text-xs font-medium text-muted-foreground hover:bg-muted hover:text-foreground"><ArrowLeft className="size-4" /> Overview</Link>
    <span className="mx-1 h-6 w-px bg-border" />
    {items.map(({label, href, icon: Icon}) => <Link key={href} to={href} aria-current={match(href) ? "page" : undefined} className={cn("flex items-center gap-2 rounded-lg px-3 py-2 text-sm font-medium transition-colors hover:bg-muted", match(href) ? "bg-primary/10 text-primary" : "text-muted-foreground hover:text-foreground")}><Icon className="size-4" />{label}</Link>)}
  </nav>;
}
export default function AdminLayout({ children }: { children: ReactNode }) {
  return <DashboardShell workspace="Administration" homeHref="/admin/dashboard" groups={groups}><AdminSectionNav />{children}</DashboardShell>;
}
