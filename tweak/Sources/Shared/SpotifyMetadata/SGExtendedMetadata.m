#import "SGExtendedMetadata.h"

// BatchedEntityRequest.entity_request, EntityRequest.entity_uri and .query, ExtensionQuery.extension_kind.
enum { kRequestEntity = 2, kEntityURI = 1, kEntityQuery = 2, kQueryKind = 1 };
// BatchedExtensionResponse.extended_metadata; EntityExtensionDataArray.header, .extension_kind and
// .extension_data; its header's provider_error_status.
enum { kReplyArrays = 2, kArrayHeader = 1, kArrayKind = 2, kArrayData = 3, kArrayStatus = 1 };
// EntityExtensionData.header, .entity_uri and .extension_data; its header's status_code; Any.value.
enum { kDataHeader = 1, kDataURI = 2, kDataAny = 3, kDataStatus = 1, kAnyValue = 2 };

NSData *SGMetadataRequest(NSArray<NSString *> *uris, NSArray<NSNumber *> *kinds) {
    NSMutableArray<SGPBField *> *entities = [NSMutableArray array];
    for (NSString *uri in uris) {
        NSMutableArray<SGPBField *> *entity = [NSMutableArray arrayWithObject:SGPBString(kEntityURI, uri)];
        for (NSNumber *kind in kinds) {
            [entity addObject:SGPBBytes(kEntityQuery, SGPBSerialize(@[SGPBVarint(kQueryKind, kind.unsignedLongLongValue)]))];
        }
        [entities addObject:SGPBBytes(kRequestEntity, SGPBSerialize(entity))];
    }
    return SGPBSerialize(entities);
}

static SGPBField *field(NSArray<SGPBField *> *fields, uint32_t number, uint8_t wire) {
    for (SGPBField *field in fields) {
        if (field.number == number && field.wire == wire) return field;
    }
    return nil;
}

static NSArray<SGPBField *> *messageIn(NSArray<SGPBField *> *fields, uint32_t number) {
    SGPBField *found = field(fields, number, 2);
    return found ? SGPBParse(found.payload) : nil;
}

void SGMetadataEach(NSData *reply, void (^use)(NSString *uri, uint64_t kind, NSArray<SGPBField *> *message)) {
    for (SGPBField *arrayField in SGPBParse(reply)) {
        if (arrayField.number != kReplyArrays || arrayField.wire != 2) continue;
        NSArray<SGPBField *> *array = SGPBParse(arrayField.payload);
        // A provider's status may be missing, but not other than 200 when it is there.
        SGPBField *provider = field(messageIn(array, kArrayHeader), kArrayStatus, 0);
        if (provider && provider.varint != 200) continue;
        for (SGPBField *dataField in array) {
            if (dataField.number != kArrayData || dataField.wire != 2) continue;
            NSArray<SGPBField *> *data = SGPBParse(dataField.payload);
            NSString *uri = SGPBText(field(data, kDataURI, 2));
            // proto3 leaves a 0 off the wire, so a missing status reads 0.
            if (!uri || field(messageIn(data, kDataHeader), kDataStatus, 0).varint != 200) continue;
            SGPBField *value = field(messageIn(data, kDataAny), kAnyValue, 2);
            NSArray<SGPBField *> *message = value ? SGPBParse(value.payload) : nil;
            if (message) use(uri, field(array, kArrayKind, 0).varint, message);
        }
    }
}
