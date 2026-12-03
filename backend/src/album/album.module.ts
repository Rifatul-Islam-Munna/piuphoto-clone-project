import { Module } from '@nestjs/common';
import { MongooseModule } from '@nestjs/mongoose';
import { AlbumController } from './album.controller';
import { AlbumService } from './album.service';
import { EventImageModule } from '../event-image/event-image.module';
import { Album, AlbumSchema } from './entities/album.entity';
import { Event, EventSchema } from '../event/entities/event.entity';
import { EventMemberModule } from '../event-member/event-member.module';
import { GalleryAccessModule } from '../gallery-access/gallery-access.module';
import {
  EventImage,
  EventImageSchema,
} from '../event-image/entities/event-image.entity';

@Module({
  imports: [
    EventMemberModule,
    EventImageModule,
    GalleryAccessModule,
    MongooseModule.forFeature([
      { name: Album.name, schema: AlbumSchema },
      { name: Event.name, schema: EventSchema },
      { name: EventImage.name, schema: EventImageSchema },
    ]),
  ],
  controllers: [AlbumController],
  providers: [AlbumService],
  exports: [AlbumService],
})
export class AlbumModule {}
