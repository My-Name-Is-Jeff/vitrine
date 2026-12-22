// Album redesign: what Apple Music's editors wrote about the album, where the Music app has it, between the count of its
// songs and the copyright: a line or two, and the whole of it in a sheet at a tap. The same answer has the album's genre,
// for the header's line. The search is the one the animated cover makes (Shared/AnimatedArtwork/SGMotionCatalog.m), in the
// US catalog, so the note is in English.
//
// The note is a view in the cell of Spotify's count (AlbumSections.x keeps that cell), which is measured taller for it.
#import "Core/SGCore.h"
#import "Core/SGGlass.h"
#import "Core/SGLanguage.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGAlbumAbout.h"
#import "Album.h"

static const CGFloat kNoteGap = 12;   // over the note, under Spotify's count

static char kAskedKey, kAboutKey, kCellsKey, kNoteKey;

#pragma mark - the sheet

@interface SGRAlbumNoteSheet : UIViewController
@end

@implementation SGRAlbumNoteSheet {
    NSString *_note;
}

- (instancetype)initWithAlbum:(NSString *)album note:(NSString *)note {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    self.title = album;
    _note = [note copy];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UITextView *text = [[UITextView alloc] initWithFrame:self.view.bounds];
    text.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    text.editable = NO;
    text.backgroundColor = UIColor.clearColor;
    text.alwaysBounceVertical = YES;
    text.textContainerInset = UIEdgeInsetsMake(SGRGrid, SGRSideMargin, 2 * SGRGrid, SGRSideMargin);
    text.adjustsFontForContentSizeCategory = YES;
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.lineSpacing = 3;
    NSMutableAttributedString *all = [[NSMutableAttributedString alloc] initWithString:_note
        attributes:@{NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleBody], NSForegroundColorAttributeName: SGRPrimary(), NSParagraphStyleAttributeName: paragraph}];
    [all appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n\nApple Music"
        attributes:@{NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], NSForegroundColorAttributeName: SGRSecondary()}]];
    text.attributedText = all;
    [self.view addSubview:text];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

static void showNote(NSString *album, NSString *note) {
    UIViewController *top = SGTopController();
    if (!top) return;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[[SGRAlbumNoteSheet alloc] initWithAlbum:album note:note]];
    SGPresentDark(nav);
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    sheet.prefersGrabberVisible = YES;
    [top presentViewController:nav animated:YES completion:nil];
}

#pragma mark - the note

@interface SGRAlbumNoteView : UIControl
@property (nonatomic, strong) SGAlbumAbout *about;
@property (nonatomic, copy) NSString *album;
@end

@implementation SGRAlbumNoteView {
    UILabel *_label;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _label = [UILabel new];
    _label.numberOfLines = 0;
    [self addSubview:_label];
    self.isAccessibilityElement = YES;
    return self;
}

- (void)setAbout:(SGAlbumAbout *)about {
    UIFont *font = SGRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryAccessibilityLarge);
    if (about == _about && [_label.font isEqual:font]) return;
    _about = about;
    _label.font = font;
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:about.teaser
        attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: SGRSecondary()}];
    if (about.note) {
        // The space before it does not break, so the word is never alone in a line of its own.
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\u00a0" stringByAppendingString:SGL(@"More")]
            attributes:@{NSFontAttributeName: SGRFont(UIFontTextStyleSubheadline, UIFontWeightSemibold, UIContentSizeCategoryAccessibilityLarge), NSForegroundColorAttributeName: SGRPrimary()}]];
    }
    _label.attributedText = text;
    self.accessibilityLabel = about.teaser;
    self.accessibilityHint = about.note ? SGL(@"More") : nil;
    self.accessibilityTraits = about.note ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    self.enabled = about.note != nil;
}

- (CGFloat)heightForWidth:(CGFloat)width {
    return ceil([_label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _label.frame = self.bounds;
}

- (void)opened {
    showNote(_album, _about.note);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    _label.alpha = highlighted ? 0.5 : 1;
}

@end

static SGAlbumAbout *aboutOn(UIView *page) {
    return page ? objc_getAssociatedObject(page, &kAboutKey) : nil;
}

// The cells that hold the count of the page's songs, one unless the list has it twice in a reuse pool.
static NSHashTable<UICollectionViewCell *> *cellsOn(UIView *page) {
    NSHashTable *cells = objc_getAssociatedObject(page, &kCellsKey);
    if (!cells) {
        cells = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(page, &kCellsKey, cells, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return cells;
}

static NSString *nameOn(UIView *page) {
    return [[objc_getAssociatedObject(page, &kAskedKey) componentsSeparatedByString:@"\n"] lastObject];
}

NSString *SGRAlbumGenre(UIView *page) {
    return aboutOn(page).genre;
}

void SGRAlbumAskAbout(UIView *page, NSString *artist, NSString *album, void (^arrived)(void)) {
    if (!artist.length || !album.length || !SGEnabled(SGRKeyAlbumNotes)) return;
    NSString *asked = [NSString stringWithFormat:@"%@\n%@", artist, album];
    if ([objc_getAssociatedObject(page, &kAskedKey) isEqualToString:asked]) return;
    objc_setAssociatedObject(page, &kAskedKey, asked, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(page, &kAboutKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakPage = page;
    SGMotionAlbumAbout(artist, album, ^(SGAlbumAbout *about) {
        UIView *strongPage = weakPage;
        if (!strongPage || ![objc_getAssociatedObject(strongPage, &kAskedKey) isEqualToString:asked]) return;
        SGLog(@"redesign album: Apple Music has %@, %@", about.teaser ? @"a note" : @"no note", about.genre ?: @"no genre");
        if (!about) return;
        objc_setAssociatedObject(strongPage, &kAboutKey, about, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (about.teaser) for (UICollectionViewCell *cell in cellsOn(strongPage)) [cell invalidateIntrinsicContentSize];
        arrived();
    });
}

// The cell is remembered whether the note is there yet or not: it is measured again when the note comes.
CGFloat SGRAlbumNoteRoom(UICollectionViewCell *cell, CGFloat width) {
    UIView *page = SGRAlbumPageOf(cell);
    if (!page || !SGEnabled(SGRKeyAlbumNotes)) return 0;
    [cellsOn(page) addObject:cell];
    SGAlbumAbout *about = aboutOn(page);
    if (!about.teaser) return 0;
    SGRAlbumNoteView *note = objc_getAssociatedObject(cell, &kNoteKey);
    if (!note) {
        note = [SGRAlbumNoteView new];
        [note addTarget:note action:@selector(opened) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(cell, &kNoteKey, note, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [cell addSubview:note];
    }
    note.album = nameOn(page);
    note.about = about;
    return kNoteGap + [note heightForWidth:width - 2 * SGRSideMargin];
}

void SGRAlbumLayNote(UICollectionViewCell *cell, CGFloat top) {
    SGRAlbumNoteView *note = objc_getAssociatedObject(cell, &kNoteKey);
    if (!note) return;
    CGFloat width = cell.bounds.size.width - 2 * SGRSideMargin;
    CGRect frame = CGRectMake(SGRSideMargin, top + kNoteGap, width, [note heightForWidth:width]);
    if (!CGRectEqualToRect(note.frame, frame)) note.frame = frame;
}

void SGRAlbumRemoveNote(UICollectionViewCell *cell) {
    UIView *note = objc_getAssociatedObject(cell, &kNoteKey);
    if (!note) return;
    [note removeFromSuperview];
    objc_setAssociatedObject(cell, &kNoteKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
