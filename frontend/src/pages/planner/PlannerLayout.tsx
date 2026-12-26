import { type ReactNode } from "react";
import { BarChart3, CalendarDays, Camera, Images, KeyRound, LayoutDashboard, Scissors, Settings, ShoppingBag, ScanFace } from "lucide-react";
import DashboardShell, { type DashboardNavGroup } from "@/components/DashboardShell";
import { useWorkspaceAccess } from "@/hooks/use-workspace-access";

const groups: DashboardNavGroup[] = [
  { label: "Projects", items: [
    { icon: CalendarDays, label: "My events", href: "/planner/dashboard", aliases: ["/planner/events", "/user/dashboard", "/user/events", "/planner/live", "/planner/event", "/planner/gallery", "/planner/retouch", "/retouch", "/planner/store", "/planner/analytics"] },
    { icon: ScanFace, label: "My pictures", href: "/user/my-pictures" },
  ] },
  { label: "Account & integrations", items: [
    { icon: KeyRound, label: "API", href: "/planner/api" },
    { icon: Settings, label: "Settings", href: "/planner/settings", aliases: ["/user/settings"] },
  ] },
];
export default function PlannerLayout({ children }: { children: ReactNode }) {
  const access = useWorkspaceAccess();
  return <DashboardShell workspace="Event planner" homeHref="/planner/dashboard" groups={groups}
    switchItems={access.data?.photographer ? [{ icon: Camera, label: "Photographer", href: "/photographer/dashboard" }] : []}>{children}</DashboardShell>;
}
