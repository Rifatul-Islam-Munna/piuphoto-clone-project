import { defaultMarketingPages } from "./marketing-pages.defaults";

export const defaultWebsiteSettings = {
  key: 'website',
  marketingPages: defaultMarketingPages,
  site: {
    title: 'airpix',
    logoUrl: '',
  },
  navbar: {
    menuItems: [{"label":{"en":"Features","gr":"Χαρακτηριστικά"},"href":"/features"},{"label":{"en":"Solutions","gr":"Λύσεις"},"href":"/solutions"},{"label":{"en":"Book a Shoot","gr":"Κράτηση φωτογράφισης"},"href":"/book-a-shoot"},{"label":{"en":"AI Magic","gr":"AI Magic"},"href":"/ai-magic"},{"label":{"en":"API","gr":"API"},"href":"/api"},{"label":{"en":"Shooting Partner","gr":"Συνεργάτες φωτογράφοι"},"href":"/shooting-partner"},{"label":{"en":"Pricing","gr":"Τιμές"},"href":"/pricing"},{"label":{"en":"Try our event","gr":"Δοκιμή εκδήλωσης"},"href":"/try-event"},{"label":{"en":"Connect & Transfer","gr":"Σύνδεση και μεταφορά"},"href":"/connect"},{"label":{"en":"Case Studies","gr":"Μελέτες περιπτώσεων"},"href":"/case-studies"}],
    loginLabel: { en: 'Login', gr: 'Συνδεση' },
    dashboardLabel: { en: 'Dashboard', gr: 'Πινακας' },
    profileLabel: { en: 'Profile', gr: 'Προφιλ' },
    logoutLabel: { en: 'Logout', gr: 'Αποσυνδεση' },
  },
  hero: {
    titleSuffix: { en: 'Photos Can Fly', gr: 'Οι φωτογραφιες μπορουν να πεταξουν' },
    description: {
      en: 'An event live streaming photos solution to let photographers & guests enjoy photos as easy as ABC',
      gr: 'Λυση ζωντανης μεταδοσης φωτογραφιων για εκδηλωσεις, ωστε φωτογραφοι και καλεσμενοι να απολαμβανουν φωτογραφιες πανευκολα',
    },
    appStoreText: { en: 'Download on App Store', gr: 'Ληψη στο App Store' },
    playStoreText: { en: 'Get it on Google Play', gr: 'Ληψη στο Google Play' },
  },
  productShowcase: {
    imageUrl: '',
  },
  featuresGrid: {
    items: [
      {
        icon: '📱',
        variant: 'yellow',
        title: { en: 'Real-Time Photo Transfer', gr: 'Μεταφορα φωτογραφιων σε πραγματικο χρονο' },
        description: { en: 'Photos fly from camera to phone instantly', gr: 'Οι φωτογραφιες πετουν απο καμερα σε κινητο αμεσα' },
      },
      {
        icon: '⚡',
        variant: 'blue',
        title: { en: 'Lightning Fast', gr: 'Αστραπιαια ταχυτητα' },
        description: { en: 'Upload speeds optimized for events', gr: 'Ταχυτητες ανεβασματος βελτιστοποιημενες για εκδηλωσεις' },
      },
      {
        icon: '🎯',
        variant: 'purple',
        title: { en: 'Event-Based Sorting', gr: 'Ταξινομηση ανα εκδηλωση' },
        description: { en: 'Organize photos by event automatically', gr: 'Οργανωστε φωτογραφιες ανα εκδηλωση αυτοματα' },
      },
      {
        icon: '🔒',
        variant: 'pink',
        title: { en: 'Secure & Private', gr: 'Ασφαλες και ιδιωτικο' },
        description: { en: 'Enterprise-grade security for your photos', gr: 'Ασφαλεια επιπεδου enterprise για τις φωτογραφιες σας' },
      },
    ],
  },
  flyPhotos: {
    heading: { en: 'Fly Your Photos Everywhere', gr: 'Στειλτε τις φωτογραφιες σας παντου' },
    description: {
      en: 'From camera to phone to social media - share your moments instantly',
      gr: 'Απο την καμερα στο κινητο και στα social media - μοιραστειτε τις στιγμες σας αμεσα',
    },
    cameraImageUrl: '',
    phoneImageUrl: '',
  },
  eventStreaming: {
    heading: {
      en: 'Instant Event Streaming and Photo Organization',
      gr: 'Αμεση μεταδοση εκδηλωσης και οργανωση φωτογραφιων',
    },
    chips: [
      { en: 'AI Selection', gr: 'Επιλογη AI' },
      { en: 'AI Beautify', gr: 'Βελτιωση AI' },
    ],
    ctaLabel: { en: 'Get Started', gr: 'Ξεκινηστε' },
    phoneImageUrl: '',
    features: [
      { en: 'AI-powered photo selection and curation', gr: 'Επιλογη και επιμελεια φωτογραφιων με AI' },
      { en: 'Automatic enhancement and beautification', gr: 'Αυτοματη βελτιωση και ομορφυνση' },
      { en: 'Real-time streaming to all guests', gr: 'Ζωντανη μεταδοση σε ολους τους καλεσμενους' },
      { en: 'Instant social media sharing', gr: 'Αμεσο διαμοιρασμο στα social media' },
      { en: 'Cloud backup for all photos', gr: 'Cloud backup για ολες τις φωτογραφιες' },
    ],
  },
  apiSection: {
    heading: { en: 'API Integration for Every Company', gr: 'Ενσωματωση API για καθε εταιρεια' },
    description: {
      en: 'Seamlessly integrate airpix into your existing workflow',
      gr: 'Ενσωματωστε το airpix ομαλα στην υπαρχουσα ροη εργασιας σας',
    },
    cardTitle: {
      en: 'Integrate airpix in your product or website with ease',
      gr: 'Ενσωματωστε το airpix στο προϊον ή στην ιστοσελιδα σας ευκολα',
    },
    imageUrl: '',
    features: [
      { en: 'Simple REST API with comprehensive documentation', gr: 'Απλο REST API με πληρη τεκμηριωση' },
      { en: 'Real-time webhooks for instant updates', gr: 'Realtime webhooks για αμεσες ενημερωσεις' },
      { en: 'SDKs for all major platforms', gr: 'SDKs για ολες τις βασικες πλατφορμες' },
      { en: '99.9% uptime SLA guarantee', gr: 'Εγγυηση SLA 99.9% uptime' },
    ],
  },
  connectionSection: {
    heading: { en: 'Plug & Play or Go Wireless', gr: 'Συνδεστε αμεσα ή ασυρματα' },
    description: {
      en: 'Connect your camera to your phone in seconds - wired or wireless',
      gr: 'Συνδεστε την καμερα σας με το κινητο σε δευτερολεπτα - ενσυρματα ή ασυρματα',
    },
    wiredTitle: { en: 'Wired (OTG Cable)', gr: 'Ενσυρματα (καλωδιο OTG)' },
    wiredDescription: {
      en: 'Connect directly with an OTG cable for the fastest, most reliable transfer speeds',
      gr: 'Συνδεθειτε απευθειας με καλωδιο OTG για την πιο γρηγορη και αξιοπιστη μεταφορα',
    },
    wirelessTitle: { en: 'Wireless (FTP)', gr: 'Ασυρματα (FTP)' },
    wirelessDescription: {
      en: 'Go cable-free with FTP connection for ultimate flexibility during events',
      gr: 'Χωρις καλωδια με συνδεση FTP για μεγιστη ευελιξια στις εκδηλωσεις',
    },
    ctaLabel: { en: 'Get Started', gr: 'Ξεκινηστε' },
    imageUrl: '',
  },
  trustedBrands: {
    heading: { en: 'Trusted by Top Brands', gr: 'Εμπιστοσυνη απο κορυφαια brands' },
    brands: [
      'Canon', 'Nikon', 'Sony', 'Adobe', 'Capture One', 'Lightroom',
      'DJI', 'GoPro', 'Leica', 'Fujifilm', 'Olympus', 'Panasonic',
      'Hasselblad', 'Phase One', 'Sigma', 'Tamron', 'Profoto', 'Godox',
      'Peak Design', 'Think Tank', 'Lowepro', 'Manfrotto', 'SanDisk', 'Lexar',
    ],
  },
  caseStudy: {
    imageUrl: '',
    quote: {
      en: 'airpix transformed how we deliver wedding photos. Guests can now see and share their photos in real-time, creating an unforgettable experience. Our client satisfaction has never been higher.',
      gr: 'Το airpix μεταμορφωσε τον τροπο που παραδιδουμε φωτογραφιες γαμου. Οι καλεσμενοι μπορουν τωρα να βλεπουν και να μοιραζονται φωτογραφιες σε πραγματικο χρονο, δημιουργωντας αξέχαστη εμπειρια. Η ικανοποιηση των πελατων μας δεν ηταν ποτε υψηλοτερη.',
    },
    name: 'Sarah Chen',
    title: { en: 'Lead Photographer', gr: 'Επικεφαλης φωτογραφος' },
    company: { en: 'Eternal Moments Photography', gr: 'Eternal Moments Photography' },
  },
  newsroom: {
    heading: { en: 'Newsroom', gr: 'Νεα' },
    description: { en: 'Stay updated with the latest from airpix', gr: 'Μεινετε ενημερωμενοι με τα νεα του airpix' },
    readMoreLabel: { en: 'Read more', gr: 'Διαβαστε περισσοτερα' },
    items: [
      {
        date: 'Jan 15, 2026',
        imageUrl: '',
        title: {
          en: 'airpix Launches AI-Powered Photo Selection Feature',
          gr: 'Το airpix λανσαρει δυνατοτητα επιλογης φωτογραφιων με AI',
        },
        excerpt: {
          en: 'Our new AI technology automatically selects the best photos from your event, saving photographers hours of manual curation work.',
          gr: 'Η νεα μας τεχνολογια AI επιλεγει αυτοματα τις καλυτερες φωτογραφιες της εκδηλωσης σας, εξοικονομωντας ωρες χειροκινητης επιμελειας.',
        },
      },
      {
        date: 'Dec 28, 2025',
        imageUrl: '',
        title: {
          en: 'How Event Photographers Are Embracing Real-Time Streaming',
          gr: 'Πως οι φωτογραφοι εκδηλωσεων υιοθετουν το realtime streaming',
        },
        excerpt: {
          en: 'A deep dive into the growing trend of instant photo delivery at weddings, corporate events, and concerts.',
          gr: 'Μια βαθια ματια στην αυξανομενη ταση αμεσης παραδοσης φωτογραφιων σε γαμους, εταιρικες εκδηλωσεις και συναυλιες.',
        },
      },
      {
        date: 'Dec 10, 2025',
        imageUrl: '',
        title: {
          en: 'airpix Partners with Major Camera Manufacturers',
          gr: 'Το airpix συνεργαζεται με μεγαλους κατασκευαστες καμερων',
        },
        excerpt: {
          en: 'New partnerships enable seamless integration with Canon, Nikon, and Sony cameras for enhanced workflow efficiency.',
          gr: 'Νεες συνεργασιες επιτρεπουν ομαλη ενσωματωση με καμερες Canon, Nikon και Sony για ακομη καλυτερη ροη εργασιας.',
        },
      },
    ],
  },
  finalCta: {
    heading: { en: 'What are you waiting for?', gr: 'Τι περιμενετε;' },
    description: { en: 'Download now for an excellent experience', gr: 'Κατεβαστε τωρα για εξαιρετικη εμπειρια' },
    appStoreText: { en: 'Download on App Store', gr: 'Ληψη στο App Store' },
    playStoreText: { en: 'Get it on Google Play', gr: 'Ληψη στο Google Play' },
  },
  footer: {
    description: {
      en: 'The event live streaming photos solution that lets photographers & guests enjoy photos instantly.',
      gr: 'Η λυση ζωντανης μεταδοσης φωτογραφιων εκδηλωσεων που επιτρεπει σε φωτογραφους και καλεσμενους να απολαμβανουν φωτογραφιες αμεσα.',
    },
    featuresHeading: { en: 'Features', gr: 'Δυνατοτητες' },
    companyHeading: { en: 'Company', gr: 'Εταιρεια' },
    contactHeading: { en: 'Contact', gr: 'Επικοινωνια' },
    copyrightText: { en: '© 2026 airpix. All rights reserved.', gr: '© 2026 airpix. Ολα τα δικαιωματα διατηρουνται.' },
    featuresLinks: [
      { label: { en: 'Real-Time Transfer', gr: 'Realtime μεταφορα' }, href: '#' },
      { label: { en: 'AI Selection', gr: 'Επιλογη AI' }, href: '#' },
      { label: { en: 'Cloud Storage', gr: 'Cloud αποθηκευση' }, href: '#' },
      { label: { en: 'API Access', gr: 'Προσβαση API' }, href: '#' },
      { label: { en: 'Integrations', gr: 'Ενσωματωσεις' }, href: '#' },
    ],
    companyLinks: [
      { label: { en: 'About Us', gr: 'Σχετικα με εμας' }, href: '#' },
      { label: { en: 'Careers', gr: 'Καριερα' }, href: '#' },
      { label: { en: 'Press', gr: 'Τυπος' }, href: '#' },
      { label: { en: 'Blog', gr: 'Blog' }, href: '#' },
      { label: { en: 'Contact', gr: 'Επικοινωνια' }, href: '#' },
    ],
    contactLinks: [
      { label: { en: 'support@airpix.app', gr: 'support@airpix.app' }, href: 'mailto:support@airpix.app' },
      { label: { en: '+1 (888) 123-4567', gr: '+1 (888) 123-4567' }, href: 'tel:+18881234567' },
      { label: { en: 'San Francisco, CA', gr: 'San Francisco, CA' }, href: '#' },
    ],
    legalLinks: [
      { label: { en: 'Terms and Conditions', gr: 'Οροι και προϋποθεσεις' }, href: '/terms-and-conditions' },
      { label: { en: 'Privacy Policy', gr: 'Πολιτικη απορρητου' }, href: '/privacy-policy' },
      { label: { en: 'Cookie Policy', gr: 'Πολιτικη cookies' }, href: '#' },
    ],
  },
  policy: {
    privacyPolicy: [
      {
        en: 'We collect account, usage, and uploaded content data needed to operate airpix services.',
        gr: 'Συλλεγουμε στοιχεια λογαριασμου, χρησης και ανεβασμενου περιεχομενου που απαιτουνται για τη λειτουργια του airpix.',
      },
      {
        en: 'We use your data to deliver photo streaming, account access, billing, support, and security.',
        gr: 'Χρησιμοποιουμε τα δεδομενα σας για photo streaming, προσβαση λογαριασμου, χρεωση, υποστηριξη και ασφαλεια.',
      },
      {
        en: 'We do not sell personal information. We may share data with infrastructure, payment, and storage providers only as needed to run the service.',
        gr: 'Δεν πουλαμε προσωπικα δεδομενα. Ενδεχεται να μοιραζομαστε δεδομενα με παροχους υποδομης, πληρωμων και αποθηκευσης μονο οπου απαιτειται για τη λειτουργια της υπηρεσιας.',
      },
    ],
    termsAndConditions: [
      {
        en: 'By using airpix, you agree to use the service lawfully and only for content you own or are authorized to manage.',
        gr: 'Χρησιμοποιωντας το airpix, συμφωνειτε να χρησιμοποιειτε την υπηρεσια νομιμα και μονο για περιεχομενο που κατεχετε ή εχετε αδεια να διαχειριζεστε.',
      },
      {
        en: 'You are responsible for account security, uploaded content, and activity performed through your account.',
        gr: 'Ειστε υπευθυνοι για την ασφαλεια του λογαριασμου, το ανεβασμενο περιεχομενο και καθε ενεργεια που γινεται μεσω του λογαριασμου σας.',
      },
      {
        en: 'We may suspend or terminate access for abuse, illegal activity, non-payment, or violations of platform rules.',
        gr: 'Μπορουμε να αναστειλουμε ή να τερματισουμε την προσβαση για καταχρηση, παρανομη δραστηριοτητα, μη πληρωμη ή παραβιαση των κανονων της πλατφορμας.',
      },
    ],
  },
};
