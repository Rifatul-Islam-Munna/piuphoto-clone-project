import { type ReactNode } from "react";
import { ScanFace, Inbox } from "lucide-react";
import DashboardShell from "@/components/DashboardShell";
import PlannerLayout from "../planner/PlannerLayout";
import PhotographerLayout from "../photographer/PhotographerLayout";
import { useWorkspaceAccess } from "@/hooks/use-workspace-access";

export default function UserLayout({ children }: { children: ReactNode }) {
  const access = useWorkspaceAccess();
  const user = JSON.parse(localStorage.getItem("user") || "{}") || {};
  if (user.role === "photographer" && access.data?.photographer) return <PhotographerLayout>{children}</PhotographerLayout>;
  if (access.data?.planner) return <PlannerLayout>{children}</PlannerLayout>;
  return <DashboardShell workspace="My account" homeHref="/user/my-pictures" groups={[
    { label: "Personal gallery", items: [
      { icon: ScanFace, label: "My pictures", href: "/user/my-pictures" },
    ] },
    { label: "Assignments", items: [
      { icon: Inbox, label: "Invitations", href: "/user/invitations" },
    ] },
  ]}>{children}</DashboardShell>;
}
