import {
  type CreateBucketCommandInput,
  CreateBucketCommand,
  DeleteObjectCommand,
  GetObjectCommand,
  HeadBucketCommand,
  PutBucketPolicyCommand,
  PutObjectCommand,
  S3Client,
} from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import {
  HttpException,
  HttpStatus,
  Injectable,
  Logger,
  OnModuleDestroy,
  OnModuleInit,
  StreamableFile,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { createReadStream } from 'fs';
import { stat } from 'fs/promises';
import { createHmac, randomUUID, timingSafeEqual } from 'crypto';
import { extname } from 'path';
import { Readable } from 'stream';
import { MAX_RECOVERY_BYTES, normalizeJpeg } from './jpeg-recovery';
import {
  resolveStorageProviderConfig,
  type StorageProvider,
} from './storage-provider.config';
import { MAX_UPLOAD_SIZE, PresignUploadDto } from '../image/dto/presign-upload.dto';

@Injectable()
export class MinioService implements OnModuleInit, OnModuleDestroy {
  private logger = new Logger(MinioService.name);

  constructor(private configService: ConfigService) {}

  private s3: S3Client;
  private bucketName: string;
  private publicUrl: string;
  private urlSecret: string;
  private endpointUrl: string;
  private storageProvider: StorageProvider | 'minio' = 'minio';
  private storageRegion = 'us-east-1';

  async onModuleInit() {
    const storageUrl = this.configService.get<string>('STORAGE_S3_URL')?.trim();
    const isCloudStorage = Boolean(storageUrl);
    const endpoint = new URL(
      storageUrl || this.configService.getOrThrow<string>('MINIO_URL'),
    );
    if (
      !['http:', 'https:'].includes(endpoint.protocol) ||
      endpoint.username ||
      endpoint.password ||
      endpoint.search ||
      endpoint.hash
    ) {
      throw new Error(
        'Storage endpoint must be an HTTP(S) URL without credentials, query, or fragment.',
      );
    }

    const bucketInUrl = decodeURIComponent(
      endpoint.pathname.replace(/^\/+|\/+$/g, ''),
    );
    const configuredBucket =
      this.configService.get<string>('BUCKET')?.trim() ||
      this.configService.get<string>('STORAGE_BUCKET_NAME')?.trim() ||
      this.configService.get<string>('STORAGE_PRIVATE_BUCKET')?.trim();
    this.bucketName = isCloudStorage
      ? configuredBucket || bucketInUrl
      : this.configService.get<string>('MINIO_BUCKET_NAME')?.trim() ||
        'piuphoto-public-bucket';
    if (!this.bucketName || this.bucketName.includes('/')) {
      throw new Error(
        'Set BUCKET, STORAGE_BUCKET_NAME, STORAGE_PRIVATE_BUCKET or include one bucket in STORAGE_S3_URL.',
      );
    }

    const accessKeyId = this.configService.getOrThrow<string>(
      isCloudStorage ? 'STORAGE_ACCESS_KEY' : 'MINIO_ACCESS_KEY',
    );
    const secretAccessKey = this.configService.getOrThrow<string>(
      isCloudStorage ? 'STORAGE_SECRET_KEY' : 'MINIO_SECRET_KEY',
    );
    if (!accessKeyId.trim() || !secretAccessKey.trim()) {
      throw new Error('Storage access key and secret key must not be empty.');
    }

    const providerSettings = isCloudStorage
      ? resolveStorageProviderConfig({
          provider: this.configService.get<string>('STORAGE_PROVIDER'),
          endpoint: endpoint.origin,
          region: this.configService.get<string>('STORAGE_REGION')?.trim(),
          forcePathStyle: this.configService.get<string>(
            'STORAGE_FORCE_PATH_STYLE',
          ),
        })
      : undefined;
    this.storageProvider = providerSettings?.provider ?? 'minio';
    this.storageRegion =
      providerSettings?.region ||
      this.configService.get<string>('MINIO_REGION')?.trim() ||
      'us-east-1';
    this.endpointUrl = endpoint.origin;

    if (this.storageProvider === 'bunny') {
      const bunnyZoneName = bucketInUrl || this.bucketName;
      if (
        this.bucketName !== bunnyZoneName ||
        accessKeyId.trim() !== bunnyZoneName
      ) {
        throw new Error(
          'For Bunny Storage, STORAGE_ACCESS_KEY must equal the zone name in STORAGE_S3_URL, and the configured bucket must match it.',
        );
      }
    }

    this.urlSecret =
      this.configService.get<string>('STORAGE_URL_SECRET') || secretAccessKey;
    const explicitPublicUrl =
      this.configService.get<string>('STORAGE_PUBLIC_URL')?.trim() || '';
    this.publicUrl = isCloudStorage
      ? explicitPublicUrl.replace(/\/+$/, '')
      : `${endpoint.origin}/${this.bucketName}`;
    if (this.publicUrl) {
      const publicEndpoint = new URL(this.publicUrl);
      const invalidPublicUrl =
        !['http:', 'https:'].includes(publicEndpoint.protocol) ||
        publicEndpoint.username ||
        publicEndpoint.password ||
        publicEndpoint.search ||
        publicEndpoint.hash;
      const isPrivateR2Endpoint =
        this.storageProvider === 'r2' &&
        publicEndpoint.hostname.endsWith('.r2.cloudflarestorage.com');
      const isPrivateBunnyEndpoint =
        this.storageProvider === 'bunny' &&
        (publicEndpoint.hostname.endsWith('.storage.bunnycdn.com') ||
          publicEndpoint.host === endpoint.host);
      if (invalidPublicUrl || isPrivateR2Endpoint || isPrivateBunnyEndpoint) {
        throw new Error(
          'STORAGE_PUBLIC_URL must be a public HTTP(S) delivery URL, not the private storage API endpoint.',
        );
      }
      if (
        this.storageProvider === 'bunny' &&
        publicEndpoint.protocol !== 'https:'
      ) {
        throw new Error('Bunny STORAGE_PUBLIC_URL must use HTTPS.');
      }
    }

    this.s3 = new S3Client({
      region: this.storageRegion,
      endpoint: this.endpointUrl,
      credentials: {
        accessKeyId,
        secretAccessKey,
      },
      forcePathStyle: providerSettings?.forcePathStyle ?? true,
      // Avoid optional streaming checksum headers unsupported by S3-compatible stores.
      requestChecksumCalculation: 'WHEN_REQUIRED',
      responseChecksumValidation: 'WHEN_REQUIRED',
    });

    // Bunny zones are created in the Bunny dashboard and do not support
    // bucket creation, HEAD bucket checks, or bucket policies through S3.
    if (this.storageProvider !== 'bunny') {
      await this.createBucketIfNotExists(this.bucketName);
      // R2 public access is configured through its public domain, not a bucket policy.
      if (this.storageProvider !== 'r2') {
        await this.makeBucketPublic(this.bucketName);
      }
    }

    const providerName =
      this.storageProvider === 'r2'
        ? 'Cloudflare R2'
        : this.storageProvider === 'bunny'
          ? 'Bunny Storage'
          : this.storageProvider === 's3'
            ? 'S3-compatible'
            : 'MinIO';
    this.logger.log(
      `${providerName} storage ready (${this.bucketName}, region ${this.storageRegion}).`,
    );
  }

  onModuleDestroy() {
    this.s3?.destroy();
  }

  async createBucketIfNotExists(bucketName: string) {
    if (this.storageProvider === 'bunny') return;

    try {
      await this.s3.send(new HeadBucketCommand({ Bucket: bucketName }));
      return;
    } catch (error: any) {
      if (error?.$metadata?.httpStatusCode !== 404 && !['NoSuchBucket', 'NotFound'].includes(error?.name)) {
        throw error;
      }
    }

    const createBucketInput: CreateBucketCommandInput = { Bucket: bucketName };
    const endpointHost = new URL(this.endpointUrl).hostname;
    if (
      this.storageProvider === 's3' &&
      endpointHost.endsWith('.amazonaws.com') &&
      this.storageRegion !== 'us-east-1'
    ) {
      createBucketInput.CreateBucketConfiguration = {
        LocationConstraint: this.storageRegion as NonNullable<
          CreateBucketCommandInput['CreateBucketConfiguration']
        >['LocationConstraint'],
      };
    }

    try {
      await this.s3.send(new CreateBucketCommand(createBucketInput));
      this.logger.log(`Bucket '${bucketName}' created.`);
    } catch (err: any) {
      if (err?.name === 'BucketAlreadyOwnedByYou' || err?.name === 'BucketAlreadyExists') {
        await this.s3.send(new HeadBucketCommand({ Bucket: bucketName }));
      } else {
        console.error('Error creating bucket:', err);
        throw err;
      }
    }
  }

  private fileToken(fileName: string): string {
    return createHmac('sha256', this.urlSecret)
      .update(JSON.stringify([this.bucketName, fileName]))
      .digest('hex');
  }

  private fileUrl(fileName: string, requestOrigin?: string): string {
    const key = fileName.split('/').map(encodeURIComponent).join('/');
    if (this.publicUrl) return `${this.publicUrl}/${key}`;

    const apiUrl = this.configService.get<string>('PUBLIC_API_URL')?.trim() || requestOrigin;
    if (!apiUrl) {
      throw new Error('PUBLIC_API_URL or an upload request origin is required without STORAGE_PUBLIC_URL.');
    }
    return `${apiUrl.replace(/\/+$/, '')}/image/file/${encodeURIComponent(fileName)}?token=${this.fileToken(fileName)}`;
  }

  /** Resolve public bucket URLs and our HMAC-signed private-file URLs only. */
  private storedObjectKey(fileUrl: string): string {
    let objectUrl: URL;
    try {
      objectUrl = new URL(fileUrl);
    } catch {
      throw new HttpException('Photo is not hosted in configured storage', HttpStatus.BAD_REQUEST);
    }
    if (!['http:', 'https:'].includes(objectUrl.protocol) ||
        objectUrl.username || objectUrl.password) {
      throw new HttpException('Photo is not hosted in configured storage', HttpStatus.BAD_REQUEST);
    }

    let key: string | undefined;
    if (this.publicUrl) {
      const baseUrl = new URL(this.publicUrl);
      const prefix = baseUrl.pathname.endsWith('/')
        ? baseUrl.pathname : baseUrl.pathname + '/';
      if (objectUrl.origin === baseUrl.origin &&
          objectUrl.pathname.startsWith(prefix)) {
        try {
          key = objectUrl.pathname.slice(prefix.length)
            .split('/').map(decodeURIComponent).join('/');
        } catch {
          throw new HttpException('Invalid storage object path', HttpStatus.BAD_REQUEST);
        }
      }
    }

    // Cloud storage without a public delivery domain uses /image/file/:key?token=HMAC.
    // Verify the same bucket/key HMAC used by fileUrl(); never fetch the URL
    // itself or permit an arbitrary host to act as a storage proxy.
    if (!key && objectUrl.pathname.startsWith('/image/file/')) {
      let candidate: string;
      try {
        candidate = decodeURIComponent(objectUrl.pathname.slice('/image/file/'.length));
      } catch {
        throw new HttpException('Invalid storage object path', HttpStatus.BAD_REQUEST);
      }
      const supplied = objectUrl.searchParams.get('token') || '';
      if (/^[a-f0-9]{64}$/i.test(supplied)) {
        const expected = Buffer.from(this.fileToken(candidate), 'hex');
        const received = Buffer.from(supplied, 'hex');
        if (expected.length === received.length && timingSafeEqual(expected, received)) {
          key = candidate;
        }
      }
    }

    if (!key || key.split('/').some((part) => !part || part === '.' || part === '..')) {
      throw new HttpException('Photo is not hosted in configured storage', HttpStatus.BAD_REQUEST);
    }
    return key;
  }

  canStreamStoredUrl(fileUrl: string): boolean {
    try {
      this.storedObjectKey(fileUrl);
      return true;
    } catch {
      return false;
    }
  }

  /** Streams original photo bytes from the configured object-storage bucket. */
  async openStoredUrl(fileUrl: string, signal?: AbortSignal): Promise<Readable> {
    const key = this.storedObjectKey(fileUrl);
    const response = await this.s3.send(
      new GetObjectCommand({ Bucket: this.bucketName, Key: key }),
      { abortSignal: signal },
    );
    if (!response.Body) {
      throw new HttpException('Storage photo is unavailable', HttpStatus.NOT_FOUND);
    }
    return response.Body as Readable;
  }

  /** Recover only a deterministic AirPix preview input; never overwrite an original. */
  async recoverImagorJpeg(fileUrl: string, recoveryKey: string) {
    if (!/^__airpix_imagor_recovery\/v1\/[a-f0-9]{64}\.jpg$/.test(recoveryKey)) {
      throw new Error('Invalid JPEG recovery destination');
    }
    const signal = AbortSignal.timeout(65_000);
    const body = await this.openStoredUrl(fileUrl, signal);
    const chunks: Buffer[] = [];
    let bytes = 0;
    try {
      for await (const chunk of body) {
        const part = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
        bytes += part.length;
        if (bytes > MAX_RECOVERY_BYTES) throw new Error('JPEG recovery input exceeds the 64 MiB limit');
        chunks.push(part);
      }
    } finally {
      body.destroy();
    }
    const normalized = await normalizeJpeg(Buffer.concat(chunks, bytes));
    signal.throwIfAborted();
    await this.s3.send(new PutObjectCommand({
      Bucket: this.bucketName,
      Key: recoveryKey,
      Body: normalized,
      ContentType: 'image/jpeg',
      ContentLength: normalized.length,
    }), { abortSignal: signal });
  }

  async presignUpload(file: PresignUploadDto, requestOrigin?: string) {
    if (!file.fileName?.trim() || file.fileName.length > 255 || !Number.isInteger(file.size) || file.size <= 0 || file.size > MAX_UPLOAD_SIZE) {
      throw new HttpException('A file name and size between 1 byte and 256 MiB are required', HttpStatus.BAD_REQUEST);
    }
    const contentType = this.resolveContentType({
      originalname: file.fileName,
      mimetype: file.contentType?.trim() || 'application/octet-stream',
    });
    const allowed = new Set([
      'image/jpeg', 'image/jpg', 'image/png', 'image/webp', 'image/avif',
      'image/heic', 'image/heif', 'image/tiff', 'image/x-adobe-dng',
      'image/x-sony-arw', 'image/x-canon-cr2', 'image/x-canon-cr3',
      'image/x-nikon-nef', 'image/x-nikon-nrw', 'image/x-fuji-raf',
      'image/x-panasonic-rw2', 'image/x-olympus-orf', 'image/x-pentax-pef',
      'application/pdf', 'video/mp4', 'video/webm', 'video/ogg',
      'video/quicktime', 'video/x-matroska',
    ]);
    if (!allowed.has(contentType)) {
      throw new HttpException('Unsupported image, camera RAW, PDF, or video file', HttpStatus.BAD_REQUEST);
    }
    const extension = extname(file.fileName).toLowerCase();
    const key = `${randomUUID()}${/^\.[a-z0-9]{1,10}$/.test(extension) ? extension : ''}`;
    const url = this.fileUrl(key, requestOrigin);
    const expiresIn = 900;
    const uploadUrl = await getSignedUrl(this.s3, new PutObjectCommand({
      Bucket: this.bucketName,
      Key: key,
      ContentType: contentType,
      ContentLength: file.size,
    }), {
      expiresIn,
      signableHeaders: new Set(['content-type', 'content-length']),
    });

    return { uploadUrl, method: 'PUT' as const, headers: { 'Content-Type': contentType }, key, url, expiresIn };
  }

  async readFile(fileName: string, token: string): Promise<StreamableFile> {
    const expected = Buffer.from(this.fileToken(fileName));
    const supplied = Buffer.from(typeof token === 'string' ? token : '');
    if (supplied.length !== expected.length || !timingSafeEqual(supplied, expected)) {
      throw new HttpException('File not found', HttpStatus.NOT_FOUND);
    }

    try {
      const object = await this.s3.send(new GetObjectCommand({
        Bucket: this.bucketName,
        Key: fileName,
      }));
      return new StreamableFile(object.Body as Readable, {
        type: object.ContentType || 'application/octet-stream',
        length: object.ContentLength,
        disposition: 'inline',
      });
    } catch (error: any) {
      if (error?.name === 'NoSuchKey' || error?.$metadata?.httpStatusCode === 404) {
        throw new HttpException('File not found', HttpStatus.NOT_FOUND);
      }
      this.logger.error('Could not read storage file.');
      throw new HttpException('Failed to read file', HttpStatus.BAD_GATEWAY);
    }
  }

  async makeBucketPublic(bucketName: string) {
    if (this.storageProvider === 'r2' || this.storageProvider === 'bunny') return;
    const policy = {
      Version: '2012-10-17',
      Statement: [
        {
          Sid: 'PublicRead',
          Effect: 'Allow',
          Principal: '*',
          Action: ['s3:GetObject'],
          Resource: [`arn:aws:s3:::${bucketName}/*`],
        },
      ],
    };

    const command = new PutBucketPolicyCommand({
      Bucket: bucketName,
      Policy: JSON.stringify(policy),
    });

    try {
      await this.s3.send(command);
      console.log(`Bucket '${bucketName}' is now public.`);
    } catch (err) {
      console.error('Error setting bucket policy:', err);
      throw err;
    }
  }

  private resolveContentType(file: any): string {
    const supplied = file?.mimetype?.toString()?.toLowerCase();
    if (supplied && supplied !== 'application/octet-stream') return supplied;

    const extension = extname(file?.originalname || file?.filename || '').toLowerCase();
    const known: Record<string, string> = {
      '.jpg': 'image/jpeg',
      '.jpeg': 'image/jpeg',
      '.png': 'image/png',
      '.webp': 'image/webp',
      '.avif': 'image/avif',
      '.heic': 'image/heic',
      '.heif': 'image/heif',
      '.tif': 'image/tiff',
      '.tiff': 'image/tiff',
      '.dng': 'image/x-adobe-dng',
      '.arw': 'image/x-sony-arw',
      '.cr2': 'image/x-canon-cr2',
      '.cr3': 'image/x-canon-cr3',
      '.nef': 'image/x-nikon-nef',
      '.nrw': 'image/x-nikon-nrw',
      '.raf': 'image/x-fuji-raf',
      '.rw2': 'image/x-panasonic-rw2',
      '.orf': 'image/x-olympus-orf',
      '.pef': 'image/x-pentax-pef',
      '.pdf': 'application/pdf',
      '.mp4': 'video/mp4',
      '.m4v': 'video/mp4',
      '.webm': 'video/webm',
      '.ogg': 'video/ogg',
      '.mov': 'video/quicktime',
      '.mkv': 'video/x-matroska',
    };
    return known[extension] || supplied || 'application/octet-stream';
  }

  async uploadFile(filePath: any, requestOrigin?: string) {
    let fileContent: Readable;
    try {
      const url = this.fileUrl(filePath.filename, requestOrigin);
      const metadata = await stat(filePath.path);
      fileContent = createReadStream(filePath.path);

      const command = new PutObjectCommand({
        Bucket: this.bucketName,
        Key: filePath.filename,
        Body: fileContent,
        ContentType: this.resolveContentType(filePath),
        ContentLength: metadata.size,
      });

      await this.s3.send(command);
      return url;
    } catch (err) {
      console.error('Error uploading file:', err);
      throw new HttpException(
        'Failed to upload file',
        HttpStatus.INTERNAL_SERVER_ERROR,
      );
    } finally {
      fileContent?.destroy();
    }
  }

  async deleteService(fileName: string) {
    if (!fileName || typeof fileName !== 'string') {
      throw new HttpException('Invalid file name', HttpStatus.BAD_REQUEST);
    }

    try {
      const command = new DeleteObjectCommand({
        Bucket: this.bucketName,
        Key: fileName,
      });

      await this.s3.send(command);
      this.logger.debug('file deleted', fileName);
      return true;
    } catch (err) {
      console.error('Error Delete file:', err);
      throw new HttpException(
        'Can not Delete File',
        HttpStatus.INTERNAL_SERVER_ERROR,
      );
    }
  }
}
