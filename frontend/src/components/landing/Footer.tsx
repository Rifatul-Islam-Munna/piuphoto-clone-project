import { Link } from "react-router-dom";
import type { ReactNode } from "react";
import { useSiteSettings } from "./site-settings-context";
import type { LocalizedLink } from "@/lib/site-settings";

function FooterLink({ href, children, className }: { href: string; children: ReactNode; className: string }) {
  if (href.startsWith("/") && !href.startsWith("//")) return <Link to={href} className={className}>{children}</Link>;
  if (href.startsWith("#") && href !== "#") return <Link to={"/?section=" + encodeURIComponent(href.slice(1))} className={className}>{children}</Link>;
  if (/^(https?:\/\/|mailto:|tel:)/i.test(href)) return <a href={href} className={className}>{children}</a>;
  return <span className={className}>{children}</span>;
}
const unique = (links: LocalizedLink[]) => links.filter((link, i) => Boolean(link.href && link.href !== "#") && links.findIndex(row => row.href === link.href) === i);
const Footer = () => {
  const { settings, t } = useSiteSettings();
  const features = unique([...settings.footer.featuresLinks, ...settings.navbar.menuItems]);
  const company = unique(settings.footer.companyLinks);
  const legal = unique(settings.footer.legalLinks);
  const contact = settings.footer.contactLinks;
  const linkClass = "block break-words text-white/65 text-sm transition-colors hover:text-white";
  return <footer className="border-t border-white/10 bg-dark-section px-6 py-12 text-white sm:py-16">
    <div className="container-custom">
      <div className="grid gap-10 sm:grid-cols-2 lg:grid-cols-[1fr_1.65fr_1fr]">
        <div><Link to="/" className="mb-4 flex items-center gap-2.5"><img src={settings.site.logoUrl || "/aipix-icon.jpg"} alt={settings.site.title} className="size-9 rounded-lg bg-white object-contain p-0.5" /><span className="text-xl font-bold">{settings.site.title}</span></Link><p className="max-w-xs text-sm leading-relaxed text-white/65">{t(settings.footer.description)}</p></div>
        <div><h4 className="mb-4 font-semibold">{t(settings.footer.featuresHeading)}</h4><ul className="grid grid-cols-2 gap-x-5 gap-y-3">{features.map(link => <li key={link.href}><FooterLink href={link.href} className={linkClass}>{t(link.label)}</FooterLink></li>)}</ul></div>
        <div className="space-y-7">{company.length > 0 && <div><h4 className="mb-3 font-semibold">{t(settings.footer.companyHeading)}</h4><ul className="space-y-2">{company.map(link => <li key={link.href}><FooterLink href={link.href} className={linkClass}>{t(link.label)}</FooterLink></li>)}</ul></div>}{contact.length > 0 && <div><h4 className="mb-3 font-semibold">{t(settings.footer.contactHeading)}</h4><ul className="space-y-2">{contact.map((link,i) => <li key={link.href+i}><FooterLink href={link.href} className={linkClass}>{t(link.label)}</FooterLink></li>)}</ul></div>}</div>
      </div>
      <div className="mt-10 flex flex-col items-start justify-between gap-4 border-t border-white/10 pt-6 text-sm sm:flex-row sm:items-center"><p className="text-white/50">{t(settings.footer.copyrightText).replace(/Â©/g,"©")}</p><div className="flex flex-wrap gap-x-5 gap-y-2">{legal.map(link => <FooterLink key={link.href} href={link.href} className="text-white/60 text-sm hover:text-white">{t(link.label)}</FooterLink>)}</div></div>
    </div>
  </footer>;
};
export default Footer;
