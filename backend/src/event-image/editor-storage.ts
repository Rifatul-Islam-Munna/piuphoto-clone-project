import { HttpException } from '@nestjs/common';
import { randomUUID } from 'crypto';
import { mkdtemp, rm, writeFile } from 'fs/promises';
import { tmpdir } from 'os';
import { join } from 'path';
import sharp from 'sharp';
import { MinioService } from '../lib/minio.service';

export const EDITOR_MAX_BYTES = 64 * 1024 * 1024;

export async function validateEditorJpeg(file?: Express.Multer.File): Promise<Buffer> {
  if (!file?.buffer?.length || file.buffer.length > EDITOR_MAX_BYTES) {
    throw new HttpException('Select a valid photo under 64 MB', 400);
  }
  try {
    const meta = await sharp(file.buffer, { limitInputPixels: 80_000_000 }).metadata();
    if (meta.format !== 'jpeg' || !meta.width || !meta.height || meta.width * meta.height > 80_000_000) {
      throw new Error('Invalid JPEG');
    }
    // Decode once to reject truncated or malformed input without re-encoding it.
    await sharp(file.buffer, { limitInputPixels: 80_000_000, failOn: 'error' }).stats();
    return file.buffer;
  } catch {
    throw new HttpException('Invalid JPEG or photo exceeds the supported dimensions', 400);
  }
}

export async function storeEditorJpeg(storage: MinioService, bytes: Buffer, scope: string, origin?: string) {
  const key = 'editor/' + scope + '/' + randomUUID() + '.jpg';
  const dir = await mkdtemp(join(tmpdir(), 'airpix-editor-'));
  try {
    const path = join(dir, 'photo.jpg');
    await writeFile(path, bytes);
    const url = await storage.uploadFile({ path, filename: key, originalname: key, mimetype: 'image/jpeg' }, origin);
    return { key, url };
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
}
