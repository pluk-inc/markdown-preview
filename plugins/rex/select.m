#import "page.h"

enum { LAYERS = 2, TALL = 256 };

static mdcore_rect *marks;
static long marks_count = -1;

void forget_marks(void) { marks_count = -1; }

static void find_marks(void) {
    if (marks_count >= 0) return;
    marks_count = 0;
    long from, to;
    bool text = mdcore_selection_range(shown.core, &from, &to) && from != to;
    long count = text ? mdcore_source_rects(shown.core, from, to, NULL, 0) : 0;
    marks = reallocf(marks, (size_t)(count + 1) * sizeof *marks);
    if (!marks) return;
    if (count > 0) marks_count = MIN(count, mdcore_source_rects(shown.core, from, to, marks, count));
    if (mdcore_front_rows_rect(shown.core, &marks[marks_count])) marks_count++;
}

static struct { int width; mdcore_color color; long shown; } layers[LAYERS];

static void send_layer(uint32_t image, mdcore_color color) {
    typeof(*layers) *layer = &layers[image - IMAGE_MARKS];
    if (layer->width == view.width && memcmp(&color, &layer->color, sizeof color) == 0) return;
    if (!share_image(image, view.width, TALL, ^(void *pixels) { memset_pattern4(pixels, &color, (size_t)view.width * TALL * 4); })) return;
    layer->width = view.width;
    layer->color = color;
    send_image(image, view.width, TALL);
}

void draw_boxes(uint32_t image, mdcore_color color, const mdcore_rect *boxes, long count, long scroll) {
    long *placed = &layers[image - IMAGE_MARKS].shown;
    if (*placed > 0) remove_image(image);
    *placed = 0;
    if (count == 0) return;
    send_layer(image, color);
    double scale = shown.look.scale, left = left_edge(&shown, view.width), top = top_margin(shown.look);
    for (long i = 0; i < count; i++) {
        long y = lround((boxes[i].y + top) * scale) - scroll, end = y + lround(boxes[i].height * scale);
        if (end <= 0 || y >= view.height) continue;
        long x = MAX(0, lround((boxes[i].x + left) * scale)), right = MIN(view.width, lround((boxes[i].x + left + boxes[i].width) * scale));
        for (y = MAX(0, y), end = MIN(end, view.height); y < end && x < right; y += TALL) place_image(image, ++*placed, image == IMAGE_MARKS ? 2 : 1, x, y, right - x, MIN(TALL, end - y));
    }
}

void draw_marks(long scroll) {
    find_marks();
    mdcore_color color = accent(shown.look);
    color.a = 0x59;
    draw_boxes(IMAGE_MARKS, color, marks, marks_count, scroll);
}

void forget_layer(void) { for (int i = 0; i < LAYERS; i++) layers[i].width = 0; }

NSString *copy_selection(void) {
    find_marks();
    long length = 0;
    const char *text = marks_count > 0 ? mdcore_selection_reader_copy(shown.core, &length) : NULL;
    return copy_bytes(text, length);
}
