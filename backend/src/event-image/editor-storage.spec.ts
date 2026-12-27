import sharp from 'sharp';
import { validateEditorJpeg, storeEditorJpeg } from './editor-storage';
import { editorAiPrompt } from './editor-ai-tools';
import { readFile, stat } from 'fs/promises';

describe('Mobile photo editor storage and AI tools', () => {
  const jpeg = () => sharp({ create: { width: 40, height: 30, channels: 3, background: '#bd845a' } }).jpeg().toBuffer();

  it('validates JPEG bytes without recompressing the user export', async () => {
    const buffer = await jpeg();
    expect(await validateEditorJpeg({ buffer } as Express.Multer.File)).toBe(buffer);
  });
  it('rejects invalid files and non-JPEG payloads', async () => {
    await expect(validateEditorJpeg({ buffer: Buffer.from('not a photo') } as Express.Multer.File)).rejects.toMatchObject({ status: 400 });
    await expect(validateEditorJpeg()).rejects.toMatchObject({ status: 400 });
    const png = await sharp(await jpeg()).png().toBuffer();
    await expect(validateEditorJpeg({ buffer: png } as Express.Multer.File)).rejects.toMatchObject({ status: 400 });
  });
  it('uploads original rendered bytes with unique keys and removes temporary files', async () => {
    const buffer = await jpeg();
    let temp = '';
    const uploadFile = jest.fn(async (file: { path: string; filename: string }) => {
      temp = file.path;
      expect(await readFile(temp)).toEqual(buffer);
      return 'https://cdn.example.com/' + file.filename;
    });
    const saved = await storeEditorJpeg({ uploadFile } as never, buffer, 'event-id');
    expect(saved.url).toContain('/editor/event-id/');
    await expect(stat(temp)).rejects.toMatchObject({ code: 'ENOENT' });
  });
  it('validates allowlisted AI tools and intensity', () => {
    for (const tool of ['skin', 'facial', 'body', 'group']) {
      expect(editorAiPrompt(tool, 60)).toContain('60 out of 100');
    }
    expect(() => editorAiPrompt('toString', 60)).toThrow();
    expect(() => editorAiPrompt('skin', 101)).toThrow();
  });
});
