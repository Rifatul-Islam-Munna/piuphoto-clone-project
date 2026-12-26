import { SettingsService } from './settings.service';
import { SettingSchema } from './entities/setting.entity';
import { plainToInstance } from 'class-transformer';
import { validateSync } from 'class-validator';
import { UpdateSettingDto } from './dto/update-setting.dto';

describe('Website marketing page settings', () => {
  it('accepts the marketingPages DTO and persists it as a schema field', () => {
    const dto = plainToInstance(UpdateSettingDto, { marketingPages: { aiMagic: { title: { en: 'Updated' } } } });
    expect(validateSync(dto, { whitelist: true, forbidNonWhitelisted: true })).toHaveLength(0);
    expect(SettingSchema.path('marketingPages')).toBeDefined();
  });
  it('merges one page update while preserving other pages and existing site settings', async () => {
    const current = {
      _id: 'existing', key: 'website', site: { title: 'Airpix' },
      marketingPages: { features: { title: { en: 'Features' } }, aiMagic: { title: { en: 'AI' }, hero: { imageUrl: '/hero.webp' } } },
    };
    const findOneAndUpdate = jest.fn((_query, update) => ({ lean: async () => ({ ...current, ...update.$set }) }));
    const model = { find: () => ({ sort: () => ({ lean: async () => [current] }) }), findOneAndUpdate };
    const service = new SettingsService(model as any);
    const result = await service.updateWebsiteSettings({ marketingPages: { aiMagic: { hero: { videoUrl: 'https://storage.example/video.mp4' } } } });
    expect(result.data.marketingPages.features.title.en).toBe('Features');
    expect(result.data.marketingPages.aiMagic.hero).toMatchObject({ imageUrl: '/hero.webp', videoUrl: 'https://storage.example/video.mp4' });
    expect(result.data.site.title).toBe('Airpix');
  });
});
