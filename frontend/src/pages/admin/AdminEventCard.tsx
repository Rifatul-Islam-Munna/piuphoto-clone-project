import { useState } from "react";
import { Link } from "react-router-dom";
import { CalendarDays, ExternalLink, Eye, Image, Power, RefreshCw, Share2, ShieldCheck, Trash2, UserRound } from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { toast } from "sonner";
import type { AdminEvent } from "./AdminEventDetail";

type Props = { event: AdminEvent; onActive:()=>void; onPublish:()=>void; onDelete:()=>void; busy?:boolean };
export default function AdminEventCard({event,onActive,onPublish,onDelete,busy}: Props) {
  const id=encodeURIComponent(event._id);
  const href="/admin/events/"+id;
  const [failed,setFailed]=useState("");
  const [share,setShare]=useState(false);
  const publicUrl=window.location.origin+window.location.pathname+"#/event/"+id;
  const owner=event.userId?.name || event.userId?.email || "Unknown owner";
  const cls="flex min-h-[65px] min-w-0 flex-col items-center justify-center gap-1.5 bg-card px-1 py-2 text-center text-[11px] font-medium leading-tight transition-colors hover:bg-primary/5 hover:text-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-primary sm:text-xs disabled:opacity-50";
  return <article className="admin-event-card min-w-0 overflow-hidden rounded-2xl border bg-card">
    <div className="relative aspect-[16/7] bg-primary/5">
      <Link to={href} className="absolute inset-0 flex items-center justify-center overflow-hidden" aria-label={"Open "+event.title}>
        {event.image?.url && failed!==event.image.url?<img src={event.image.url} alt="" loading="lazy" onError={()=>setFailed(event.image?.url||"")} className="h-full w-full object-cover"/>:<div className="flex flex-col items-center gap-2 text-primary/60"><span className="flex size-12 items-center justify-center rounded-xl border border-primary/20 bg-card"><Image className="size-6"/></span><span className="text-xs font-medium">No cover image</span></div>}
      </Link>
      <div className="absolute left-3 top-3 flex flex-wrap gap-1.5"><Badge variant="secondary" className="bg-card text-foreground">{event.isPublished?"Published":"Draft"}</Badge><Badge variant="secondary" className="bg-card text-foreground">{event.isActive?"Active":"Inactive"}</Badge></div>
    </div>
    <div className="space-y-1.5 p-4"><Link to={href} className="block truncate text-lg font-semibold hover:text-primary" title={event.title}>{event.title}</Link><div className="flex flex-wrap gap-x-4 gap-y-1 text-xs text-muted-foreground"><span className="flex items-center gap-1.5"><UserRound className="size-3.5"/>{owner}</span><span className="flex items-center gap-1.5"><CalendarDays className="size-3.5"/>{new Date(event.createdAt).toLocaleDateString()}</span></div></div>
    <div className="admin-event-actions grid grid-cols-4 gap-px border-t bg-border">
      <Link to={href} className={cls}><Eye className="size-5"/><span>Event details</span></Link>
      <Link to={href+"?section=cache"} className={cls}><RefreshCw className="size-5"/><span>Image cache</span></Link>
      <a href={"#/event/"+id} target="_blank" rel="noreferrer" className={cls}><ExternalLink className="size-5"/><span>Open gallery</span></a>
      <button type="button" className={cls} onClick={()=>setShare(true)}><Share2 className="size-5"/><span>Share</span></button>
      {event.userId?.name?<Link to={"/admin/users?q="+encodeURIComponent(event.userId.name)} className={cls}><UserRound className="size-5"/><span>Find owner</span></Link>:<button disabled className={cls}><UserRound className="size-5"/><span>Find owner</span></button>}
      <button type="button" onClick={onActive} disabled={busy} className={cls}><Power className="size-5"/><span>{event.isActive?"Deactivate":"Activate"}</span></button>
      <button type="button" onClick={onPublish} disabled={busy} className={cls}><ShieldCheck className="size-5"/><span>{event.isPublished?"Unpublish":"Publish"}</span></button>
      <button type="button" onClick={onDelete} disabled={busy} className={cls+" hover:bg-destructive/5 hover:text-destructive"}><Trash2 className="size-5"/><span>Delete</span></button>
    </div>
    <Dialog open={share} onOpenChange={setShare}><DialogContent><DialogHeader><DialogTitle>Share {event.title}</DialogTitle><DialogDescription>Gallery access follows event privacy and publication settings.</DialogDescription></DialogHeader><Input readOnly value={publicUrl} aria-label="Gallery URL"/><Button onClick={async()=>{try{await navigator.clipboard.writeText(publicUrl);toast.success("Link copied");}catch{toast.error("Could not copy link");}}}>Copy gallery link</Button></DialogContent></Dialog>
  </article>;
}
