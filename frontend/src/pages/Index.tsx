import { useEffect } from "react";
import Navbar from "@/components/landing/Navbar";
import HeroSection from "@/components/landing/HeroSection";
import ProductShowcase from "@/components/landing/ProductShowcase";
import FeaturesGrid from "@/components/landing/FeaturesGrid";
import FlyPhotosSection from "@/components/landing/FlyPhotosSection";
import EventStreamingSection from "@/components/landing/EventStreamingSection";
import APISection from "@/components/landing/APISection";
import ConnectionSection from "@/components/landing/ConnectionSection";
import { Link } from "react-router-dom";
import { Button } from "@/components/ui/button";
import { ArrowRight } from "lucide-react";
import TrustedBySection from "@/components/landing/TrustedBySection";
import CaseStudySection from "@/components/landing/CaseStudySection";
import NewsroomSection from "@/components/landing/NewsroomSection";
import FinalCTASection from "@/components/landing/FinalCTASection";
import Footer from "@/components/landing/Footer";
import { useSearchParams } from "react-router-dom";

const Index = () => {
  const [searchParams, setSearchParams] = useSearchParams();

  useEffect(() => {
    const section = searchParams.get("section");
    if (!section) return;

    const element = document.getElementById(section);
    if (!element) return;

    const timer = window.setTimeout(() => {
      element.scrollIntoView({ behavior: "smooth", block: "start" });
      const nextParams = new URLSearchParams(searchParams);
      nextParams.delete("section");
      setSearchParams(nextParams, { replace: true });
    }, 80);

    return () => window.clearTimeout(timer);
  }, [searchParams, setSearchParams]);

  return (
    <div className="min-h-screen">
      <Navbar />
      <main>
        <HeroSection />
        <ProductShowcase />
        <FeaturesGrid />
        <FlyPhotosSection />
        <EventStreamingSection />
        <APISection />
        <ConnectionSection />
        <section id="pricing" className="section-padding bg-card"><div className="container-custom flex flex-col items-center gap-4 text-center"><h2 className="text-3xl font-bold">Plans for your photography workflow</h2><p className="max-w-lg text-muted-foreground">Compare current subscription plans and credit packages on our dedicated pricing page.</p><Button asChild><Link to="/pricing" className="gap-2">View pricing <ArrowRight className="size-4" /></Link></Button></div></section>
        <TrustedBySection />
        <CaseStudySection />
        <NewsroomSection />
        <FinalCTASection />
      </main>
      <Footer />
    </div>
  );
};

export default Index;
