import { useState } from "react";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { toast } from "sonner";
import { DeleteRequestAxios } from "@/api-hooks/api-hooks";

export function useDeleteGalleryPhotos(onDeleted: (ids: string[]) => void) {
  const client = useQueryClient();
  const [targets, setTargets] = useState<string[]>([]);
  const deletion = useMutation({
    mutationFn: async (ids: string[]) => {
      const deleted: string[] = [];
      const failed: string[] = [];
      // Limit concurrency rather than flooding the API with an entire collection.
      for (let i = 0; i < ids.length; i += 4) {
        await Promise.all(ids.slice(i, i + 4).map(async (id) => {
          try {
            const [response, error] = await DeleteRequestAxios<{ message: string }>(
              "/eventImage/delete?id=" + encodeURIComponent(id),
              { withToken: true, withCredentials: true },
            );
            if (error || !response) failed.push(error?.message || "Delete failed");
            else deleted.push(id);
          } catch (error) {
            failed.push(error instanceof Error ? error.message : "Delete failed");
          }
        }));
      }
      return { deleted, failed };
    },
    onSuccess: ({ deleted, failed }) => {
      setTargets([]);
      if (deleted.length) {
        onDeleted(deleted);
        toast.success(deleted.length + (deleted.length === 1 ? " item deleted" : " items deleted"));
      }
      if (failed.length) toast.error(failed.length + " item(s) could not be deleted: " + failed[0]);
      for (const key of ["phase2-gallery-images", "user-gallery-images", "phase2-gallery-albums", "phase2-enhancement-jobs", "retouch-jobs"]) {
        void client.invalidateQueries({ queryKey: [key] });
      }
    },
    onError: (error: Error) => toast.error(error.message),
  });
  return {
    count: targets.length,
    pending: deletion.isPending,
    request: (ids: string[]) => { if (!deletion.isPending) setTargets([...new Set(ids)]); },
    close: () => { if (!deletion.isPending) setTargets([]); },
    confirm: () => { if (targets.length && !deletion.isPending) deletion.mutate(targets); },
  };
}