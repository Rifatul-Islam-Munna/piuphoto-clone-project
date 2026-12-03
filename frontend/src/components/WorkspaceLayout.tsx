import { type ReactNode } from "react";
import { useLocation } from "react-router-dom";
import PhotographerLayout from "@/pages/photographer/PhotographerLayout";
import PlannerLayout from "@/pages/planner/PlannerLayout";

export default function WorkspaceLayout({ children }: { children: ReactNode }) {
  const { pathname } = useLocation();
  return pathname.startsWith("/photographer/") ? <PhotographerLayout>{children}</PhotographerLayout> : <PlannerLayout>{children}</PlannerLayout>;
}
