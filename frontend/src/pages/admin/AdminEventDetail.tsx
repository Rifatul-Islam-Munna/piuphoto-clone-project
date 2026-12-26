import { useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router-dom";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { ArrowLeft, CalendarDays, ExternalLink, Image, Loader2, RefreshCw, Share2, Trash2, UserRound } from "lucide-react";
import { toast } from "sonner";
import AdminLayout from "./AdminLayout";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { useQueryWrapper } from "@/api-hooks/react-query-wrapper";
import { DeleteRequestAxios, PatchRequestAxios, PostRequestAxios } from "@/api-hooks/api-hooks";

export type AdminEvent = { _id: string; title: string; description?: string; image?: {url?:string}; isPublished: boolean; isActive: boolean; createdAt: string; userId?: {_id?:string; name?:string;email?:string} };
type CacheStatus = { enabled:boolean; eventId:string; totalPhotos:number; eligiblePhotos:number; ready:number; pending:number; processing:number; failed:number; unsupported:number; unprocessed:number; staleReady:number; remaining:number; progressPercent:number; galleryReady:boolean; failureReasons:Array<{message:string;count:number}> };
const auth = {withToken:true,withCredentials:true};
export default function AdminEventDetail() {
  const { eventId = "" } = useParams();
  const [params, setParams] = useSearchParams();
  const tab = params.get("section") === "cache" ? "cache" : "overview";
  const id = encodeURIComponent(eventId);
  const qc = useQueryClient();
  const navigate = useNavigate();
  const [share, setShare] = useState(false);
  const eventQ = useQueryWrapper<AdminEvent>(["admin-events","detail",eventId], "/event/get-one?id="+id, {...auth,enabled:!!eventId});
  const cacheQ = useQueryWrapper<CacheStatus>(["admin-event-cache",eventId], "/eventImage/admin/"+id+"/cache-status", {...auth,enabled:!!eventId && tab==="cache"});
  const event = eventQ.data;
  const cache = cacheQ.data;
  const url = window.location.origin + window.location.pathname + "#/event/" + id;
  const toggle = useMutation({mutationFn:async (action: "active"|"published")=>{
    const [response,error] = await PatchRequestAxios("/event/toggle-"+action+"?id="+id,{},auth);
    if(error||!response) throw new Error(error?.message||"Could not update event");
  }, onSuccess:()=>{qc.invalidateQueries({queryKey:["admin-events"]});toast.success("Event updated");}, onError:(error:Error)=>toast.error(error.message)});
  const remove = useMutation({mutationFn:async()=>{
    const [response,error]=await DeleteRequestAxios("/event/delete?id="+id,auth);
    if(error||!response) throw new Error(error?.message||"Could not delete event");
  },onSuccess:()=>{qc.invalidateQueries({queryKey:["admin-events"]});toast.success("Event deleted");navigate("/admin/events",{replace:true});},onError:(error:Error)=>toast.error(error.message)});
  const recache=useMutation({mutationFn:async()=>{
    const [response,error]=await PostRequestAxios<{enabled:boolean;queued:number;status:CacheStatus}>("/eventImage/admin/"+id+"/recache",{},auth);
    if(error||!response) throw new Error(error?.message||"Could not queue cache");
    return response;
  },onSuccess:(response)=>{response.enabled?toast.success("Queued "+response.queued+" eligible photos"):toast.error("Image caching is disabled");cacheQ.refetch();},onError:(error:Error)=>toast.error(error.message)});
  return <AdminLayout><div className="space-y-5">
    <Button variant="ghost" asChild><Link to="/admin/events"><ArrowLeft className="mr-2 size-4"/> All events</Link></Button>
    {eventQ.isLoading ? <div className="flex justify-center p-10"><Loader2 className="size-6 animate-spin"/></div> : !event || eventQ.isError ? <div className="rounded-xl border bg-card p-6"><p>Unable to load event details.</p><Button variant="outline" className="mt-3" onClick={()=>eventQ.refetch()}>Retry</Button></div> : <>
      <div className="flex flex-wrap items-start justify-between gap-3"><div><h1 className="text-2xl font-semibold tracking-tight">{event.title}</h1><div className="mt-2 flex flex-wrap gap-2"><Badge variant={event.isActive?"default":"secondary"}>{event.isActive?"Active":"Inactive"}</Badge><Badge variant="outline">{event.isPublished?"Published":"Draft"}</Badge></div></div><div className="flex flex-wrap gap-2"><Button variant="outline" onClick={()=>setShare(true)}><Share2 className="mr-2 size-4"/> Share</Button><Button asChild><a href={url} target="_blank" rel="noreferrer"><ExternalLink className="mr-2 size-4"/> Open gallery</a></Button></div></div>
      <nav aria-label="Event detail sections" className="flex flex-wrap gap-1 rounded-xl border bg-card p-2">{[["overview","Event details"],["cache","Image cache"]].map(([value,label])=><Button key={value} size="sm" variant={tab===value?"secondary":"ghost"} aria-pressed={tab===value} onClick={()=>setParams(value==="overview"?{}:{section:value})}>{label}</Button>)}</nav>
      {tab==="overview" ? <div className="grid gap-4 lg:grid-cols-[1.15fr_1fr]">
        <section className="overflow-hidden rounded-xl border bg-card"><div className="flex aspect-video items-center justify-center bg-muted">{event.image?.url?<img src={event.image.url} alt="" className="h-full w-full object-cover"/>:<Image className="size-12 text-muted-foreground"/>}</div><div className="space-y-2 p-5"><h2 className="font-semibold">Description</h2><p className="whitespace-pre-wrap text-sm text-muted-foreground">{event.description || "No description provided."}</p></div></section>
        <div className="space-y-4"><section className="space-y-4 rounded-xl border bg-card p-5"><h2 className="font-semibold">Event information</h2><div className="flex items-center gap-3"><UserRound className="size-5 text-primary"/><div><p className="text-sm font-medium">{event.userId?.name || "Unknown owner"}</p><p className="text-xs text-muted-foreground">{event.userId?.email}</p></div></div><div className="flex items-center gap-3"><CalendarDays className="size-5 text-primary"/><div><p className="text-sm font-medium">{new Date(event.createdAt).toLocaleDateString()}</p><p className="text-xs text-muted-foreground">Created</p></div></div>{event.userId?.name&&<Button asChild variant="outline"><Link to={"/admin/users?q="+encodeURIComponent(event.userId.name)}>Find owner</Link></Button>}</section><section className="space-y-3 rounded-xl border bg-card p-5"><h2 className="font-semibold">Event controls</h2><div className="flex flex-wrap gap-2"><Button variant="outline" disabled={toggle.isPending} onClick={()=>toggle.mutate("active")}>{event.isActive?"Deactivate":"Activate"}</Button><Button variant="outline" disabled={toggle.isPending} onClick={()=>toggle.mutate("published")}>{event.isPublished?"Unpublish":"Publish"}</Button><Button variant="outline" className="text-destructive" disabled={remove.isPending} onClick={()=>{if(confirm("Permanently delete "+event.title+"? This cannot be undone."))remove.mutate();}}><Trash2 className="mr-2 size-4"/> Delete event</Button></div></section></div>
      </div> : <section className="space-y-5 rounded-xl border bg-card p-5 sm:p-6"><div className="flex flex-wrap items-center justify-between gap-3"><div><h2 className="text-lg font-semibold">Image cache</h2><p className="text-sm text-muted-foreground">Cloudflare R2 cache progress. Original uploads are not changed.</p></div><div className="flex flex-wrap gap-2"><Button variant="outline" disabled={cacheQ.isFetching||recache.isPending} onClick={()=>cacheQ.refetch()}><RefreshCw className="mr-2 size-4"/> Refresh</Button><Button disabled={!cache?.enabled||!cache?.eligiblePhotos||cacheQ.isFetching||recache.isPending} onClick={()=>recache.mutate()}>{recache.isPending?<Loader2 className="mr-2 size-4 animate-spin"/>:<RefreshCw className="mr-2 size-4"/>} Re-cache images</Button></div></div>
        {cacheQ.isLoading ? <p className="text-sm text-muted-foreground">Loading cache status…</p> : cacheQ.isError || !cache ? <p className="text-sm text-destructive">Could not load image cache status. Try refreshing.</p> : <>
          {!cache.enabled && <p className="rounded-lg bg-muted p-3 text-sm text-muted-foreground">Image caching is disabled in the backend configuration.</p>}
          <div className="space-y-2"><div className="flex justify-between gap-2 text-sm"><span>R2-ready photos</span><span className="font-medium tabular-nums">{cache.ready} / {cache.eligiblePhotos}</span></div><div className="h-2.5 overflow-hidden rounded-full bg-muted"><div className="h-full rounded-full bg-primary" style={{width:Math.max(0,Math.min(100,cache.progressPercent))+"%"}}/></div></div>
          <div className="grid grid-cols-2 gap-3 md:grid-cols-3">{[["Ready",cache.ready],["Pending",cache.pending+cache.unprocessed],["Processing",cache.processing],["Failed",cache.failed],["Unsupported",cache.unsupported],["Total photos",cache.totalPhotos]].map(([label,value])=><div key={label} className="rounded-xl border p-4"><p className="text-xs text-muted-foreground">{label}</p><p className="mt-1 text-xl font-semibold tabular-nums">{value}</p></div>)}</div>
          {cache.eligiblePhotos===0&&<p className="rounded-lg bg-muted p-3 text-sm">No photos match the Imagor source rules. Check the original image URLs and STORAGE_PUBLIC_URL.</p>}
          {cache.failureReasons?.length>0&&<div className="space-y-2"><h3 className="font-medium">Failure reasons</h3>{cache.failureReasons.map(reason=><div key={reason.message} className="flex items-start justify-between gap-3 rounded-lg bg-muted p-3 text-sm"><span className="break-all">{reason.message}</span><Badge variant="secondary">{reason.count}</Badge></div>)}</div>}
          <p className="text-sm text-muted-foreground">{cache.galleryReady?"All cacheable photos are processed. Unsupported files were excluded.":cache.remaining+" photos are not cached yet. Ready photos use direct R2; failed free photos use the original URLs."}</p>
        </>}
      </section>}
      <Dialog open={share} onOpenChange={setShare}><DialogContent><DialogHeader><DialogTitle>Share {event.title}</DialogTitle><DialogDescription>Gallery access follows the event’s privacy and publication settings.</DialogDescription></DialogHeader><Input value={url} readOnly aria-label="Gallery URL"/><div className="flex flex-wrap gap-2"><Button onClick={async()=>{try{await navigator.clipboard.writeText(url);toast.success("Link copied");}catch{toast.error("Could not copy the link");}}}>Copy link</Button><Button variant="outline" asChild><a href={url} target="_blank" rel="noreferrer">Open gallery</a></Button></div></DialogContent></Dialog>
    </>}
  </div></AdminLayout>;
}
