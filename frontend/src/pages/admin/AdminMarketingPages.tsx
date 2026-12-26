import { useEffect, useId, useMemo, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router-dom";
import { useQueryClient } from "@tanstack/react-query";
import { ArrowLeft, ExternalLink, ImagePlus, Loader2, Plus, Save, Trash2, Video } from "lucide-react";
import { toast } from "sonner";
import { UploadFileAxios } from "@/lib/direct-upload";
import { PatchRequestAxios } from "@/api-hooks/api-hooks";
import { useQueryWrapper } from "@/api-hooks/react-query-wrapper";
import { defaultSiteSettings, mergeSiteSettings, type LocalizedText, type SiteSettingsResponse } from "@/lib/site-settings";
import { emptyMarketingSection, emptyMarketingText, marketingPageLabels, marketingPageRoutes, safeMarketingAction, safeMediaUrl, type MarketingAction, type MarketingComparison, type MarketingItem, type MarketingMedia, type MarketingPage, type MarketingPageKey, type MarketingSection, type MarketingStatus } from "@/lib/marketing-pages";
import AdminLayout from "./AdminLayout";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Checkbox } from "@/components/ui/checkbox";

const keys = Object.keys(marketingPageRoutes) as MarketingPageKey[];
const clone = <T,>(value: T): T => JSON.parse(JSON.stringify(value));
const newId = () => typeof crypto !== "undefined" && "randomUUID" in crypto ? crypto.randomUUID() : Date.now().toString(36) + Math.random().toString(36).slice(2);
type UploadChange = (delta: number) => void;

function TextField({ label, value, onChange, long = false }: { label: string; value: LocalizedText; onChange: (v: LocalizedText) => void; long?: boolean }) {
  const id = useId();
  const Field = long ? Textarea : Input;
  return <div className="grid gap-3 sm:grid-cols-2">
    <div className="space-y-1.5"><Label htmlFor={id + "-en"}>{label} (EN)</Label><Field id={id + "-en"} value={value?.en || ""} onChange={e => onChange({ ...value, en: e.target.value })} /></div>
    <div className="space-y-1.5"><Label htmlFor={id + "-gr"}>{label} (GR, optional)</Label><Field id={id + "-gr"} value={value?.gr || ""} onChange={e => onChange({ ...value, gr: e.target.value })} placeholder="English used if blank" /></div>
  </div>;
}

function MediaUploadField({ label, value, onChange, type = "image", onBusy }: { label: string; value: string; onChange: (url: string) => void; type?: "image" | "video"; onBusy: UploadChange }) {
  const input = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const id = useId();
  const safe = safeMediaUrl(value);
  const upload = async (file?: File) => {
    if (!file) return;
    const allowed = type === "image" ? ["image/jpeg", "image/png", "image/webp", "image/avif", "image/jpg"] : ["video/mp4", "video/webm", "video/ogg"];
    if (!allowed.includes(file.type)) { toast.error(type === "image" ? "Use a JPG, PNG, WebP or AVIF image." : "Use an MP4, WebM or Ogg video."); return; }
    if (file.size > 256 * 1024 * 1024) { toast.error("Files must be 256 MB or smaller."); return; }
    setBusy(true); onBusy(1);
    try {
      const [result, error] = await UploadFileAxios(file, true);
      if (error || !result?.url) throw new Error(error?.message || "Upload failed");
      onChange(result.url);
      toast.success(label + " uploaded. Save the page to publish.");
    } catch (error) { toast.error(error instanceof Error ? error.message : "Upload failed"); }
    finally { setBusy(false); onBusy(-1); if (input.current) input.current.value = ""; }
  };
  const Icon = type === "video" ? Video : ImagePlus;
  return <div className="min-w-0 space-y-2 rounded-xl border bg-background/40 p-3">
    <Label htmlFor={id}>{label}</Label>
    <div className="relative flex aspect-video w-full items-center justify-center overflow-hidden rounded-lg border bg-muted">
      {safe ? type === "video" ? <video key={safe} src={safe} controls playsInline preload="metadata" className="size-full bg-black object-contain" /> : <img src={safe} alt={label + " preview"} className="size-full object-contain" /> : <div className="flex flex-col items-center gap-1.5 text-xs text-muted-foreground"><Icon className="size-7" />No {type} selected</div>}
    </div>
    <Input id={id} value={value || ""} onChange={e => onChange(e.target.value)} placeholder="Media URL or upload below" disabled={busy} aria-invalid={Boolean(value && !safe)} />
    {value && !safe && <p className="text-xs text-destructive">Use an HTTP(S) or site-relative media URL.</p>}
    <input type="file" ref={input} accept={type === "image" ? "image/jpeg,image/png,image/webp,image/avif" : "video/mp4,video/webm,video/ogg"} className="hidden" onChange={e => void upload(e.target.files?.[0])} />
    <div className="flex flex-wrap gap-2"><Button type="button" size="sm" variant="outline" className="gap-2" disabled={busy} onClick={() => input.current?.click()}>{busy ? <Loader2 className="size-4 animate-spin" /> : <Icon className="size-4" />}{busy ? "Uploading..." : "Upload " + type}</Button>{value && <Button type="button" size="sm" variant="ghost" disabled={busy} onClick={() => onChange("")}>Clear</Button>}</div>
  </div>;
}

function MediaFields({ value, onChange, onBusy }: { value: MarketingMedia; onChange: (v: MarketingMedia) => void; onBusy: UploadChange }) {
  // Update each property rather than replacing a stale media object after another upload.
  const latest = useRef(value);
  latest.current = value;
  const update = (patch: Partial<MarketingMedia>) => {
    const next = { ...latest.current, ...patch };
    latest.current = next;
    onChange(next);
  };
  return <div className="space-y-4">
    <div className="grid gap-3 md:grid-cols-3">
      <MediaUploadField label="Image" value={value.imageUrl} onChange={imageUrl => update({ imageUrl })} onBusy={onBusy} />
      <MediaUploadField label="Video (optional)" type="video" value={value.videoUrl} onChange={videoUrl => update({ videoUrl })} onBusy={onBusy} />
      <MediaUploadField label="Video poster (optional)" value={value.posterUrl} onChange={posterUrl => update({ posterUrl })} onBusy={onBusy} />
    </div>
    <TextField label="Media description / alt text" value={value.alt} onChange={alt => update({ alt })} />
    <div className="max-w-xs space-y-1.5"><Label>Image fit</Label><Select value={value.fit || (value.imageUrl?.endsWith(".png") ? "contain" : "cover")} onValueChange={fit => update({ fit: fit as MarketingMedia["fit"] })}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent><SelectItem value="cover">Fill frame (crop)</SelectItem><SelectItem value="contain">Show whole image</SelectItem></SelectContent></Select></div>
    <p className="text-xs text-muted-foreground">If a video is supplied, it replaces the image. The image also serves as a fallback poster. Supported: JPG, PNG, WebP, AVIF, MP4, WebM and Ogg, up to 256 MB each.</p>
  </div>;
}

function StatusField({ status, onChange }: { status: MarketingStatus; onChange: (s: MarketingStatus) => void }) {
  return <div className="max-w-xs space-y-1.5"><Label>Availability</Label><Select value={status} onValueChange={s => onChange(s as MarketingStatus)}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent><SelectItem value="available">Available</SelectItem><SelectItem value="configured">Requires setup</SelectItem><SelectItem value="upcoming">Coming soon</SelectItem></SelectContent></Select></div>;
}
function ItemEditor({ item, onChange, onRemove }: { item: MarketingItem; onChange: (v: MarketingItem) => void; onRemove: () => void }) {
  return <div className="space-y-3 rounded-xl border p-4"><div className="flex items-center justify-between gap-2"><p className="text-sm font-semibold">{item.title.en || "New feature"}</p><Button type="button" variant="ghost" size="icon" className="text-destructive" aria-label="Remove feature" onClick={onRemove}><Trash2 className="size-4" /></Button></div>
    <TextField label="Feature title" value={item.title} onChange={title => onChange({ ...item, title })} />
    <TextField label="Description" value={item.description} onChange={description => onChange({ ...item, description })} long />
    <StatusField status={item.status} onChange={status => onChange({ ...item, status })} />
  </div>;
}
function ComparisonEditor({ item, onChange, onRemove, onBusy }: { item: MarketingComparison; onChange: (v: MarketingComparison) => void; onRemove: () => void; onBusy: UploadChange }) {
  const latest = useRef(item);
  latest.current = item;
  const update = (patch: Partial<MarketingComparison>) => { const next = { ...latest.current, ...patch }; if ((patch.beforeUrl !== undefined && patch.beforeUrl !== latest.current.beforeUrl) || (patch.afterUrl !== undefined && patch.afterUrl !== latest.current.afterUrl)) next.demo = false; latest.current = next; onChange(next); };
  return <div className="space-y-4 rounded-xl border p-4"><div className="flex items-center justify-between gap-2"><p className="font-semibold">{item.label.en || "New comparison"}</p><Button type="button" variant="ghost" size="icon" className="text-destructive" aria-label="Remove comparison" onClick={onRemove}><Trash2 className="size-4" /></Button></div>
    <TextField label="Tab label" value={item.label} onChange={label => update({ label })} />
    <TextField label="Description" value={item.description} onChange={description => update({ description })} long />
    <div className="grid gap-3 md:grid-cols-2"><MediaUploadField label="Before image" value={item.beforeUrl} onChange={beforeUrl => update({ beforeUrl })} onBusy={onBusy} /><MediaUploadField label="After image" value={item.afterUrl} onChange={afterUrl => update({ afterUrl })} onBusy={onBusy} /></div>
    <TextField label="Comparison image alt text" value={item.alt} onChange={alt => update({ alt })} />
    <StatusField status={item.status} onChange={status => update({ status })} />
    <div className="flex items-center gap-2"><Checkbox id={"demo-" + item.id} checked={item.demo} disabled={!item.beforeUrl || !item.afterUrl} onCheckedChange={checked => update({ demo: checked === true })} /><Label htmlFor={"demo-" + item.id} className="text-xs text-muted-foreground">Illustrative sample (turn off when using genuine Airpix before/after results)</Label></div>
    <p className="text-xs text-muted-foreground">Use the same framing, dimensions and crop for both photos so the draggable comparison aligns.</p>
  </div>;
}

function SectionEditor({ section, onChange, onRemove, onBusy }: { section: MarketingSection; onChange: (patch: Partial<MarketingSection>) => void; onRemove: () => void; onBusy: UploadChange }) {
  const latest = useRef(section);
  latest.current = section;
  const update = (patch: Partial<MarketingSection>) => { latest.current = { ...latest.current, ...patch }; onChange(patch); };
  return <details className="rounded-xl border bg-card">
    <summary className="cursor-pointer list-none p-4 sm:p-5"><div className="flex items-center justify-between gap-3"><div><h3 className="font-semibold">{section.title.en || "New section"}</h3><p className="mt-1 text-xs text-muted-foreground capitalize">{section.layout} · {section.items.length} features{section.comparisons.length ? " · " + section.comparisons.length + " comparisons" : ""}</p></div><span className="text-sm font-medium text-primary">Edit section</span></div></summary>
    <div className="space-y-5 border-t p-4 sm:p-5">
      <div className="flex flex-wrap items-end justify-between gap-3"><div className="w-48 space-y-1.5"><Label>Section layout</Label><Select value={section.layout} onValueChange={layout => update({ layout: layout as MarketingSection["layout"] })}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent><SelectItem value="split">Image and text</SelectItem><SelectItem value="comparison">Before / after</SelectItem><SelectItem value="steps">Workflow steps</SelectItem><SelectItem value="cards">Feature cards</SelectItem></SelectContent></Select></div><Button type="button" variant="outline" size="sm" className="gap-2 text-destructive" onClick={onRemove}><Trash2 className="size-4" />Remove section</Button></div>
      <TextField label="Section heading" value={section.title} onChange={title => update({ title })} />
      <TextField label="Description" value={section.description} onChange={description => update({ description })} long />
      <TextField label="Additional note" value={section.detail} onChange={detail => update({ detail })} />
      <div className="space-y-3"><h4 className="font-semibold">Section media</h4><MediaFields value={section.media} onChange={media => update({ media })} onBusy={onBusy} /></div>
      <div className="space-y-3"><div className="flex items-center justify-between gap-2"><h4 className="font-semibold">Features / steps</h4><Button type="button" size="sm" variant="outline" className="gap-2" onClick={() => update({ items: [...latest.current.items, { id: newId(), title: emptyMarketingText(), description: emptyMarketingText(), status: "upcoming" }] })}><Plus className="size-4" />Add feature</Button></div>
        {section.items.map(item => <ItemEditor key={item.id} item={item} onChange={next => update({ items: latest.current.items.map(row => row.id === item.id ? next : row) })} onRemove={() => update({ items: latest.current.items.filter(row => row.id !== item.id) })} />)}
      </div>
      {section.layout === "comparison" && <div className="space-y-3"><div className="flex items-center justify-between gap-2"><h4 className="font-semibold">Before / after examples</h4><Button type="button" size="sm" variant="outline" className="gap-2" onClick={() => update({ comparisons: [...latest.current.comparisons, { id: newId(), label: emptyMarketingText(), description: emptyMarketingText(), beforeUrl: "", afterUrl: "", alt: emptyMarketingText(), status: "upcoming", demo: false }] })}><Plus className="size-4" />Add comparison</Button></div>
      {section.comparisons.map(pair => <ComparisonEditor key={pair.id} item={pair} onChange={next => update({ comparisons: latest.current.comparisons.map(row => row.id === pair.id ? next : row) })} onRemove={() => update({ comparisons: latest.current.comparisons.filter(row => row.id !== pair.id) })} onBusy={onBusy} />)}</div>}
    </div>
  </details>;
}

function ActionFields({ label, value, onChange }: { label: string; value: MarketingAction; onChange: (v: MarketingAction) => void }) {
  const id = useId();
  return <div className="space-y-2 rounded-lg border p-3"><TextField label={label + " text"} value={value.label} onChange={text => onChange({ ...value, label: text })} /><Label htmlFor={id}>Destination</Label><Input id={id} value={value.href} onChange={e => onChange({ ...value, href: e.target.value })} placeholder="/register or https://..." />{value.href && !safeMarketingAction(value.href) && <p className="text-xs text-destructive">Use a site route or HTTP(S) URL.</p>}</div>;
}

export default function AdminMarketingPages() {
  const client = useQueryClient();
  const [params, setParams] = useSearchParams();
  const selected = keys.includes(params.get("page") as MarketingPageKey) ? params.get("page") as MarketingPageKey : "features";
  const query = useQueryWrapper<SiteSettingsResponse>(["admin-site-settings"], "/settings/admin", { withToken: true, withCredentials: true });
  const saved = useMemo(() => mergeSiteSettings(defaultSiteSettings, query.data?.data).marketingPages, [query.data]);
  const [drafts, setDrafts] = useState<Partial<Record<MarketingPageKey, MarketingPage>>>({});
  const [saving, setSaving] = useState(false);
  const [uploads, setUploads] = useState(0);
  const value = drafts[selected] || saved[selected];
  const dirty = Boolean(drafts[selected]);
  const dirtyCount = Object.keys(drafts).length;
  const busy = saving || uploads > 0;
  useEffect(() => {
    const confirmLeave = (e: BeforeUnloadEvent) => { if (dirtyCount || uploads) { e.preventDefault(); e.returnValue = ""; } };
    window.addEventListener("beforeunload", confirmLeave);
    return () => window.removeEventListener("beforeunload", confirmLeave);
  }, [dirtyCount, uploads]);
  const update = (mutator: (page: MarketingPage) => void) => setDrafts(current => { const next = clone(current[selected] || saved[selected]); mutator(next); return { ...current, [selected]: next }; });
  const onBusy = (delta: number) => setUploads(n => Math.max(0, n + delta));
  const save = async () => {
    if (!dirty || busy || !query.data) return;
    if (!value.title.en.trim()) { toast.error("Enter an English page title."); return; }
    const invalid = [value.primary, value.secondary].some(a => a.href && !safeMarketingAction(a.href)) ||
      [value.hero, ...value.sections.map(s => s.media)].some(m => [m.imageUrl,m.videoUrl,m.posterUrl].some(url => url && !safeMediaUrl(url))) ||
      value.sections.some(s => s.comparisons.some(c => [c.beforeUrl,c.afterUrl].some(url => url && !safeMediaUrl(url))));
    if (invalid) { toast.error("Correct invalid URLs before publishing."); return; }
    setSaving(true);
    try {
      const [result, error] = await PatchRequestAxios<SiteSettingsResponse>("/settings/admin", { marketingPages: { [selected]: value } }, { withToken: true, withCredentials: true });
      if (error || !result?.data) throw new Error(error?.message || "Could not save page");
      client.setQueryData(["admin-site-settings"], result);
      client.invalidateQueries({ queryKey: ["site-settings-public"] });
      setDrafts(current => { const next = { ...current }; delete next[selected]; return next; });
      toast.success(marketingPageLabels[selected] + " published");
    } catch (error) { toast.error(error instanceof Error ? error.message : "Could not save page"); }
    finally { setSaving(false); }
  };

  return <AdminLayout><div className="mx-auto max-w-6xl space-y-5">
    <div className="flex flex-wrap items-start justify-between gap-3"><div><Link to="/admin/settings?section=brand" className="mb-2 inline-flex items-center gap-1.5 text-sm text-muted-foreground hover:text-primary"><ArrowLeft className="size-4" />Website settings</Link><h1 className="text-2xl font-bold">Website pages</h1><p className="mt-1 text-sm text-muted-foreground">Manage page content, comparison examples and public media. Save each page to publish changes.</p></div><Button variant="outline" asChild><Link to={marketingPageRoutes[selected]} target="_blank" rel="noreferrer"><ExternalLink className="mr-2 size-4" />View live page</Link></Button></div>
    <nav aria-label="Website pages" className="flex flex-wrap gap-1.5 rounded-xl border bg-card p-2">{keys.map(key => <Button key={key} type="button" size="sm" disabled={busy} variant={key === selected ? "secondary" : "ghost"} aria-pressed={key === selected} onClick={() => setParams({page:key})}>{marketingPageLabels[key]}{drafts[key] && <span className="ml-1.5 size-2 rounded-full bg-primary" aria-label="Unsaved" />}</Button>)}</nav>
    {query.isLoading ? <div className="flex h-48 items-center justify-center"><Loader2 className="size-7 animate-spin text-primary" /></div> : query.isError || !query.data ? <div className="rounded-xl border bg-card p-5"><p>Could not load website settings. Retry before editing.</p><Button variant="outline" className="mt-3" onClick={() => query.refetch()}>Retry</Button></div> :
      <><div className="sticky top-16 z-10 flex flex-wrap items-center justify-between gap-3 rounded-xl border bg-card p-3"><div><p className="font-semibold">{marketingPageLabels[selected]}</p><p className="text-xs text-muted-foreground">{uploads ? uploads + " uploads in progress" : dirty ? "Unsaved changes" : "Published content"}{dirtyCount > 1 ? " · " + dirtyCount + " pages with drafts" : ""}</p></div><div className="flex gap-2"><Button type="button" variant="outline" disabled={!dirty || busy} onClick={() => setDrafts(current => { const next={...current}; delete next[selected]; return next; })}>Discard draft</Button><Button type="button" className="gap-2" disabled={!dirty || busy} onClick={() => void save()}>{saving ? <Loader2 className="size-4 animate-spin" /> : <Save className="size-4" />}Save & publish</Button></div></div>
      <fieldset disabled={busy} className="min-w-0 space-y-5 disabled:opacity-75">
        <section className="space-y-5 rounded-xl border bg-card p-4 sm:p-6"><div><h2 className="text-lg font-semibold">Page hero</h2><p className="text-sm text-muted-foreground">The main heading, opening media and links.</p></div>
          <TextField label="Page category" value={value.eyebrow} onChange={eyebrow => update(p => {p.eyebrow=eyebrow;})} />
          <TextField label="Main title" value={value.title} onChange={title => update(p => {p.title=title;})} />
          <TextField label="Intro text" value={value.description} onChange={description => update(p => {p.description=description;})} long />
          <MediaFields key={selected} value={value.hero} onChange={hero => update(p => {p.hero=hero;})} onBusy={onBusy} />
          <ActionFields label="Primary button" value={value.primary} onChange={action => update(p => {p.primary=action;})} />
          <ActionFields label="Secondary button" value={value.secondary} onChange={action => update(p => {p.secondary=action;})} />
        </section>
        <div className="flex flex-wrap items-center justify-between gap-3"><div><h2 className="text-lg font-semibold">Page sections</h2>{selected === "pricing" && <p className="text-xs text-muted-foreground">Manage actual prices, billing and credits in <Link className="text-primary underline" to="/admin/plans">Subscription plans</Link>.</p>}</div><Button type="button" variant="outline" size="sm" className="gap-2" onClick={() => update(p => {p.sections.push(emptyMarketingSection(newId()));})}><Plus className="size-4" />Add section</Button></div>
        {value.sections.map(section => <SectionEditor key={selected + section.id} section={section} onBusy={onBusy} onChange={patch => update(p => {p.sections=p.sections.map(s => s.id === section.id ? {...s,...patch} : s);})} onRemove={() => update(p => {p.sections=p.sections.filter(s => s.id !== section.id);})} />)}
        <section className="space-y-4 rounded-xl border bg-card p-4 sm:p-6"><h2 className="text-lg font-semibold">Closing call to action</h2><TextField label="Heading" value={value.ctaTitle} onChange={ctaTitle => update(p => {p.ctaTitle=ctaTitle;})} /><TextField label="Description" value={value.ctaDescription} onChange={ctaDescription => update(p => {p.ctaDescription=ctaDescription;})} long /></section>
      </fieldset>
      <div className="flex justify-end"><Button type="button" disabled={!dirty || busy} className="gap-2" onClick={() => void save()}>{saving ? <Loader2 className="size-4 animate-spin" /> : <Save className="size-4" />}Save & publish</Button></div></>}
  </div></AdminLayout>;
}
