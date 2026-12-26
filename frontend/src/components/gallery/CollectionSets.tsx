import { useState } from "react";
import { Folder, FolderPlus, Images, Loader2, MoreHorizontal, Pencil, Trash2, Upload } from "lucide-react";
import { useQueryClient } from "@tanstack/react-query";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { AlertDialog, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle, AlertDialogCancel } from "@/components/ui/alert-dialog";
import { PostRequestAxios, PatchRequestAxios, DeleteRequestAxios } from "@/api-hooks/api-hooks";
import { UploadFileAxios } from "@/lib/direct-upload";
import { cn } from "@/lib/utils";

export type PhotoSet = { _id: string; title: string; imagesCount?: number; deleting?: boolean };
type Props = { eventId: string; sets: PhotoSet[]; selected: string; onSelect: (id: string) => void; onRefresh: () => void };
const auth = { withToken: true, withCredentials: true };

export default function CollectionSets({ eventId, sets, selected, onSelect, onRefresh }: Props) {
  const client = useQueryClient();
  const [editing, setEditing] = useState<PhotoSet | "new" | null>(null);
  const [name, setName] = useState("");
  const [deleting, setDeleting] = useState<PhotoSet | null>(null);
  const [busy, setBusy] = useState(false);
  const [progress, setProgress] = useState("");
  const refresh = () => {
    void client.invalidateQueries({ queryKey: ["phase2-gallery-albums", eventId] });
    void client.invalidateQueries({ queryKey: ["events"] });
    void client.invalidateQueries({ queryKey: ["project-card-photos", eventId] });
    void client.invalidateQueries({ queryKey: ["user-gallery-images"] });
    void client.invalidateQueries({ queryKey: ["retouch-jobs"] });
    onRefresh();
  };
  const openEdit = (set: PhotoSet | "new") => { setName(set === "new" ? "" : set.title); setEditing(set); };
  const save = async () => {
    if (!name.trim() || !editing || busy) return;
    setBusy(true);
    try {
      const [response, error] = editing === "new"
        ? await PostRequestAxios<{ data: PhotoSet }>("/album", { eventId, title: name.trim() }, auth)
        : await PatchRequestAxios<{ data: PhotoSet }>("/album/update?id=" + encodeURIComponent(editing._id), { title: name.trim() }, auth);
      if (error || !response?.data) throw new Error(error?.message || "Could not save set");
      onSelect(response.data._id);
      setEditing(null);
      refresh();
      toast.success("Set saved");
    } catch (error) { toast.error(error instanceof Error ? error.message : "Could not save set"); }
    finally { setBusy(false); }
  };
  const remove = async () => {
    if (!deleting || busy) return;
    setBusy(true);
    try {
      const [response, error] = await DeleteRequestAxios<{ deletedImageCount: number }>("/album/delete?id=" + encodeURIComponent(deleting._id), auth);
      if (error || !response) throw new Error(error?.message || "Could not delete set");
      if (selected === deleting._id) onSelect("all");
      setDeleting(null);
      refresh();
      toast.success("Set deleted with " + (response.deletedImageCount ?? 0) + " photos/videos");
    } catch (error) { toast.error(error instanceof Error ? error.message : "Could not delete set"); refresh(); }
    finally { setBusy(false); }
  };
  const upload = async (files: File[]) => {
    const destination = sets.find(set => set._id === selected && !set.deleting);
    if (!files.length || !destination || busy) return;
    setBusy(true);
    let completed = 0;
    const failures: string[] = [];
    try {
      for (let i = 0; i < files.length; i++) {
        const file = files[i];
        setProgress("Uploading " + (i + 1) + " / " + files.length);
        try {
          const [stored, uploadError] = await UploadFileAxios(file);
          if (uploadError || !stored?.url) throw new Error(uploadError?.message || "Upload failed");
          const [record, error] = await PostRequestAxios("/eventImage", {
            eventId, albumId: destination._id, imageUrl: stored.url,
            mediaType: file.type.startsWith("video/") ? "video" : "photo",
            isEnhanced: false,
            clientTransferId: "web-" + crypto.randomUUID(),
          }, auth);
          if (error || !record) throw new Error(error?.message || "Photo registration failed");
          completed++;
        } catch (error) { failures.push(error instanceof Error ? error.message : "Upload failed"); }
      }
      if (completed) toast.success(completed + " item(s) uploaded to " + destination.title);
      if (failures.length) toast.error(failures.length + " failed: " + failures[0]);
      refresh();
    } finally { setProgress(""); setBusy(false); }
  };
  if (!eventId) return null;
  return <section className="space-y-3 rounded-xl border bg-card p-4">
    <div className="flex flex-wrap items-center justify-between gap-2">
      <div><h2 className="font-semibold">Photo sets</h2><p className="text-xs text-muted-foreground">Choose a set to view or upload its photos.</p></div>
      <div className="flex flex-wrap items-center gap-2">
        <Button size="sm" variant="outline" disabled={busy} onClick={() => openEdit("new")}><FolderPlus className="mr-2 size-4" /> New set</Button>
        <Button size="sm" asChild disabled={busy || !sets.some(s => s._id === selected && !s.deleting)}>
          <label className={cn("cursor-pointer", (busy || !sets.some(s => s._id === selected && !s.deleting)) && "pointer-events-none opacity-50")}>
            {progress ? <Loader2 className="mr-2 size-4 animate-spin" /> : <Upload className="mr-2 size-4" />}{progress || "Upload to set"}
            <input type="file" multiple accept="image/*,video/*" className="sr-only" disabled={busy || !sets.some(s => s._id === selected && !s.deleting)} onChange={(e) => { const files = Array.from(e.target.files || []); e.target.value = ""; void upload(files); }} />
          </label>
        </Button>
      </div>
    </div>
    <div className="grid gap-2 sm:grid-cols-2 xl:grid-cols-4">
      <button type="button" disabled={busy} onClick={() => onSelect("all")} className={cn("flex items-center gap-3 rounded-lg border p-3 text-left hover:border-primary/40", selected === "all" && "border-primary bg-primary/5")}><Images className="size-5 shrink-0 text-primary" /><span className="font-medium text-sm">All photos</span></button>
      {sets.map(set => <div key={set._id} className={cn("flex items-center rounded-lg border hover:border-primary/40", selected === set._id && "border-primary bg-primary/5")}>
        <button type="button" className="flex min-w-0 flex-1 items-center gap-3 p-3 text-left" disabled={busy || set.deleting} onClick={() => onSelect(set._id)}>
          <Folder className="size-5 shrink-0 text-primary" /><span className="min-w-0"><span className="block truncate text-sm font-medium">{set.title}</span><span className="block text-xs text-muted-foreground">{set.deleting ? "Deletion pending" : (set.imagesCount ?? 0) + " items"}</span></span>
        </button>
        <DropdownMenu><DropdownMenuTrigger asChild><Button size="icon" variant="ghost" className="mr-1 size-8 shrink-0" aria-label={"Manage " + set.title} disabled={busy}><MoreHorizontal className="size-4" /></Button></DropdownMenuTrigger>
          <DropdownMenuContent align="end">
            {!set.deleting && <DropdownMenuItem onClick={() => openEdit(set)}><Pencil className="mr-2 size-4" />Rename set</DropdownMenuItem>}
            <DropdownMenuItem className="text-destructive" onClick={() => setDeleting(set)}><Trash2 className="mr-2 size-4" />{set.deleting ? "Retry deletion" : "Delete set"}</DropdownMenuItem>
          </DropdownMenuContent>
        </DropdownMenu>
      </div>)}
    </div>
    <Dialog open={editing !== null} onOpenChange={open => { if (!open && !busy) setEditing(null); }}>
      <DialogContent><DialogHeader><DialogTitle>{editing === "new" ? "Create photo set" : "Rename photo set"}</DialogTitle><DialogDescription>Choose a name for this set in the collection.</DialogDescription></DialogHeader>
        <form onSubmit={e => { e.preventDefault(); void save(); }} className="space-y-4"><Input aria-label="Set name" value={name} onChange={e => setName(e.target.value)} autoFocus maxLength={120} placeholder="e.g. Ceremony" disabled={busy} /><DialogFooter><Button type="button" variant="outline" disabled={busy} onClick={() => setEditing(null)}>Cancel</Button><Button type="submit" disabled={busy || !name.trim()}>{busy ? "Saving..." : "Save set"}</Button></DialogFooter></form>
      </DialogContent>
    </Dialog>
    <AlertDialog open={deleting !== null} onOpenChange={open => { if (!open && !busy) setDeleting(null); }}>
      <AlertDialogContent><AlertDialogHeader><AlertDialogTitle>Delete {deleting?.title}?</AlertDialogTitle><AlertDialogDescription>This permanently removes this set and all its photos and videos from the collection. Other sets are not affected.</AlertDialogDescription></AlertDialogHeader><AlertDialogFooter><AlertDialogCancel disabled={busy}>Cancel</AlertDialogCancel><Button variant="destructive" disabled={busy} onClick={() => void remove()}>{busy ? "Deleting..." : "Delete set and photos"}</Button></AlertDialogFooter></AlertDialogContent>
    </AlertDialog>
  </section>;
}
