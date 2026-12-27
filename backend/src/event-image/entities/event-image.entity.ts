import { Prop, Schema, SchemaFactory } from '@nestjs/mongoose';
import { HydratedDocument, Types } from 'mongoose';

export type EventImageDocument = HydratedDocument<EventImage>;

@Schema({ timestamps: true, autoIndex: true, virtuals: true })
export class EventImage {
  @Prop({ type: Types.ObjectId, ref: 'Event', required: true, index: true })
  eventId: Types.ObjectId;

  @Prop({ required: true, trim: true })
  imageUrl: string;

  @Prop({ default: false })
  isManuallyEdited?: boolean;

  // Never serve a previous version's face matches while an edited photo is being reindexed.
  @Prop({ default: false })
  faceIndexPending?: boolean;

  @Prop({ trim: true })
  editorOperationId?: string;

  @Prop({ type: Types.ObjectId, ref: 'EventImage' })
  editedFromId?: Types.ObjectId;

  // Persistent, leased Imagor queue. Original imageUrl is never overwritten.
  @Prop({ type: String, enum: ['pending', 'processing', 'ready', 'failed', 'unsupported'] })
  imagorStatus?: string;
  @Prop({ type: String }) imagorSource?: string;
  @Prop({ type: String }) imagorSignature?: string;
  @Prop({ type: String }) imagorConfig?: string;
  @Prop({ type: String }) imagorLease?: string;
  @Prop({ type: Date }) imagorNextAt?: Date;
  @Prop({ type: Number }) imagorAttempts?: number;
  @Prop({ type: String }) imagorLastError?: string;
  @Prop({ type: String }) imagorRecoverySource?: string;
  @Prop({ type: String }) imagorRecoveryFailedSource?: string;
  @Prop({ type: String }) imagorSmallUrl?: string;
  @Prop({ type: String }) imagorViewUrl?: string;
  @Prop({ type: [String], default: undefined }) imagorTransformUrls?: string[];

  @Prop({ type: Types.ObjectId, ref: 'User', required: true, index: true })
  userTakenBy: Types.ObjectId;

  @Prop({ type: Types.ObjectId, ref: 'Album', index: true })
  albumId?: Types.ObjectId;

  @Prop({ default: false, index: true })
  isEnhanced: boolean;

  @Prop({ type: String, enum: ['pending', 'processing', 'completed', 'failed', 'skipped'], index: true })
  enhancementStatus?: 'pending' | 'processing' | 'completed' | 'failed' | 'skipped';

  @Prop({ type: String })
  enhancementMessage?: string;

  @Prop({ type: Types.ObjectId, ref: 'EventImage', index: true })
  enhancedFromId?: Types.ObjectId;

  @Prop({ default: true, index: true })
  isPublished: boolean;

  @Prop({ default: true, index: true })
  isForSale: boolean;

  @Prop({ trim: true })
  clientTransferId?: string;

  @Prop({ unique: true, sparse: true, trim: true })
  falRequestId?: string;

  @Prop({ type: String, enum: ['photo', 'video'], default: 'photo', index: true })
  mediaType: 'photo' | 'video';

  @Prop({ default: false, index: true })
  aiRecommended: boolean;

  @Prop({
    type: String,
    enum: ['pending', 'approved', 'flagged', 'rejected'],
    default: 'pending',
    index: true,
  })
  aiReviewStatus: 'pending' | 'approved' | 'flagged' | 'rejected';

  @Prop({ min: 0, max: 100 })
  aiQualityScore?: number;

  @Prop({ min: 0 })
  aiBlurScore?: number;

  @Prop({ type: [String], default: [] })
  aiReviewReasons: string[];

  @Prop({ trim: true })
  aiDescription?: string;

  @Prop({ type: [String], default: [] })
  aiTags: string[];

  @Prop({ type: [String], default: [] })
  recognizedNumbers: string[];

  @Prop({ type: [String], default: [] })
  outfitTags: string[];

  @Prop({ trim: true, index: true })
  perceptualHash?: string;

  @Prop({ type: Types.ObjectId, ref: 'EventImage' })
  duplicateOfId?: Types.ObjectId;

  @Prop({
    type: String,
    enum: ['approve', 'reject', 'clear'],
  })
  reviewerDecision?: 'approve' | 'reject' | 'clear';

  @Prop({ type: Types.ObjectId, ref: 'User' })
  reviewedBy?: Types.ObjectId;

  @Prop()
  reviewedAt?: Date;
}

export const EventImageSchema = SchemaFactory.createForClass(EventImage);

EventImageSchema.index({ eventId: 1, createdAt: -1 });
EventImageSchema.index({ imagorStatus: 1, imagorNextAt: 1, createdAt: 1 });
EventImageSchema.index({ eventId: 1, userTakenBy: 1, createdAt: -1 });
EventImageSchema.index({ eventId: 1, albumId: 1, createdAt: -1 });

EventImageSchema.index(
  { eventId: 1, clientTransferId: 1 },
  {
    unique: true,
    name: 'event_client_transfer_unique',
    partialFilterExpression: { clientTransferId: { $type: 'string' } },
  },
);
