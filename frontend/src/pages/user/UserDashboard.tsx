import { UploadFileAxios } from "@/lib/direct-upload";
import { Fragment, useEffect, useMemo, useRef, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Calendar,
  Camera,
  CheckCircle2,
  Copy,
  Download,
  ExternalLink,
  Eye,
  FolderPlus,
  Loader2,
  MoreHorizontal,
  Pencil,
  Plus,
  QrCode,
  Radio,
  Search,
  ShieldCheck,
  Sparkles,
  Trash2,
  Upload,
  UserPlus,
  Users,
  X,
} from "lucide-react";
import QRCode from "qrcode";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Switch } from "@/components/ui/switch";
import { Badge } from "@/components/ui/badge";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";
import EventProjectCard from "./EventProjectCard";
import { cn } from "@/lib/utils";
import PlannerLayout from "../planner/PlannerLayout";
import EventTeamDialog from "../planner/EventTeamDialog";
import PendingTeamInvitations from "../planner/PendingTeamInvitations";
import {
  DeleteRequestAxios,
  GetRequestAxios,
  PatchRequestAxios,
  PostRequestAxios,
} from "@/api-hooks/api-hooks";
import { useQueryWrapper } from "@/api-hooks/react-query-wrapper";

type PhotographerOption = {
  _id: string;
  name: string;
  email?: string | null;
  phone?: string | null;
  userId?: string | null;
};

type EventInvitation = {
  _id: string;
  status: "pending" | "accepted";
  createdAt: string;
  respondedAt?: string | null;
  photographer: PhotographerOption | null;
};

type InviteSummary = {
  maxPhotographers: number | null;
  totalInvited: number;
  pendingInvites: number;
  acceptedInvites: number;
  remainingInvites: number | null;
};

type EventType = {
  _id: string;
  title: string;
  description?: string;
  image?: { url?: string };
  photosCount?: number;
  isPublished: boolean;
  isActive: boolean;
  autoEnhanceImages?: boolean;
  autoPublishImages?: boolean;
  requireReview?: boolean;
  createdAt: string;
  invitations: EventInvitation[];
  inviteSummary: InviteSummary;
};

type AlbumType = {
  _id: string;
  title: string;
  description?: string;
  eventId?: string | { _id?: string; title?: string };
};

type AlbumsResponse = {
  data: AlbumType[];
};

type EventsResponse = {
  data: EventType[];
  page: number;
  limit: number;
  totalItems: number;
  totalPages: number;
  hasNextPage: boolean;
  hasPreviousPage: boolean;
  subscription?: {
    maxPhotographers: number | null;
    planTitle?: string | null;
    unlimitedPhotographers?: boolean;
  };
};

type EventFormData = {
  title: string;
  description: string;
  image?: { url?: string };
  autoEnhanceImages: boolean;
  autoPublishImages: boolean;
  requireReview: boolean;
};

type UserListResponse = {
  data: PhotographerOption[];
};

const defaultFormData: EventFormData = {
  title: "",
  description: "",
  autoEnhanceImages: false,
  autoPublishImages: true,
  requireReview: false,
};

export default function UserDashboard({ workspace = "planner", embedded = false }: { workspace?: "planner" | "photographer"; embedded?: boolean } = {}) {
  const Layout = embedded ? Fragment : PlannerLayout;
  const queryClient = useQueryClient();
  const [dialogOpen, setDialogOpen] = useState(false);
  const [formData, setFormData] = useState<EventFormData>(defaultFormData);
  const [editingEvent, setEditingEvent] = useState<EventType | null>(null);
  const [viewEvent, setViewEvent] = useState<EventType | null>(null);
  const [qrEvent, setQrEvent] = useState<EventType | null>(null);
  const [qrDataUrl, setQrDataUrl] = useState<string | null>(null);
  const [qrPayload, setQrPayload] = useState("");
  const [faceQrDataUrl, setFaceQrDataUrl] = useState<string | null>(null);
  const [faceQrPayload, setFaceQrPayload] = useState("");
  const [albumEvent, setAlbumEvent] = useState<EventType | null>(null);
  const [albums, setAlbums] = useState<AlbumType[]>([]);
  const [albumsLoading, setAlbumsLoading] = useState(false);
  const [albumForm, setAlbumForm] = useState({ title: "", description: "" });
  const [inviteEventId, setInviteEventId] = useState<string | null>(null);
  const [teamEvent, setTeamEvent] = useState<EventType | null>(null);
  const [selectedPhotographerId, setSelectedPhotographerId] = useState<
    string | undefined
  >(undefined);
  const [imageFile, setImageFile] = useState<File | null>(null);
  const [imagePreview, setImagePreview] = useState<string | null>(null);
  const [page, setPage] = useState(1);
  const fileInputRef = useRef<HTMLInputElement>(null);

  const [search, setSearch] = useState("");
  const [statusFilter, setStatusFilter] = useState("all");
  const [fromDate, setFromDate] = useState("");
  const [toDate, setToDate] = useState("");
  const [columns, setColumns] = useState(2);
  const filtering = Boolean(search.trim() || statusFilter !== "all" || fromDate || toDate);
  const { data: eventsData, isLoading, isError: eventsError, refetch: refetchEvents } = useQueryWrapper<EventsResponse>(
    ["events", page],
    `/event/my-events?workspace=planner&page=${page}&limit=10`,
    { withToken: true, withCredentials: true, enabled: !filtering },
  );
  const filteredQuery = useQuery({
    queryKey: ["events", "all-for-filter"],
    enabled: filtering,
    staleTime: 30_000,
    queryFn: async () => {
      const rows: EventType[] = [];
      let page = 1;
      while (true) {
        const [response, error] = await GetRequestAxios<EventsResponse>(`/event/my-events?workspace=planner&page=${page}&limit=100`, { withToken: true, withCredentials: true });
        if (error || !response) throw new Error(error?.message || "Failed to load events");
        rows.push(...response.data);
        if (!response.hasNextPage || !response.data.length) return rows;
        page++;
      }
    },
  });

  const photographersQuery = useQueryWrapper<UserListResponse>(
    ["photographers-for-invite"],
    "/user/photographers-for-invite",
    {
      withToken: true,
      withCredentials: true,
      enabled: !!inviteEventId,
    },
  );

  const uploadImage = async (file: File): Promise<{ url: string }> => {
    const [response, error] = await UploadFileAxios(file);

    if (error || !response) {
      throw new Error(error?.message || "Failed to upload image");
    }

    return { url: response.url };
  };

  const createEvent = async (data: EventFormData, draft = false) => {
    const eventData = {
      ...(draft ? { isPublished: false } : workspace === "photographer" ? { isPublished: true } : {}),
      title: data.title,
      description: data.description,
      autoEnhanceImages: data.autoEnhanceImages,
      autoPublishImages: data.autoPublishImages,
      requireReview: data.requireReview,
    };

    if (data.image?.url) {
      Object.assign(eventData, { image: data.image });
    }

    const [response, error] = await PostRequestAxios<EventType>(
      "/event",
      eventData,
      { withToken: true, withCredentials: true },
    );

    if (error || !response) {
      throw new Error(error?.message || "Failed to create event");
    }

    return response;
  };

  const updateEvent = async ({
    id,
    data,
  }: {
    id: string;
    data: EventFormData;
  }) => {
    const [response, error] = await PatchRequestAxios<EventType>(
      `/event/update?id=${id}`,
      data,
      { withToken: true, withCredentials: true },
    );

    if (error || !response) {
      throw new Error(error?.message || "Failed to update event");
    }

    return response;
  };

  const deleteEvent = async (id: string) => {
    const [response, error] = await DeleteRequestAxios<EventType>(
      `/event/delete?id=${id}`,
      {
        withToken: true,
        withCredentials: true,
      },
    );

    if (error || !response) {
      throw new Error(error?.message || "Failed to delete event");
    }

    return response;
  };

  const toggleEventActive = async (id: string) => {
    const [response, error] = await PatchRequestAxios<EventType>(
      `/event/toggle-active?id=${id}`,
      {},
      {
        withToken: true,
        withCredentials: true,
      },
    );

    if (error || !response) {
      throw new Error(error?.message || "Failed to toggle event status");
    }

    return response;
  };

  const toggleEventPublished = async (id: string) => {
    const [response, error] = await PatchRequestAxios<EventType>(
      `/event/toggle-published?id=${id}`,
      {},
      {
        withToken: true,
        withCredentials: true,
      },
    );

    if (error || !response) {
      throw new Error(error?.message || "Failed to toggle event status");
    }

    return response;
  };

  const invitePhotographer = async ({
    eventId,
    photographerId,
  }: {
    eventId: string;
    photographerId: string;
  }) => {
    const [response, error] = await PostRequestAxios<{
      message: string;
      data: EventInvitation;
    }>(
      "/event/invite-photographer",
      { eventId, photographerId },
      {
        withToken: true,
        withCredentials: true,
      },
    );

    if (error || !response) {
      throw new Error(error?.message || "Failed to invite photographer");
    }

    return response;
  };

  const loadAlbums = async (eventId: string) => {
    setAlbumsLoading(true);
    const [response, error] = await GetRequestAxios<AlbumsResponse>(
      `/album/get-all?eventId=${eventId}`,
      { withToken: true, withCredentials: true },
    );
    setAlbumsLoading(false);

    if (error || !response) {
      toast.error(error?.message || "Failed to load albums");
      setAlbums([]);
      return;
    }

    setAlbums(response.data || []);
  };

  const createAlbum = async () => {
    if (!albumEvent || !albumForm.title.trim()) {
      return;
    }

    const [response, error] = await PostRequestAxios<{
      message: string;
      data: AlbumType;
    }>(
      "/album",
      {
        eventId: albumEvent._id,
        title: albumForm.title.trim(),
        description: albumForm.description.trim(),
      },
      { withToken: true, withCredentials: true },
    );

    if (error || !response) {
      toast.error(error?.message || "Failed to create album");
      return;
    }

    toast.success("Album created");
    setAlbums((current) => [response.data, ...current]);
    setAlbumForm({ title: "", description: "" });
    loadAlbums(albumEvent._id);
  };

  const deleteAlbum = async (album: AlbumType) => {
    if (
      !confirm(`Delete set "${album.title}" and all its photos and videos? This cannot be undone.`)
    ) {
      return;
    }

    const [response, error] = await DeleteRequestAxios<{
      message: string;
      data: AlbumType;
    }>(`/album/delete?id=${album._id}`, {
      withToken: true,
      withCredentials: true,
    });

    if (error || !response) {
      toast.error(error?.message || "Failed to delete album");
      return;
    }

    toast.success("Album deleted");
    setAlbums((current) => current.filter((item) => item._id !== album._id));
  };

  const createMutation = useMutation({
    mutationFn: async (data: EventFormData) => {
      let imageUrl = data.image?.url;

      if (imageFile) {
        const uploaded = await uploadImage(imageFile);
        imageUrl = uploaded.url;
      }

      return createEvent({
        ...data,
        image: imageUrl ? { url: imageUrl } : undefined,
      });
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["events"] });
      toast.success("Event created successfully");
      setDialogOpen(false);
      setFormData(defaultFormData);
      setImageFile(null);
      setImagePreview(null);
    },
    onError: (error: Error) => {
      toast.error(error.message || "Failed to create event");
    },
  });

  const updateMutation = useMutation({
    mutationFn: async ({ id, data }: { id: string; data: EventFormData }) => {
      let imageUrl = data.image?.url;

      if (imageFile) {
        const uploaded = await uploadImage(imageFile);
        imageUrl = uploaded.url;
      }

      const nextImage = imageFile
        ? { url: imageUrl }
        : imagePreview
          ? data.image
          : { url: "" };

      return updateEvent({ id, data: { ...data, image: nextImage } });
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["events"] });
      toast.success("Event updated successfully");
      setDialogOpen(false);
      setFormData(defaultFormData);
      setEditingEvent(null);
      setImageFile(null);
      setImagePreview(null);
    },
    onError: (error: Error) => {
      toast.error(error.message || "Failed to update event");
    },
  });

  const deleteMutation = useMutation({
    mutationFn: deleteEvent,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["events"] });
      toast.success("Event deleted successfully");
    },
    onError: (error: Error) => {
      toast.error(error.message || "Failed to delete event");
    },
  });

  const toggleActiveMutation = useMutation({
    mutationFn: toggleEventActive,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["events"] });
      toast.success("Event status updated");
    },
    onError: (error: Error) => {
      toast.error(error.message || "Failed to update event status");
    },
  });

  const togglePublishedMutation = useMutation({
    mutationFn: toggleEventPublished,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["events"] });
      toast.success("Event publish status updated");
    },
    onError: (error: Error) => {
      toast.error(error.message || "Failed to update event status");
    },
  });

  const inviteMutation = useMutation({
    mutationFn: invitePhotographer,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["events"] });
      setSelectedPhotographerId(undefined);
      toast.success("Photographer invited");
    },
    onError: (error: Error) => {
      toast.error(error.message || "Failed to invite photographer");
    },
  });

  const handleSubmit = () => {
    if (editingEvent) {
      updateMutation.mutate({ id: editingEvent._id, data: formData });
      return;
    }

    createMutation.mutate(formData);
  };

  const handleDelete = (id: string) => {
    if (!confirm("Are you sure you want to delete this event?")) {
      return;
    }

    deleteMutation.mutate(id);
  };

  const handleDialogClose = (open: boolean) => {
    setDialogOpen(open);

    if (!open) {
      setEditingEvent(null);
      setFormData(defaultFormData);
      setImageFile(null);
      setImagePreview(null);
    }
  };

  const handleImageSelect = (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];

    if (file) {
      setImageFile(file);
      const reader = new FileReader();
      reader.onloadend = () => setImagePreview(reader.result as string);
      reader.readAsDataURL(file);
    }
  };

  const handleRemoveImage = () => {
    setImageFile(null);
    setImagePreview(null);
    setFormData((prev) => ({ ...prev, image: undefined }));

    if (fileInputRef.current) {
      fileInputRef.current.value = "";
    }
  };

  const handleOpenInviteDialog = (eventId: string) => {
    setInviteEventId(eventId);
    setSelectedPhotographerId(undefined);
  };

  const handleOpenAlbumsDialog = (event: EventType) => {
    setAlbumEvent(event);
    setAlbumForm({ title: "", description: "" });
    loadAlbums(event._id);
  };

  const handleCloseAlbumsDialog = (open: boolean) => {
    if (!open) {
      setAlbumEvent(null);
      setAlbums([]);
      setAlbumForm({ title: "", description: "" });
    }
  };

  const handleCloseInviteDialog = (open: boolean) => {
    if (!open) {
      setInviteEventId(null);
      setSelectedPhotographerId(undefined);
    }
  };

  const getPublicGalleryUrl = (eventId: string) =>
    `${window.location.origin}${window.location.pathname}#/event/${eventId}`;

  const handleGenerateQrCode = async (event: EventType) => {
    const webUrl = getPublicGalleryUrl(event._id);
    const faceUrl = `${webUrl}?face=1`;
    const payload = webUrl;
    const globalFacePayload = faceUrl;

    setQrEvent(event);
    setQrPayload(payload);
    setFaceQrPayload(globalFacePayload);
    setQrDataUrl(null);
    setFaceQrDataUrl(null);

    try {
      const options = {
        width: 720,
        margin: 2,
        errorCorrectionLevel: "M" as const,
        color: { dark: "#111827", light: "#ffffff" },
      };
      const [dataUrl, globalFaceDataUrl] = await Promise.all([
        QRCode.toDataURL(payload, options),
        QRCode.toDataURL(globalFacePayload, options),
      ]);
      setQrDataUrl(dataUrl);
      setFaceQrDataUrl(globalFaceDataUrl);
    } catch (error) {
      toast.error(
        error instanceof Error ? error.message : "Failed to generate QR codes",
      );
    }
  };

  const handleDownloadQrCode = (kind: "session" | "face") => {
    if (!qrEvent) return;
    const dataUrl = kind === "face" ? faceQrDataUrl : qrDataUrl;
    if (!dataUrl) return;
    const link = document.createElement("a");
    link.href = dataUrl;
    link.download = `${qrEvent.title || "event"}-${kind === "face" ? "face-delivery" : "session-gallery"}-qr.png`;
    link.click();
  };

  const handleCopyQrLink = async (kind: "session" | "face") => {
    const value = kind === "face" ? faceQrPayload : qrPayload;
    if (!value) return;
    await navigator.clipboard.writeText(value);
    toast.success(kind === "face" ? "Face delivery link copied" : "Session gallery link copied");
  };

  const handleCloseQrDialog = (open: boolean) => {
    if (!open) {
      setQrEvent(null);
      setQrDataUrl(null);
      setQrPayload("");
      setFaceQrDataUrl(null);
      setFaceQrPayload("");
    }
  };

  const myEvents = eventsData?.data || [];
  const matchingEvents = filtering ? (filteredQuery.data || []).filter(event => {
    const date = new Date(event.createdAt);
    const dateKey = Number.isNaN(date.getTime()) ? "" : [date.getFullYear(), String(date.getMonth() + 1).padStart(2, "0"), String(date.getDate()).padStart(2, "0")].join("-");
    return event.title.toLowerCase().includes(search.trim().toLowerCase()) &&
      (statusFilter === "all" || (statusFilter === "published" && event.isPublished) || (statusFilter === "draft" && !event.isPublished) || (statusFilter === "active" && event.isActive) || (statusFilter === "inactive" && !event.isActive)) &&
      (!fromDate || dateKey >= fromDate) && (!toDate || dateKey <= toDate);
  }) : myEvents;
  const totalPages = Math.max(1, filtering ? Math.ceil(matchingEvents.length / 10) : eventsData?.totalPages || 1);
  useEffect(() => { if (page > totalPages && !(filtering ? filteredQuery.isLoading : isLoading)) setPage(totalPages); }, [page, totalPages, filtering, filteredQuery.isLoading, isLoading]);
  const visibleEvents = filtering ? matchingEvents.slice((page - 1) * 10, page * 10) : myEvents;
  const openEditEvent = (event: EventType) => {
    setEditingEvent(event);
    setFormData({ title: event.title, description: event.description || "", image: event.image, autoEnhanceImages: Boolean(event.autoEnhanceImages), autoPublishImages: event.autoPublishImages !== false, requireReview: event.requireReview === true });
    setImagePreview(event.image?.url || null);
    setDialogOpen(true);
  };
  const duplicateMutation = useMutation({
    mutationFn: (event: EventType) => createEvent({
      title: event.title + " (copy)", description: event.description || "", image: event.image,
      autoEnhanceImages: Boolean(event.autoEnhanceImages), autoPublishImages: event.autoPublishImages !== false, requireReview: event.requireReview === true,
    }, true),
    onSuccess: () => { queryClient.invalidateQueries({ queryKey: ["events"] }); setPage(1); toast.success("Event duplicated"); },
    onError: (error: Error) => toast.error(error.message || "Could not duplicate event"),
  });

  const selectedInviteEvent =
    myEvents.find((event) => event._id === inviteEventId) || null;

  const availablePhotographers = useMemo(() => {
    const invitedPhotographerIds = new Set(
      (selectedInviteEvent?.invitations || [])
        .map((invitation) => invitation.photographer?._id)
        .filter(Boolean),
    );

    return (photographersQuery.data?.data || []).filter(
      (photographer) => !invitedPhotographerIds.has(photographer._id),
    );
  }, [photographersQuery.data?.data, selectedInviteEvent]);

  return (
    <Layout>
      <div className="space-y-6">
        {!embedded && <PendingTeamInvitations />}
        <div className="flex flex-wrap items-center justify-between gap-4">
          <div><h1 className="text-2xl font-semibold tracking-tight">{embedded ? "My sessions" : "My events"}</h1><p className="mt-1 text-sm text-muted-foreground">{filtering ? matchingEvents.length : eventsData?.totalItems ?? 0} events in your workspace</p></div>
          <Button onClick={() => setDialogOpen(true)} className="gap-2"><Plus className="size-4" /> Create event</Button>
        </div>
        <div className="flex flex-wrap items-end gap-3 rounded-xl border bg-card p-3">
          <div className="min-w-[180px] flex-1"><Label htmlFor="event-search" className="sr-only">Search events</Label><div className="relative"><Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" /><Input id="event-search" value={search} onChange={e => { setSearch(e.target.value); setPage(1); }} placeholder="Search events..." className="pl-9" /></div></div>
          <Select value={statusFilter} onValueChange={value => { setStatusFilter(value); setPage(1); }}><SelectTrigger className="w-[150px]"><SelectValue /></SelectTrigger><SelectContent><SelectItem value="all">All statuses</SelectItem><SelectItem value="published">Published</SelectItem><SelectItem value="draft">Draft</SelectItem><SelectItem value="active">Active</SelectItem><SelectItem value="inactive">Inactive</SelectItem></SelectContent></Select>
          <div className="flex flex-wrap items-center gap-2"><Input aria-label="Created from" type="date" value={fromDate} onChange={e => { setFromDate(e.target.value); setPage(1); }} className="w-[145px]" /><span className="text-xs text-muted-foreground">to</span><Input aria-label="Created to" type="date" value={toDate} onChange={e => { setToDate(e.target.value); setPage(1); }} className="w-[145px]" /></div>
          {(search || statusFilter !== "all" || fromDate || toDate) && <Button variant="ghost" onClick={() => { setSearch(""); setStatusFilter("all"); setFromDate(""); setToDate(""); setPage(1); }}>Clear</Button>}
          <div className="ml-auto hidden gap-1 rounded-lg border p-1 lg:flex">{[1, 2, 3].map(value => <Button key={value} variant={columns === value ? "secondary" : "ghost"} size="sm" aria-label={value + " columns"} aria-pressed={columns === value} onClick={() => setColumns(value)} className="h-7 px-2">{value}</Button>)}</div>
        </div>
        {(filtering ? filteredQuery.isLoading : isLoading) ? <div className="grid gap-5 sm:grid-cols-2">{[1, 2, 3, 4].map(value => <div key={value} className="overflow-hidden rounded-2xl border bg-card"><div className="aspect-[16/8] animate-pulse bg-muted" /><div className="h-44 animate-pulse bg-muted/40" /></div>)}</div> : (filtering ? filteredQuery.isError : eventsError) ? <div className="rounded-xl border bg-card p-10 text-center"><p className="font-medium">Could not load events</p><Button variant="outline" className="mt-3" onClick={() => filtering ? filteredQuery.refetch() : refetchEvents()}>Retry</Button></div> : visibleEvents.length === 0 ? <div className="flex flex-col items-center rounded-2xl border border-dashed bg-card px-4 py-16 text-center"><Calendar className="mb-4 size-10 text-primary/70" /><h2 className="text-lg font-semibold">{filtering ? "No matching events" : "No events yet"}</h2><p className="mt-1 text-sm text-muted-foreground">{filtering ? "Try changing your filters." : "Create an event to start managing your photos."}</p>{!filtering && <Button className="mt-4" onClick={() => setDialogOpen(true)}><Plus className="mr-2 size-4" /> Create event</Button>}</div> : <>
          <div className={cn("grid gap-5", columns === 1 ? "grid-cols-1 max-w-3xl" : columns === 3 ? "grid-cols-1 md:grid-cols-2 2xl:grid-cols-3" : "grid-cols-1 md:grid-cols-2")}>
            {visibleEvents.map(event => <EventProjectCard key={event._id} event={event} workspace={workspace} onShare={() => void handleGenerateQrCode(event)} onCopy={() => { if (confirm('Duplicate "' + event.title + '" as a new event? Photos and team members will not be copied.')) duplicateMutation.mutate(event); }} copying={duplicateMutation.isPending} onDelete={() => handleDelete(event._id)} onTeam={() => setTeamEvent(event)} onEdit={() => openEditEvent(event)} onToggleActive={() => toggleActiveMutation.mutate(event._id)} onTogglePublished={() => togglePublishedMutation.mutate(event._id)} />)}
          </div>
          {totalPages > 1 && <div className="flex flex-wrap items-center justify-between gap-3 text-sm text-muted-foreground"><span>Page {page} of {totalPages}</span><div className="flex gap-2"><Button variant="outline" size="sm" disabled={page <= 1} onClick={() => setPage(p => Math.max(1, p - 1))}>Previous</Button><Button variant="outline" size="sm" disabled={page >= totalPages} onClick={() => setPage(p => p + 1)}>Next</Button></div></div>}
        </>}

        <EventTeamDialog
          eventId={teamEvent?._id || null}
          eventTitle={teamEvent?.title}
          open={Boolean(teamEvent)}
          onOpenChange={(nextOpen) => {
            if (!nextOpen) setTeamEvent(null);
          }}
        />
        <Dialog open={dialogOpen} onOpenChange={handleDialogClose}>
          <DialogContent className="max-h-[90vh] overflow-y-auto">
            <DialogHeader>
              <DialogTitle>
                {editingEvent ? "Edit Event" : "Create New Event"}
              </DialogTitle>
              <DialogDescription>
                {editingEvent
                  ? "Update event details."
                  : "Create event, then invite photographers."}
              </DialogDescription>
            </DialogHeader>
            <div className="grid gap-4 py-4">
              <div className="space-y-2">
                <Label htmlFor="title">Event Title</Label>
                <Input
                  id="title"
                  value={formData.title}
                  onChange={(event) =>
                    setFormData({ ...formData, title: event.target.value })
                  }
                  placeholder="Enter event title"
                />
              </div>
              <div className="space-y-2">
                <Label>Event Image</Label>
                <div
                  className="cursor-pointer rounded-lg border-2 border-dashed p-4 text-center transition-colors hover:bg-muted/50"
                  onClick={() => fileInputRef.current?.click()}
                >
                  {imagePreview || formData.image?.url ? (
                    <div className="relative inline-block">
                      <img
                        src={imagePreview || formData.image?.url}
                        alt="Preview"
                        className="mx-auto max-h-40 rounded"
                      />
                      <Button
                        type="button"
                        variant="destructive"
                        size="sm"
                        className="absolute right-2 top-2 h-6 w-6 p-0"
                        onClick={(event) => {
                          event.stopPropagation();
                          handleRemoveImage();
                        }}
                      >
                        <X className="h-4 w-4" />
                      </Button>
                    </div>
                  ) : (
                    <div className="py-4">
                      <Upload className="mx-auto mb-2 h-8 w-8 text-muted-foreground" />
                      <p className="text-sm text-muted-foreground">
                        Click to upload image
                      </p>
                    </div>
                  )}
                </div>
                <input
                  type="file"
                  ref={fileInputRef}
                  className="hidden"
                  accept="image/*"
                  onChange={handleImageSelect}
                />
              </div>
              <div className="space-y-2">
                <Label htmlFor="description">Description</Label>
                <Textarea
                  id="description"
                  value={formData.description}
                  onChange={(event) =>
                    setFormData({
                      ...formData,
                      description: event.target.value,
                    })
                  }
                  placeholder="Enter event description"
                  rows={3}
                />
              </div>
              <div className="flex items-center justify-between rounded-lg border p-4">
                <div className="space-y-1">
                  <Label htmlFor="autoEnhanceImages">AI image enhance</Label>
                  <p className="text-sm text-muted-foreground">
                    New uploads keep original and add enhanced copy.
                  </p>
                </div>
                <Switch
                  id="autoEnhanceImages"
                  checked={formData.autoEnhanceImages}
                  onCheckedChange={(checked) =>
                    setFormData({
                      ...formData,
                      autoEnhanceImages: checked,
                    })
                  }
                />
              </div>
              <div className="flex items-center justify-between rounded-lg border p-4">
                <div className="space-y-1">
                  <Label htmlFor="autoPublishImages">
                    Publish while shooting
                  </Label>
                  <p className="text-sm text-muted-foreground">
                    Send new uploads directly to the live gallery.
                  </p>
                </div>
                <Switch
                  id="autoPublishImages"
                  checked={formData.autoPublishImages}
                  disabled={formData.requireReview}
                  onCheckedChange={(checked) =>
                    setFormData({ ...formData, autoPublishImages: checked })
                  }
                />
              </div>
              <div className="flex items-center justify-between rounded-lg border p-4">
                <div className="space-y-1">
                  <Label htmlFor="requireReview">Review before delivery</Label>
                  <p className="text-sm text-muted-foreground">
                    Keep new photos hidden until a publisher approves them.
                  </p>
                </div>
                <Switch
                  id="requireReview"
                  checked={formData.requireReview}
                  onCheckedChange={(checked) =>
                    setFormData({
                      ...formData,
                      requireReview: checked,
                      autoPublishImages: checked
                        ? false
                        : formData.autoPublishImages,
                    })
                  }
                />
              </div>
            </div>
            <DialogFooter>
              <Button variant="outline" onClick={() => setDialogOpen(false)}>
                Cancel
              </Button>
              <Button
                onClick={handleSubmit}
                disabled={
                  !formData.title ||
                  createMutation.isPending ||
                  updateMutation.isPending
                }
              >
                {(createMutation.isPending || updateMutation.isPending) && (
                  <Loader2 className="mr-2 h-4 w-4 animate-spin" />
                )}
                {editingEvent ? "Update Event" : "Create Event"}
              </Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>

        <Dialog open={!!inviteEventId} onOpenChange={handleCloseInviteDialog}>
          <DialogContent className="max-w-2xl">
            <DialogHeader>
              <DialogTitle>Manage Photographer Invitations</DialogTitle>
              <DialogDescription>
                {selectedInviteEvent?.title || "Event"} supports unlimited
                photographer collaboration.
              </DialogDescription>
            </DialogHeader>

            {selectedInviteEvent ? (
              <div className="space-y-6">
                <PendingTeamInvitations />
                <div className="grid gap-3 md:grid-cols-3">
                  <Card>
                    <CardContent className="pt-6">
                      <p className="text-xs uppercase text-muted-foreground">
                        Team model
                      </p>
                      <p className="text-2xl font-bold">Unlimited</p>
                    </CardContent>
                  </Card>
                  <Card>
                    <CardContent className="pt-6">
                      <p className="text-xs uppercase text-muted-foreground">
                        Pending
                      </p>
                      <p className="text-2xl font-bold">
                        {selectedInviteEvent.inviteSummary.pendingInvites}
                      </p>
                    </CardContent>
                  </Card>
                  <Card>
                    <CardContent className="pt-6">
                      <p className="text-xs uppercase text-muted-foreground">
                        Accepted
                      </p>
                      <p className="text-2xl font-bold">
                        {selectedInviteEvent.inviteSummary.acceptedInvites}
                      </p>
                    </CardContent>
                  </Card>
                </div>

                <div className="space-y-3 rounded-lg border p-4">
                  <div>
                    <h3 className="font-medium">Invite photographer</h3>
                    <p className="text-sm text-muted-foreground">
                      Pending stays pending until photographer accepts.
                    </p>
                  </div>

                  {availablePhotographers.length === 0 ? (
                    <p className="text-sm text-muted-foreground">
                      No available photographer left to invite.
                    </p>
                  ) : (
                    <div className="flex flex-col gap-3 sm:flex-row">
                      <Select
                        value={selectedPhotographerId}
                        onValueChange={setSelectedPhotographerId}
                      >
                        <SelectTrigger className="sm:flex-1">
                          <SelectValue placeholder="Select photographer" />
                        </SelectTrigger>
                        <SelectContent>
                          {availablePhotographers.map((photographer) => (
                            <SelectItem
                              key={photographer._id}
                              value={photographer._id}
                            >
                              {photographer.name}
                              {photographer.email
                                ? ` - ${photographer.email}`
                                : ""}
                            </SelectItem>
                          ))}
                        </SelectContent>
                      </Select>
                      <Button
                        onClick={() => {
                          if (!selectedPhotographerId || !selectedInviteEvent) {
                            return;
                          }

                          inviteMutation.mutate({
                            eventId: selectedInviteEvent._id,
                            photographerId: selectedPhotographerId,
                          });
                        }}
                        disabled={
                          !selectedPhotographerId || inviteMutation.isPending
                        }
                      >
                        {inviteMutation.isPending && (
                          <Loader2 className="mr-2 h-4 w-4 animate-spin" />
                        )}
                        Send Invite
                      </Button>
                    </div>
                  )}
                </div>

                <div className="space-y-3">
                  <div>
                    <h3 className="font-medium">Current invitations</h3>
                    <p className="text-sm text-muted-foreground">
                      Per-event photographer status list.
                    </p>
                  </div>

                  {selectedInviteEvent.invitations.length === 0 ? (
                    <div className="rounded-lg border border-dashed p-6 text-sm text-muted-foreground">
                      No invitations yet.
                    </div>
                  ) : (
                    <div className="max-h-72 space-y-3 overflow-y-auto pr-1">
                      {selectedInviteEvent.invitations.map((invitation) => (
                        <div
                          key={invitation._id}
                          className="flex items-center justify-between rounded-lg border p-3"
                        >
                          <div>
                            <p className="font-medium">
                              {invitation.photographer?.name || "Unknown"}
                            </p>
                            <p className="text-sm text-muted-foreground">
                              {invitation.photographer?.email ||
                                invitation.photographer?.phone ||
                                invitation.photographer?.userId ||
                                "-"}
                            </p>
                          </div>
                          <div className="text-right">
                            <Badge
                              variant={
                                invitation.status === "accepted"
                                  ? "default"
                                  : "secondary"
                              }
                            >
                              {invitation.status}
                            </Badge>
                            <p className="mt-1 text-xs text-muted-foreground">
                              {new Date(
                                invitation.respondedAt || invitation.createdAt,
                              ).toLocaleDateString()}
                            </p>
                          </div>
                        </div>
                      ))}
                    </div>
                  )}
                </div>
              </div>
            ) : null}
          </DialogContent>
        </Dialog>

        <Dialog open={!!albumEvent} onOpenChange={handleCloseAlbumsDialog}>
          <DialogContent className="max-w-2xl">
            <DialogHeader>
              <DialogTitle>Collection photo sets</DialogTitle>
              <DialogDescription>
                Create photo sets for {albumEvent?.title || "this collection"}.
              </DialogDescription>
            </DialogHeader>

            <div className="space-y-6">
              <PendingTeamInvitations />
              <div className="grid gap-3 rounded-lg border p-4">
                <div>
                  <h3 className="font-medium">Create set</h3>
                  <p className="text-sm text-muted-foreground">
                    Photographers can upload directly into sets.
                  </p>
                </div>
                <div className="grid gap-3 sm:grid-cols-2">
                  <Input
                    value={albumForm.title}
                    onChange={(event) =>
                      setAlbumForm({ ...albumForm, title: event.target.value })
                    }
                    placeholder="Album title"
                  />
                  <Input
                    value={albumForm.description}
                    onChange={(event) =>
                      setAlbumForm({
                        ...albumForm,
                        description: event.target.value,
                      })
                    }
                    placeholder="Description"
                  />
                </div>
                <Button
                  onClick={createAlbum}
                  disabled={!albumForm.title.trim() || albumsLoading}
                >
                  <FolderPlus className="mr-2 h-4 w-4" />
                  Create set
                </Button>
              </div>

              {albumsLoading ? (
                <div className="flex h-24 items-center justify-center">
                  <Loader2 className="h-6 w-6 animate-spin text-muted-foreground" />
                </div>
              ) : albums.length === 0 ? (
                <div className="rounded-lg border border-dashed p-6 text-sm text-muted-foreground">
                  No sets yet.
                </div>
              ) : (
                <div className="max-h-72 space-y-3 overflow-y-auto pr-1">
                  {albums.map((album) => (
                    <div
                      key={album._id}
                      className="flex items-center justify-between rounded-lg border p-3"
                    >
                      <div>
                        <p className="font-medium">{album.title}</p>
                        <p className="text-sm text-muted-foreground">
                          {album.description || "No description"}
                        </p>
                      </div>
                      <Button
                        variant="outline"
                        size="sm"
                        onClick={() =>
                          albumEvent &&
                          (window.location.hash = "/" + workspace + "/gallery?eventId=" + encodeURIComponent(albumEvent._id) + "&albumId=" + encodeURIComponent(album._id) + (workspace === "photographer" ? "&scope=managed" : ""))
                        }
                      >
                        Open set
                      </Button>
                      <Button
                        variant="destructive"
                        size="sm"
                        onClick={() => deleteAlbum(album)}
                      >
                        Delete
                      </Button>
                    </div>
                  ))}
                </div>
              )}
            </div>
          </DialogContent>
        </Dialog>

        <Dialog
          open={!!viewEvent}
          onOpenChange={(open) => !open && setViewEvent(null)}
        >
          <DialogContent className="max-w-2xl">
            <DialogHeader>
              <DialogTitle>{viewEvent?.title}</DialogTitle>
              <DialogDescription>Event preview</DialogDescription>
            </DialogHeader>
            <div className="space-y-4">
              {viewEvent?.image?.url && (
                <div className="relative h-64 w-full overflow-hidden rounded-lg bg-muted">
                  <img
                    src={viewEvent.image.url}
                    alt={viewEvent.title}
                    className="h-full w-full object-cover"
                  />
                </div>
              )}
              {viewEvent?.description && (
                <div>
                  <h3 className="mb-2 font-semibold">Description</h3>
                  <p className="text-muted-foreground">
                    {viewEvent.description}
                  </p>
                </div>
              )}
              <div className="flex gap-2">
                <Badge variant={viewEvent?.isActive ? "default" : "secondary"}>
                  {viewEvent?.isActive ? "Active" : "Inactive"}
                </Badge>
                <Badge
                  variant={viewEvent?.isPublished ? "outline" : "destructive"}
                >
                  {viewEvent?.isPublished ? "Published" : "Draft"}
                </Badge>
                {viewEvent?.autoEnhanceImages && (
                  <Badge variant="secondary">
                    <Sparkles className="mr-1 h-3 w-3" />
                    AI Enhance
                  </Badge>
                )}
              </div>

              <div>
                <h3 className="mb-2 font-semibold">Photographers</h3>
                {viewEvent?.invitations?.length ? (
                  <div className="space-y-2">
                    {viewEvent.invitations.map((invitation) => (
                      <div
                        key={invitation._id}
                        className="flex items-center justify-between rounded-lg border p-3"
                      >
                        <div>
                          <p className="font-medium">
                            {invitation.photographer?.name || "Unknown"}
                          </p>
                          <p className="text-sm text-muted-foreground">
                            {invitation.photographer?.email ||
                              invitation.photographer?.phone ||
                              "-"}
                          </p>
                        </div>
                        <Badge
                          variant={
                            invitation.status === "accepted"
                              ? "default"
                              : "secondary"
                          }
                        >
                          {invitation.status}
                        </Badge>
                      </div>
                    ))}
                  </div>
                ) : (
                  <p className="text-sm text-muted-foreground">
                    No photographer invited yet.
                  </p>
                )}
              </div>
            </div>
            <DialogFooter>
              <Button variant="outline" onClick={() => setViewEvent(null)}>
                Close
              </Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>

        <Dialog open={!!qrEvent} onOpenChange={handleCloseQrDialog}>
          <DialogContent className="max-h-[92vh] max-w-5xl overflow-y-auto">
            <DialogHeader>
              <DialogTitle className="flex items-center gap-2 text-xl">
                <QrCode className="h-5 w-5" /> Share {qrEvent?.title}
              </DialogTitle>
              <DialogDescription>
                Use the session QR for a street/mini-session gallery, or the
                face QR so guests can build a reusable personal profile from 2-5
                selfies.
              </DialogDescription>
            </DialogHeader>
            <div className="grid gap-5 md:grid-cols-2">
              <Card>
                <CardHeader>
                  <CardTitle className="text-base">
                    Quick session gallery QR
                  </CardTitle>
                  <CardDescription>
                    Scan to see every published photo from this session. The
                    gallery keeps updating on web and in the mobile app.
                  </CardDescription>
                </CardHeader>
                <CardContent className="space-y-3">
                  <div className="flex min-h-64 items-center justify-center rounded-lg border bg-white p-4">
                    {qrDataUrl ? (
                      <img
                        src={qrDataUrl}
                        alt="Session gallery QR"
                        className="h-56 w-56"
                      />
                    ) : (
                      <Loader2 className="h-8 w-8 animate-spin text-muted-foreground" />
                    )}
                  </div>
                  <div className="rounded-xl border bg-muted/30 p-3 text-xs text-muted-foreground">
                    Guests can view published images according to the event’s privacy and access settings.
                  </div>
                  <div className="grid gap-2 sm:grid-cols-2">
                    <Button variant="outline" onClick={() => void handleCopyQrLink("session")} disabled={!qrPayload}>
                      <Copy className="mr-2 h-4 w-4" /> Copy link
                    </Button>
                    <Button onClick={() => handleDownloadQrCode("session")} disabled={!qrDataUrl}>
                      <Download className="mr-2 h-4 w-4" /> Download QR
                    </Button>
                  </div>
                </CardContent>
              </Card>
              <Card>
                <CardHeader>
                  <CardTitle className="text-base">
                    Global face delivery QR
                  </CardTitle>
                  <CardDescription>
                    Guest takes 2-5 selfies, adds email + WhatsApp, then
                    matching photos from enabled events can be delivered
                    automatically.
                  </CardDescription>
                </CardHeader>
                <CardContent className="space-y-3">
                  <div className="flex min-h-64 items-center justify-center rounded-lg border bg-white p-4">
                    {faceQrDataUrl ? (
                      <img
                        src={faceQrDataUrl}
                        alt="Global face delivery QR"
                        className="h-56 w-56"
                      />
                    ) : (
                      <Loader2 className="h-8 w-8 animate-spin text-muted-foreground" />
                    )}
                  </div>
                  <div className="rounded-xl border bg-muted/30 p-3 text-xs text-muted-foreground">
                    Reusable identity: 2-5 selfies + email + WhatsApp. Future matches can reach the guest automatically when the event allows it.
                  </div>
                  <div className="grid gap-2 sm:grid-cols-2">
                    <Button variant="outline" onClick={() => void handleCopyQrLink("face")} disabled={!faceQrPayload}>
                      <Copy className="mr-2 h-4 w-4" /> Copy link
                    </Button>
                    <Button onClick={() => handleDownloadQrCode("face")} disabled={!faceQrDataUrl}>
                      <Download className="mr-2 h-4 w-4" /> Download QR
                    </Button>
                  </div>
                </CardContent>
              </Card>
            </div>
            <div className="rounded-xl border bg-muted/30 p-3 text-sm text-muted-foreground">
              Face delivery requires face search to be enabled in Delivery & Privacy. Sharing does not change your event settings.
              Email/WhatsApp auto-delivery remains controlled by the event owner
              under Delivery & Privacy.
            </div>
            <DialogFooter className="gap-2 sm:justify-between">
              <Button
                variant="outline"
                onClick={() =>
                  qrEvent &&
                  window.open(getPublicGalleryUrl(qrEvent._id), "_blank")
                }
              >
                <ExternalLink className="mr-2 h-4 w-4" /> Open session gallery
              </Button>
              <Button
                variant="outline"
                onClick={() =>
                  qrEvent &&
                  (window.location.hash = `#/${workspace}/event/${qrEvent._id}/${workspace === "photographer" ? "manage" : "experience"}`)
                }
              >
                <ShieldCheck className="mr-2 h-4 w-4" /> Delivery & Privacy
              </Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>
      </div>
    </Layout>
  );
}
