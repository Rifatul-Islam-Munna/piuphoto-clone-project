import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { ArrowDownToLine, ArrowRight, Camera, Check, ChevronRight, Clock3, ImageIcon, Images, Sparkles, Zap } from "lucide-react";
import Navbar from "@/components/landing/Navbar";
import Footer from "@/components/landing/Footer";
import PricingSection from "@/components/landing/PricingSection";
import BeforeAfter from "@/components/landing/BeforeAfter";
import { useSiteSettings } from "@/components/landing/site-settings-context";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/utils";
import { defaultMarketingPages, marketingPageLabels, marketingText, safeMarketingAction, safeMediaUrl, type MarketingAction, type MarketingComparison, type MarketingItem, type MarketingMedia, type MarketingPageKey, type MarketingSection } from "@/lib/marketing-pages";

export function MarketingStatusTag({ status }: { status: MarketingItem["status"] }) {
  if (status === "available") return null;
  return <span className={cn("inline-flex w-fit items-center gap-1 rounded-full px-2 py-0.5 text-[11px] font-medium", status === "upcoming" ? "bg-primary/10 text-primary" : "bg-muted text-muted-foreground")} title={status === "configured" ? "Requires supported plan and service configuration" : "Not launched yet"}>
    {status === "upcoming" ? <Clock3 className="size-3" /> : null}{status === "upcoming" ? "Coming soon" : "Requires setup"}
  </span>;
}

function ActionButton({ action, secondary = false, className }: { action: MarketingAction; secondary?: boolean; className?: string }) {
  const { language } = useSiteSettings();
  const label = marketingText(action.label, language), href = safeMarketingAction(action.href);
  if (!label || !href) return null;
  return <Button asChild variant={secondary ? "outline" : "default"} size="lg" className={cn("h-12 gap-2 rounded-lg px-5", className)}>
    {href.startsWith("/") ? <Link to={href}>{label}{!secondary && <ArrowRight className="size-4" />}</Link> : <a href={href} target="_blank" rel="noreferrer">{label}{!secondary && <ArrowRight className="size-4" />}</a>}
  </Button>;
}

export function MarketingMediaView({ media, eager = false, className }: { media: MarketingMedia; eager?: boolean; className?: string }) {
  const { language } = useSiteSettings();
  const video = safeMediaUrl(media?.videoUrl), img = safeMediaUrl(media?.imageUrl), poster = safeMediaUrl(media?.posterUrl) || img;
  const alt = marketingText(media?.alt, language);
  const fit = media?.fit === "contain" || (!media?.fit && img.endsWith(".png")) ? "object-contain bg-card" : "object-cover";
  return <div className={cn("relative isolate min-w-0 overflow-hidden rounded-2xl border bg-muted", className)}>
    {video ? <video key={video} src={video} poster={poster || undefined} controls playsInline preload="metadata" aria-label={alt || "Page video"} className="aspect-[16/10] w-full bg-black object-contain" /> :
      img ? <img src={img} alt={alt} loading={eager ? "eager" : "lazy"} decoding="async" className={cn("aspect-[16/10] w-full", fit)} /> :
        <div className="flex aspect-[16/10] flex-col items-center justify-center gap-2 text-sm text-muted-foreground"><ImageIcon className="size-10 text-primary/50" />Media coming soon</div>}
  </div>;
}
function FeatureList({ items, grid = false }: { items: MarketingItem[]; grid?: boolean }) {
  const { language } = useSiteSettings();
  if (!items?.length) return null;
  return <ul className={cn("grid gap-4", grid && "sm:grid-cols-2")}>
    {items.map(item => <li key={item.id} className="flex gap-3">
      <div className={cn("mt-0.5 flex size-8 shrink-0 items-center justify-center rounded-lg", item.status === "upcoming" ? "bg-muted text-muted-foreground" : "bg-primary/10 text-primary")}>{item.status === "upcoming" ? <Clock3 className="size-4" /> : <Check className="size-4" strokeWidth={2.5} />}</div>
      <div className="min-w-0 space-y-1"><div className="flex flex-wrap items-center gap-2"><h3 className="text-sm font-semibold sm:text-base">{marketingText(item.title, language)}</h3><MarketingStatusTag status={item.status} /></div><p className="text-sm leading-relaxed text-muted-foreground">{marketingText(item.description, language)}</p></div>
    </li>)}
  </ul>;
}

export function ComparisonGallery({ comparisons }: { comparisons: MarketingComparison[] }) {
  const { language } = useSiteSettings();
  const [selectedId, setSelectedId] = useState(comparisons[0]?.id);
  const selected = comparisons.find(c => c.id === selectedId) || comparisons[0];
  if (!selected) return <div className="rounded-2xl border border-dashed p-12 text-center text-muted-foreground">Comparison previews coming soon</div>;
  return <div className="min-w-0 space-y-4">
    <BeforeAfter key={selected.id + selected.beforeUrl + selected.afterUrl} before={selected.beforeUrl} after={selected.afterUrl} alt={marketingText(selected.alt, language) || marketingText(selected.label, language)} illustrative={selected.demo} />
    <div role="group" aria-label="Retouch comparison options" className="flex flex-wrap gap-2">
      {comparisons.map(c => <button key={c.id} type="button" aria-pressed={selected.id === c.id} onClick={() => setSelectedId(c.id)} className={cn("rounded-full border px-4 py-2 text-xs font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary focus-visible:ring-offset-2", selected.id === c.id ? "border-primary bg-primary text-primary-foreground" : "border-border bg-card text-foreground hover:border-primary/50 hover:text-primary")}>{marketingText(c.label, language)}</button>)}
    </div>
    <div className="flex flex-wrap items-center gap-2 text-sm"><strong>{marketingText(selected.label, language)}</strong><MarketingStatusTag status={selected.status} /></div>
    <p className="text-sm leading-relaxed text-muted-foreground">{marketingText(selected.description, language)}</p>
  </div>;
}

const stepIcons = [Camera, Zap, Sparkles, Images, ArrowDownToLine];
function SectionContent({ section, index, pageKey }: { section: MarketingSection; index: number; pageKey: MarketingPageKey }) {
  const { language } = useSiteSettings();
  const title = marketingText(section.title, language), description = marketingText(section.description, language), detail = marketingText(section.detail, language);
  const isSolutions = pageKey === "solutions";
  const heading = <div className="space-y-3"><h2 className="text-3xl font-bold leading-[1.12] tracking-tight sm:text-[2.25rem]">{title}</h2>{description && <p className="max-w-xl text-base leading-relaxed text-muted-foreground sm:text-lg">{description}</p>}</div>;
  return <section id={section.id} className={cn("scroll-mt-28 border-t border-border/60 py-14 sm:py-20 lg:py-24", index % 2 ? "bg-background" : "bg-card")}>
    <div className="container-custom">
      {section.layout === "steps" ? <>
        <div className="mx-auto mb-10 max-w-2xl text-center"><h2 className="text-3xl font-bold sm:text-4xl">{title}</h2><p className="mx-auto mt-3 max-w-xl text-muted-foreground">{description}</p></div>
        <div className="grid gap-3 sm:grid-cols-2 lg:flex lg:items-stretch">{section.items.map((item, i) => {
          const Icon = stepIcons[i % stepIcons.length];
          return <div key={item.id} className="relative flex flex-1 flex-col gap-3 rounded-xl border bg-background p-5"><div className="flex items-center justify-between"><span className="flex size-11 items-center justify-center rounded-xl bg-primary/10 text-primary"><Icon className="size-5" /></span><span className="text-sm font-semibold tabular-nums text-primary/80">{String(i+1).padStart(2,"0")}</span></div><h3 className="font-semibold">{marketingText(item.title, language)}</h3><MarketingStatusTag status={item.status} /><p className="text-sm leading-relaxed text-muted-foreground">{marketingText(item.description, language)}</p>{i < section.items.length-1 && <ChevronRight className="absolute -right-3 top-1/2 z-10 hidden size-5 -translate-y-1/2 rounded-full bg-card text-primary lg:block" />}</div>
        })}</div>
        {(section.media.imageUrl || section.media.videoUrl) && <MarketingMediaView media={section.media} className="mx-auto mt-8 max-w-3xl" />}
      </> : section.layout === "cards" ? <>
        <div className="mx-auto mb-9 max-w-2xl text-center">{heading}</div>
        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">{section.items.map(item => <div key={item.id} className="rounded-xl border bg-background p-6"><div className="mb-4 flex items-center gap-3"><span className="rounded-lg bg-primary/10 p-2 text-primary">{item.status === "upcoming" ? <Clock3 className="size-5" /> : <Check className="size-5" />}</span><MarketingStatusTag status={item.status} /></div><h3 className="text-lg font-semibold">{marketingText(item.title, language)}</h3><p className="mt-2 text-sm leading-relaxed text-muted-foreground">{marketingText(item.description, language)}</p></div>)}</div>
        {(section.media.imageUrl || section.media.videoUrl) && <MarketingMediaView media={section.media} className="mx-auto mt-8 max-w-3xl" />}
      </> : <div className="grid items-center gap-10 lg:grid-cols-2 lg:gap-16">
        <div className={cn("min-w-0", index % 2 === 0 ? "lg:order-2" : "lg:order-1")}>
          {section.layout === "comparison" ? <><ComparisonGallery comparisons={section.comparisons} />{(section.media.imageUrl || section.media.videoUrl) && <MarketingMediaView media={section.media} className="mt-5" />}</> : <MarketingMediaView media={section.media} />}
        </div>
        <div className={cn("min-w-0 space-y-7", index % 2 === 0 ? "lg:order-1" : "lg:order-2")}>{heading}
          <FeatureList items={section.items} grid={isSolutions} />
          {detail && <p className="rounded-lg border-l-2 border-primary bg-primary/5 px-4 py-3 text-sm leading-relaxed text-muted-foreground">{detail}</p>}
          {isSolutions && <div className="flex flex-wrap gap-3"><Button asChild className="gap-2"><Link to="/register">Get started <ArrowRight className="size-4" /></Link></Button><Button variant="outline" asChild><Link to="/api">Explore API</Link></Button></div>}
          {section.id === "ai" && pageKey === "features" && <Button variant="outline" asChild><Link to="/ai-magic">Explore AI Magic <ArrowRight className="ml-2 size-4" /></Link></Button>}
        </div>
      </div>}
    </div>
  </section>;
}

export default function MarketingPage({ pageKey }: { pageKey: MarketingPageKey }) {
  const { settings, language } = useSiteSettings();
  const page = settings.marketingPages?.[pageKey] || defaultMarketingPages[pageKey];
  const title = marketingText(page.title, language), description = marketingText(page.description, language), eyebrow = marketingText(page.eyebrow, language);
  const hasHeroMedia = Boolean(safeMediaUrl(page.hero?.videoUrl) || safeMediaUrl(page.hero?.imageUrl));
  useEffect(() => { window.scrollTo({ top: 0, behavior: "auto" }); document.title = marketingPageLabels[pageKey] + " | " + settings.site.title; }, [pageKey, settings.site.title]);
  return <div className="min-h-screen bg-background">
    <Navbar />
    <main className="pt-16 lg:pt-20">
      <section className="relative overflow-hidden bg-gradient-to-br from-background via-card to-primary/10 py-16 sm:py-20 lg:py-24">
        <div className={cn("container-custom grid items-center gap-10", hasHeroMedia ? "lg:grid-cols-[1fr_1fr] lg:gap-16" : "max-w-4xl text-center")}>
          <div className={cn("space-y-6", !hasHeroMedia && "mx-auto max-w-3xl")}>
            {eyebrow && <p className="text-sm font-semibold uppercase tracking-[.13em] text-primary">{eyebrow}</p>}
            <h1 className="text-4xl font-bold leading-[1.06] tracking-[-.04em] sm:text-5xl lg:text-[3.6rem]">{title}</h1>
            <p className="max-w-xl text-lg leading-relaxed text-muted-foreground sm:text-xl" style={!hasHeroMedia ? {marginInline:"auto"} : undefined}>{description}</p>
            <div className={cn("flex flex-wrap gap-3", !hasHeroMedia && "justify-center")}><ActionButton action={page.primary} /><ActionButton action={page.secondary} secondary /></div>
          </div>
          {hasHeroMedia && <div className="min-w-0"><MarketingMediaView media={page.hero} eager className="rounded-3xl border-primary/15" />
            {pageKey === "solutions" && !page.hero.videoUrl && <div className="mt-3 grid grid-cols-3 gap-3">{page.sections.filter(s => s.media.imageUrl && !s.media.videoUrl).slice(0, 3).map(s => <button key={s.id} type="button" onClick={() => document.getElementById(s.id)?.scrollIntoView({behavior:"smooth",block:"start"})} className="group min-w-0 overflow-hidden rounded-xl border bg-card"><img src={safeMediaUrl(s.media.imageUrl)} alt={marketingText(s.media.alt, language)} className="aspect-[16/10] w-full object-cover transition-opacity group-hover:opacity-80" /><span className="block truncate px-2 py-1.5 text-center text-[11px] font-medium">{marketingText(s.title, language)}</span></button>)}</div>}
          </div>}
        </div>
      </section>
      {page.sections.length > 1 && <nav aria-label="On this page" className="border-y bg-card"><div className="container-custom flex gap-1 overflow-x-auto py-2 lg:flex-wrap lg:overflow-visible">{page.sections.map(section => <button key={section.id} type="button" onClick={() => document.getElementById(section.id)?.scrollIntoView({behavior:"smooth",block:"start"})} className="shrink-0 rounded-lg px-3 py-2 text-sm font-medium text-muted-foreground transition-colors hover:bg-primary/10 hover:text-primary">{marketingText(section.title, language)}</button>)}</div></nav>}
      {pageKey === "pricing" && <PricingSection />}
      {page.sections.map((section, i) => <SectionContent key={pageKey + section.id} section={section} index={i} pageKey={pageKey} />)}
      {marketingText(page.ctaTitle, language) && <section className="bg-dark-section py-14 text-white sm:py-20"><div className="container-custom flex flex-col items-start justify-between gap-7 md:flex-row md:items-center"><div className="max-w-2xl"><h2 className="text-3xl font-bold text-white sm:text-4xl">{marketingText(page.ctaTitle, language)}</h2><p className="mt-3 text-white/70">{marketingText(page.ctaDescription, language)}</p></div><div className="flex shrink-0 flex-wrap gap-3"><ActionButton action={page.primary} /><Button asChild variant="outline" size="lg" className="h-12 bg-transparent text-white hover:bg-white/10 hover:text-white"><Link to="/features">View features</Link></Button></div></div></section>}
    </main>
    <Footer />
  </div>;
}
