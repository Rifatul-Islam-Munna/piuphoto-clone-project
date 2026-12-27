jest.mock('../face-search/face-vector.service', () => ({ FaceVectorService: class FaceVectorService {} }));
jest.mock('../face-search/qdrant-face.service', () => ({ QdrantFaceService: class QdrantFaceService {} }));

import { Types } from 'mongoose';
import { EventImageService } from './event-image.service';
import sharp from 'sharp';
import axios from 'axios';

describe('Gallery photo editing', () => {
  const eventId = new Types.ObjectId();
  const id = new Types.ObjectId();
  const albumId = new Types.ObjectId();
  const ownerId = new Types.ObjectId();
  const source = { _id: id, eventId, albumId, userTakenBy: ownerId,
    imageUrl: 'https://cdn.example.com/original.jpg', mediaType: 'photo', isPublished: true, isForSale: true };
  const event = { userId: ownerId, requireReview: false };
  const operation = 'edit-1234567890';
  const file = async () => ({ buffer: await sharp({ create: { width: 40, height: 30, channels: 3, background: '#b07060' } }).jpeg().toBuffer() } as Express.Multer.File);
  function fixture() {
    const images = {
      findById: jest.fn().mockResolvedValue(source),
      findOne: jest.fn().mockResolvedValue(null),
      create: jest.fn().mockImplementation(async data => ({ ...data, _id: new Types.ObjectId() })),
      findOneAndUpdate: jest.fn().mockImplementation(async (_, update) => ({ ...source, ...update.$set })),
    };
    const members = { assertCanUpload: jest.fn().mockResolvedValue(event) };
    const users = { findOneAndUpdate: jest.fn().mockReturnValue({ select: jest.fn().mockReturnValue({
      lean: jest.fn().mockResolvedValue({ _id: ownerId }),
    }) }), findByIdAndUpdate: jest.fn().mockResolvedValue(null) };
    const storage = { uploadFile: jest.fn().mockResolvedValue('https://cdn.example.com/edited.jpg'),
      deleteService: jest.fn().mockResolvedValue(undefined) };
    const transfer = { markEditedPhoto: jest.fn().mockResolvedValue(null) };
    const service = new EventImageService(images as never, {} as never, {} as never, {} as never,
      users as never, {} as never, {} as never, { get: jest.fn().mockReturnValue('test-key') } as never,
      {} as never, {} as never, members as never, transfer as never, {} as never, {} as never,
      { queueAnalysis: jest.fn() } as never, {} as never,
      { publish: jest.fn().mockResolvedValue(0) } as never, {} as never, undefined, storage as never);
    const internal = service as any;
    jest.spyOn(internal,'assertCanUseEvent').mockResolvedValue(event);
    jest.spyOn(internal,'assertAlbumBelongsToEvent').mockResolvedValue(undefined);
    jest.spyOn(internal,'assertEventUploadLimit').mockResolvedValue(undefined);
    jest.spyOn(internal,'resolvePublishPolicy').mockResolvedValue('auto_upload');
    jest.spyOn(internal,'resolveEnhancementSettings').mockResolvedValue({});
    jest.spyOn(internal,'queuePhotoAutomation').mockImplementation(()=>undefined);
    jest.spyOn(internal,'queueFaceIndex').mockImplementation(()=>undefined);
    const plan = jest.spyOn(internal,'getOwnerPlanMeta').mockResolvedValue({ hasEditorAi: true, credits: 12 });
    return {service, images, members, users, storage, transfer, plan};
  }
  afterEach(() => jest.restoreAllMocks());

  it('saves a separate photo in the same set without mutating the original', async () => {
    const f=fixture();
    const result=await f.service.saveEditorPhoto(String(id),'copy',source.imageUrl,operation,await file(),String(ownerId));
    expect(result.data._id).not.toEqual(id);
    expect(f.images.findOneAndUpdate).not.toHaveBeenCalled();
    expect(f.images.create).toHaveBeenCalledWith(expect.objectContaining({
      eventId, albumId, editedFromId: id, imageUrl:'https://cdn.example.com/edited.jpg', isManuallyEdited:true,
    }));
    expect(f.members.assertCanUpload).toHaveBeenCalledWith(String(eventId),String(ownerId),undefined,String(albumId));
  });
  it('replaces using the same ID and optimistic source URL while preserving gallery visibility', async () => {
    const f=fixture();
    const result=await f.service.saveEditorPhoto(String(id),'replace',source.imageUrl,operation,await file(),String(ownerId));
    expect(result.data._id).toEqual(id);
    expect(f.images.create).not.toHaveBeenCalled();
    expect(f.images.findOneAndUpdate).toHaveBeenCalledWith(expect.objectContaining({_id:id,imageUrl:source.imageUrl}),
      expect.objectContaining({$set:expect.objectContaining({imageUrl:'https://cdn.example.com/edited.jpg',imagorStatus:'pending'})}), {new:true});
    expect(result.data.isPublished).toBe(true);
    expect(f.transfer.markEditedPhoto).toHaveBeenCalledWith(String(eventId),String(id),'https://cdn.example.com/edited.jpg');
  });
  it('refuses stale edits, and permission failures occur before storage', async () => {
    const f=fixture();
    await expect(f.service.saveEditorPhoto(String(id),'replace','https://old.example.com/photo.jpg',operation,await file(),String(ownerId))).rejects.toMatchObject({status:409});
    expect(f.storage.uploadFile).not.toHaveBeenCalled();
    f.members.assertCanUpload.mockRejectedValue(new Error('No access'));
    await expect(f.service.saveEditorPhoto(String(id),'copy',source.imageUrl,operation,await file(),String(ownerId))).rejects.toThrow('No access');
    expect(f.storage.uploadFile).not.toHaveBeenCalled();
  });
  it('returns a previous saved copy on retry without uploading twice', async () => {
    const f=fixture();
    f.images.findOne.mockResolvedValue({...source,_id:new Types.ObjectId()});
    await expect(f.service.saveEditorPhoto(String(id),'copy',source.imageUrl,operation,await file(),String(ownerId))).resolves.toMatchObject({idempotent:true});
    expect(f.storage.uploadFile).not.toHaveBeenCalled();
  });
  it('rejects AI if the event plan is ineligible or the reference is missing', async () => {
    const f=fixture(); f.plan.mockResolvedValue({hasEditorAi:false,credits:12});
    await expect(f.service.runEditorAi(String(id),'skin',50,await file(),undefined,String(ownerId))).rejects.toMatchObject({status:403});
    await expect(f.service.runEditorAi(String(id),'group',50,await file(),undefined,String(ownerId))).rejects.toMatchObject({status:400});
    expect(f.users.findOneAndUpdate).not.toHaveBeenCalled();
  });
  it('uses the cloud provider and returns edited bytes without publishing a draft', async () => {
    const f=fixture();
    const output=await sharp({create:{width:40,height:30,channels:3,background:'#eab090'}}).jpeg().toBuffer();
    jest.spyOn(axios,'post').mockResolvedValue({data:{images:[{url:'https://fal.media/result.jpg'}]}});
    jest.spyOn(axios,'get').mockResolvedValue({data:output});
    const result=await f.service.runEditorAi(String(id),'skin',50,await file(),undefined,String(ownerId));
    expect(await sharp(result).metadata()).toMatchObject({format:'jpeg',width:40,height:30});
    expect(f.users.findOneAndUpdate).toHaveBeenCalledWith({_id:ownerId,credits:{$gte:3}},{$inc:{credits:-3}},{new:true});
    expect(f.storage.deleteService).toHaveBeenCalledTimes(1);
    expect(f.images.create).not.toHaveBeenCalled();
  });
  it('refunds AI credits and removes staged drafts on provider failure', async () => {
    const f=fixture();
    jest.spyOn(axios,'post').mockRejectedValue(new Error('network'));
    await expect(f.service.runEditorAi(String(id),'skin',50,await file(),undefined,String(ownerId))).rejects.toMatchObject({status:502});
    expect(f.users.findByIdAndUpdate).toHaveBeenCalledWith(String(ownerId),{$inc:{credits:3}});
    expect(f.storage.deleteService).toHaveBeenCalledTimes(1);
  });
});
