export const featureMapping = {
  "photo.upload": "Photo Upload",
  "photo.gallery": "Photo Gallery",
  "photo.download": "Photo Download",
  "photo.share": "Photo Sharing",
  "photo.qr": "QR Code Generation",
  "photo.aiRetouch": "AI Retouch",
  "photo.editor": "Mobile Photo Editor (filters, color, crop & creative tools)",
  "photo.editor.ai": "Mobile Photo Editor - AI Beauty & Group Photo",
  "custom.enhancer": "Custom AI Enhancer Prompt",
  "event.create": "Create Events",
  "event.live": "Live Album",
  "event.realtime": "Real-time Photo Sync",
};

export const limitMapping = {
  "credit": "Plan Credits",
  "photos.monthly": "Monthly Photo Upload Limit",
  "events.active": "Max Active Events",
  "photographers.max": "Maximum Photographers",
  "albums.categories": "Categories Per Album",
  "storage.gb": "PiuCloud Storage (GB)",
  "notifications.email": "Email deliveries included",
  "notifications.whatsapp": "WhatsApp deliveries included",
};

export function getFeatureDescription(key: string): string {
  return featureMapping[key as keyof typeof featureMapping] || key;
}

export function getLimitDescription(key: string): string {
  return limitMapping[key as keyof typeof limitMapping] || key;
}

export type FeatureKey = keyof typeof featureMapping;
export type LimitKey = keyof typeof limitMapping;

