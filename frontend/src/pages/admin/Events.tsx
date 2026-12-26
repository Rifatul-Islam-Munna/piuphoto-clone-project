import { UploadFileAxios } from "@/lib/direct-upload";
import { useEffect, useRef, useState } from "react";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { Calendar, Loader2, Search, Plus, Upload, X } from "lucide-react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { useSearchParams } from "react-router-dom";
import AdminEventCard from "./AdminEventCard";
import AdminLayout from "./AdminLayout";
import { DeleteRequestAxios, PatchRequestAxios, PostRequestAxios } from "@/api-hooks/api-hooks";
import { useQueryWrapper } from "@/api-hooks/react-query-wrapper";

type EventType = {
  _id: string;
  title: string;
  description?: string;
  image?: { url?: string };
  isPublished: boolean;
  isActive: boolean;
  createdAt: string;
  userId?: {
    _id?: string;
    name?: string;
    email?: string;
  };
};

type EventsResponse = {
  data: EventType[];
  page: number;
  limit: number;
  totalItems: number;
  totalPages: number;
  hasNextPage: boolean;
  hasPreviousPage: boolean;
};

type UserOption = {
  _id: string;
  name: string;
  email: string;
};

type UsersResponse = {
  data: UserOption[];
};

type EventFormData = {
  title: string;
  description: string;
  userId: string;
  image?: { url?: string };
};

const defaultFormData: EventFormData = {
  title: "",
  description: "",
  userId: "",
};

export default function Events() {
  const queryClient = useQueryClient();
  const fileInputRef = useRef<HTMLInputElement>(null);
  const [params, setParams] = useSearchParams();
  const [dialogOpen, setDialogOpen] = useState(params.get("create") === "1");
  const [formData, setFormData] = useState<EventFormData>(()=>({...defaultFormData,userId:params.get("userId")||""}));
  useEffect(()=>{if(params.get("create")==="1"){setDialogOpen(true);if(params.get("userId"))setFormData(current=>({...current,userId:params.get("userId")!}));const next=new URLSearchParams(params);next.delete("create");next.delete("userId");setParams(next,{replace:true});}},[params,setParams]);
  const [imageFile, setImageFile] = useState<File | null>(null);
  const [imagePreview, setImagePreview] = useState<string | null>(null);
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState("");
  const [activeFilter, setActiveFilter] = useState(params.get("active")==="true"?"true":"all");
  const [publishedFilter, setPublishedFilter] = useState("all");
  const [userSearch,setUserSearch]=useState("");
  const filters=new URLSearchParams({page:String(page),limit:"10",isActive:activeFilter,isPublished:publishedFilter});
  if(search.trim()) filters.set("query",Array.from(search.trim()).map(ch=>[46,42,43,63,94,36,40,41,124,91,93,92].includes(ch.charCodeAt(0))?String.fromCharCode(92)+ch:ch).join(""));

  const eventsQuery = useQueryWrapper<EventsResponse>(
    ["admin-events", page, search, activeFilter, publishedFilter],
    "/event/get-all?"+filters.toString(),
    { withToken: true, withCredentials: true },
  );

  const usersQuery = useQueryWrapper<UsersResponse>(
    ["admin-users-for-events",userSearch],
    "/user/get-all-admin?limit=100&isActive=all"+(userSearch.trim()?"&query="+encodeURIComponent(userSearch.trim()):""),
    { withToken: true, withCredentials: true, enabled:dialogOpen },
  );

  const selectedUserQuery=useQueryWrapper<UserOption>(["admin-event-user",formData.userId],"/user/get-user-profile-admin?id="+encodeURIComponent(formData.userId),{withToken:true,withCredentials:true,enabled:dialogOpen&&!!formData.userId});
  const refreshEvents = async () => {
    await queryClient.invalidateQueries({ queryKey: ["admin-events"] });
  };

  const uploadImage = async (file: File) => {
    const [response, error] = await UploadFileAxios(file, true);

    if (error || !response) {
      throw new Error(error?.message || "Image upload failed");
    }

    return response.url;
  };

  const createEventMutation = useMutation({
    mutationFn: async (data: EventFormData) => {
      let image = data.image;

      if (imageFile) {
        const url = await uploadImage(imageFile);
        image = { url };
      }

      const [response, error] = await PostRequestAxios<EventType>(
        "/event",
        {
          title: data.title,
          description: data.description,
          userId: data.userId,
          ...(image ? { image } : {}),
        },
        { withToken: true, withCredentials: true },
      );

      if (error || !response) {
        throw new Error(error?.message || "Failed to create event");
      }

      return response;
    },
    onSuccess: async () => {
      toast.success("Event created");
      setDialogOpen(false);
      setFormData(defaultFormData);
      setImageFile(null);
      setImagePreview(null);
      await refreshEvents();
    },
    onError: (error: Error) => {
      toast.error(error.message || "Failed to create event");
    },
  });

  const deleteEventMutation = useMutation({
    mutationFn: async (id: string) => {
      const [response, error] = await DeleteRequestAxios<EventType>(`/event/delete?id=${id}`, {
        withToken: true,
        withCredentials: true,
      });

      if (error || !response) {
        throw new Error(error?.message || "Failed to delete event");
      }

      return response;
    },
    onSuccess: async () => {
      toast.success("Event deleted");
      await refreshEvents();
    },
    onError: (error: Error) => {
      toast.error(error.message || "Failed to delete event");
    },
  });

  const toggleActiveMutation = useMutation({
    mutationFn: async (id: string) => {
      const [response, error] = await PatchRequestAxios<EventType>(`/event/toggle-active?id=${id}`, {}, {
        withToken: true,
        withCredentials: true,
      });

      if (error || !response) {
        throw new Error(error?.message || "Failed to toggle active");
      }

      return response;
    },
    onSuccess: refreshEvents,
    onError: (error: Error) => toast.error(error.message),
  });

  const togglePublishedMutation = useMutation({
    mutationFn: async (id: string) => {
      const [response, error] = await PatchRequestAxios<EventType>(`/event/toggle-published?id=${id}`, {}, {
        withToken: true,
        withCredentials: true,
      });

      if (error || !response) {
        throw new Error(error?.message || "Failed to toggle published");
      }

      return response;
    },
    onSuccess: refreshEvents,
    onError: (error: Error) => toast.error(error.message),
  });

  const handleImageSelect = (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    if (!file) return;

    setImageFile(file);
    const reader = new FileReader();
    reader.onloadend = () => setImagePreview(reader.result as string);
    reader.readAsDataURL(file);
  };

  const clearImage = () => {
    setImageFile(null);
    setImagePreview(null);
    if (fileInputRef.current) fileInputRef.current.value = "";
  };

  const events = eventsQuery.data?.data || [];
  const users = Array.from(new Map([...(usersQuery.data?.data||[]),...(selectedUserQuery.data?[selectedUserQuery.data]:[])].map(user=>[user._id,user])).values());
  const loading = eventsQuery.isLoading;
  useEffect(()=>{if(eventsQuery.data && page>Math.max(1,eventsQuery.data.totalPages))setPage(Math.max(1,eventsQuery.data.totalPages));},[eventsQuery.data,page]);

  return (
    <AdminLayout>
      <div className="space-y-6">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div><h1 className="text-2xl font-semibold tracking-tight">Events</h1><p className="mt-1 text-sm text-muted-foreground">{eventsQuery.data?.totalItems ?? 0} matching events</p></div>
          <Button onClick={() => setDialogOpen(true)}><Plus className="mr-2 size-4"/> Create event</Button>
        </div>
        <div className="flex flex-wrap items-center gap-3 rounded-xl border bg-card p-3">
          <div className="relative min-w-[180px] flex-1"><Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground"/><Input aria-label="Search events" value={search} onChange={(e)=>{setSearch(e.target.value);setPage(1);}} placeholder="Search event names or descriptions" className="pl-9"/></div>
          <Select value={activeFilter} onValueChange={(value)=>{setActiveFilter(value);setPage(1);}}><SelectTrigger className="w-[135px]"><SelectValue/></SelectTrigger><SelectContent><SelectItem value="all">All activity</SelectItem><SelectItem value="true">Active</SelectItem><SelectItem value="false">Inactive</SelectItem></SelectContent></Select>
          <Select value={publishedFilter} onValueChange={(value)=>{setPublishedFilter(value);setPage(1);}}><SelectTrigger className="w-[150px]"><SelectValue/></SelectTrigger><SelectContent><SelectItem value="all">All publication</SelectItem><SelectItem value="true">Published</SelectItem><SelectItem value="false">Draft</SelectItem></SelectContent></Select>
          {(search||activeFilter!=="all"||publishedFilter!=="all")&&<Button size="sm" variant="ghost" onClick={()=>{setSearch("");setActiveFilter("all");setPublishedFilter("all");setPage(1);}}>Clear</Button>}
        </div>
        {loading ? <div className="grid gap-4 md:grid-cols-2">{[1,2,3,4].map(n=><div key={n} className="overflow-hidden rounded-2xl border bg-card"><div className="aspect-[16/7] animate-pulse bg-muted"/><div className="h-36 animate-pulse bg-muted/40"/></div>)}</div> : eventsQuery.isError ? <div className="rounded-xl border bg-card p-10 text-center"><p>Could not load events.</p><Button variant="outline" className="mt-3" onClick={()=>eventsQuery.refetch()}>Retry</Button></div> : !events.length ? <div className="rounded-2xl border border-dashed bg-card p-12 text-center"><Calendar className="mx-auto mb-3 size-10 text-primary"/><h2 className="font-semibold">No matching events</h2><p className="text-sm text-muted-foreground">Try changing filters or create an event.</p></div> : <div className="grid gap-5 md:grid-cols-2">
          {events.map(event=><AdminEventCard key={event._id} event={event} busy={toggleActiveMutation.isPending||togglePublishedMutation.isPending||deleteEventMutation.isPending} onActive={()=>toggleActiveMutation.mutate(event._id)} onPublish={()=>togglePublishedMutation.mutate(event._id)} onDelete={()=>{if(confirm("Permanently delete "+event.title+"? This cannot be undone."))deleteEventMutation.mutate(event._id);}}/>)}
        </div>}
        {!!eventsQuery.data && eventsQuery.data.totalPages>1&&<div className="flex flex-wrap items-center justify-between gap-2"><span className="text-sm text-muted-foreground">Page {eventsQuery.data.page} of {eventsQuery.data.totalPages}</span><div className="flex gap-2"><Button size="sm" variant="outline" disabled={!eventsQuery.data.hasPreviousPage} onClick={()=>setPage(p=>Math.max(1,p-1))}>Previous</Button><Button size="sm" variant="outline" disabled={!eventsQuery.data.hasNextPage} onClick={()=>setPage(p=>p+1)}>Next</Button></div></div>}

        <Dialog open={dialogOpen} onOpenChange={setDialogOpen}>
          <DialogContent className="max-h-[90vh] overflow-y-auto">
            <DialogHeader>
              <DialogTitle>Create Event</DialogTitle>
              <DialogDescription>Create event for any user.</DialogDescription>
            </DialogHeader>
            <div className="grid gap-4 py-4">
              <div className="space-y-2">
                <Label>User</Label>
                <Input placeholder="Search users by name" aria-label="Search event owner" value={userSearch} onChange={e=>setUserSearch(e.target.value)}/>
                {usersQuery.isFetching&&<p className="text-xs text-muted-foreground">Searching users…</p>}
                <Select value={formData.userId} onValueChange={(value) => setFormData({ ...formData, userId: value })}>
                  <SelectTrigger>
                    <SelectValue placeholder="Select user" />
                  </SelectTrigger>
                  <SelectContent>
                    {users.map((user) => (
                      <SelectItem key={user._id} value={user._id}>
                        {user.name} - {user.email}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </div>
              <div className="space-y-2">
                <Label>Event Title</Label>
                <Input
                  value={formData.title}
                  onChange={(event) => setFormData({ ...formData, title: event.target.value })}
                  placeholder="Event title"
                />
              </div>
              <div className="space-y-2">
                <Label>Image</Label>
                <div
                  className="cursor-pointer rounded-lg border-2 border-dashed p-4 text-center hover:bg-muted/50"
                  onClick={() => fileInputRef.current?.click()}
                >
                  {imagePreview ? (
                    <div className="relative inline-block">
                      <img src={imagePreview} alt="Preview" className="mx-auto max-h-40 rounded" />
                      <Button
                        type="button"
                        variant="destructive"
                        size="sm"
                        className="absolute right-2 top-2 h-6 w-6 p-0"
                        onClick={(event) => {
                          event.stopPropagation();
                          clearImage();
                        }}
                      >
                        <X className="h-4 w-4" />
                      </Button>
                    </div>
                  ) : (
                    <div className="py-4">
                      <Upload className="mx-auto mb-2 h-8 w-8 text-muted-foreground" />
                      <p className="text-sm text-muted-foreground">Click to upload image</p>
                    </div>
                  )}
                </div>
                <input ref={fileInputRef} type="file" className="hidden" accept="image/*" onChange={handleImageSelect} />
              </div>
              <div className="space-y-2">
                <Label>Description</Label>
                <Textarea
                  value={formData.description}
                  onChange={(event) => setFormData({ ...formData, description: event.target.value })}
                  placeholder="Description"
                />
              </div>
            </div>
            <DialogFooter>
              <Button variant="outline" onClick={() => setDialogOpen(false)}>
                Cancel
              </Button>
              <Button
                onClick={() => createEventMutation.mutate(formData)}
                disabled={!formData.userId || !formData.title || createEventMutation.isPending}
              >
                {createEventMutation.isPending && <Loader2 className="mr-2 h-4 w-4 animate-spin" />}
                Create
              </Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>

      </div>
    </AdminLayout>
  );
}

