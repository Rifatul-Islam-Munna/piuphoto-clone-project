import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useLocation } from "react-router-dom";
import { Camera, CalendarDays, Inbox, Loader2, MoreHorizontal, Smartphone, Images, Scissors, ShoppingBag, BarChart3 } from "lucide-react";
import { useQueryWrapper } from "@/api-hooks/react-query-wrapper";
import { GetRequestAxios, PatchRequestAxios } from "@/api-hooks/api-hooks";
import { useWorkspaceAccess } from "@/hooks/use-workspace-access";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription } from "@/components/ui/dialog";
import { DropdownMenu, DropdownMenuTrigger, DropdownMenuContent, DropdownMenuItem } from "@/components/ui/dropdown-menu";
import { cn } from "@/lib/utils";
import QRCode from "qrcode";
import { toast } from "sonner";
import PhotographerLayout from "./PhotographerLayout";
import UserDashboard from "../user/UserDashboard";
import EventProjectCard, { type ProjectEvent } from "../user/EventProjectCard";

type LegacyInvitation = {
  _id: string;
  status: "pending" | "accepted";
  event?: Partial<ProjectEvent> | null;
  inviter?: { name?: string; email?: string } | null;
};

type InvitationResponse = {
  data: LegacyInvitation[];
  pendingItems: number;
  acceptedItems: number;
};

type Membership = {
  _id: string;
  role: string;
  status: string;
  canPublish?: boolean;
  eventId?: Partial<ProjectEvent> | null;
  assignedAlbumIds?: Array<{ _id?: string; title?: string }>;
};

type MembershipResponse = { data: Membership[]; totalItems: number };

export default function PhotographerDashboard() {
  const queryClient = useQueryClient();
  const { pathname, search } = useLocation();
  const view = pathname.endsWith("/sessions") ? "owned" : pathname.endsWith("/invitations") ? "invitations" : new URLSearchParams(search).get("view") === "assigned" ? "assigned" : "all";
  const [shareEvent, setShareEvent] = useState<ProjectEvent | null>(null);
  const [qrs, setQrs] = useState<string[]>([]);
  const workspaceAccess = useWorkspaceAccess();
  const invitations = useQueryWrapper<InvitationResponse>(
    ["photographer-invitations"],
    "/event/my-photographer-invitations",
    { withToken: true, withCredentials: true },
  );
  const memberships = useQueryWrapper<MembershipResponse>(
    ["photographer-memberships"],
    "/event-members/mine",
    { withToken: true, withCredentials: true },
  );

  const acceptMutation = useMutation({
    mutationFn: async (id: string) => {
      const [response, error] = await PatchRequestAxios(
        `/event/accept-invitation?id=${id}`,
        {},
        { withToken: true, withCredentials: true },
      );
      if (error || !response)
        throw new Error(error?.message || "Failed to accept invitation");
      return response;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["photographer-invitations"] });
      queryClient.invalidateQueries({ queryKey: ["photographer-memberships"] });
      queryClient.invalidateQueries({ queryKey: ["workspace-access"] });
      queryClient.invalidateQueries({ queryKey: ["events"] });
      queryClient.invalidateQueries({ queryKey: ["photographer-event-details"] });
      toast.success("Event joined");
    },
    onError: (error: Error) => toast.error(error.message),
  });

  const acceptMemberMutation = useMutation({
    mutationFn: async (id: string) => {
      const [response, error] = await PatchRequestAxios(
        `/event-members/accept?id=${id}`,
        {},
        { withToken: true, withCredentials: true },
      );
      if (error || !response)
        throw new Error(error?.message || "Failed to accept team invitation");
      return response;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["photographer-memberships"] });
      queryClient.invalidateQueries({ queryKey: ["workspace-access"] });
      queryClient.invalidateQueries({ queryKey: ["photographer-invitations"] });
      queryClient.invalidateQueries({ queryKey: ["events"] });
      queryClient.invalidateQueries({ queryKey: ["photographer-event-details"] });
      toast.success("Team invitation accepted");
    },
    onError: (error: Error) => toast.error(error.message),
  });
  const pending = (invitations.data?.data || []).filter(
    (item) => item.status === "pending",
  );
  const legacyPendingEventIds = new Set(
    pending.map((invite) => invite.event?._id).filter(Boolean),
  );
  const pendingMemberships = (memberships.data?.data || []).filter((item) => {
    if (item.status !== "pending") return false;
    return !legacyPendingEventIds.has(item.eventId?._id);
  });
  const activeMemberships = (memberships.data?.data || []).filter(
    (item) =>
      item.status === "active" &&
      ["photographer", "assistant_photographer"].includes(item.role),
  );
  const loading = invitations.isLoading || memberships.isLoading;

  const assigned = new Map<string, { event: ProjectEvent; role: string; sets?: string[]; canPublish?: boolean }>();
  for (const member of activeMemberships) {
    const e = member.eventId;
    if (e?._id) assigned.set(e._id, { event: { ...e, _id: e._id, title: e.title || "Event" }, role: member.role, sets: member.assignedAlbumIds?.map(a => a.title || "Category"), canPublish: member.canPublish });
  }
  for (const invite of invitations.data?.data || []) {
    const e = invite.event;
    if (invite.status === "accepted" && e?._id && !assigned.has(e._id)) assigned.set(e._id, { event: { ...e, _id: e._id, title: e.title || "Event" }, role: "photographer" });
  }
  const assignedIds = [...assigned.keys()].sort();
  const details = useQuery({
    queryKey: ["photographer-event-details", assignedIds],
    enabled: assignedIds.length > 0 && view !== "owned" && view !== "invitations",
    staleTime: 60000,
    queryFn: async () => {
      const found: ProjectEvent[] = [];
      for (let page = 1; ; page++) {
        const [res, error] = await GetRequestAxios<{ data: ProjectEvent[]; totalItems: number }>("/event/my-events?page=" + page + "&limit=100", { withToken: true, withCredentials: true });
        if (error || !res) throw new Error("Could not load event covers");
        const rows = res.data || [];
        found.push(...rows.filter(e => assignedIds.includes(e._id)));
        if (found.length >= assignedIds.length || rows.length === 0 || page * 100 >= res.totalItems || rows.length < 100) break;
      }
      return found;
    },
  });
  const pendingCount = pending.length + pendingMemberships.length;
  const share = async (event: ProjectEvent) => {
    setShareEvent(event); setQrs([]);
    const url = window.location.origin + window.location.pathname + "#/event/" + event._id;
    try { setQrs(await Promise.all([QRCode.toDataURL(url, { width: 480, margin: 2 }), QRCode.toDataURL(url + "?face=1", { width: 480, margin: 2 })])); }
    catch { toast.error("Could not generate QR codes"); }
  };
  const shareUrl = shareEvent ? window.location.origin + window.location.pathname + "#/event/" + shareEvent._id : "";
  const tabs = [
    { key: "all", label: "All events", to: "/photographer/dashboard" },
    { key: "owned", label: "My sessions", to: "/photographer/sessions" },
    { key: "assigned", label: "Assignments", to: "/photographer/dashboard?view=assigned", count: assigned.size },
    { key: "invitations", label: "Invitations", to: "/photographer/invitations", count: pendingCount },
  ];
  const showOwned = view === "all" || view === "owned";
  const showAssigned = view === "assigned" || (view === "all" && (assigned.size > 0 || !workspaceAccess.data?.planner));
  const showInvitations = view === "invitations" || (view === "all" && pendingCount > 0);
  return (
    <PhotographerLayout>
      <div className="space-y-6">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div><h1 className="text-2xl font-semibold tracking-tight">Photography workspace</h1><p className="mt-1 text-sm text-muted-foreground">Manage your sessions and shooting assignments from one place.</p></div>
          <div className="flex items-center gap-2">
            <span className="hidden items-center gap-2 text-xs text-muted-foreground sm:flex"><Smartphone className="size-4" /> Capture via mobile app</span>
            <DropdownMenu><DropdownMenuTrigger asChild><Button variant="outline" className="gap-2"><MoreHorizontal className="size-4" /> Workspace tools</Button></DropdownMenuTrigger><DropdownMenuContent align="end">
              <DropdownMenuItem asChild><Link to="/photographer/gallery"><Images className="mr-2 size-4" /> Galleries</Link></DropdownMenuItem>
              <DropdownMenuItem asChild><Link to="/photographer/retouch"><Scissors className="mr-2 size-4" /> Retouch</Link></DropdownMenuItem>
              <DropdownMenuItem asChild><Link to="/photographer/store"><ShoppingBag className="mr-2 size-4" /> Store</Link></DropdownMenuItem>
              <DropdownMenuItem asChild><Link to="/photographer/analytics"><BarChart3 className="mr-2 size-4" /> Analytics</Link></DropdownMenuItem>
            </DropdownMenuContent></DropdownMenu>
          </div>
        </div>
        <nav aria-label="Photography events" className="flex flex-wrap gap-1 rounded-xl border bg-card p-1.5">
          {tabs.map(tab => <Link key={tab.key} to={tab.to} aria-current={view === tab.key ? "page" : undefined} className={cn("flex items-center gap-2 rounded-lg px-3 py-2 text-sm font-medium hover:bg-muted sm:px-4", view === tab.key ? "bg-primary/10 text-primary" : "text-muted-foreground")}>{tab.label}{tab.count != null && tab.count > 0 && <span className="rounded-full bg-primary/10 px-2 py-0.5 text-xs text-primary">{tab.count}</span>}</Link>)}
        </nav>
        {showOwned && (workspaceAccess.isLoading ? <div className="flex h-32 items-center justify-center"><Loader2 className="size-6 animate-spin" /></div> : workspaceAccess.isError ? <div className="rounded-xl border bg-card p-5 text-sm">Could not load workspace access. <Button variant="outline" size="sm" onClick={() => workspaceAccess.refetch()}>Retry</Button></div> : workspaceAccess.data?.planner ? <UserDashboard workspace="photographer" embedded /> : view === "owned" ? <div className="rounded-2xl border bg-card px-6 py-12 text-center"><CalendarDays className="mx-auto mb-3 size-9 text-primary" /><h2 className="font-semibold">Create your own sessions</h2><p className="mt-1 text-sm text-muted-foreground">Activate a photographer plan that includes event creation.</p><Button asChild className="mt-4"><Link to="/photographer/plans">View photographer plans</Link></Button></div> : null)}
        {(showAssigned || showInvitations) && loading && <div className="flex h-24 items-center justify-center"><Loader2 className="size-6 animate-spin text-primary" /></div>}
        {(invitations.isError || memberships.isError) && <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl border bg-card p-4 text-sm"><span>Could not load all assignments and invitations.</span><Button variant="outline" size="sm" onClick={() => { void invitations.refetch(); void memberships.refetch(); }}>Retry</Button></div>}
        {showAssigned && !loading && <section className="space-y-4">
          <div><h2 className="text-xl font-semibold">Shooting assignments</h2><p className="mt-1 text-sm text-muted-foreground">{assigned.size} assigned events</p></div>
          {assigned.size ? <div className="grid gap-5 md:grid-cols-2">{[...assigned.values()].map(({ event, role, sets, canPublish }) => <EventProjectCard key={event._id} workspace="photographer" event={details.data?.find(row => row._id === event._id) || event} assignedRole={role} assignedSets={sets} canPublish={canPublish} onShare={() => void share(event)} />)}</div> : <div className="rounded-2xl border border-dashed bg-card px-6 py-12 text-center"><Camera className="mx-auto mb-3 size-9 text-primary/70" /><h3 className="font-semibold">No shooting assignments yet</h3><p className="mt-1 text-sm text-muted-foreground">Accept an invitation to access an event.</p><Button variant="outline" asChild className="mt-4"><Link to="/photographer/invitations">View invitations</Link></Button></div>}
        </section>}
        {showInvitations && !loading && <section className="space-y-4"><h2 className="text-xl font-semibold">Invitations</h2>
          {pendingCount === 0 ? <div className="rounded-2xl border border-dashed bg-card px-6 py-12 text-center"><Inbox className="mx-auto mb-3 size-9 text-primary/70" /><h3 className="font-semibold">You're all caught up</h3><p className="mt-1 text-sm text-muted-foreground">No invitations waiting for you.</p></div> : <div className="grid gap-4 md:grid-cols-2">
            {pending.map(invite => <div key={invite._id} className="flex items-center justify-between gap-4 rounded-xl border bg-card p-5"><div className="min-w-0"><p className="truncate font-semibold">{invite.event?.title || "Event invitation"}</p><p className="mt-1 text-xs text-muted-foreground">From {invite.inviter?.name || invite.inviter?.email || "Event planner"}</p></div><Button size="sm" disabled={acceptMutation.isPending} onClick={() => acceptMutation.mutate(invite._id)}>Join event</Button></div>)}
            {pendingMemberships.map(member => <div key={member._id} className="flex items-center justify-between gap-4 rounded-xl border bg-card p-5"><div className="min-w-0"><p className="truncate font-semibold">{member.eventId?.title || "Team invitation"}</p><p className="mt-1 text-xs capitalize text-muted-foreground">{member.role.replace(/_/g, " ")}</p></div><Button size="sm" disabled={acceptMemberMutation.isPending} onClick={() => acceptMemberMutation.mutate(member._id)}>Join event</Button></div>)}
          </div>}
        </section>}
        <Dialog open={Boolean(shareEvent)} onOpenChange={open => { if (!open) setShareEvent(null); }}>
          <DialogContent className="max-w-2xl"><DialogHeader><DialogTitle>Share {shareEvent?.title}</DialogTitle><DialogDescription>Share the gallery or personal face-delivery link.</DialogDescription></DialogHeader>
            <div className="grid gap-4 sm:grid-cols-2">{["Session gallery", "Face delivery"].map((label, i) => <div key={label} className="space-y-3 rounded-xl border p-4 text-center"><p className="font-medium">{label}</p>{qrs[i] ? <img src={qrs[i]} alt={label + " QR code"} className="mx-auto w-full max-w-48" /> : <Loader2 className="mx-auto size-8 animate-spin" />}<div className="flex flex-wrap justify-center gap-2"><Button variant="outline" size="sm" onClick={async () => { try { await navigator.clipboard.writeText(shareUrl + (i ? "?face=1" : "")); toast.success("Link copied"); } catch { toast.error("Could not copy link"); } }}>Copy link</Button><Button size="sm" disabled={!qrs[i]} asChild={Boolean(qrs[i])}>{qrs[i] ? <a href={qrs[i]} download={(shareEvent?.title || "event") + "-" + (i ? "face" : "gallery") + "-qr.png"}>Download QR</a> : "Download QR"}</Button></div></div>)}</div>
          </DialogContent>
        </Dialog>
      </div>
    </PhotographerLayout>
  );
}
