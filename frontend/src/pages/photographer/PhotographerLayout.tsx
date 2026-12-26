import { type ReactNode } from "react";
import { CalendarDays, Camera, CreditCard, KeyRound, Settings, ScanFace } from "lucide-react";
import DashboardShell, { type DashboardNavGroup } from "@/components/DashboardShell";
import { useWorkspaceAccess } from "@/hooks/use-workspace-access";

const groups: DashboardNavGroup[] = [
  { label: "Workspace", items: [
    { icon: Camera, label: "My events", href: "/photographer/dashboard", aliases: ["/photographer/sessions", "/photographer/invitations", "/photographer/gallery", "/photographer/retouch", "/photographer/event", "/photographer/live", "/photographer/store", "/photographer/analytics", "/user/invitations", "/retouch"] },
    { icon: ScanFace, label: "My pictures", href: "/user/my-pictures" },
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
