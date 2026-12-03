jest.mock('../event-image/event-image.service', () => ({ EventImageService: class EventImageService {} }));
import { AlbumService } from './album.service';
import { Types } from 'mongoose';

describe('Photo set deletion', () => {
  const eventId = new Types.ObjectId();
  const setId = new Types.ObjectId();
  const userId = new Types.ObjectId().toString();
  const makeService = () => {
    const row = { _id: setId, eventId };
    const album = {
      findById: jest.fn().mockReturnValue({ select: jest.fn().mockReturnValue({ lean: jest.fn().mockResolvedValue(row) }) }),
      updateOne: jest.fn().mockResolvedValue({ modifiedCount: 1 }),
      findOneAndDelete: jest.fn().mockReturnValue({ lean: jest.fn().mockResolvedValue(row) }),
    };
    const images = { updateMany: jest.fn() };
    const members = { assertCanUpload: jest.fn().mockResolvedValue({}) };
    const photoService = { removeAlbumPhotos: jest.fn().mockResolvedValue(7) };
    const service = new AlbumService(album as never, {} as never, images as never, members as never, {} as never, photoService as never);
    return { service, album, images, members, photoService };
  };

  it('authorizes the set, marks it deleting, cascades photos, then deletes the set', async () => {
    const { service, album, images, members, photoService } = makeService();
    const result = await service.remove(String(setId), userId, 'photographer');
    expect(members.assertCanUpload).toHaveBeenCalledWith(String(eventId), userId, 'photographer', String(setId));
    expect(album.updateOne).toHaveBeenCalledWith({ _id: String(setId), eventId }, { $set: { deleting: true } });
    expect(photoService.removeAlbumPhotos).toHaveBeenCalledWith(String(eventId), String(setId));
    expect(album.findOneAndDelete).toHaveBeenCalledWith({ _id: String(setId), eventId });
    expect(images.updateMany).not.toHaveBeenCalled();
    expect(result.deletedImageCount).toBe(7);
  });

  it('does not delete photos or set without permission', async () => {
    const { service, album, members, photoService } = makeService();
    members.assertCanUpload.mockRejectedValue(new Error('Denied'));
    await expect(service.remove(String(setId), userId, 'photographer')).rejects.toThrow('Denied');
    expect(photoService.removeAlbumPhotos).not.toHaveBeenCalled();
    expect(album.updateOne).not.toHaveBeenCalled();
  });

  it('retains the deleting set for retry when cleanup fails', async () => {
    const { service, album, photoService } = makeService();
    photoService.removeAlbumPhotos.mockRejectedValue(new Error('Cleanup failed'));
    await expect(service.remove(String(setId), userId, 'photographer')).rejects.toThrow('Cleanup failed');
    expect(album.updateOne).toHaveBeenCalled();
    expect(album.findOneAndDelete).not.toHaveBeenCalled();
  });
});
