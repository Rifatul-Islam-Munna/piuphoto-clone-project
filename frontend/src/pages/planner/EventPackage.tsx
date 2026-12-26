import { useEffect, useRef, useState } from "react";
import { Link, useLocation, useParams } from "react-router-dom";
import { ArrowLeft, Download, Loader2, Package, X } from "lucide-react";
import { toast } from "sonner";
import WorkspaceLayout from "@/components/WorkspaceLayout";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { useQueryWrapper } from "@/api-hooks/react-query-wrapper";
import { GetRequestAxios } from "@/api-hooks/api-hooks";
import { archiveName, createGalleryZip, galleryFileName, hasDirectDiskSave, reserveZipFile, type ZipResult } from "@/lib/gallery-zip-download";

type Media = { _id: string; imageUrl: string; mediaType?: "photo" | "video" };
type MediaPage = { data: Media[]; hasNextPage: boolean };
type EventDetails = { _id: string; title: string };
type Album = { _id: string; title: string };

export default function EventPackage() {
  const photographer = useLocation().pathname.startsWith("/photographer/");
  const { eventId = "" } = useParams();
  const [album, setAlbum] = useState("all");
  const [busy, setBusy] = useState(false);
  const [progress, setProgress] = useState("");
  const [ready, setReady] = useState<Extract<ZipResult, {kind: "ready"}> | null>(null);
  const abort = useRef<AbortController>();
  const event = useQueryWrapper<EventDetails>(["project-package-event", eventId], "/event/get-one?id=" + encodeURIComponent(eventId), { withToken: true, withCredentials: true, enabled: !!eventId });
  const albums = useQueryWrapper<{ data: Album[] }>(["project-package-sets", eventId], "/album/get-all?eventId=" + encodeURIComponent(eventId), { withToken: true, withCredentials: true, enabled: !!eventId });
  const title = event.data?.title || "Event photos";
  useEffect(() => () => abort.current?.abort(), []);
  useEffect(() => () => { if (ready) URL.revokeObjectURL(ready.objectUrl); }, [ready]);
  async function download() {
    const controller = new AbortController();
    abort.current = controller;
    setReady(null);
    setBusy(true);
    setProgress("Preparing files...");
    const name = archiveName(title + (album === "all" ? "" : "-" + (albums.data?.data.find(a => a._id === album)?.title || "photo-set")));
    let writable: WritableStream<Uint8Array> | null = null;
    try {
      if (hasDirectDiskSave()) writable = await reserveZipFile(name);
      const rows: Media[] = [];
      let page = 1;
      let next = true;
      while (next) {
        if (controller.signal.aborted) throw new Error("Download cancelled");
        const query = new URLSearchParams({ eventId, page: String(page), limit: "100" });
        if (album !== "all") query.set("albumId", album);
        const [result, error] = await GetRequestAxios<MediaPage>("/eventImage/get-all?" + query, { withToken: true, withCredentials: true });
        if (error || !result) throw new Error(error?.message || "Could not load photos");
        rows.push(...result.data);
        next = Boolean(result.hasNextPage && result.data.length);
        page++;
      }
      const files = rows.map((row, index) => ({ url: row.imageUrl, name: galleryFileName(row.imageUrl, row._id, row.mediaType, index) }));
      const result = await createGalleryZip(files, name, { writable, signal: controller.signal, onProgress: (done, total) => setProgress(done + " of " + total + " files") });
      if (result.kind === "ready") setReady(result);
      else toast.success("ZIP saved");
    } catch (error) {
      if (writable) await writable.abort().catch(() => undefined);
      if (!controller.signal.aborted && !(error instanceof DOMException && error.name === "AbortError")) toast.error(error instanceof Error ? error.message : "Could not create ZIP");
    } finally { setBusy(false); setProgress(""); abort.current = undefined; }
  }
  return <WorkspaceLayout><div className="mx-auto max-w-3xl space-y-6">
    <Button variant="ghost" asChild><Link to={photographer ? "/photographer/dashboard" : "/planner/dashboard"}><ArrowLeft className="mr-2 size-4" /> All events</Link></Button>
    <div><h1 className="text-2xl font-semibold">Download package</h1><p className="mt-1 text-sm text-muted-foreground">{title}</p></div>
    <Card><CardContent className="space-y-5 p-6">
      <div className="flex items-start gap-4"><span className="flex size-12 shrink-0 items-center justify-center rounded-xl bg-primary/10 text-primary"><Package className="size-6" /></span><div><h2 className="font-semibold">Export event media</h2><p className="mt-1 text-sm text-muted-foreground">Create a ZIP of the original files accessible to your account. Select a photo set or export the entire event.</p></div></div>
      <div className="space-y-2"><Label>Photo set</Label><Select value={album} onValueChange={setAlbum} disabled={busy}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent><SelectItem value="all">All photo sets</SelectItem>{(albums.data?.data || []).map(set => <SelectItem key={set._id} value={set._id}>{set.title}</SelectItem>)}</SelectContent></Select></div>
      {busy && <p role="status" className="text-sm font-medium text-primary">{progress}</p>}
      <div className="flex flex-wrap gap-2"><Button onClick={download} disabled={busy || !eventId || event.isError || event.isLoading}>{busy ? <Loader2 className="mr-2 size-4 animate-spin" /> : <Download className="mr-2 size-4" />} Create ZIP</Button>{busy && <Button variant="outline" onClick={() => abort.current?.abort()}><X className="mr-2 size-4" /> Cancel</Button>}{ready && <Button variant="outline" asChild><a href={ready.objectUrl} download={ready.fileName}><Download className="mr-2 size-4" /> Save ZIP ({ready.count} files)</a></Button>}</div>
      <p className="text-xs text-muted-foreground">Large exports work best in a browser that can stream directly to disk. Otherwise, export smaller photo sets.</p>
    </CardContent></Card>
  </div></WorkspaceLayout>;
}
