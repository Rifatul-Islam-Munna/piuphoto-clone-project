import { useState } from "react";
import { Link } from "react-router-dom";
import { CalendarDays, Camera, ClipboardCheck, CopyPlus, ExternalLink, Images, MoreHorizontal, Package, Scissors, Settings2, Share2, Trash2, Users, type LucideIcon } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { cn } from "@/lib/utils";
import { useQueryWrapper } from "@/api-hooks/react-query-wrapper";

export type ProjectEvent = {
  _id: string; title: string; description?: string; image?: { url?: string };
  isActive?: boolean; isPublished?: boolean; createdAt?: string; photosCount?: number;
  inviteSummary?: { acceptedInvites?: number; pendingInvites?: number };
};
type CoverPhoto = { _id: string; imageUrl?: string; thumbnailUrl?: string; previewUrl?: string; mediaType?: string };
type Props = {
  event: ProjectEvent;
  onShare: () => void; onCopy?: () => void; onDelete?: () => void;
  onTeam?: () => void; onEdit?: () => void; onToggleActive?: () => void; onTogglePublished?: () => void;
  workspace?: "planner" | "photographer"; assignedRole?: string; assignedSets?: string[]; canPublish?: boolean;
  copying?: boolean;
};

export default function EventProjectCard({ event, onShare, onCopy, onDelete, onTeam, onEdit, onToggleActive, onTogglePublished, copying, workspace = "planner", assignedRole, assignedSets, canPublish }: Props) {
  const id = encodeURIComponent(event._id);
  const assigned = Boolean(assignedRole);
  const prefix = "/" + workspace;
  const base = prefix + "/event/" + id;
  const scope = workspace === "photographer" ? (assigned ? "&scope=assigned" : "&scope=managed") : "";
  const settings = base + (workspace === "photographer" ? "/manage" : "/experience");
  const photos = useQueryWrapper<{ data: CoverPhoto[] }>(["project-card-photos", event._id],
    "/eventImage/get-all?eventId=" + id + "&page=1&limit=2",
    { withToken: true, withCredentials: true, enabled: (event.photosCount ?? 0) > 0, staleTime: 60_000 });
  const previews = (photos.data?.data || []).filter(p => p.mediaType !== "video").map(p => p.thumbnailUrl || p.previewUrl || p.imageUrl).filter(Boolean);
  const cover = event.image?.url || previews[0];
  const [failedCover, setFailedCover] = useState<string>();
  const count = event.photosCount;
  const gallery = prefix + "/gallery?eventId=" + id + scope;
  const retouch = prefix + "/retouch?eventId=" + id + scope;
  const actions: Array<{ icon: LucideIcon; label: string; to?: string; action?: () => void; danger?: boolean; disabled?: boolean }> = assigned ? [
    { icon: Images, label: "Manage photos", to: gallery },
    { icon: Scissors, label: "Retouch", to: retouch },
    ...(canPublish ? [{ icon: ClipboardCheck, label: "Review", to: retouch + "&mode=review" }] : []),
    { icon: Share2, label: "Share", action: onShare },
    { icon: ExternalLink, label: "Preview gallery", to: "/event/" + id },
  ] : [
    { icon: Settings2, label: "Event settings", to: settings },
    { icon: Images, label: "Manage photos", to: gallery },
    { icon: Scissors, label: "Retouch", to: retouch },
    { icon: ClipboardCheck, label: "Review", to: retouch + "&mode=review" },
    { icon: Share2, label: "Share", action: onShare },
    { icon: Package, label: "Package", to: base + "/package" },
    { icon: CopyPlus, label: "Duplicate", action: onCopy, disabled: copying },
    { icon: Trash2, label: "Delete", action: onDelete, danger: true },
  ];
  return (
    <article className="event-project-card group min-w-0 overflow-hidden rounded-2xl border bg-card">
      <div className="relative isolate aspect-[16/8] overflow-hidden bg-primary/5">
        <Link to={gallery} aria-label={"Manage photos for " + event.title} className="absolute inset-0 flex items-center justify-center focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-primary">
          {cover && cover !== failedCover ? <img src={cover} alt="" loading="lazy" onError={() => setFailedCover(cover)} className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-[1.02]" /> :
            <div className="flex flex-col items-center gap-2 text-primary/60"><span className="flex size-14 items-center justify-center rounded-2xl border border-primary/20 bg-card"><Camera className="size-7" /></span><span className="text-xs font-medium">No cover image</span></div>}
        </Link>
        <div className="absolute left-3 top-3 flex flex-wrap gap-1.5">
          {assigned ? <Badge variant="secondary" className="bg-card text-foreground">Assigned</Badge> : event.isPublished != null && <Badge className={cn("border-0", event.isPublished ? "bg-card text-foreground" : "bg-muted text-muted-foreground")} variant="secondary">{event.isPublished ? "Published" : "Draft"}</Badge>}
          {event.isActive && <Badge className="gap-1.5 border-0 bg-card text-foreground" variant="secondary"><span className="size-1.5 rounded-full bg-primary" /> Active</Badge>}
        </div>
        <div className="absolute bottom-3 right-3 flex items-center gap-1.5 rounded-lg bg-card px-3 py-2 text-sm font-semibold text-foreground"><Images className="size-4 text-primary" /> {count == null ? "Photos" : count.toLocaleString() + (count === 1 ? " photo" : " photos")}</div>
        {!assigned && <DropdownMenu>
          <DropdownMenuTrigger asChild><Button aria-label={"More actions for " + event.title} variant="secondary" size="icon" className="absolute right-3 top-3 size-8 rounded-lg bg-card text-foreground hover:bg-muted"><MoreHorizontal className="size-4" /></Button></DropdownMenuTrigger>
          <DropdownMenuContent align="end">
            <DropdownMenuItem asChild><Link to={settings}>Edit event details</Link></DropdownMenuItem>
            <DropdownMenuItem onClick={onTeam}>Manage team</DropdownMenuItem>
            <DropdownMenuItem asChild><Link to={prefix + "/live/" + id}>Live console</Link></DropdownMenuItem>
            <DropdownMenuItem asChild><Link to={prefix + "/store?eventId=" + id + scope}>Store & sales</Link></DropdownMenuItem>
            <DropdownMenuItem asChild><Link to={prefix + "/analytics?eventId=" + id + scope}>Analytics</Link></DropdownMenuItem>
            <DropdownMenuItem asChild><a href={"#/event/" + id} target="_blank" rel="noreferrer"><ExternalLink className="mr-2 size-4" /> Preview gallery</a></DropdownMenuItem>
            <DropdownMenuItem onClick={onToggleActive}>{event.isActive ? "Deactivate" : "Activate"}</DropdownMenuItem>
            <DropdownMenuItem onClick={onTogglePublished}>{event.isPublished ? "Unpublish" : "Publish"}</DropdownMenuItem>
          </DropdownMenuContent>
        </DropdownMenu>}
      </div>
      <div className="flex items-start justify-between gap-3 px-4 py-3.5 sm:px-5">
        <div className="min-w-0">
          <Link to={gallery} className="block truncate text-lg font-semibold tracking-tight hover:text-primary" title={event.title}>{event.title}</Link>
          <div className="mt-1.5 flex flex-wrap gap-x-3 gap-y-1 text-xs text-muted-foreground">
            {event.createdAt && <span className="flex items-center gap-1.5"><CalendarDays className="size-3.5" />{new Date(event.createdAt).toLocaleDateString()}</span>}
            {assigned ? <span className="capitalize">{assignedRole?.replace(/_/g, " ")}{assignedSets?.length ? " · " + assignedSets.join(", ") : ""}</span> : <button onClick={onTeam} className="flex items-center gap-1.5 hover:text-primary"><Users className="size-3.5" />{event.inviteSummary?.acceptedInvites ?? 0} team members</button>}
          </div>
        </div>
        {previews.find(p => p !== cover) && <img src={previews.find(p => p !== cover)} alt="" loading="lazy" className="size-12 shrink-0 rounded-lg border object-cover" />}
      </div>
      <div className={cn("grid gap-px border-t bg-border", assigned ? (actions.length === 5 ? "grid-cols-5" : "grid-cols-4") : "event-project-actions grid-cols-4")}>
        {actions.map(({ icon: Icon, label, to, action, danger, disabled }) => {
          const style = cn("flex min-h-[66px] min-w-0 flex-col items-center justify-center gap-1.5 bg-card px-1 py-2 text-center text-[11px] font-medium leading-tight transition-colors focus-visible:z-10 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-primary sm:text-xs", danger ? "hover:bg-destructive/5 hover:text-destructive" : "hover:bg-primary/5 hover:text-primary");
          const content = <><Icon className="size-[19px] shrink-0" strokeWidth={1.8} /><span>{label}</span></>;
          return to ? <Link key={label} to={to} className={style}>{content}</Link> : <button key={label} type="button" onClick={action} disabled={disabled} className={cn(style, "disabled:opacity-50")}>{content}</button>;
        })}
      </div>
    </article>
  );
}
