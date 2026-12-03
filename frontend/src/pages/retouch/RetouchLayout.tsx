import { type ReactNode } from "react";
import { Scissors } from "lucide-react";
import DashboardShell from "@/components/DashboardShell";

export default function RetouchLayout({ children }: { children: ReactNode }) {
  return <DashboardShell workspace="Retouch & review" homeHref="/retouch"
    groups={[{ label: "Production", items: [{ icon: Scissors, label: "Retouch queue", href: "/retouch" }] }]}>{children}</DashboardShell>;
}
