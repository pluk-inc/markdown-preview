#import "page.h"
#import <Accelerate/Accelerate.h>

static const uint32_t IMAGE = IMAGE_BUTTON;
static const double SIZE = 28, GAP = 8;

static struct { HitKind kind; long id; double x, y, width, height; } block;
static bool hot, placed;
static double copied_until;
static NSString *sent;

static double gap(void) { return block.height < SIZE + 4 * GAP ? fmax(0, (block.height - SIZE) / 2) : GAP; }

static double top_of(double scroll) {
    double view_top = scroll / shown.look.scale - top_margin(shown.look);
    return fmin(fmax(block.y + gap(), view_top + GAP), block.y + block.height - SIZE - gap());
}

static bool spot(double scroll, long *x, long *y, int *size) {
    double scale = shown.look.scale;
    *size = (int)lround(SIZE * scale);
    *x = lround((block.x + block.width - SIZE - gap() + left_edge(&shown, view.width)) * scale);
    *y = lround((top_of(scroll) + top_margin(shown.look)) * scale) - scroll;
    return block.kind && *y >= 0 && *y + *size <= view.height && *x >= 0 && *x + *size <= view.width;
}

int look_at_button(bool inside, double x, double y, double scroll) {
    typeof(block) was = block, now = {0};
    bool was_hot = hot;
    double at_x = x, at_y = y - scroll;
    page_point(&shown, view.width, &x, &y);
    mdcore_code_block code;
    mdcore_figure figure;
    long found = inside ? mdcore_code_block_at(shown.core, x, y, &code) : 0;
    if (found == 1) now = (typeof(block)){HIT_COPY, code.id, code.x, code.y, code.width, code.height};
    else if (inside && found == 0 && (found = mdcore_figure_at(shown.core, x, y, &figure)) == 1)
        now = (typeof(block)){HIT_FIGURE, figure.block, figure.x, figure.y, figure.width, figure.height};
    if (found < 0) return -1;
    block = now;
    long left, top;
    int size;
    hot = spot(scroll, &left, &top, &size) && at_x >= left && at_x <= left + size && at_y >= top && at_y <= top + size;
    if (!hot) copied_until = 0;
    return hot != was_hot || block.kind != was.kind || block.id != was.id || block.x != was.x || block.y != was.y ||
           block.width != was.width || block.height != was.height;
}

bool on_button(Hit *hit) {
    bool on = hot || block.kind == HIT_FIGURE;
    if (on) *hit = (Hit){block.kind, nil, block.id};
    return on;
}

NSString *copy_code(void) {
    long length = 0;
    const char *text = mdcore_code_text(shown.core, block.id, &length);
    NSString *answer = copy_bytes(text, length);
    copied_until = answer == COPIED ? now_ms() + 3000 : 0;
    return answer;
}

double copy_ends(void) { return copied_until; }

void forget_copy(void) { copied_until = 0; }

void forget_button(void) {
    sent = nil;
    placed = false;
}

static void paint_clear(void *pixels, int width, int height, double scale, void (^draw)(void)) {
    CGContextRef cg = CGBitmapContextCreate(pixels, (size_t)width, (size_t)height, 8, (size_t)width * 4, NSColorSpace.sRGBColorSpace.CGColorSpace,
                                            kCGImageAlphaPremultipliedLast | (uint32_t)kCGBitmapByteOrder32Big);
    CGContextTranslateCTM(cg, 0, height);
    CGContextScaleCTM(cg, scale, -scale);
    NSGraphicsContext *before = NSGraphicsContext.currentContext;
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES];
    draw();
    NSGraphicsContext.currentContext = before;
    CGContextRelease(cg);
    vImage_Buffer all = {pixels, (vImagePixelCount)height, (vImagePixelCount)width, (size_t)width * 4};
    vImageUnpremultiplyData_RGBA8888(&all, &all, kvImageNoFlags);
}

bool send_drawn(uint32_t image, NSString *__strong *sent, NSString *what, int width, int height, double scale, void (^draw)(void)) {
    mdcore_color text = shade(shown.look, 1), page = shade(shown.look, 0);
    NSString *wanted = [NSString stringWithFormat:@"%@ %d %d %d.%d.%d %d.%d.%d", what, width, height, text.r, text.g, text.b, page.r, page.g, page.b];
    if ([*sent isEqual:wanted]) return true;
    if (!share_image(image, width, height, ^(void *pixels) { paint_clear(pixels, width, height, scale, draw); })) return false;
    send_image(image, width, height);
    *sent = wanted;
    return true;
}

static void draw_face(NSString *symbol, bool lit, Look look) {
    [system_color(shade(look, lit ? 0.16 : 0.09)) set];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0, 0, SIZE, SIZE) xRadius:7 yRadius:7] fill];
    NSImageSymbolConfiguration *style = [[NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightMedium]
        configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[system_color(shade(look, lit ? 0.95 : 0.7))]]];
    NSImage *image = [[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] imageWithSymbolConfiguration:style];
    NSSize part = image.size;
    [image drawInRect:NSMakeRect((SIZE - part.width) / 2, (SIZE - part.height) / 2, part.width, part.height) fromRect:NSZeroRect
            operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
}

void prepare_button(void) {
    Look look = shown.look;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        int size = (int)SIZE;
        NSMutableData *pixels = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        paint_clear(pixels.mutableBytes, size, size, 1, ^{ draw_face(@"square.on.square", false, look); });
    });
}

static bool send_button(int size) {
    NSString *symbol = block.kind == HIT_FIGURE ? @"arrow.up.left.and.arrow.down.right" : copied_until > 0 ? @"checkmark" : @"square.on.square";
    bool lit = hot;
    return send_drawn(IMAGE, &sent, [NSString stringWithFormat:@"%@ %d", symbol, lit], size, size, size / SIZE, ^{ draw_face(symbol, lit, shown.look); });
}

void draw_button(long scroll) {
    long x, y;
    int size;
    bool fits = spot(scroll, &x, &y, &size) && send_button(size);
    if (fits) place_image(IMAGE, 1, 3, x, y, size, size);
    else if (placed) remove_image(IMAGE);
    placed = fits;
}
