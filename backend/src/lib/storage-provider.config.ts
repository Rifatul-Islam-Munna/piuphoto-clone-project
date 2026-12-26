export type StorageProvider = 'r2' | 's3' | 'bunny';

export interface StorageProviderConfigInput {
  provider?: string;
  endpoint: string;
  region?: string;
  forcePathStyle?: string;
}

export interface StorageProviderSettings {
  provider: StorageProvider;
  region: string;
  forcePathStyle: boolean;
  requestChecksumCalculation?: 'WHEN_REQUIRED';
}

function parseBoolean(value: string | undefined, fallback: boolean) {
  if (value === undefined || value.trim() === '') return fallback;
  const normalized = value.trim().toLowerCase();
  if (['1', 'true', 'yes', 'on'].includes(normalized)) return true;
  if (['0', 'false', 'no', 'off'].includes(normalized)) return false;
  throw new Error('STORAGE_FORCE_PATH_STYLE must be true or false');
}

/**
 * Resolves provider-specific AWS SDK settings while keeping application
 * storage operations provider-neutral. An omitted provider preserves existing
 * deployments by detecting Cloudflare R2, otherwise using generic S3.
 */
export function resolveStorageProviderConfig(
  input: StorageProviderConfigInput,
): StorageProviderSettings {
  const endpoint = new URL(input.endpoint);
  const hostname = endpoint.hostname.toLowerCase();
  const inferredProvider: StorageProvider = hostname.endsWith(
    '.r2.cloudflarestorage.com',
  )
    ? 'r2'
    : 's3';
  const rawProvider = String(input.provider ?? '').trim().toLowerCase();
  const provider = (rawProvider || inferredProvider) as StorageProvider;

  if (!['r2', 's3', 'bunny'].includes(provider)) {
    throw new Error(
      `Unsupported STORAGE_PROVIDER '${rawProvider}'. Use r2, s3, or bunny.`,
    );
  }

  if (
    provider === 'r2' &&
    !hostname.endsWith('.r2.cloudflarestorage.com')
  ) {
    throw new Error(
      'STORAGE_PROVIDER=r2 requires a Cloudflare R2 S3 endpoint (*.r2.cloudflarestorage.com).',
    );
  }

  const bunnyRegion = hostname.match(
    /^([a-z0-9]+)-s3\.storage\.bunnycdn\.com$/,
  )?.[1];

  if (
    provider === 's3' &&
    (hostname.endsWith('.r2.cloudflarestorage.com') ||
      hostname.endsWith('.storage.bunnycdn.com'))
  ) {
    throw new Error(
      'This endpoint belongs to Cloudflare R2 or Bunny Storage. Set STORAGE_PROVIDER to r2 or bunny.',
    );
  }

  if (provider === 'bunny' && !bunnyRegion) {
    throw new Error(
      'STORAGE_PROVIDER=bunny requires a regional Bunny S3 endpoint such as https://de-s3.storage.bunnycdn.com.',
    );
  }

  const configuredRegion = String(input.region ?? '').trim();
  const awsRegionFromEndpoint = hostname.match(
    /^s3[.-]([a-z0-9-]+)\.amazonaws\.com$/,
  )?.[1];
  if (provider === 'r2' && configuredRegion && configuredRegion !== 'auto') {
    throw new Error('STORAGE_REGION must be auto for Cloudflare R2.');
  }
  if (provider === 's3' && configuredRegion === 'auto') {
    throw new Error('STORAGE_REGION must be an actual S3 region, not auto.');
  }
  if (
    provider === 'bunny' &&
    configuredRegion &&
    configuredRegion !== bunnyRegion
  ) {
    throw new Error(
      `STORAGE_REGION '${configuredRegion}' does not match the Bunny endpoint region '${bunnyRegion}'.`,
    );
  }

  const region =
    configuredRegion ||
    (provider === 'r2'
      ? 'auto'
      : provider === 'bunny'
        ? bunnyRegion!
        : awsRegionFromEndpoint || 'us-east-1');

  // Path-style addressing is shared with the Imagor S3-compatible route.
  const forcePathStyle = parseBoolean(input.forcePathStyle, true);
  if (!forcePathStyle) {
    throw new Error(
      'STORAGE_FORCE_PATH_STYLE=false is not supported; storage requests use path-style S3 addressing.',
    );
  }

  return {
    provider,
    region,
    forcePathStyle,
    ...(provider === 'bunny'
      ? { requestChecksumCalculation: 'WHEN_REQUIRED' as const }
      : {}),
  };
}
