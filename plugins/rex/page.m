#import "page.h"
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static const double SLICE = 4000, COLUMN = 820, MARGIN = 24;
static const NSUInteger KEPT = 128 << 20, LONGEST = 32 << 20;

@interface PagePicture : NSObject {
  @public
    void *svg;
    NSImage *system;
    CGImageSourceRef file;
    NSSize size;
    double duration;
    long plays;
    NSMutableArray<NSNumber *> *ends;
    long wide;
    NSData *data;
    NSString *copy;
}
@end

@implementation PagePicture
- (void)dealloc {
    if (svg) mdcore_svg_close(svg);
    if (file) CFRelease(file);
}
@end

@interface Downloads : NSObject <NSURLSessionDataDelegate>
@end

static NSMutableDictionary<NSString *, id> *pictures;
static NSMutableArray<NSString *> *arrived;
static NSCache<NSString *, NSImage *> *drawn;
static NSString *folder;
static NSURLSession *session;
static NSMutableArray<NSURLSessionTask *> *waiting;
static int pending, loading;
static const int AT_ONCE = 6;
static double first_arrived;

static CGColorSpaceRef srgb(void) { return NSColorSpace.sRGBColorSpace.CGColorSpace; }

static mdcore_color hex(int v) { return (mdcore_color){(v >> 16) & 255, (v >> 8) & 255, v & 255, 255}; }

static uint8_t part(double from, double to, double amount) { return (uint8_t)lround((from + (to - from) * amount) * 255); }

static mdcore_color blend(Rgb from, Rgb to, double amount) {
    return (mdcore_color){part(from.r, to.r, amount), part(from.g, to.g, amount), part(from.b, to.b, amount), 255};
}

mdcore_color shade(Look look, double amount) { return blend(look.theme.color, look.theme.text, amount); }
static mdcore_color entry(Look look, int number) { return blend(look.theme.palette[number], look.theme.palette[number], 0); }
static bool themed(Look look) { return look.theme.entries == 0x7e; }

mdcore_color accent(Look look) { return themed(look) ? entry(look, 4) : hex(look.theme.dark ? 0x419cff : 0x0068da); }

static void set_style(void *core, Look look) {
    double size = 15 * look.zoom;
    bool dark = look.theme.dark;
    static const int code[13][2] = {
        {0x9b2393, 0xfc5fa3}, {0xc41a16, 0xfc6a5d}, {0x5d6c79, 0x6c7986}, {0x4a5560, 0x92a1b1},
        {0x1c00cf, 0xd0bf69}, {0x3900a0, 0xd0a8ff}, {0x6c36a9, 0xa167e6}, {0x0b4f79, 0x5dd8ff},
        {0x0f68a0, 0x41a1c0}, {0x326d74, 0x67b7a4}, {0x643820, 0xfd8f3f}, {0x815f03, 0xbf8555},
        {0x0e0eff, 0x5482ff}};
    static const int dark_alert[7] = {0x4493f8, 0x3fb950, 0xab7df8, 0xd29922, 0xf85149, 0x39c5cf, 0xdb6d28};
    static const int chart[7] = {0, 9, 11, 1, 5, 10, 2};
    mdcore_style s = {
        .body_font = (__bridge const void *)[NSFont systemFontOfSize:size],
        .bold_font = (__bridge const void *)[NSFont systemFontOfSize:size weight:NSFontWeightBold],
        .heading_font = (__bridge const void *)[NSFont systemFontOfSize:size weight:NSFontWeightSemibold],
        .code_font = (__bridge const void *)[NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular],
        .body_size = size, .line_height = 1.6, .zoom = look.zoom, .page_padding = 40 * look.zoom, .paper = SLICE, .paper_scrolls = true, .dark = dark,
        .text = shade(look, 1), .secondary = shade(look, 0.62), .link = accent(look),
        .code_background = shade(look, 0.06), .code_border = shade(look, 0.12), .code_block = shade(look, 0.045),
        .rule = shade(look, 0.14), .quote_bar = shade(look, 0.2), .token = hex(dark ? 0x3f638b : 0xbfdcff),
    };
    static const int code_entry[13] = {5, 2, 0, 0, 3, 6, 5, 4, 4, 6, 3, 3, 4}, alert_entry[7] = {4, 2, 5, 3, 1, 6, 3};
    for (int i = 0; i < 13; i++) s.code[i] = hex(code[i][dark]);
    for (int i = 0; i < 7 && dark; i++) s.alert[i] = hex(dark_alert[i]);
    if (dark) s.highlight = (mdcore_color){0xff, 0xd8, 0x4d, 77};
    s.critical = s.code[1];
    if (themed(look)) {
        for (int i = 0; i < 13; i++) s.code[i] = code_entry[i] ? entry(look, code_entry[i]) : shade(look, 0.5);
        for (int i = 0; i < 7; i++) s.alert[i] = entry(look, alert_entry[i]);
        s.critical = entry(look, 1);
    }
    s.chart[0] = s.link;
    for (int i = 0; i < 7; i++) s.chart[i + 1] = s.code[chart[i]];
    mdcore_set_style(core, &s);
}

NSColor *system_color(mdcore_color c) { return [NSColor colorWithSRGBRed:c.r / 255.0 green:c.g / 255.0 blue:c.b / 255.0 alpha:1]; }

static void find_times(PagePicture *picture) {
    size_t count = CGImageSourceGetCount(picture->file);
    if (count < 2) return;
    NSArray<NSArray *> *kinds = @[
        @[(id)kCGImagePropertyGIFDictionary, (id)kCGImagePropertyGIFUnclampedDelayTime, (id)kCGImagePropertyGIFLoopCount],
        @[(id)kCGImagePropertyPNGDictionary, (id)kCGImagePropertyAPNGUnclampedDelayTime, (id)kCGImagePropertyAPNGLoopCount],
        @[(id)kCGImagePropertyWebPDictionary, (id)kCGImagePropertyWebPUnclampedDelayTime, (id)kCGImagePropertyWebPLoopCount]];
    NSDictionary *all = CFBridgingRelease(CGImageSourceCopyProperties(picture->file, NULL));
    for (NSArray *kind in kinds) {
        NSDictionary *facts = all[kind[0]];
        if (!facts) continue;
        picture->plays = MAX(0, [facts[kind[2]] longValue]);
        picture->ends = [NSMutableArray array];
        for (size_t i = 0; i < count; i++) {
            NSDictionary *frame = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(picture->file, i, NULL));
            double delay = [frame[kind[0]][kind[1]] doubleValue];
            picture->duration += delay < 0.011 ? 0.1 : delay;
            [picture->ends addObject:@(picture->duration)];
        }
        return;
    }
}

static PagePicture *open_picture(NSData *data, NSURL *url, bool vector) {
    PagePicture *picture = [PagePicture new];
    picture->data = data;
    if (vector) {
        if (!data) data = [NSData dataWithContentsOfURL:url];
        picture->svg = data.length > 0 ? mdcore_svg_open(data.bytes, (long)data.length) : NULL;
        if (!picture->svg) {
            picture->system = data.length > 0 ? [[NSImage alloc] initWithData:limit_masks(data)] : nil;
            picture->size = picture->system.size;
            return picture->size.width > 0 && picture->size.height > 0 ? picture : nil;
        }
        bool repeats;
        mdcore_svg_info(picture->svg, &picture->size.width, &picture->size.height, &picture->duration, &repeats);
        picture->plays = repeats ? 0 : 1;
        return picture;
    }
    picture->file = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    if (!picture->file) return nil;
    NSDictionary *facts = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(picture->file, 0, NULL));
    double w = [facts[(id)kCGImagePropertyPixelWidth] doubleValue], h = [facts[(id)kCGImagePropertyPixelHeight] doubleValue];
    bool turned = [facts[(id)kCGImagePropertyOrientation] intValue] >= 5;
    picture->size = turned ? NSMakeSize(h, w) : NSMakeSize(w, h);
    picture->wide = (long)picture->size.width;
    find_times(picture);
    return w > 0 && h > 0 ? picture : nil;
}

static bool remote(NSString *address) {
    NSString *low = address.lowercaseString;
    return [low hasPrefix:@"https://"] || [low hasPrefix:@"http://"];
}

static void load_next(void) {
    while (loading < AT_ONCE && waiting.count > 0) {
        loading++;
        [waiting.firstObject resume];
        [waiting removeObjectAtIndex:0];
    }
}

@implementation Downloads {
    NSMutableDictionary<NSNumber *, NSMutableData *> *parts;
}

- (void)URLSession:(NSURLSession *)from dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response
    completionHandler:(void (^)(NSURLSessionResponseDisposition))answer {
    bool good = [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode == 200 &&
                response.expectedContentLength <= (long long)LONGEST;
    if (!parts) parts = [NSMutableDictionary dictionary];
    if (good) parts[@(task.taskIdentifier)] = [NSMutableData data];
    answer(good ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
}

- (void)URLSession:(NSURLSession *)from dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    NSMutableData *part = parts[@(task.taskIdentifier)];
    if (part.length + data.length > LONGEST) [task cancel];
    else [part appendData:data];
}

- (void)URLSession:(NSURLSession *)from task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    NSData *data = parts[@(task.taskIdentifier)];
    [parts removeObjectForKey:@(task.taskIdentifier)];
    NSString *address = task.taskDescription;
    PagePicture *picture = !error && data ? open_picture(data, nil, [task.response.MIMEType containsString:@"svg"]) : nil;
    @synchronized(pictures) {
        if (from != session) return;
        pending--;
        loading--;
        load_next();
        if (picture) {
            pictures[address] = picture;
            if (arrived.count == 0) first_arrived = now_ms();
            [arrived addObject:address];
        }
    }
    wake_up();
}
@end

static void download(NSString *address) {
    NSURL *url = [NSURL URLWithString:address];
    if (!url) return;
    if (!session) {
        NSURLSessionConfiguration *settings = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        settings.timeoutIntervalForRequest = 15;
        settings.timeoutIntervalForResource = 60;
        session = [NSURLSession sessionWithConfiguration:settings delegate:[Downloads new] delegateQueue:nil];
        waiting = [NSMutableArray array];
    }
    pending++;
    NSURLSessionDataTask *task = [session dataTaskWithURL:url];
    task.taskDescription = address;
    [waiting addObject:task];
    load_next();
}

NSString *file_of(NSString *address, NSString *from) {
    NSString *name = [address componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"?#"]].firstObject;
    name = name.stringByRemovingPercentEncoding ?: name;
    return (name.isAbsolutePath ? name : [from stringByAppendingPathComponent:name]).stringByStandardizingPath;
}

static PagePicture *picture_of(NSString *address) {
    @synchronized(pictures) {
        id found = pictures[address];
        if (!found) {
            if (remote(address)) {
                download(address);
            } else if (![address containsString:@"://"]) {
                NSString *file = file_of(address, folder);
                found = open_picture(nil, [NSURL fileURLWithPath:file], [file.pathExtension.lowercaseString isEqualToString:@"svg"]);
            }
            pictures[address] = found ?: NSNull.null;
        }
        return [found isKindOfClass:PagePicture.class] ? found : nil;
    }
}

void use_folder(NSString *name) {
    if (!pictures) {
        pictures = [NSMutableDictionary dictionary];
        arrived = [NSMutableArray array];
        drawn = [NSCache new];
        drawn.totalCostLimit = KEPT;
    }
    @synchronized(pictures) {
        folder = name;
        [session invalidateAndCancel];
        session = nil;
        pending = loading = 0;
        [pictures removeAllObjects];
        [arrived removeAllObjects];
    }
    forget_drawn();
}

void forget_files(void) {
    @synchronized(pictures) {
        for (NSString *address in pictures.allKeys) {
            if (!remote(address)) [pictures removeObjectForKey:address];
        }
    }
    forget_drawn();
}

void forget_drawn(void) { [drawn removeAllObjects]; }

bool downloading(void) {
    @synchronized(pictures) { return pending > 0 || arrived.count > 0; }
}

NSArray<NSString *> *take_arrived(double patience) {
    @synchronized(pictures) {
        if (arrived.count == 0 || (pending > 0 && now_ms() - first_arrived < patience)) return @[];
        NSArray *list = [arrived copy];
        [arrived removeAllObjects];
        return list;
    }
}

static void give_sizes(void *core, NSArray<NSString *> *addresses) {
    NSMutableArray<NSData *> *keys = [NSMutableArray array];
    mdcore_image_size *sizes = calloc(addresses.count + 1, sizeof *sizes);
    for (NSString *address in addresses) {
        PagePicture *picture = picture_of(address);
        [keys addObject:[address dataUsingEncoding:NSUTF8StringEncoding]];
        sizes[keys.count - 1] = (mdcore_image_size){keys.lastObject.bytes, (long)keys.lastObject.length,
            picture ? picture->size.width : 0, picture ? picture->size.height : 0, picture ? picture->wide : 0};
    }
    if (keys.count > 0) mdcore_set_image_sizes(core, sizes, (long)keys.count);
    free(sizes);
}

double column_width(Look look, int width) {
    double room = width / look.scale;
    return fmin(COLUMN * look.zoom, room - 2 * fmin(40 * look.zoom, room * 0.05));
}

double top_margin(Look look) { return MARGIN * look.zoom; }

bool same_look(Look a, Look b) {
    return memcmp(&a.theme, &b.theme, offsetof(Theme, entries)) == 0 && a.theme.entries == b.theme.entries && a.zoom == b.zoom && a.scale == b.scale;
}

static void list_wide(Layout *page) {
    free(page->wide);
    page->wide = NULL;
    page->wide_count = mdcore_scrolling_codes(page->core, 0, INFINITY, NULL, 0);
    if (page->wide_count <= 0) return;
    mdcore_scrolling_code *found = calloc((size_t)page->wide_count, sizeof *found);
    page->wide = calloc((size_t)page->wide_count, sizeof *page->wide);
    page->wide_count = MIN(page->wide_count, mdcore_scrolling_codes(page->core, 0, INFINITY, found, page->wide_count));
    for (long i = 0; i < page->wide_count; i++) page->wide[i].place = found[i];
    free(found);
}

static void forget_pages(void);

bool same_layout(const Layout *page) { return page->revision == mdcore_document_revision(page->core); }

static bool settle(Layout *page, bool (^stale)(void)) {
    for (int pass = 0; pass < 20 && !mdcore_paper_lay_out(page->core); pass++) {
        if (stale && stale()) return false;
        NSMutableArray<NSString *> *wanted = [NSMutableArray array];
        long length, w, h;
        const char *bytes;
        while ((bytes = mdcore_image_wanted(page->core, &length, &w, &h))) {
            NSString *address = [[NSString alloc] initWithBytes:bytes length:(NSUInteger)length encoding:NSUTF8StringEncoding];
            if (address) [wanted addObject:address];
        }
        give_sizes(page->core, wanted);
    }
    page->pages = mdcore_paper_pages(page->core);
    forget_pages();
    double top = 0, height = 0;
    if (page->pages > 0) mdcore_paper_page(page->core, page->pages - 1, &top, &height);
    page->px = (long)ceil((top + height + 2 * top_margin(page->look)) * page->look.scale);
    list_wide(page);
    page->revision = mdcore_document_revision(page->core);
    return true;
}

bool lay_out_page(Layout *page, bool (^stale)(void)) {
    double start = now_ms();
    set_style(page->core, page->look);
    mdcore_resize(page->core, page->column, SLICE, page->look.scale);
    bool done = settle(page, stale);
    page->ms = now_ms() - start;
    return done;
}

void settle_again(Layout *page) {
    forget_finds();
    forget_links();
    forget_marks();
    settle(page, nil);
}

bool take_folds(void *from, void *to) {
    enum { SOME = 256 };
    mdcore_block_info *was = calloc(SOME, sizeof *was), *now = calloc(SOME, sizeof *now);
    bool changed = false;
    for (long first = 0, count = SOME; count == SOME && was && now; first += SOME) {
        count = MIN(mdcore_blocks(from, first, was, SOME), mdcore_blocks(to, first, now, SOME));
        for (long i = 0; i < count; i++) {
            if (was[i].fold != MDCORE_FOLD_NONE && now[i].fold != MDCORE_FOLD_NONE && was[i].fold != now[i].fold)
                changed |= mdcore_fold_toggle_block(to, first + i, false);
        }
    }
    free(was);
    free(now);
    return changed;
}

bool give_arrived(Layout *page, NSArray<NSString *> *addresses) {
    if (addresses.count == 0) return false;
    give_sizes(page->core, addresses);
    settle_again(page);
    return true;
}

static size_t frame_at(PagePicture *picture, double time) {
    size_t frame = 0;
    while (frame + 1 < picture->ends.count && time >= picture->ends[frame].doubleValue) frame++;
    return frame;
}

static CGImageRef image_at(PagePicture *picture, double time, long width, long height) CF_RETURNS_RETAINED {
    @synchronized(picture) {
        CGImageRef made = NULL;
        if (picture->svg || picture->system) {
            CGContextRef cg = CGBitmapContextCreate(NULL, (size_t)width, (size_t)height, 8, 0, srgb(),
                                                    kCGImageAlphaPremultipliedFirst | (uint32_t)kCGBitmapByteOrder32Little);
            if (cg && picture->system) {
                NSGraphicsContext *before = NSGraphicsContext.currentContext;
                NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:cg flipped:NO];
                [picture->system drawInRect:NSMakeRect(0, 0, width, height)];
                NSGraphicsContext.currentContext = before;
                made = CGBitmapContextCreateImage(cg);
            } else if (cg && mdcore_svg_draw(picture->svg, time, width, height, CGBitmapContextGetData(cg), (long)CGBitmapContextGetBytesPerRow(cg))) {
                made = CGBitmapContextCreateImage(cg);
            }
            CGContextRelease(cg);
        } else {
            made = CGImageSourceCreateThumbnailAtIndex(picture->file, frame_at(picture, time), (__bridge CFDictionaryRef)@{
                (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                (id)kCGImageSourceShouldCacheImmediately: @YES,
                (id)kCGImageSourceThumbnailMaxPixelSize: @(MAX(width, height)),
            });
        }
        return made;
    }
}

static NSImage *fitted(PagePicture *picture, NSString *address, NSRect rect, double scale) {
    long width = lround(rect.size.width * scale), height = lround(rect.size.height * scale);
    if (width < 1 || height < 1 || width * height > 64 << 20) return nil;
    NSString *key = [NSString stringWithFormat:@"%ld %ld %@", width, height, address];
    NSImage *found = [drawn objectForKey:key];
    if (found) return found;
    CGImageRef made = image_at(picture, picture->svg ? picture->duration : 0, width, height);
    if (!made) return nil;
    found = [[NSImage alloc] initWithCGImage:made size:rect.size];
    CGImageRelease(made);
    [drawn setObject:found forKey:key cost:(NSUInteger)(width * height * 4)];
    return found;
}

static NSString *address_of(const char *bytes, long length) {
    return [[NSString alloc] initWithBytes:bytes length:(NSUInteger)length encoding:NSUTF8StringEncoding];
}

static mdcore_paper_image *list_pictures(const Layout *page, long number, long *count) {
    *count = mdcore_paper_images(page->core, number, NULL, 0);
    mdcore_paper_image *list = calloc((size_t)MAX(1, *count), sizeof *list);
    *count = MIN(*count, mdcore_paper_images(page->core, number, list, *count));
    return list;
}

typedef struct { double top, height; } Edges;

@interface Placed : NSObject {
    @public NSString *address;
    @public NSRect place;
    @public double radius;
}
@end
@implementation Placed
@end

static NSMutableDictionary<NSNumber *, NSArray<Placed *> *> *placed;
static NSData *edges;
static void *placed_core;

static void forget_pages(void) {
    @synchronized(PagePicture.class) { placed_core = NULL; }
}

static NSData *edges_of(const Layout *page) {
    @synchronized(PagePicture.class) {
        if (placed_core == page->core) return edges;
        NSMutableData *all = [NSMutableData dataWithLength:(NSUInteger)page->pages * sizeof(Edges)];
        Edges *list = all.mutableBytes;
        for (long i = 0; i < page->pages; i++) mdcore_paper_page(page->core, i, &list[i].top, &list[i].height);
        placed = [NSMutableDictionary dictionary];
        placed_core = page->core;
        return edges = all;
    }
}

static long first_page(const Edges *list, long count, double y) {
    long from = 0;
    while (from < count) {
        long middle = (from + count) / 2;
        if (list[middle].top + list[middle].height < y) from = middle + 1;
        else count = middle;
    }
    return from;
}

static NSArray<Placed *> *pictures_on(const Layout *page, long number, double top, bool ask) {
    NSArray<Placed *> *known;
    @synchronized(PagePicture.class) { known = placed[@(number)]; }
    if (known || !ask) return known;
    long count;
    mdcore_paper_image *list = list_pictures(page, number, &count);
    NSMutableArray<Placed *> *all = [NSMutableArray array];
    for (long i = 0; i < count; i++) {
        Placed *each = [Placed new];
        each->address = address_of(list[i].address, list[i].length);
        each->place = NSMakeRect(list[i].x, top + list[i].y, list[i].w, list[i].h);
        each->radius = list[i].radius;
        if (each->address) [all addObject:each];
    }
    free(list);
    @synchronized(PagePicture.class) { if (placed_core == page->core) placed[@(number)] = all; }
    return all;
}

static void draw_picture(Placed *placed, double scale) {
    PagePicture *picture = picture_of(placed->address);
    if (!picture) return;
    NSRect rect = placed->place;
    [NSGraphicsContext saveGraphicsState];
    [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:placed->radius yRadius:placed->radius] addClip];
    [fitted(picture, placed->address, rect, scale) drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
                                             fraction:1 respectFlipped:YES hints:nil];
    [NSGraphicsContext restoreGraphicsState];
}

static void draw_task(mdcore_task task, Look look) {
    NSRect box = NSInsetRect(NSMakeRect(task.x, task.y, task.size, task.size), 1, 1);
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:box xRadius:3 yRadius:3];
    mdcore_color c = task.checked ? accent(look) : shade(look, 0.35);
    [system_color(c) set];
    if (!task.checked) { [shape stroke]; return; }
    [shape fill];
    NSBezierPath *check = [NSBezierPath bezierPath];
    [check moveToPoint:NSMakePoint(NSMinX(box) + box.size.width * 0.24, NSMinY(box) + box.size.height * 0.52)];
    [check lineToPoint:NSMakePoint(NSMinX(box) + box.size.width * 0.43, NSMinY(box) + box.size.height * 0.72)];
    [check lineToPoint:NSMakePoint(NSMinX(box) + box.size.width * 0.77, NSMinY(box) + box.size.height * 0.28)];
    check.lineWidth = 1.5;
    [NSColor.whiteColor set];
    [check stroke];
}

static void draw_range(const Layout *page, CGContextRef cg, double from, double to, bool pictures) {
    NSData *all = edges_of(page);
    const Edges *list = all.bytes;
    for (long number = first_page(list, page->pages, from); number < page->pages && list[number].top <= to; number++) {
        CGContextSaveGState(cg);
        CGContextTranslateCTM(cg, 0, list[number].top);
        mdcore_paper_draw(page->core, number, cg);
        CGContextRestoreGState(cg);
        for (Placed *each in pictures_on(page, number, list[number].top, true)) {
            if (pictures && NSMinY(each->place) <= to && NSMaxY(each->place) >= from) draw_picture(each, page->look.scale);
        }
    }
    mdcore_task tasks[256];
    long boxes = MIN(256, mdcore_tasks(page->core, from, to, tasks, 256));
    for (long i = 0; i < boxes; i++) draw_task(tasks[i], page->look);
}

double left_edge(const Layout *page, int width) { return floor((width / page->look.scale - page->column) / 2); }

void page_point(const Layout *page, int width, double *x, double *y) {
    *x = *x / page->look.scale - left_edge(page, width);
    *y = *y / page->look.scale - top_margin(page->look);
}

NSArray<NSString *> *pictures_near(const Layout *page, double y, NSString *wanted) {
    NSMutableOrderedSet<NSString *> *near = [NSMutableOrderedSet orderedSet];
    double x = 0;
    page_point(page, 0, &x, &y);
    NSData *all = edges_of(page);
    const Edges *list = all.bytes;
    for (long number = first_page(list, page->pages, y - 2 * SLICE); number < page->pages && list[number].top <= y + 2 * SLICE; number++) {
        for (Placed *each in pictures_on(page, number, list[number].top, true)) {
            bool large = each->place.size.width >= 100 && each->place.size.height >= 100;
            if ((large || [each->address isEqual:wanted]) && picture_of(each->address)) [near addObject:each->address];
        }
    }
    return near.array;
}

static NSString *preview_folder;

static void remove_preview_folder(void) { [NSFileManager.defaultManager removeItemAtPath:preview_folder error:nil]; }

static NSString *preview_place(NSString *own, NSString *name) {
    if (!preview_folder) {
        preview_folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"markdown-rex-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        atexit(remove_preview_folder);
    }
    NSString *place = [preview_folder stringByAppendingPathComponent:own];
    [NSFileManager.defaultManager createDirectoryAtPath:place withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions: @0700} error:nil];
    return [place stringByAppendingPathComponent:name];
}

NSString *picture_file(NSString *address) {
    PagePicture *picture = picture_of(address);
    if (!picture->data) return file_of(address, folder);
    if (picture->copy) return picture->copy;
    NSString *type = picture->file ? [UTType typeWithIdentifier:(__bridge NSString *)CGImageSourceGetType(picture->file)].preferredFilenameExtension : @"svg";
    NSString *name = [NSURL URLWithString:address].path.lastPathComponent.stringByDeletingPathExtension;
    NSString *file = preview_place(NSUUID.UUID.UUIDString, [name.length > 1 ? name : @"picture" stringByAppendingPathExtension:type ?: @"png"]);
    if ([picture->data writeToFile:file atomically:YES]) picture->copy = file;
    return picture->copy;
}

NSString *figure_file(const Layout *page, long block) {
    double width, height, room = 24;
    if (!mdcore_figure_picture(page->core, block, NULL, &width, &height)) return nil;
    NSString *file = preview_place(@"diagram", @"Diagram.pdf");
    CGRect paper = CGRectMake(0, 0, width + 2 * room, height + 2 * room);
    CGContextRef cg = CGPDFContextCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:file], &paper, NULL);
    if (!cg) return nil;
    Rgb color = page->look.theme.color;
    CGContextBeginPage(cg, NULL);
    CGContextSetRGBFillColor(cg, color.r, color.g, color.b, 1);
    CGContextFillRect(cg, paper);
    CGContextTranslateCTM(cg, room, height + room);
    CGContextScaleCTM(cg, 1, -1);
    bool drawn = mdcore_figure_picture(page->core, block, cg, &width, &height);
    CGContextEndPage(cg);
    CGContextRelease(cg);
    return drawn ? file : nil;
}

static long links_page = -1, links_count;
static double links_top, links_end;
static mdcore_paper_link *links;
static mdcore_paper_image *images;
static long images_count;

void forget_links(void) { links_page = -1; }

static bool load_links(const Layout *page, double y) {
    if (links_page >= 0 && y >= links_top && y <= links_end) return true;
    links_page = -1;
    for (long number = 0; number < page->pages; number++) {
        double top, height;
        if (!mdcore_paper_page(page->core, number, &top, &height) || top + height < y) continue;
        if (top > y) return false;
        long room = 64;
        while (true) {
            links = reallocf(links, (size_t)room * sizeof *links);
            links_count = links ? mdcore_paper_links(page->core, number, links, room) : 0;
            if (links_count <= room) break;
            room = links_count;
        }
        free(images);
        images = list_pictures(page, number, &images_count);
        links_page = number;
        links_top = top;
        links_end = top + height;
        return true;
    }
    return false;
}

static bool inside(double x, double y, double left, double top, double width, double height) {
    return x >= left && x <= left + width && y >= top && y <= top + height;
}

static const double ROOM = 4;

bool task_at_line(NSData *source, long line, size_t *place) {
    const char *at = source.bytes, *end = at + source.length;
    for (; line > 1 && at < end; at++) {
        if (*at == '\n' || (*at == '\r' && (at + 1 == end || at[1] != '\n'))) line--;
    }
    for (; at + 2 < end && *at != '\n' && *at != '\r'; at++) {
        if (at[0] != '[' || at[2] != ']' || (at[1] != ' ' && at[1] != 'x' && at[1] != 'X')) continue;
        *place = (size_t)(at - (const char *)source.bytes);
        return true;
    }
    return false;
}

Hit hit_at(const Layout *page, int width, double x, double y) {
    page_point(page, width, &x, &y);
    long number, length;
    bool definition;
    if (mdcore_note_at(page->core, x, y, &number, &definition)) {
        const char *text = definition ? NULL : mdcore_note_text(page->core, number, &length);
        NSString *words = text ? [[NSString alloc] initWithBytes:text length:(NSUInteger)length encoding:NSUTF8StringEncoding] : nil;
        return (Hit){definition ? HIT_NOTE_TEXT : HIT_NOTE, words, number};
    }
    mdcore_task tasks[8];
    long count = MIN(8, mdcore_tasks(page->core, y - ROOM, y + ROOM, tasks, 8));
    for (long i = 0; i < count; i++) {
        if (inside(x, y, tasks[i].x - ROOM, tasks[i].y - ROOM, tasks[i].size + 2 * ROOM, tasks[i].size + 2 * ROOM)) return (Hit){HIT_TASK, nil, tasks[i].line};
    }
    if (!load_links(page, y)) return (Hit){HIT_NONE, nil, 0};
    y -= links_top;
    for (long i = 0; i < links_count; i++) {
        if (inside(x, y, links[i].x, links[i].y, links[i].w, links[i].h)) return (Hit){HIT_LINK, address_of(links[i].target, links[i].length), 0};
    }
    for (long i = 0; i < images_count; i++) {
        if (!inside(x, y, images[i].x, images[i].y, images[i].w, images[i].h)) continue;
        NSString *address = address_of(images[i].address, images[i].length);
        if (address && picture_of(address)) return (Hit){HIT_PICTURE, address, 0};
    }
    if (mdcore_fold_at(page->core, x, y + links_top)) return (Hit){HIT_FOLD, nil, 0};
    return (Hit){HIT_NONE, nil, 0};
}

static void draw_pixels(const Layout *page, void *pixels, int width, int height, double x, double y, void (^draw)(CGContextRef cg)) {
    Look look = page->look;
    CGContextRef cg = CGBitmapContextCreate(pixels, (size_t)width, (size_t)height, 8, (size_t)width * 4, srgb(),
                                            kCGImageAlphaPremultipliedLast | (uint32_t)kCGBitmapByteOrder32Big);
    CGContextSetRGBFillColor(cg, look.theme.color.r, look.theme.color.g, look.theme.color.b, 1);
    CGContextFillRect(cg, CGRectMake(0, 0, width, height));
    CGContextTranslateCTM(cg, 0, height);
    CGContextScaleCTM(cg, look.scale, -look.scale);
    CGContextTranslateCTM(cg, -x, -y);
    NSGraphicsContext *before = NSGraphicsContext.currentContext;
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES];
    draw(cg);
    NSGraphicsContext.currentContext = before;
    CGContextRelease(cg);
}

void draw_strip(const Layout *page, void *pixels, int width, int height, long y) {
    double from = y / page->look.scale - top_margin(page->look), to = from + height / page->look.scale;
    draw_pixels(page, pixels, width, height, -left_edge(page, width), from, ^(CGContextRef cg) { draw_range(page, cg, from, to, true); });
}

static bool in_wide(const Layout *page, double y) {
    for (long i = 0; i < page->wide_count; i++) {
        double top = page->wide[i].place.y;
        if (y >= top && y <= top + page->wide[i].place.height) return true;
    }
    return false;
}

NSArray<Moving *> *moving_between(const Layout *page, double top, double bottom, double *known_top, double *known_bottom) {
    NSMutableArray<Moving *> *moving = [NSMutableArray array];
    NSData *all = edges_of(page);
    const Edges *list = all.bytes;
    double from = *known_top, to = *known_bottom, scale = page->look.scale;
    for (long number = first_page(list, page->pages, from); number < page->pages && list[number].top <= to; number++) {
        double end = list[number].top + list[number].height;
        NSArray<Placed *> *placed = pictures_on(page, number, list[number].top, list[number].top <= bottom && end >= top);
        if (!placed && end < top) *known_top = end;
        if (!placed && end >= top) { *known_bottom = list[number].top; break; }
        for (Placed *each in placed) {
            PagePicture *picture = picture_of(each->address);
            NSRect place = each->place;
            if (!picture || picture->duration <= 0 || NSMinY(place) > to || NSMaxY(place) < from || in_wide(page, place.origin.y)) continue;
            if (place.size.width * scale * place.size.height * scale > 16 << 20) continue;
            Moving *made = [Moving new];
            made->address = each->address;
            made->place = place;
            made->radius = each->radius;
            made->duration = picture->duration;
            made->plays = picture->plays;
            made->picture = picture;
            [moving addObject:made];
        }
    }
    return moving;
}

unsigned long long moment_of(const Moving *moving, double time) {
    PagePicture *picture = moving->picture;
    @synchronized(picture) { return picture->svg ? mdcore_svg_state(picture->svg, time) : frame_at(picture, time); }
}

void draw_ground(const Layout *page, void *pixels, int width, int height, NSRect place) {
    draw_pixels(page, pixels, width, height, place.origin.x, place.origin.y, ^(CGContextRef cg) {
        draw_range(page, cg, place.origin.y, NSMaxY(place), false);
    });
}

bool draw_moment(const Moving *moving, double time, double scale, void *pixels, int width, int height) {
    CGImageRef image = image_at(moving->picture, time, width, height);
    if (!image) return false;
    CGContextRef cg = CGBitmapContextCreate(pixels, (size_t)width, (size_t)height, 8, (size_t)width * 4, srgb(),
                                            kCGImageAlphaPremultipliedLast | (uint32_t)kCGBitmapByteOrder32Big);
    CGPathRef edge = CGPathCreateWithRoundedRect(CGRectMake(0, 0, width, height), fmin(moving->radius * scale, width / 2.0), fmin(moving->radius * scale, height / 2.0), NULL);
    CGContextAddPath(cg, edge);
    CGContextClip(cg);
    CGContextDrawImage(cg, CGRectMake(0, 0, width, height), image);
    CGPathRelease(edge);
    CGContextRelease(cg);
    CGImageRelease(image);
    return true;
}

void draw_match(const Layout *page, void *pixels, int width, int height, double x, double y, double room) {
    double scale = page->look.scale;
    bool dark = page->look.theme.dark;
    draw_pixels(page, pixels, width, height, x - room, y - room, ^(CGContextRef cg) {
        draw_range(page, cg, y - room, y - room + height / scale, true);
        CGContextSetBlendMode(cg, dark ? kCGBlendModeScreen : kCGBlendModeMultiply);
        if (dark) CGContextSetRGBFillColor(cg, 0.55, 0.34, 0, 1);
        else CGContextSetRGBFillColor(cg, 1, 0.75, 0.1, 1);
        CGPathRef mark = CGPathCreateWithRoundedRect(CGRectMake(x - room / 2, y, width / scale - room, height / scale - 2 * room), 3, 3, NULL);
        CGContextAddPath(cg, mark);
        CGContextFillPath(cg);
        CGPathRelease(mark);
    });
}

void draw_wide_part(const Layout *page, long id, void *pixels, int width, int height, double x, double y) {
    double room = 80 * page->look.zoom;
    draw_pixels(page, pixels, width, height, x, room, ^(CGContextRef cg) {
        mdcore_paper_draw_wide(page->core, id, y - room, y + height / page->look.scale + 1, cg);
    });
}
