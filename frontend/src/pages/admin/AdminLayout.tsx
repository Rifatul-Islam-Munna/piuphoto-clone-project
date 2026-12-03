import { type ReactNode } from "react";
import { LayoutDashboard, Users, Calendar, Settings, CreditCard, Package2, Receipt } from "lucide-react";
import DashboardShell, { type DashboardNavGroup } from "@/components/DashboardShell";

const groups: DashboardNavGroup[] = [
  { label: "Overview", items: [
    { icon: LayoutDashboard, label: "Dashboard", href: "/admin/dashboard" },
  ] },
  { label: "Management", items: [
    { icon: Users, label: "Users", href: "/admin/users" },
    { icon: Calendar, label: "Events", href: "/admin/events" },
  ] },
  { label: "Subscriptions & billing", items: [
    { icon: CreditCard, label: "Subscription plans", href: "/admin/plans" },
    { icon: Package2, label: "Add-ons", href: "/admin/addons" },
    { icon: Receipt, label: "Billing", href: "/admin/billing" },
  ] },
  { label: "Configuration", items: [{ icon: Settings, label: "Settings", href: "/admin/settings" }] },
];

export default function AdminLayout({ children }: { children: ReactNode }) {
  return <DashboardShell workspace="Administration" homeHref="/admin/dashboard" groups={groups}>{children}</DashboardShell>;
}
