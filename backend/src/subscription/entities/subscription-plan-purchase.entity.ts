import { Prop, Schema, SchemaFactory } from '@nestjs/mongoose';
import { HydratedDocument, Types } from 'mongoose';
import { BillingUnit } from './subscription-plan.entity';

export enum SubscriptionPlanPurchaseStatus {
  PENDING = 'pending',
  COMPLETED = 'completed',
}

export type SubscriptionPlanPurchaseDocument =
  HydratedDocument<SubscriptionPlanPurchase>;

@Schema({ timestamps: true, autoIndex: true, virtuals: true })
export class SubscriptionPlanPurchase {
  @Prop({ type: Types.ObjectId, ref: 'SubscriptionPlan', required: true, index: true })
  planId: Types.ObjectId;

  @Prop({ type: Types.ObjectId, ref: 'User', required: true, index: true })
  userId: Types.ObjectId;

  @Prop({ required: true, trim: true, unique: true })
  stripeSessionId: string;

  @Prop({ trim: true })
  stripePaymentIntentId?: string;

  @Prop({
    type: String,
    enum: SubscriptionPlanPurchaseStatus,
    default: SubscriptionPlanPurchaseStatus.PENDING,
    index: true,
  })
  status: SubscriptionPlanPurchaseStatus;

  @Prop({ required: true, min: 0 })
  price: number;

  @Prop({ required: true, uppercase: true, trim: true })
  currency: string;

  @Prop({ required: true, min: 0 })
  credit: number;

  @Prop({ type: String, enum: BillingUnit, required: true })
  billingUnit: BillingUnit;

  @Prop({ type: String, enum: ['personal', 'business'] })
  billingType?: 'personal' | 'business';

  @Prop({ trim: true })
  billingName?: string;

  @Prop({ trim: true })
  billingEmail?: string;

  @Prop({ trim: true })
  billingCountry?: string;

  @Prop({ type: String, enum: ['registered', 'unregistered'] })
  businessTaxStatus?: 'registered' | 'unregistered';

  @Prop({ trim: true })
  billingAddressText?: string;

  @Prop({ type: [{ _id: false, type: { type: String }, maskedValue: String }], default: undefined })
  billingTaxIds?: { type: string; maskedValue: string }[];

  @Prop({ type: String, enum: ['none', 'exempt', 'reverse'] })
  billingTaxTreatment?: 'none' | 'exempt' | 'reverse';

  @Prop({ trim: true })
  stripeCustomerId?: string;

  @Prop({ trim: true })
  stripeInvoiceId?: string;

  @Prop({ min: 0 })
  taxAmount?: number;

  @Prop({ min: 0 })
  totalAmount?: number;

  @Prop()
  completedAt?: Date;

  createdAt?: Date;

  updatedAt?: Date;
}

export const SubscriptionPlanPurchaseSchema = SchemaFactory.createForClass(
  SubscriptionPlanPurchase,
);

SubscriptionPlanPurchaseSchema.index({ userId: 1, createdAt: -1 });
