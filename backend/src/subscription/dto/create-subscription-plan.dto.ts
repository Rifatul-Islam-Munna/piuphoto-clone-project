import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import {
  IsString,
  IsNumber,
  IsOptional,
  IsBoolean,
  IsArray,
  IsEnum,
  IsIn,
  IsNotEmpty,
  IsEmail,
  MaxLength,
  Matches,
  IsObject,
  ValidateNested,
  Min,
} from 'class-validator';
import { BillingUnit } from '../entities/subscription-plan.entity';
import { Type } from 'class-transformer';

export class CreateSubscriptionPlanDto {
  @ApiProperty({ example: 'Premium Plan' })
  @IsString()
  @IsOptional()
  title?: string;

  @ApiPropertyOptional({ example: 'Get unlimited access' })
  @IsString()
  @IsOptional()
  description?: string;

  @ApiProperty({ example: 99 })
  @IsNumber()
  @Min(0)
  price: number;

  @ApiPropertyOptional({ example: 79 })
  @IsNumber()
  @Min(0)
  @IsOptional()
  discount_price?: number;

  @ApiPropertyOptional({ example: [] })
  @IsArray()
  @IsOptional()
  permissions?: Record<string, unknown>[];

  @ApiPropertyOptional({ example: ['Feature 1', 'Feature 2'] })
  @IsArray()
  @IsOptional()
  features?: string[];

  @ApiPropertyOptional({ example: 1 })
  @IsNumber()
  @IsOptional()
  order?: number;

  @ApiPropertyOptional({ example: true })
  @IsBoolean()
  @IsOptional()
  isPopular?: boolean;

  @ApiPropertyOptional({ example: 'USD' })
  @IsString()
  @IsOptional()
  currency?: string;

  @ApiPropertyOptional({ enum: BillingUnit, default: BillingUnit.PER_MONTH })
  @IsEnum(BillingUnit)
  @IsOptional()
  billingUnit?: BillingUnit;

  @ApiPropertyOptional({ example: true })
  @IsBoolean()
  @IsOptional()
  isActive?: boolean;
}

export class UpdateSubscriptionPlanDto {
  @ApiPropertyOptional({ example: 'Premium Plan' })
  @IsString()
  @IsOptional()
  title?: string;

  @ApiPropertyOptional({ example: 'Get unlimited access' })
  @IsString()
  @IsOptional()
  description?: string;

  @ApiPropertyOptional({ example: 99 })
  @IsNumber()
  @Min(0)
  @IsOptional()
  price?: number;

  @ApiPropertyOptional({ example: 79 })
  @IsNumber()
  @Min(0)
  @IsOptional()
  discount_price?: number;

  @ApiPropertyOptional({ example: [] })
  @IsArray()
  @IsOptional()
  permissions?: Record<string, unknown>[];

  @ApiPropertyOptional({ example: ['Feature 1', 'Feature 2'] })
  @IsArray()
  @IsOptional()
  features?: string[];

  @ApiPropertyOptional({ example: 1 })
  @IsNumber()
  @IsOptional()
  order?: number;

  @ApiPropertyOptional({ example: true })
  @IsBoolean()
  @IsOptional()
  isPopular?: boolean;

  @ApiPropertyOptional({ example: 'USD' })
  @IsString()
  @IsOptional()
  currency?: string;

  @ApiPropertyOptional({ enum: BillingUnit })
  @IsEnum(BillingUnit)
  @IsOptional()
  billingUnit?: BillingUnit;

  @ApiPropertyOptional({ example: true })
  @IsBoolean()
  @IsOptional()
  isActive?: boolean;
}

export class SubscriptionPlanFilterDto {
  @ApiPropertyOptional({ description: 'Page number', example: 1, default: 1 })
  @IsNumber()
  @IsOptional()
  page?: number = 1;

  @ApiPropertyOptional({ description: 'Items per page', example: 10, default: 10 })
  @IsNumber()
  @IsOptional()
  limit?: number = 10;

  @ApiPropertyOptional({
    description: 'Filter by billing unit',
    enum: BillingUnit,
  })
  @IsEnum(BillingUnit)
  @IsOptional()
  billingUnit?: BillingUnit;

  @ApiPropertyOptional({
    description: 'Filter by active status (true/false)',
    example: 'true',
    enum: ['true', 'false'],
  })
  @IsString()
  @IsOptional()
  isActive?: string = 'true';

  @ApiPropertyOptional({
    description: 'Show only popular plans',
    example: 'true',
    enum: ['true', 'false'],
  })
  @IsString()
  @IsOptional()
  isPopular?: string;

  @ApiPropertyOptional({
    description: 'Search by title',
    example: 'Premium',
  })
  @IsString()
  @IsOptional()
  query?: string;
}

export class FindOnePlanDto {
  @ApiProperty({ example: '507f1f77bcf86cd799439011' })
  @IsString()
  id: string;
}

export class CreateSubscriptionCheckoutDto {
  @ApiProperty({ example: '507f1f77bcf86cd799439011' })
  @IsString()
  id: string;
}

export class BusinessBillingAddressDto {
  @IsString()
  @Matches(/^[A-Z]{2}$/)
  country: string;

  @IsString()
  @IsNotEmpty()
  @MaxLength(200)
  line1: string;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  line2?: string;

  @IsString()
  @IsNotEmpty()
  @MaxLength(100)
  city: string;

  @IsOptional()
  @IsString()
  @MaxLength(100)
  state?: string;

  @IsOptional()
  @IsString()
  @MaxLength(30)
  postalCode?: string;
}

export class CreateWebSubscriptionCheckoutDto extends CreateSubscriptionCheckoutDto {
  @ApiProperty({ enum: ['personal', 'business'] })
  @IsIn(['personal', 'business'])
  billingType: 'personal' | 'business';

  @ApiProperty()
  @IsString()
  @IsNotEmpty()
  @MaxLength(200)
  billingName: string;

  @ApiProperty()
  @IsEmail()
  @MaxLength(254)
  billingEmail: string;

  @ApiPropertyOptional({ enum: ['registered', 'unregistered'] })
  @IsOptional()
  @IsIn(['registered', 'unregistered'])
  businessTaxStatus?: 'registered' | 'unregistered';

  @ApiPropertyOptional({ type: BusinessBillingAddressDto })
  @IsOptional()
  @IsObject()
  @ValidateNested()
  @Type(() => BusinessBillingAddressDto)
  billingAddress?: BusinessBillingAddressDto;
}

export class VerifySubscriptionCheckoutDto {
  @ApiProperty({ example: 'cs_test_123' })
  @IsString()
  sessionId: string;
}

export class PurchaseHistoryFilterDto {
  @ApiPropertyOptional({ enum: ['all', 'plan', 'addon'], default: 'all' })
  @IsString()
  @IsOptional()
  type?: string = 'all';

  @ApiPropertyOptional({ example: 1, default: 1 })
  @IsOptional()
  page?: number = 1;

  @ApiPropertyOptional({ example: 10, default: 10 })
  @IsOptional()
  limit?: number = 10;
}

export class InvoiceQueryDto {
  @ApiProperty({ example: '507f1f77bcf86cd799439011' })
  @IsString()
  id: string;

  @ApiProperty({ enum: ['plan', 'addon'] })
  @IsString()
  type: string;
}
