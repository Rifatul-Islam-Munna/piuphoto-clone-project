import { type ReactNode } from "react";
import { BarChart3, CalendarDays, Camera, Images, KeyRound, LayoutDashboard, Scissors, Settings, ShoppingBag, ScanFace } from "lucide-react";
import DashboardShell, { type DashboardNavGroup } from "@/components/DashboardShell";
import { useWorkspaceAccess } from "@/hooks/use-workspace-access";

const groups: DashboardNavGroup[] = [
  { label: "Overview", items: [
    { icon: LayoutDashboard, label: "Overview", href: "/planner/dashboard", aliases: ["/user/dashboard"] },
    { icon: CalendarDays, label: "Events & team", href: "/planner/events", aliases: ["/user/events", "/planner/live"] },
  ] },
  { label: "Photo management", items: [
    { icon: Images, label: "Galleries", href: "/planner/gallery", aliases: ["/user/gallery", "/planner/event"] },
    { icon: Scissors, label: "Retouch", href: "/retouch" },
    { icon: ScanFace, label: "My pictures", href: "/user/my-pictures" },
  ] },
  { label: "Business & insights", items: [
    { icon: ShoppingBag, label: "Store", href: "/planner/store" },
    { icon: BarChart3, label: "Analytics", href: "/planner/analytics" },
  ] },
  { label: "Settings & integrations", items: [
    { icon: KeyRound, label: "API", href: "/planner/api" },
    { icon: Settings, label: "Settings", href: "/planner/settings", aliases: ["/user/settings"] },
  ] },
];
export default function PlannerLayout({ children }: { children: ReactNode }) {
  const access = useWorkspaceAccess();
  return <DashboardShell workspace="Event planner" homeHref="/planner/dashboard" groups={groups}
    switchItems={access.data?.photographer ? [{ icon: Camera, label: "Photographer", href: "/photographer/dashboard" }] : []}>{children}</DashboardShell>;
}
