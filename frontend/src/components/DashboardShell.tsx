import { useState, type ReactNode, type CSSProperties } from "react";
import { Link, useLocation, useNavigate } from "react-router-dom";
import { ArrowLeft, ChevronRight, LogOut, type LucideIcon } from "lucide-react";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { useSiteSettings } from "@/components/landing/site-settings-context";
import {
  Sidebar, SidebarContent, SidebarFooter, SidebarGroup, SidebarGroupContent,
  SidebarGroupLabel, SidebarHeader, SidebarInset, SidebarMenu, SidebarMenuButton,
  SidebarMenuItem, SidebarProvider, SidebarRail, SidebarSeparator, SidebarTrigger, useSidebar,
} from "@/components/ui/sidebar";
import { cn } from "@/lib/utils";

export type DashboardNavItem = {
  icon: LucideIcon;
  label: string;
  href: string;
  aliases?: string[];
};
export type DashboardNavGroup = { label: string; items: DashboardNavItem[] };
type Props = {
  children: ReactNode;
  workspace: string;
  homeHref: string;
  groups: DashboardNavGroup[];
  switchItems?: DashboardNavItem[];
};

function matches(path: string, item: DashboardNavItem) {
  return [item.href, ...(item.aliases ?? [])].some(
    (href) => path === href || path.startsWith(href + "/"),
  );
}

function Brand({ homeHref, workspace }: Pick<Props, "homeHref" | "workspace">) {
  const { settings } = useSiteSettings();
  const { setOpenMobile } = useSidebar();
  const [failedLogo, setFailedLogo] = useState("");
  const configured = settings.site.logoUrl?.trim() || "";
  const logo = configured && configured !== failedLogo ? configured : "/aipix-icon.jpg";
  return (
    <Link to={homeHref} onClick={() => setOpenMobile(false)}
      className="flex min-h-12 min-w-0 items-center gap-3 rounded-lg px-2 py-1.5 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-sidebar-ring group-data-[collapsible=icon]:justify-center group-data-[collapsible=icon]:px-0"
      aria-label={workspace + " home"}>
      <img src={logo}
        alt="Airpix logo"
        onError={() => setFailedLogo(configured)}
        className="size-10 shrink-0 rounded-lg border border-border/60 bg-white object-contain p-0.5 group-data-[collapsible=icon]:size-9" />
      <div className="min-w-0 flex-1 group-data-[collapsible=icon]:hidden"><p className="truncate text-lg font-bold leading-tight tracking-tight text-foreground">Airpix</p><p className="mt-0.5 truncate text-xs font-medium text-muted-foreground">{workspace}</p></div>
    </Link>
  );
}

function DashboardNavigation({ groups, switchItems = [] }: Pick<Props, "groups" | "switchItems">) {
  const { pathname } = useLocation();
  const { setOpenMobile } = useSidebar();
  const allGroups = switchItems.length ? [...groups, { label: "Switch workspace", items: switchItems }] : groups;
  return (
    <SidebarContent className="gap-0 px-3 py-2 group-data-[collapsible=icon]:px-1.5">
      {allGroups.map((group, index) => (
        <SidebarGroup key={group.label} className="px-0 py-2 group-data-[collapsible=icon]:py-1">
          {index > 0 && <SidebarSeparator className="mx-1 mb-2 w-auto bg-sidebar-border/80 group-data-[collapsible=icon]:mx-2 group-data-[collapsible=icon]:mb-1" />}
          <SidebarGroupLabel className="h-7 px-2.5 text-[10px] font-semibold uppercase tracking-[0.09em] text-sidebar-foreground/60 group-data-[collapsible=icon]:hidden">{group.label}</SidebarGroupLabel>
          <SidebarGroupContent>
            <SidebarMenu className="gap-0.5 group-data-[collapsible=icon]:items-center">
              {group.items.map((item) => {
                const active = matches(pathname, item);
                return (
                  <SidebarMenuItem key={item.href}>
                    <SidebarMenuButton asChild tooltip={item.label} isActive={active}
                      className={cn("relative h-9 gap-3 rounded-md px-2.5 text-[13px] font-medium text-sidebar-foreground/90 transition-colors hover:bg-sidebar-accent hover:text-sidebar-accent-foreground group-data-[collapsible=icon]:!size-9",
                        "data-[active=true]:bg-primary/10 data-[active=true]:font-semibold data-[active=true]:text-primary data-[active=true]:before:absolute data-[active=true]:before:inset-y-2 data-[active=true]:before:left-0 data-[active=true]:before:w-[3px] data-[active=true]:before:rounded-r data-[active=true]:before:bg-primary group-data-[collapsible=icon]:before:hidden")}>
                      <Link to={item.href} onClick={() => setOpenMobile(false)} aria-current={active ? "page" : undefined}>
                        <item.icon className="!size-[18px] shrink-0" strokeWidth={1.8} />
                        <span>{item.label}</span>
                      </Link>
                    </SidebarMenuButton>
                  </SidebarMenuItem>
                );
              })}
            </SidebarMenu>
          </SidebarGroupContent>
        </SidebarGroup>
      ))}
    </SidebarContent>
  );
}

function AccountFooter({ workspace }: { workspace: string }) {
  const navigate = useNavigate();
  let user: { name?: string; email?: string } = {};
  try { user = JSON.parse(localStorage.getItem("user") || "{}") || {}; } catch { /* invalid stored profile */ }
  const name = user.name || user.email || workspace;
  const initials = name.trim().split(/\s+/).slice(0, 2).map((part) => part[0]).join("").toUpperCase() || "A";
  const logout = () => {
    localStorage.removeItem("access_token");
    localStorage.removeItem("user");
    navigate("/login", { replace: true });
  };
  return (
    <SidebarFooter className="gap-1 border-t border-sidebar-border p-3 group-data-[collapsible=icon]:p-1.5">
      <SidebarMenu>
        <SidebarMenuItem>
          <div className="flex h-12 min-w-0 items-center gap-2.5 rounded-lg bg-sidebar-accent/60 px-2 group-data-[collapsible=icon]:justify-center group-data-[collapsible=icon]:px-0">
            <Avatar className="size-8 shrink-0 rounded-lg">
              <AvatarFallback className="rounded-lg bg-primary/10 text-xs font-semibold text-primary">{initials}</AvatarFallback>
            </Avatar>
            <div className="min-w-0 flex-1 group-data-[collapsible=icon]:hidden">
              <p className="truncate text-sm font-semibold">{name}</p>
              <p className="truncate text-xs text-muted-foreground">{user.email || workspace}</p>
            </div>
          </div>
        </SidebarMenuItem>
        <SidebarMenuItem>
          <SidebarMenuButton tooltip="Log out" onClick={logout} className="h-9 gap-3 px-2 text-muted-foreground hover:text-destructive group-data-[collapsible=icon]:mx-auto">
            <LogOut /><span>Log out</span>
          </SidebarMenuButton>
        </SidebarMenuItem>
      </SidebarMenu>
    </SidebarFooter>
  );
}

function ProjectNavigation() {
  const { pathname, search } = useLocation();
  const params = new URLSearchParams(search);
  const photographer = pathname.startsWith("/photographer/");
  const prefix = photographer ? "/photographer" : "/planner";
  const match = pathname.match(/^\/(?:planner|photographer)\/(?:event|live)\/([^/]+)/);
  const eventId = match?.[1] || params.get("eventId");
  if (!eventId || !pathname.startsWith(prefix + "/")) return null;
  const id = encodeURIComponent(eventId);
  const managed = !photographer || params.get("scope") === "managed" || pathname.endsWith("/manage") || pathname.endsWith("/package") || pathname.startsWith(prefix + "/live/");
  const scope = photographer ? (managed ? "&scope=managed" : "&scope=assigned") : "";
  const items = [
    ...(managed ? [{ label: "Settings", to: prefix + "/event/" + id + (photographer ? "/manage" : "/experience"), active: pathname.endsWith("/experience") || pathname.endsWith("/manage") }] : []),
    { label: "Photos", to: prefix + "/gallery?eventId=" + id + scope, active: pathname === prefix + "/gallery" },
    { label: "Retouch", to: prefix + "/retouch?eventId=" + id + scope, active: pathname === prefix + "/retouch" && params.get("mode") !== "review" },
    ...(managed || params.get("mode") === "review" ? [{ label: "Review", to: prefix + "/retouch?eventId=" + id + scope + "&mode=review", active: pathname === prefix + "/retouch" && params.get("mode") === "review" }] : []),
    ...(managed ? [
      { label: "Live", to: prefix + "/live/" + id, active: pathname.startsWith(prefix + "/live/") },
      { label: "Package", to: prefix + "/event/" + id + "/package", active: pathname.endsWith("/package") },
      { label: "Store", to: prefix + "/store?eventId=" + id + scope, active: pathname === prefix + "/store" },
      { label: "Analytics", to: prefix + "/analytics?eventId=" + id + scope, active: pathname === prefix + "/analytics" },
    ] : []),
  ];
  return <nav aria-label="Event tools" className="mb-5 flex flex-wrap items-center gap-1.5 rounded-xl border bg-card p-2">
    <Link to={prefix + "/dashboard"} className="flex items-center gap-1.5 rounded-lg px-3 py-2 text-xs font-medium text-muted-foreground hover:bg-muted hover:text-foreground"><ArrowLeft className="size-4" /> All events</Link>
    <span className="mx-1 h-6 w-px bg-border" />
    {items.map(item => <Link key={item.label} to={item.to} aria-current={item.active ? "page" : undefined} className={cn("rounded-lg px-3 py-2 text-xs font-medium transition-colors hover:bg-muted", item.active ? "bg-primary/10 text-primary" : "text-muted-foreground hover:text-foreground")}>{item.label}</Link>)}
  </nav>;
}

export default function DashboardShell({ children, workspace, homeHref, groups, switchItems }: Props) {
  const { pathname } = useLocation();
  const active = groups.flatMap((group) => group.items).find((item) => matches(pathname, item));
  return (
    <SidebarProvider defaultOpen={!document.cookie.split("; ").includes("sidebar:state=false")}
      style={{ "--sidebar-width": "16rem", "--sidebar-width-icon": "3.5rem" } as CSSProperties}>
      <Sidebar collapsible="icon" className="border-sidebar-border">
        <SidebarHeader className="border-b border-sidebar-border px-3 py-2.5 group-data-[collapsible=icon]:px-1">
          <Brand homeHref={homeHref} workspace={workspace} />
        </SidebarHeader>
        <DashboardNavigation groups={groups} switchItems={switchItems} />
        <AccountFooter workspace={workspace} />
        <SidebarRail />
      </Sidebar>
      <SidebarInset className="min-w-0 bg-muted/20">
        <header className="sticky top-0 z-20 flex h-16 shrink-0 items-center gap-3 border-b bg-background/95 px-4 backdrop-blur sm:px-6">
          <SidebarTrigger className="-ml-1 text-muted-foreground" />
          <div className="h-5 w-px bg-border" />
          <nav aria-label="Breadcrumb" className="flex min-w-0 items-center gap-2 text-sm">
            <Link to={homeHref} className="truncate text-muted-foreground hover:text-foreground">{workspace}</Link>
            {active && <><ChevronRight className="size-3.5 shrink-0 text-muted-foreground" /><span className="truncate font-medium">{active.label}</span></>}
          </nav>
        </header>
        <div className="mx-auto w-full min-w-0 max-w-[1600px] px-4 py-5 sm:px-6 lg:px-8 lg:py-7"><ProjectNavigation />{children}</div>
      </SidebarInset>
    </SidebarProvider>
  );
}
