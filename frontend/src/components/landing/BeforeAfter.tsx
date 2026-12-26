import { useId, useState } from "react";
import { ChevronsLeftRight, Images } from "lucide-react";
import { cn } from "@/lib/utils";
import { safeMediaUrl } from "@/lib/marketing-pages";

type Props = { before: string; after: string; alt: string; illustrative?: boolean; className?: string };

export default function BeforeAfter({ before, after, alt, illustrative, className }: Props) {
  const [position, setPosition] = useState(50);
  const labelId = useId();
  const original = safeMediaUrl(before), enhanced = safeMediaUrl(after);
  if (!original || !enhanced) {
    return <div className={cn("flex aspect-[3/2] flex-col items-center justify-center gap-3 rounded-2xl border border-dashed bg-muted/60 px-6 text-center text-muted-foreground", className)}>
      <Images className="size-9 text-primary/60" /><span className="text-sm">Comparison preview coming soon</span>
    </div>;
  }
  const sample = illustrative && original === enhanced;
  return <figure className={cn("min-w-0", className)}>
    <div className="relative isolate aspect-[3/2] w-full overflow-hidden rounded-2xl border bg-muted select-none focus-within:ring-2 focus-within:ring-primary focus-within:ring-offset-2">
      <img src={enhanced} alt={alt + " - after"} draggable={false} className="absolute inset-0 size-full object-cover" />
      <img src={original} alt={alt + " - before"} draggable={false} className={cn("absolute inset-0 size-full object-cover", sample && "brightness-[.72] saturate-[.65]")} style={{ clipPath: "inset(0 " + (100 - position) + "% 0 0)" }} />
      <span className="pointer-events-none absolute left-3 top-3 z-10 rounded-md bg-black/65 px-2.5 py-1 text-xs font-semibold text-white">Before</span>
      <span className="pointer-events-none absolute right-3 top-3 z-10 rounded-md bg-primary px-2.5 py-1 text-xs font-semibold text-primary-foreground">After</span>
      <div className="pointer-events-none absolute inset-y-0 z-10 w-0.5 -translate-x-1/2 bg-white" style={{ left: position + "%" }}>
        <div className="absolute left-1/2 top-1/2 flex size-11 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full border border-white bg-card text-primary"><ChevronsLeftRight className="size-6" aria-hidden="true" /></div>
      </div>
      <input aria-labelledby={labelId} aria-valuetext={position + '% before'} type="range" min={0} max={100} step={1} value={position} onChange={e => setPosition(Number(e.target.value))} className="marketing-compare-range absolute inset-0 z-20 h-full w-full cursor-ew-resize opacity-0 focus:opacity-[.01]" />
      <span id={labelId} className="sr-only">Compare before and after images</span>
    </div>
    <figcaption className="mt-2 flex flex-wrap items-center justify-between gap-1 text-xs text-muted-foreground"><span>Drag the divider to compare.</span>{illustrative && <span>Illustrative preview, not an Airpix processing result.</span>}</figcaption>
  </figure>;
}
