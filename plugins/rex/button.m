#import "page.h"
#import <Accelerate/Accelerate.h>

static const uint32_t IMAGE = 17;
static const double SIZE = 28, GAP = 8;

static mdcore_code_block block;
static bool showing, hot, placed, copied;
static NSString *sent;

static double gap(void) { return block.height < SIZE + 4 * GAP ? fmax(0, (block.height - SIZE) / 2) : GAP; }

static double top_of(double scroll) {
    double view_top = scroll / shown.look.scale - top_margin(shown.look);
    return fmin(fmax(block.y + gap(), view_top + GAP), block.y + block.height - SIZE - gap());
}

bool look_at_code(bool inside, double x, double y, double scroll) {
    bool was_showing = showing, was_hot = hot;
    mdcore_code_block was = block;
    page_point(&shown, view.width, &x, &y);
    long answer = inside ? mdcore_code_block_at(shown.core, x, y, &block) : 0;
    if (answer >= 0) showing = answer == 1;
    double left = block.x + block.width - SIZE - gap(), top = top_of(scroll);
    hot = showing && x >= left && x <= left + SIZE && y >= top && y <= top + SIZE;
    if (!hot) copied = false;
    return showing != was_showing || hot != was_hot || block.id != was.id || block.x != was.x || block.y != was.y ||
           block.width != was.width || block.height != was.height;
}

bool on_copy_button(long *id) {
    *id = block.id;
    return hot;
}

NSString *copy_code(void) {
    long length = 0;
    const char *text = mdcore_code_text(shown.core, block.id, &length);
    NSString *answer = copy_bytes(text, length);
    copied = answer == COPIED;
    return answer;
}

void forget_copy(void) { copied = false; }

void forget_button(void) {
    sent = nil;
    placed = false;
}

static void draw_face(void *pixels, int size, NSString *symbol, bool lit, Look look) {
    CGContextRef cg = CGBitmapContextCreate(pixels, (size_t)size, (size_t)size, 8, (size_t)size * 4, NSColorSpace.sRGBColorSpace.CGColorSpace,
                                            kCGImageAlphaPremultipliedLast | (uint32_t)kCGBitmapByteOrder32Big);
    CGContextScaleCTM(cg, size / SIZE, size / SIZE);
    NSGraphicsContext *before = NSGraphicsContext.currentContext;
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:cg flipped:NO];
    [system_color(shade(look, lit ? 0.16 : 0.09)) set];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0, 0, SIZE, SIZE) xRadius:7 yRadius:7] fill];
    NSImageSymbolConfiguration *style = [[NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightMedium]
        configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[system_color(shade(look, lit ? 0.95 : 0.7))]]];
    NSImage *image = [[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] imageWithSymbolConfiguration:style];
    NSSize part = image.size;
    [image drawInRect:NSMakeRect((SIZE - part.width) / 2, (SIZE - part.height) / 2, part.width, part.height)];
    NSGraphicsContext.currentContext = before;
    CGContextRelease(cg);
    vImage_Buffer all = {pixels, (vImagePixelCount)size, (vImagePixelCount)size, (size_t)size * 4};
    vImageUnpremultiplyData_RGBA8888(&all, &all, kvImageNoFlags);
}

void prepare_button(void) {
    Look look = shown.look;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        int size = (int)SIZE;
        NSMutableData *pixels = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        draw_face(pixels.mutableBytes, size, @"square.on.square", false, look);
    });
}

static bool send_button(int size) {
    NSString *symbol = copied ? @"checkmark" : @"square.on.square";
    bool lit = hot;
    mdcore_color text = shade(shown.look, 1), page = shade(shown.look, 0);
    NSString *wanted = [NSString stringWithFormat:@"%@ %d %d %d.%d.%d %d.%d.%d", symbol, lit, size, text.r, text.g, text.b, page.r, page.g, page.b];
    if ([sent isEqual:wanted]) return true;
    if (!share_image(IMAGE, size, size, ^(void *pixels) { draw_face(pixels, size, symbol, lit, shown.look); })) return false;
    send_image(IMAGE, size, size);
    sent = wanted;
    return true;
}

void draw_button(long scroll) {
    double scale = shown.look.scale;
    int size = (int)lround(SIZE * scale);
    long x = lround((block.x + block.width - SIZE - gap() + left_edge(&shown, view.width)) * scale);
    long y = lround((top_of(scroll) + top_margin(shown.look)) * scale) - scroll;
    bool fits = showing && y >= 0 && y + size <= view.height && x >= 0 && x + size <= view.width && send_button(size);
    if (fits) place_image(IMAGE, 1, 2, x, y, size, size);
    else if (placed) remove_image(IMAGE);
    placed = fits;
}
