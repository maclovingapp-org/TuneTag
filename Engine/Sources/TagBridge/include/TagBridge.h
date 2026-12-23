#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One embedded image.
@interface TTPicture : NSObject
@property (nonatomic, copy) NSData *data;
@property (nonatomic, copy) NSString *mimeType;
/// TagLib's picture type name, e.g. "Front Cover".
@property (nonatomic, copy) NSString *kind;
@property (nonatomic, copy) NSString *caption;
@end

/// Everything read from one file.
@interface TTReadResult : NSObject
/// Text properties: uppercase key to values.
@property (nonatomic, copy) NSDictionary<NSString *, NSArray<NSString *> *> *fields;
@property (nonatomic, copy) NSArray<TTPicture *> *pictures;
@property (nonatomic) NSInteger durationMilliseconds;
@property (nonatomic) NSInteger bitrate;
@property (nonatomic) NSInteger sampleRate;
@property (nonatomic) NSInteger channels;
@property (nonatomic) NSInteger bitsPerSample;
@property (nonatomic, copy) NSString *codec;
@property (nonatomic) BOOL lossless;
/// The tag formats found in the file, e.g. "ID3v2.4", "APEv2".
@property (nonatomic, copy) NSArray<NSString *> *tagKinds;
/// YES when the format keeps track and disc totals in fields of their own (Vorbis comments, Matroska).
@property (nonatomic) BOOL separateTotals;
@property (nonatomic) BOOL supportsPictures;
/// NO for tracker modules, which only hold a title and a comment.
@property (nonatomic) BOOL supportsAllFields;
@end

typedef NS_ENUM(NSInteger, TTID3Version) {
    TTID3VersionKeep = 0,
    TTID3VersionV23 = 3,
    TTID3VersionV24 = 4,
};

typedef NS_ENUM(NSInteger, TTLegacyTagPolicy) {
    /// Update it when the file has one, never add one.
    TTLegacyTagPolicyKeep = 0,
    TTLegacyTagPolicyWrite = 1,
    TTLegacyTagPolicyRemove = 2,
};

@interface TTWriteOptions : NSObject
@property (nonatomic) TTID3Version id3Version;
@property (nonatomic) TTLegacyTagPolicy id3v1;
/// Remove APE tags from MP3 files.
@property (nonatomic) BOOL removeAPEFromMP3;
@end

@interface TTTagFile : NSObject
+ (nullable TTReadResult *)readPath:(NSString *)path
                       withPictures:(BOOL)withPictures
                              error:(NSError **)error;

/// Applies `changes` (an empty array removes a field) and, when not nil, replaces every picture.
/// Fields that aren't in `changes` and data TuneTag doesn't show are left as they are.
+ (BOOL)writePath:(NSString *)path
          changes:(NSDictionary<NSString *, NSArray<NSString *> *> *)changes
         pictures:(nullable NSArray<TTPicture *> *)pictures
          options:(TTWriteOptions *)options
            error:(NSError **)error;

/// Picture type names in the order of the ID3 specification.
+ (NSArray<NSString *> *)pictureKinds;
@end

NS_ASSUME_NONNULL_END
