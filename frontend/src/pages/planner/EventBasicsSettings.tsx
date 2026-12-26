import { useEffect, useState } from "react";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { Camera, Loader2, Save } from "lucide-react";
import { toast } from "sonner";
import { useQueryWrapper } from "@/api-hooks/react-query-wrapper";
import { PatchRequestAxios } from "@/api-hooks/api-hooks";
import { UploadFileAxios } from "@/lib/direct-upload";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Switch } from "@/components/ui/switch";

type EventDetails = { _id: string; title: string; description?: string; image?: { url?: string }; autoEnhanceImages?: boolean; autoPublishImages?: boolean; requireReview?: boolean };
export default function EventBasicsSettings({ eventId }: { eventId: string }) {
  const qc = useQueryClient();
  const query = useQueryWrapper<EventDetails>(["event-details", eventId], "/event/get-one?id=" + encodeURIComponent(eventId), { withToken: true, withCredentials: true, enabled: Boolean(eventId) });
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [cover, setCover] = useState("");
  const [file, setFile] = useState<File | null>(null);
  const [enhance, setEnhance] = useState(false);
  const [publish, setPublish] = useState(true);
  const [review, setReview] = useState(false);
  useEffect(() => {
    const row = query.data;
    if (!row) return;
    setTitle(row.title || ""); setDescription(row.description || ""); setCover(row.image?.url || ""); setFile(null);
    setEnhance(Boolean(row.autoEnhanceImages)); setPublish(row.autoPublishImages !== false); setReview(Boolean(row.requireReview));
  }, [query.data]);
  useEffect(() => {
    if (!file) return;
    const url = URL.createObjectURL(file);
    setCover(url);
    return () => URL.revokeObjectURL(url);
  }, [file]);
  const save = useMutation({
    mutationFn: async () => {
      let url = cover;
      if (file) { const [uploaded, error] = await UploadFileAxios(file); if (error || !uploaded?.url) throw new Error(error?.message || "Cover upload failed"); url = uploaded.url; }
      const [response, error] = await PatchRequestAxios("/event/update?id=" + encodeURIComponent(eventId), { title: title.trim(), description, image: { url }, autoEnhanceImages: enhance, autoPublishImages: publish, requireReview: review }, { withToken: true, withCredentials: true });
      if (error || !response) throw new Error(error?.message || "Could not save event");
    },
    onSuccess: () => { qc.invalidateQueries({ queryKey: ["event-details", eventId] }); qc.invalidateQueries({ queryKey: ["events"] }); qc.invalidateQueries({ queryKey: ["phase2-settings", eventId] }); toast.success("Event details saved"); },
    onError: (error: Error) => toast.error(error.message),
  });
  return <Card><CardHeader><CardTitle className="text-base">Event details</CardTitle></CardHeader><CardContent>
    {query.isLoading ? <p className="text-sm text-muted-foreground">Loading event details...</p> : query.isError || !query.data ? <p className="text-sm text-destructive">Could not load event details.</p> : <div className="grid gap-5 md:grid-cols-[220px_1fr]">
      <div className="space-y-2"><Label>Event cover</Label><div className="flex aspect-[4/3] items-center justify-center overflow-hidden rounded-xl border bg-muted">{cover ? <img src={cover} alt="Event cover preview" className="h-full w-full object-cover" /> : <Camera className="size-8 text-muted-foreground" />}</div><Input aria-label="Upload event cover" type="file" accept="image/*" onChange={e => { if (e.target.files?.[0]) setFile(e.target.files[0]); }} /><Button type="button" variant="ghost" size="sm" disabled={!cover} onClick={() => { setFile(null); setCover(""); }}>Remove cover</Button></div>
      <div className="space-y-4"><div className="space-y-1.5"><Label htmlFor="project-title">Event name</Label><Input id="project-title" value={title} onChange={e => setTitle(e.target.value)} /></div><div className="space-y-1.5"><Label htmlFor="project-description">Description</Label><Textarea id="project-description" value={description} onChange={e => setDescription(e.target.value)} /></div>
      <div className="grid gap-2"><label className="flex items-center justify-between gap-3 rounded-lg border p-3 text-sm">AI image enhancement<Switch checked={enhance} onCheckedChange={setEnhance} /></label><label className="flex items-center justify-between gap-3 rounded-lg border p-3 text-sm">Publish while shooting<Switch checked={publish} disabled={review} onCheckedChange={setPublish} /></label><label className="flex items-center justify-between gap-3 rounded-lg border p-3 text-sm">Review before delivery<Switch checked={review} onCheckedChange={value => { setReview(value); if (value) setPublish(false); }} /></label></div>
      <Button disabled={!title.trim() || save.isPending} onClick={() => save.mutate()}>{save.isPending ? <Loader2 className="mr-2 size-4 animate-spin" /> : <Save className="mr-2 size-4" />} Save event details</Button></div>
    </div>}
  </CardContent></Card>;
}
