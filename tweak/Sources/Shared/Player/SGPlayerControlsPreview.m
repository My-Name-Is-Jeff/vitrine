#import "SGPlayerControlsPreview.h"
#import "SGLastTrack.h"
#import "PlayerState.h"
#import <math.h>
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Core/SGCore.h"

typedef NS_ENUM(NSInteger, SGPreviewPart) {
    SGPreviewNone, SGPreviewArtwork, SGPreviewLyrics, SGPreviewProgress, SGPreviewButtons, SGPreviewVolume, SGPreviewDevices, SGPreviewFooter
};

static SGPreviewPart changedPart(SGPlayerPreviewState a, SGPlayerPreviewState b) {
    if (a.queueInCover != b.queueInCover || a.artworkBackdrop != b.artworkBackdrop || a.glassHeader != b.glassHeader) return SGPreviewArtwork;
    if (a.lyrics != b.lyrics) return SGPreviewLyrics;
    if (a.quality != b.quality || a.choruses != b.choruses) return SGPreviewProgress;
    if (a.volume != b.volume) return SGPreviewVolume;
    if (a.deviceName != b.deviceName || a.litDevice != b.litDevice || a.device != b.device) return SGPreviewDevices;
    if (a.shuffle != b.shuffle || a.repeat != b.repeat || a.coverColor != b.coverColor) return SGPreviewButtons;
    if (a.add != b.add || a.queue != b.queue || a.share != b.share || a.spotifyIcons != b.spotifyIcons) return SGPreviewFooter;
    return SGPreviewNone;
}

static NSString *clockText(double seconds) {
    NSInteger t=(NSInteger)MAX(0,floor(isfinite(seconds)?seconds:0));
    return [NSString stringWithFormat:@"%ld:%02ld",(long)t/60,(long)t%60];
}
static UIColor *artworkColor(UIImage *image) {
    if (!image.CGImage) return SGColorRGB(0xEFA7CC);
    unsigned char rgba[4]={0}; CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(rgba,1,1,8,4,space,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return SGColorRGB(0xEFA7CC);
    CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
    CGContextDrawImage(ctx,CGRectMake(0,0,1,1),image.CGImage); CGContextRelease(ctx);
    UIColor *rgb=[UIColor colorWithRed:rgba[0]/255. green:rgba[1]/255. blue:rgba[2]/255. alpha:1];
    CGFloat h=0,s=0,b=0,a=1; [rgb getHue:&h saturation:&s brightness:&b alpha:&a];
    return [UIColor colorWithHue:h saturation:MAX(.22,s) brightness:MAX(.45,b) alpha:1];
}
static UIImageView *glyph(NSString *symbol) {
    UIImageView *image = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
    image.contentMode = UIViewContentModeScaleAspectFit;
    image.tintColor = UIColor.whiteColor;
    return image;
}

static UILabel *text(NSString *title, UIColor *color) {
    UILabel *label = [UILabel new];
    label.text = SGL(title);
    label.textColor = color;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.65;
    return label;
}

@interface SGPlayerControlsPreview () <SGPlayerStateObserver>
@end

@implementation SGPlayerControlsPreview {
    SGPlayerPreviewStateProvider _provider;
    SGPlayerPreviewState _state;
    BOOL _read, _showQueue, _shownCurrent;
    NSString *_trackURI; NSURL *_artworkURL;
    CGFloat _position; UIColor *_coverColor;
    SGPreviewPart _focus;
    CAGradientLayer *_backdrop;
    UIView *_artwork, *_queueSample, *_progress, *_progressFill, *_markers[2], *_volumeTrack, *_volumeFill, *_outline;
    UILabel *_source, *_heading, *_artworkLabel, *_lyrics, *_quality, *_deviceName, *_elapsed, *_remaining;
    UIImageView *_coverImage, *_down, *_more, *_lyricButton, *_shuffle, *_previous, *_play, *_next, *_repeat, *_add, *_queue, *_share, *_device, *_speaker;
    UIStackView *_buttons, *_footer;
}

- (instancetype)initWithProvider:(SGPlayerPreviewStateProvider)provider {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _provider = [provider copy];
    self.backgroundColor = SGColorRGB(0x171C26);
    self.layer.cornerRadius = 24;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitImage;
    self.accessibilityLabel = SGL(@"Player preview");
    self.accessibilityIdentifier = @"player-controls-preview";

    _backdrop = [CAGradientLayer layer];
    _backdrop.actions = @{@"colors": NSNull.null, @"bounds": NSNull.null, @"position": NSNull.null};
    [_backdrop setStartPoint:CGPointMake(0.1, 0)];
    [_backdrop setEndPoint:CGPointMake(0.9, 1)];
    [self.layer addSublayer:_backdrop];

    _artwork = [UIView new];
    _artwork.backgroundColor = SGColorRGB(0xCF315F);
    _artwork.layer.cornerRadius = 7;
    _artwork.clipsToBounds = YES;
    _artwork.accessibilityIdentifier = @"preview-artwork";
    _coverImage = [UIImageView new];
    _coverImage.contentMode = UIViewContentModeScaleAspectFill;
    _coverImage.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _coverImage.accessibilityIdentifier = @"preview-track-cover";
    [_artwork addSubview:_coverImage];
    [self addSubview:_artwork];
    _queueSample = [UIView new];
    _queueSample.backgroundColor = [UIColor colorWithWhite:1 alpha:0.11];
    _queueSample.layer.cornerRadius = 7;
    _queueSample.accessibilityIdentifier = @"preview-queue";
    for (NSUInteger i = 0; i < 4; i++) {
        UIView *line = [UIView new];
        line.backgroundColor = [UIColor colorWithWhite:1 alpha:i % 2 ? 0.35 : 0.8];
        line.layer.cornerRadius = 2;
        [_queueSample addSubview:line];
    }
    [self addSubview:_queueSample];

    UIColor *dim = [UIColor colorWithWhite:1 alpha:0.68];
    _source = text(@"Player", UIColor.whiteColor);
    _source.textAlignment = NSTextAlignmentCenter;
    _down = glyph(@"chevron.down"); _more = glyph(@"ellipsis");
    for (UIImageView *button in @[_down,_more]) { button.backgroundColor=[UIColor colorWithWhite:0 alpha:.15]; button.contentMode=UIViewContentModeCenter; }
    _elapsed=text(@"",dim); _remaining=text(@"",dim); _remaining.textAlignment=NSTextAlignmentRight;
    _elapsed.accessibilityIdentifier=@"preview-elapsed"; _remaining.accessibilityIdentifier=@"preview-remaining";
    [self addSubview:_elapsed]; [self addSubview:_remaining];
    [self addSubview:_source]; [self addSubview:_down]; [self addSubview:_more];
    _heading = text(@"Not Playing", UIColor.whiteColor); _heading.accessibilityIdentifier=@"preview-track-title";
    _artworkLabel = text(@"", dim); _artworkLabel.accessibilityIdentifier=@"preview-track-artist";
    _lyrics = text(@"Lyrics line", UIColor.whiteColor);
    _lyrics.accessibilityIdentifier = @"preview-lyrics";
    _quality = text(@"Streaming quality", dim);
    _quality.accessibilityIdentifier = @"preview-quality";
    _deviceName = text(@"Headphones", dim);
    _deviceName.textAlignment = NSTextAlignmentCenter;
    _deviceName.accessibilityIdentifier = @"preview-device-name";
    for (UIView *view in @[_heading, _artworkLabel, _lyrics, _quality, _deviceName]) [self addSubview:view];

    _progress = [UIView new]; _progress.backgroundColor = [UIColor colorWithWhite:1 alpha:0.27]; _progress.layer.cornerRadius = 2;
    _progress.accessibilityIdentifier = @"preview-progress";
    _progressFill = [UIView new]; _progressFill.backgroundColor = UIColor.whiteColor; _progressFill.layer.cornerRadius = 2;
    [_progress addSubview:_progressFill];
    for (NSUInteger i = 0; i < 2; i++) {
        _markers[i] = [UIView new];
        _markers[i].backgroundColor = UIColor.systemYellowColor;
        _markers[i].accessibilityIdentifier = @"preview-chorus-marker";
        [_progress addSubview:_markers[i]];
    }
    [self addSubview:_progress];

    _shuffle = glyph(@"shuffle"); _shuffle.accessibilityIdentifier = @"preview-shuffle";
    _previous = glyph(@"backward.fill");
    _play = glyph(@"play.fill"); _play.accessibilityIdentifier=@"preview-play";
    _next = glyph(@"forward.fill");
    _repeat = glyph(@"repeat"); _repeat.accessibilityIdentifier = @"preview-repeat";
    _buttons = [[UIStackView alloc] initWithArrangedSubviews:@[_shuffle, _previous, _play, _next, _repeat]];
    _buttons.axis = UILayoutConstraintAxisHorizontal;
    _buttons.distribution = UIStackViewDistributionFillEqually;
    _buttons.alignment = UIStackViewAlignmentCenter;
    for (UIImageView *v in _buttons.arrangedSubviews) v.contentMode=UIViewContentModeCenter;
    _buttons.accessibilityIdentifier = @"preview-buttons";
    [self addSubview:_buttons];

    _add = glyph(@"plus.circle"); _add.accessibilityIdentifier = @"preview-add";
    _queue = glyph(@"list.bullet"); _queue.accessibilityIdentifier = @"preview-queue-button";
    _share = glyph(@"square.and.arrow.up"); _share.accessibilityIdentifier = @"preview-share";
    _device = glyph(@"hifispeaker"); _device.accessibilityIdentifier = @"preview-device";
    _lyricButton=glyph(@"quote.bubble"); _lyricButton.accessibilityIdentifier=@"preview-lyrics-button";
    BOOL redesigned = _provider && _provider().redesigned;
    if (redesigned) [self addSubview:_add];
    _footer = [[UIStackView alloc] initWithArrangedSubviews:redesigned ? @[_lyricButton,_device,_queue] : @[_add,_queue,_share,_device]];
    _footer.axis = UILayoutConstraintAxisHorizontal;
    _footer.distribution = UIStackViewDistributionFillEqually;
    _footer.alignment=UIStackViewAlignmentCenter;
    for (UIImageView *v in _footer.arrangedSubviews) v.contentMode=UIViewContentModeCenter;
    _footer.accessibilityIdentifier = @"preview-footer";
    [self addSubview:_footer];

    _speaker = glyph(@"speaker.wave.2"); _speaker.tintColor = dim;
    _speaker.accessibilityIdentifier = @"preview-volume-icon";
    _volumeTrack = [UIView new]; _volumeTrack.backgroundColor = [UIColor colorWithWhite:1 alpha:0.25];
    _volumeTrack.layer.cornerRadius = 2; _volumeTrack.accessibilityIdentifier = @"preview-volume";
    _volumeFill = [UIView new]; _volumeFill.backgroundColor = UIColor.whiteColor; _volumeFill.layer.cornerRadius = 2;
    [_volumeTrack addSubview:_volumeFill];
    [self addSubview:_speaker]; [self addSubview:_volumeTrack];

    _outline = [UIView new];
    _outline.layer.borderWidth = 1.5;
    _outline.layer.cornerRadius = 8;
    _outline.layer.cornerCurve = kCACornerCurveContinuous;
    _outline.userInteractionEnabled = NO;
    _outline.accessibilityIdentifier = @"preview-focus";
    [self addSubview:_outline];
    _coverColor=SGColorRGB(0xEFA7CC);
    [self refresh];
    SGAddPlayerStateObserver(self);
    [self reloadTrack];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(prefsChanged:) name:NSUserDefaultsDidChangeNotification object:nil];
    return self;
}

- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

- (void)prefsChanged:(NSNotification *)note {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGPlayerControlsPreview *preview = weakSelf;
        if (preview.window) [preview refresh];
    });
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) { [self refresh]; [self reloadTrack]; }
}

- (BOOL)refresh {
    if (!_provider) return NO;
    SGPlayerPreviewState next = _provider();
    SGPreviewPart part = _read ? changedPart(_state, next) : SGPreviewNone;
    if (_read && part == SGPreviewNone) return NO;
    if (_read && next.queueInCover != _state.queueInCover) _showQueue=next.queueInCover;
    _read = YES;
    _state = next; _focus = part;
    BOOL queue = next.redesigned && next.queueInCover && _showQueue;
    _artwork.hidden = queue; _queueSample.hidden = !queue;

    _lyrics.text = SGL(next.redesigned ? @"Lyrics line" : @"Lyrics preview");
    _lyrics.hidden = !next.lyrics; _quality.hidden = !next.quality;
    for (NSUInteger i = 0; i < 2; i++) _markers[i].hidden = !next.choruses;
    _volumeTrack.hidden = _speaker.hidden = !next.volume;
    _shuffle.hidden = !next.shuffle; _repeat.hidden = !next.repeat;
    _add.hidden = !next.add; _queue.hidden = !next.queue; _share.hidden = !next.share; _device.hidden = !next.device;
    _deviceName.hidden = !next.device || !next.deviceName;
    [self applyTrackColors];
    // This is a representative public-symbol sample: no proprietary glyphs are drawn. The setting is still
    // reflected in the highlighted controls, not falsely presented as the exact host's icons.
    _buttons.accessibilityValue = next.spotifyIcons ? SGL(@"Spotify's icons") : nil;

    _artwork.layer.borderWidth = next.glassHeader ? 1 : 0;
    _artwork.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.5].CGColor;
    _outline.hidden = part == SGPreviewNone;
    _outline.layer.borderColor = SGAccentMark().CGColor;
    NSArray *focusNames = @[@"Player preview", @"Artwork", next.redesigned ? @"Lyrics line" : @"Lyrics preview", @"Streaming quality", @"Controls", @"Volume", @"Connect to a device", @"Controls"];
    self.accessibilityValue = SGL(focusNames[(NSUInteger)part]);
    [self setNeedsLayout];
    return part != SGPreviewNone;
}

// PlayerState is the app's existing read-only observer. No playback command is sent by this preview.
- (void)playerStateDidChange:(SPTPlayerState *)state { [self reloadTrack]; }
- (void)playerStateDidReport:(SPTPlayerState *)state { if (self.window) [self updateProgress:state]; }
- (void)applyTrackColors {
    UIColor *cover=_coverColor ?: SGColorRGB(0xEFA7CC), *ordinary=UIColor.whiteColor;
    for (UIImageView *button in @[_shuffle,_repeat,_add,_queue,_device]) button.tintColor=_state.coverColor?cover:ordinary;
    if (_state.litDevice) _device.tintColor=SGAccentMark();
    CGFloat h=0,s=0,b=0,a=1; [cover getHue:&h saturation:&s brightness:&b alpha:&a];
    UIColor *base=_state.redesigned||_state.artworkBackdrop?[UIColor colorWithHue:h saturation:MAX(.25,s*.7) brightness:MAX(.24,b*.55) alpha:1]:SGColorRGB(0x191919);
    UIColor *end=[UIColor colorWithHue:h saturation:s*.4 brightness:MAX(.12,b*.28) alpha:1];
    _backdrop.colors=@[(id)base.CGColor,(id)end.CGColor];
}
- (void)updateProgress:(SPTPlayerState *)state {
    double length=_shownCurrent?MAX(0,state.duration):0;
    double elapsed=length>0?MIN(length,MAX(0,state.position)):0;
    _position=length>0?elapsed/length:0;
    _elapsed.text=clockText(elapsed); _remaining.text=[@"-" stringByAppendingString:clockText(length-elapsed)];
    BOOL playing=_shownCurrent&&state.isPlaying&&!state.isPaused;
    _play.image=[UIImage systemImageNamed:playing?@"pause.fill":@"play.fill"];
    _play.accessibilityLabel=SGL(playing?@"Pause":@"Play");
    _shuffle.alpha=state.options.shufflingContext?1:.75;
    _repeat.alpha=(state.options.repeatingContext||state.options.repeatingTrack)?1:.75;
    [self setNeedsLayout];
}
- (void)showCurrentArtwork:(UIImage *)image forTrackURI:(NSString *)uri {
    SGShownTrack *shown=SGShownTrackNow();
    if (!image||!uri.length||![shown.uri isEqual:uri]) return;
    _trackURI=[uri copy]; _artworkURL=shown.artworkURL;
    if (_coverImage.image!=image) { _coverImage.image=image; _coverColor=artworkColor(image); [self applyTrackColors]; }
}
- (void)reloadTrack {
    SGShownTrack *shown=SGShownTrackNow();
    SPTPlayerState *state=SGPlayerState();
    _shownCurrent=shown.current;
    _heading.text=shown.title.length?shown.title:SGL(@"Not Playing");
    _artworkLabel.text=shown.artist ?: @"";
    id source=shown.current?state.contextMetadata[@"context_description"]:nil;
    _source.text=[source isKindOfClass:NSString.class]&&[source length]?source:SGL(@"Player");
    [self updateProgress:state];
    NSURL *url=shown.artworkURL; NSString *uri=shown.uri;
    BOOL sameURI=(!_trackURI&&!uri)||[_trackURI isEqual:uri];
    BOOL sameURL=(!_artworkURL&&!url)||[_artworkURL isEqual:url];
    if (sameURI&&sameURL&&_coverImage.image) return;
    if (!sameURI||!sameURL||!_coverImage.image) {
        _trackURI=[uri copy]; _artworkURL=url;
        _coverImage.image=SGPlaceholderArtwork(SGAccentMark());
        _coverColor=SGColorRGB(0xEFA7CC); [self applyTrackColors];
        if (!url) return;
        [self requestArtwork:shown retry:0];
    }
}
// Image-only fallback for Native and for the last track. A late answer may
// not overwrite a newer track, and a failed fetch leaves the host image intact.
- (void)requestArtwork:(SGShownTrack *)shown retry:(NSUInteger)attempt {
    NSString *uri=shown.uri; NSURL *url=shown.artworkURL;
    if (!uri.length||!url) return;
    __weak typeof(self) weak=self;
    SGShownTrackArtwork(shown,^(UIImage *image){
        SGPlayerControlsPreview *view=weak;
        if (!view||![view->_trackURI isEqual:uri]||![view->_artworkURL isEqual:url]) return;
        if (image) { [view showCurrentArtwork:image forTrackURI:uri]; return; }
        if (attempt>=2||!view.window) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((attempt+1)*1.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            SGPlayerControlsPreview *next=weak;
            if (next.window&&[next->_trackURI isEqual:uri]&&[next->_artworkURL isEqual:url]) [next requestArtwork:shown retry:attempt+1];
        });
    });
}
- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(size.width, _state.redesigned ? 202 : 250); }

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    if (width <= 0 || height <= 0) return;
    CGFloat u=MIN(1,height/202), inset=MAX(5,width*.065), across=MAX(1,width-2*inset);
    CGFloat art=MIN(across,height*.44);
    CGFloat buttonsY=height*.84, footerY=height*.925;
    BOOL mirrored=self.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;
    CGRect (^position)(CGFloat,CGFloat,CGFloat,CGFloat)=^CGRect(CGFloat x,CGFloat y,CGFloat w,CGFloat h) {
        return CGRectMake(mirrored?width-x-w:x,y,w,h);
    };
    _backdrop.frame=self.bounds;
    _artwork.frame=_queueSample.frame=position((width-art)/2,height*.174,art,art);
    _coverImage.frame=_artwork.bounds;
    _source.font=[UIFont systemFontOfSize:MAX(6,width*.047) weight:UIFontWeightSemibold];
    _source.frame=position(inset+across*.16,height*.055,across*.68,height*.055);
    CGFloat headerSide=width*.11;
    _down.frame=position(inset,height*.056,headerSide,headerSide);
    _more.frame=position(width-inset-headerSide,height*.056,headerSide,headerSide);
    for (UIImageView *v in @[_down,_more]) { v.layer.cornerRadius=headerSide/2; v.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:width*.042 weight:UIImageSymbolWeightMedium]; }
    for (NSUInteger i=0;i<_queueSample.subviews.count;i++) {
        UIView *line=_queueSample.subviews[i];
        line.frame=CGRectMake(art*.1,art*(.15+i*.18),art*(i%2?.5:.72),MAX(2,art*.04));
    }
    _heading.font=[UIFont systemFontOfSize:MAX(6,width*.055) weight:UIFontWeightSemibold];
    _artworkLabel.font=_lyrics.font=[UIFont systemFontOfSize:MAX(6,width*.045) weight:UIFontWeightMedium];
    _quality.font=_deviceName.font=[UIFont systemFontOfSize:MAX(6,width*.04)];
    CGFloat titleWidth=_state.redesigned?across-width*.12:across;
    _heading.frame=position(inset,height*.64,titleWidth,height*.042);
    _artworkLabel.frame=position(inset,height*.682,titleWidth,height*.035);
    if (_state.redesigned) { _add.frame=position(width-inset-width*.068,height*.658,width*.068,width*.068); }
    _lyrics.frame=position(inset,height*.716,across,height*.026);
    _progress.frame=position(inset,height*.749,across,MAX(2,width*.014));
    _progressFill.frame=CGRectMake(0,0,across*_position,_progress.bounds.size.height);
    for(NSUInteger i=0;i<2;i++) _markers[i].frame=CGRectMake(across*(i?.74:.33),0,2,_progress.bounds.size.height);
    _elapsed.font=_remaining.font=[UIFont systemFontOfSize:MAX(5,width*.032)];
    _elapsed.frame=position(inset,height*.764,across*.25,height*.026);
    _remaining.frame=position(inset+across*.75,height*.764,across*.25,height*.026);
    _quality.textAlignment=NSTextAlignmentCenter; _quality.frame=position(inset+across*.26,height*.764,across*.48,height*.031);
    _buttons.frame=position(inset,buttonsY-height*.034,across,height*.068);
    for (UIImageView *v in _buttons.arrangedSubviews) {
        CGFloat points=(v==_shuffle||v==_repeat)?width*.061:v==_play?width*.10:width*.085;
        v.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:MAX(7,points) weight:UIImageSymbolWeightMedium];
    }
    _footer.frame=position(inset,footerY-height*.025,across,height*.046);
    for (UIImageView *v in _footer.arrangedSubviews) v.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:MAX(7,width*.065) weight:UIImageSymbolWeightMedium];
    _deviceName.frame=position(inset+across*.48,height*.95,across*.52,height*.037);
    _speaker.frame=position(inset,height*.794,10*u,10*u);
    _volumeTrack.frame=position(inset+14*u,height*.804,MAX(1,across-14*u),2*u);
    _volumeFill.frame=CGRectMake(0,0,_volumeTrack.bounds.size.width*.65,_volumeTrack.bounds.size.height);
    UIView *focused=nil;
    switch (_focus) {
      case SGPreviewArtwork: focused=_artwork.hidden?_queueSample:_artwork; break;
      case SGPreviewLyrics: focused=_lyrics; break;
      case SGPreviewProgress: focused=_progress; break;
      case SGPreviewButtons: focused=_buttons; break;
      case SGPreviewDevices: case SGPreviewFooter: focused=_footer; break;
      case SGPreviewVolume: focused=_volumeTrack; break;
      default: break;
    }
    if(focused) _outline.frame=CGRectInset(focused.frame,-3,-2);
}
@end

SGModRow *SGPlayerControlsPreviewRow(SGPlayerPreviewStateProvider provider) {
    // No action or search result; this is a demonstration next to the controls that actually set the values.
    SGModRow *row = [SGModRow new];
    row.cell = ^UITableViewCell *(UITableView *table) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.backgroundColor = SGCardBackground();
        SGPlayerControlsPreview *preview = [[SGPlayerControlsPreview alloc] initWithProvider:provider];
        preview.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:preview];
        [NSLayoutConstraint activateConstraints:@[
            [preview.centerXAnchor constraintEqualToAnchor:cell.contentView.centerXAnchor],
            [preview.widthAnchor constraintEqualToAnchor:preview.heightAnchor multiplier:.462],
            [preview.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:10],
            [preview.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-10],
            [preview.heightAnchor constraintEqualToConstant:[preview sizeThatFits:CGSizeZero].height],
        ]];
        return cell;
    };
    return row;
}
