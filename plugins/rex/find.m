#import "page.h"

enum { MOST = IMAGE_BUTTON - IMAGE_ACTIVE };
static const double ROOM = 3;

typedef struct { mdcore_rect *boxes; long count, room; } Boxes;

static bool open_now;
static NSString *words = @"";
static long number, total;
static Boxes all, active;
static double known_top, known_end = -1;
static struct { double x, y; int width, height; } sent[MOST];
static void *searched;

bool find_open(void) { return open_now; }

NSString *find_title(NSUInteger room) {
    NSString *count = words.length == 0 ? @"" : total == 0 ? @"   not found" : [NSString stringWithFormat:@"   %ld of %ld", number, total];
    NSString *end = words;
    NSUInteger taken = count.length + 7;
    if (taken + 2 < room && words.length > room - taken) end = [@"…" stringByAppendingString:[words substringFromIndex:[words rangeOfComposedCharacterSequenceAtIndex:words.length + taken + 1 - room].location]];
    return [NSString stringWithFormat:@"Find: %@▏%@", end, count];
}

void forget_finds(void) {
    known_end = -1;
    memset(sent, 0, sizeof sent);
}

static bool look_for(NSString *what, bool backwards, double *top) {
    const char *text = what.UTF8String;
    double height;
    bool found = mdcore_find(shown.core, text, (long)strlen(text), false, backwards, false, &number, &total, top, &height);
    forget_finds();
    take_sides();
    return found;
}

bool find_now(double scroll, double *top) {
    searched = shown.core;
    mdcore_note_scroll(shown.core, fmax(0, scroll / shown.look.scale - top_margin(shown.look)));
    return look_for(words, false, top);
}

bool find_again(double scroll, double *top) {
    if (!open_now || words.length == 0) return false;
    bool missing = total == 0, came = searched != shown.core && find_now(scroll, top) && missing;
    mdcore_find_count(shown.core, &number, &total);
    forget_finds();
    return came;
}

bool find_step(bool backwards, double *top) { return words.length > 0 && look_for(words, backwards, top); }

void open_find(void) { open_now = true; }

void close_find(void) {
    double none;
    if (!open_now) return;
    open_now = false;
    words = @"";
    look_for(words, false, &none);
}

bool find_type(NSString *more) {
    words = [words stringByAppendingString:more];
    return more.length > 0;
}

bool find_erase(bool everything) {
    if (words.length == 0) return false;
    words = everything ? @"" : [words substringToIndex:[words rangeOfComposedCharacterSequenceAtIndex:words.length - 1].location];
    return true;
}

static void load(Boxes *boxes, bool only_active) {
    boxes->count = mdcore_find_rects(shown.core, only_active, known_top, known_end, boxes->boxes, boxes->room);
    if (boxes->count <= boxes->room) return;
    boxes->boxes = reallocf(boxes->boxes, (size_t)boxes->count * sizeof *boxes->boxes);
    boxes->room = boxes->boxes ? boxes->count : 0;
    boxes->count = MIN(boxes->room, mdcore_find_rects(shown.core, only_active, known_top, known_end, boxes->boxes, boxes->room));
}

static void draw_active(long scroll) {
    static long placed;
    for (long i = 0; i < placed; i++) remove_image(IMAGE_ACTIVE + (uint32_t)i);
    placed = 0;
    Look look = shown.look;
    for (long i = 0; i < MIN(MOST, active.count); i++) {
        mdcore_rect box = active.boxes[i];
        int width = (int)lround((box.width + 2 * ROOM) * look.scale), height = (int)lround((box.height + 2 * ROOM) * look.scale);
        long x = lround((box.x - ROOM + left_edge(&shown, view.width)) * look.scale), y = lround((box.y - ROOM + top_margin(look)) * look.scale) - scroll;
        long left = MAX(0, -x), top = MAX(0, -y), right = MIN(width, view.width - x), bottom = MIN(height, view.height - y);
        if (right <= left || bottom <= top) continue;
        uint32_t image = IMAGE_ACTIVE + (uint32_t)i;
        if (sent[i].x != box.x || sent[i].y != box.y || sent[i].width != width || sent[i].height != height) {
            if (!share_image(image, width, height, ^(void *pixels) { draw_match(&shown, pixels, width, height, box.x, box.y, ROOM); })) continue;
            send_image(image, width, height);
            sent[i].x = box.x;
            sent[i].y = box.y;
            sent[i].width = width;
            sent[i].height = height;
        }
        place_part(image, 1, 1, x + left, y + top, right - left, bottom - top, left, top);
        placed = i + 1;
    }
}

void draw_finds(long scroll) {
    double scale = shown.look.scale, top = scroll / scale - top_margin(shown.look), high = view.height / scale;
    if (total == 0) all.count = active.count = 0;
    else if (top < known_top || top + high > known_end) {
        known_top = fmax(0, top - high);
        known_end = top + 2 * high;
        load(&all, false);
        load(&active, true);
    }
    draw_boxes(IMAGE_FINDS, (mdcore_color){0xff, 0xd0, 0x30, shown.look.theme.dark ? 0x50 : 0x70}, all.boxes, all.count, scroll);
    draw_active(scroll);
}
