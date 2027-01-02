#import "page.h"

static const uint32_t LAYER = 16;
static const int TALL = 256;
static const NSUInteger LONGEST_COPY = 4 << 20;

static mdcore_rect *marks;
static long marks_count = -1, marks_shown;
static int layer_width;
static mdcore_color layer_color;

void forget_marks(void) { marks_count = -1; }

static void find_marks(void) {
    if (marks_count >= 0) return;
    marks_count = 0;
    long from, to;
    if (!mdcore_selection_range(shown.core, &from, &to) || from == to) return;
    long count = mdcore_source_rects(shown.core, from, to, NULL, 0);
    marks = reallocf(marks, (size_t)MAX(1, count) * sizeof *marks);
    if (marks) marks_count = MIN(count, mdcore_source_rects(shown.core, from, to, marks, count));
}

static void send_layer(void) {
    mdcore_color color = accent(shown.look);
    color.a = 0x59;
    if (layer_width == view.width && memcmp(&color, &layer_color, sizeof color) == 0) return;
    if (!share_image(LAYER, view.width, TALL, ^(void *pixels) { memset_pattern4(pixels, &color, (size_t)view.width * TALL * 4); })) return;
    layer_width = view.width;
    layer_color = color;
    send_image(LAYER, view.width, TALL);
}

static void place_mark(long x, long y, long width, long height) {
    emit(@"\x1b[%ld;%ldH\x1b_Ga=p,q=2,C=1,z=1,i=%u,p=%ld,x=0,y=0,w=%ld,h=%ld,X=%ld,Y=%ld\x1b\\", y / view.cell_h + 1, x / view.cell_w + 1,
         LAYER, ++marks_shown, width, height, x % view.cell_w, y % view.cell_h);
}

void draw_marks(long scroll) {
    if (marks_shown > 0) emit(@"\x1b_Ga=d,d=i,q=2,i=%u\x1b\\", LAYER);
    marks_shown = 0;
    find_marks();
    if (marks_count == 0) return;
    send_layer();
    double scale = shown.look.scale, left = left_edge(&shown, view.width), top = top_margin(shown.look);
    for (long i = 0; i < marks_count; i++) {
        long y = lround((marks[i].y + top) * scale) - scroll, end = y + lround(marks[i].height * scale);
        if (end <= 0 || y >= view.height) continue;
        long x = MAX(0, lround((marks[i].x + left) * scale)), right = MIN(view.width, lround((marks[i].x + left + marks[i].width) * scale));
        for (y = MAX(0, y), end = MIN(end, view.height); y < end && x < right; y += TALL) place_mark(x, y, right - x, MIN(TALL, end - y));
    }
}

void forget_layer(void) { layer_width = 0; }

NSString *copy_selection(void) {
    find_marks();
    long length = 0;
    const char *text = marks_count > 0 ? mdcore_selection_reader_copy(shown.core, &length) : NULL;
    if (!text || length <= 0) return nil;
    if ((NSUInteger)length > LONGEST_COPY) return @"The selection is too long to copy";
    emit(@"\x1b]52;c;%@\x1b\\", [[NSData dataWithBytes:text length:(NSUInteger)length] base64EncodedStringWithOptions:0]);
    return @"Copied";
}
