#import "page.h"

static const uint32_t IMAGE = IMAGE_BUTTON + 1;
static const double ROW = 26, EDGE = 6, GAP = 12, INDENT = 14, WIDTH = 300;

@interface Heading : NSObject { @public NSString *title; @public long level; }
@end
@implementation Heading
@end

static NSArray<Heading *> *headings;
static long selected, first, least;
static bool open_now, placed;
static NSString *sent;
static void *known;
static long known_revision;

bool outline_open(void) { return open_now; }

long outline_count(void) { return (long)headings.count; }

static long rows(void) { return MAX(1, MIN((long)headings.count, (long)((view.height / shown.look.scale - 2 * GAP - 2 * EDGE) / ROW))); }

static NSRect card(void) {
    double all = view.width / shown.look.scale, width = fmin(WIDTH, all - 2 * GAP);
    return NSMakeRect(all - GAP - width, GAP, width, (double)rows() * ROW + 2 * EDGE);
}

static void show_selected(void) { first = MAX(0, MIN(MAX(MIN(first, selected), selected - rows() + 1), (long)headings.count - rows())); }

static void load(void) {
    long count;
    const unsigned char *titles;
    const mdcore_heading *list = mdcore_outline(shown.core, &count, &titles);
    NSMutableArray<Heading *> *all = [NSMutableArray array];
    least = 6;
    for (long i = 0; i < count; i++) {
        Heading *each = [Heading new];
        each->title = [[NSString alloc] initWithBytes:titles + list[i].title_start length:(NSUInteger)(list[i].title_end - list[i].title_start)
                                             encoding:NSUTF8StringEncoding] ?: @"";
        each->level = list[i].level;
        least = MIN(least, each->level);
        [all addObject:each];
    }
    headings = all;
    known = shown.core;
    known_revision = shown.revision;
    sent = nil;
    selected = MAX(0, MIN(selected, count - 1));
    if (count == 0) open_now = false;
}

bool open_outline(double top) {
    load();
    if (headings.count == 0) return false;
    NSMutableData *tops = [NSMutableData dataWithLength:headings.count * sizeof(double)];
    long count = mdcore_heading_tops(shown.core, tops.mutableBytes, (long)headings.count);
    selected = 0;
    while (selected + 1 < count && ((double *)tops.mutableBytes)[selected + 1] <= top) selected++;
    first = selected - rows() / 2;
    show_selected();
    return open_now = true;
}

void close_outline(void) { open_now = false; }

long outline_move(long step) {
    selected = MAX(0, MIN((long)headings.count - 1, selected + step));
    show_selected();
    return selected;
}

void outline_scroll(long step) { first = MAX(0, MIN((long)headings.count - rows(), first + step)); }

bool over_outline(double x, double y, long *row) {
    if (!open_now) return false;
    NSRect box = card();
    NSPoint point = {x / shown.look.scale, y / shown.look.scale};
    *row = first + (long)floor((point.y - box.origin.y - EDGE) / ROW);
    if (*row < first || *row >= first + rows()) *row = -1;
    return NSPointInRect(point, box);
}

void forget_outline(void) {
    sent = nil;
    placed = false;
    if (open_now) show_selected();
}

static void draw_card(NSRect box, Look look) {
    NSRect all = {NSZeroPoint, box.size};
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(all, 0.5, 0.5) xRadius:12 yRadius:12];
    [system_color(shade(look, 0.06)) set];
    [shape fill];
    [system_color(shade(look, 0.2)) set];
    [shape stroke];
    NSMutableParagraphStyle *cut = [NSMutableParagraphStyle new];
    cut.lineBreakMode = NSLineBreakByTruncatingTail;
    for (long i = first; i < MIN(first + rows(), (long)headings.count); i++) {
        Heading *each = headings[(NSUInteger)i];
        NSRect line = NSMakeRect(EDGE, EDGE + (double)(i - first) * ROW, box.size.width - 2 * EDGE, ROW);
        if (i == selected) {
            [system_color(shade(look, 0.18)) set];
            [[NSBezierPath bezierPathWithRoundedRect:line xRadius:7 yRadius:7] fill];
        }
        double indent = 8 + (double)(each->level - least) * INDENT;
        NSDictionary *style = @{NSFontAttributeName: [NSFont systemFontOfSize:13 weight:each->level == least ? NSFontWeightSemibold : NSFontWeightRegular],
                                NSForegroundColorAttributeName: system_color(shade(look, i == selected ? 1 : 0.8)), NSParagraphStyleAttributeName: cut};
        [each->title drawWithRect:NSMakeRect(line.origin.x + indent, line.origin.y + 5, line.size.width - indent - 8, ROW - 5)
                          options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine attributes:style context:nil];
    }
}

void draw_outline(void) {
    if (open_now && (known != shown.core || known_revision != shown.revision)) {
        load();
        show_selected();
    }
    if (!open_now) {
        if (placed) remove_image(IMAGE);
        placed = false;
        return;
    }
    Look look = shown.look;
    NSRect box = card();
    int width = (int)lround(box.size.width * look.scale), height = (int)lround(box.size.height * look.scale);
    mdcore_color text = shade(look, 1), page = shade(look, 0);
    NSString *wanted = [NSString stringWithFormat:@"%ld %ld %d %d %d.%d.%d %d.%d.%d", first, selected, width, height, text.r, text.g, text.b, page.r, page.g, page.b];
    if (![sent isEqual:wanted]) {
        if (!share_image(IMAGE, width, height, ^(void *pixels) { paint_clear(pixels, width, height, look.scale, ^{ draw_card(box, look); }); })) return;
        send_image(IMAGE, width, height);
        sent = wanted;
    }
    place_image(IMAGE, 1, 4, lround(box.origin.x * look.scale), lround(box.origin.y * look.scale), width, height);
    placed = true;
}
