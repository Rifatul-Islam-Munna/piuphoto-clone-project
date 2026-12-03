import { type ReactNode } from "react";
import { BarChart3, CalendarDays, Camera, CreditCard, Images, Inbox, KeyRound, Scissors, Settings, ShoppingBag, ScanFace } from "lucide-react";
import DashboardShell, { type DashboardNavGroup } from "@/components/DashboardShell";
import { useWorkspaceAccess } from "@/hooks/use-workspace-access";

const groups: DashboardNavGroup[] = [
  { label: "Shooting & assignments", items: [
    { icon: Camera, label: "Shooting workspace", href: "/photographer/dashboard" },
    { icon: CalendarDays, label: "My sessions", href: "/photographer/sessions" },
    { icon: Inbox, label: "Invitations", href: "/photographer/invitations", aliases: ["/user/invitations"] },
  ] },
  { label: "Photo management", items: [
    { icon: Images, label: "Galleries", href: "/photographer/gallery", aliases: ["/photographer/event"] },
    { icon: Scissors, label: "Retouch", href: "/photographer/retouch", aliases: ["/retouch"] },
    { icon: ScanFace, label: "My pictures", href: "/user/my-pictures" },
  ] },
  { label: "Business & billing", items: [
    { icon: ShoppingBag, label: "Store", href: "/photographer/store" },
    { icon: BarChart3, label: "Analytics", href: "/photographer/analytics" },
    { icon: CreditCard, label: "Plans & billing", href: "/photographer/plans" },
  ] },
  { label: "Settings & integrations", items: [
    { icon: KeyRound, label: "API", href: "/photographer/api" },
    { icon: Settings, label: "Settings", href: "/photographer/settings" },
  ] },
];

export default function PhotographerLayout({ children }: { children: ReactNode }) {
  const access = useWorkspaceAccess();
  return <DashboardShell workspace="Photographer" homeHref="/photographer/dashboard" groups={groups}
    switchItems={access.data?.planner ? [{ icon: CalendarDays, label: "Event planner", href: "/planner/dashboard" }] : []}>{children}</DashboardShell>;
}
