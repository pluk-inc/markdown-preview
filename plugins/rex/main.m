#import "page.h"
#include <fcntl.h>
#include <poll.h>
#include <stdatomic.h>
#include <sys/stat.h>

static const NSUInteger LARGE = 256 << 10, FIRST_PART = 64 << 10;

static NSString *path;
static NSData *source;
static Look look = {.theme = {.color = {1, 1, 1}, .text = {-1, 0, 0}}, .zoom = 1};
static bool dirty = true;
static size_t part;
static double at, target;
static long text;
static atomic_long wanted;
static atomic_bool touched;
static struct timespec version;
static dispatch_queue_t worker;
static NSMutableArray<NSValue *> *laid;
static NSMutableArray<NSString *> *late;
static NSMutableArray<NSArray *> *answers;
static dispatch_source_t watches[2];
static Hit below, pressed;
static NSString *note;
static double mouse_x = -1, mouse_y, pressed_x, pressed_y, pressed_at;
static int clicks;
static bool folds_moved;
static NSMutableDictionary<NSNumber *, NSValue *> *returns;
static bool dragging, look_again;
static NSString *sought;
static double sought_at = -1, sought_px, note_ends;
static NSMutableArray<NSArray *> *history;
static bool tried;

static bool large(void) { return source.length > LARGE; }
static bool partial(void) { return part < source.length; }
static double clamp_zoom(double zoom) { return fmax(0.5, fmin(3, zoom)); }

static bool working(void) { return shown.number != wanted; }

static NSString *title(void) {
    if (find_open() && !note) return find_title((NSUInteger)MAX(0, view.cols - 8));
    NSString *name = working() ? [path.lastPathComponent stringByAppendingString:@"  loading the full file…"] : path.lastPathComponent;
    return [[(note ?: below.text ?: name) componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet] componentsJoinedByString:@""];
}

static struct timespec changed_at(void) {
    struct stat info;
    return stat(path.fileSystemRepresentation, &info) == 0 ? info.st_mtimespec : (struct timespec){0};
}

static void watch(void) {
    NSString *names[2] = {path, path.stringByDeletingLastPathComponent};
    for (int i = 0; i < 2; i++) {
        if (watches[i]) dispatch_source_cancel(watches[i]);
        watches[i] = nil;
        int fd = open(names[i].fileSystemRepresentation, O_EVTONLY | O_CLOEXEC);
        if (fd < 0) continue;
        watches[i] = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, (uintptr_t)fd,
            DISPATCH_VNODE_WRITE | DISPATCH_VNODE_EXTEND | DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME | DISPATCH_VNODE_ATTRIB,
            dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0));
        dispatch_source_set_event_handler(watches[i], ^{ touched = true; wake_up(); });
        dispatch_source_set_cancel_handler(watches[i], ^{ close(fd); });
        dispatch_resume(watches[i]);
    }
}

static void set_text(const void *bytes, NSUInteger length) { mdcore_set_markdown(shown.core, bytes ?: "", (long)length); }

static size_t part_of(NSData *text, size_t size) {
    if (text.length <= LARGE || size >= text.length / 2) return text.length;
    const char *bytes = text.bytes;
    size_t length = size;
    while (length < 2 * size && !(bytes[length - 1] == '\n' && bytes[length] == '\n')) length++;
    for (int i = 0; i < 3 && length + 3 > 2 * size && (bytes[length] & 0xc0) == 0x80; i++) length--;
    return length;
}

static size_t turned;
static long alike;

static bool only_turned(NSData *data) {
    const char *was = source.bytes, *now = data.bytes;
    return turned > 0 && data.length == source.length && memcmp(was, now, turned) == 0 && memcmp(was + turned + 1, now + turned + 1, data.length - turned - 1) == 0;
}

static bool load_text(bool keep) {
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return false;
    bool all = !partial(), stays = keep && (all || part > LARGE) && data.length > LARGE;
    bool same = keep && only_turned(data);
    turned = 0;
    source = data;
    text++;
    if (!same) alike = text;
    if (stays) {
        part = all ? data.length : part_of(data, part);
        return true;
    }
    part = part_of(data, FIRST_PART);
    set_text(data.bytes, part);
    return true;
}

static void show_message(const char *message) {
    source = [NSData data];
    text++;
    part = 0;
    set_text(message, strlen(message));
}

static void adopt(Layout made) {
    void *old = shown.core;
    long from, to;
    bool same = made.text == text && shown.text >= alike;
    if (old != made.core) {
        dragging = false;
        if (folds_moved && same && take_folds(old, made.core)) settle_again(&made);
        if (same && mdcore_selection_range(old, &from, &to) && from != to) mdcore_select_range(made.core, from, to, false);
    }
    for (long i = 0; i < shown.wide_count && old != made.core && same; i++) {
        mdcore_scrolling_code was = shown.wide[i].place;
        for (long j = 0; j < made.wide_count && was.scroll_x != 0; j++) {
            if (made.wide[j].place.id != was.id) continue;
            made.wide[j].place.scroll_x = fmin(was.scroll_x, made.wide[j].place.most_x);
            mdcore_code_scroll_to(made.core, was.id, made.wide[j].place.scroll_x);
        }
    }
    free(shown.wide);
    shown = made;
    forget_drawn();
    forget_links();
    forget_marks();
    if (old != made.core) dispatch_async(worker, ^{ mdcore_destroy(old); });
}

static void start_job(Layout made, size_t shows) {
    bool next = shows > made.shows;
    made.shows = shows;
    made.number = ++wanted;
    NSData *bytes = source;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, next ? 0 : 200 * NSEC_PER_MSEC), worker, ^{
        bool (^stale)(void) = ^bool { return made.number != wanted; };
        if (stale()) return;
        @autoreleasepool {
            Layout page = made;
            page.wide = NULL;
            page.wide_count = 0;
            page.core = mdcore_create(NULL);
            mdcore_set_markdown(page.core, bytes.bytes, (long)shows);
            if (lay_out_page(&page, stale)) post(laid, [NSValue valueWithBytes:&page objCType:@encode(Layout)]);
            else {
                free(page.wide);
                mdcore_destroy(page.core);
            }
        }
    });
}

static void lay_out_more(void) {
    if (partial()) start_job(shown, part_of(source, part * 8));
}

static void lay_out(void) {
    Layout made = {.core = shown.core, .look = look, .column = column_width(look, view.width), .text = text, .shows = part};
    if (!partial() && shown.text == text && shown.column == made.column && same_look(shown.look, look)) {
        shown.number = ++wanted;
        return;
    }
    if (part > LARGE) { start_job(made, part); return; }
    made.number = ++wanted;
    lay_out_page(&made, nil);
    adopt(made);
    lay_out_more();
}

static void lay_out_all(void) {
    part = source.length;
    set_text(source.bytes, part);
    Layout made = {.core = shown.core, .look = look, .column = column_width(look, view.width), .text = text, .number = ++wanted};
    lay_out_page(&made, nil);
    adopt(made);
}

static bool follow_folds(void) {
    if (same_layout(&shown)) return false;
    folds_moved = true;
    stop_painter();
    settle_again(&shown);
    at = clamp_scroll(at);
    target = clamp_scroll(target);
    frame_again(lround(at), title());
    dirty = true;
    return true;
}

static void show_find(bool found, double top) {
    if (!found) return;
    mdcore_rect match;
    follow_folds();
    if (mdcore_find_rects(shown.core, true, 0, INFINITY, &match, 1) > 0) top = match.y;
    double y = (top + top_margin(shown.look)) * shown.look.scale;
    if (y < target + 2 * view.cell_h || y > target + view.height - 4 * view.cell_h) target = clamp_scroll(y - view.height / 3.0);
}

static double outline_from;

static NSData *stops(void) {
    long count = mdcore_heading_tops(shown.core, NULL, 0);
    NSMutableData *tops = [NSMutableData dataWithLength:(NSUInteger)(count + 2) * sizeof(double)];
    double *stop = tops.mutableBytes, margin = top_margin(shown.look), scale = shown.look.scale;
    mdcore_heading_tops(shown.core, stop + 1, count);
    for (long i = 1; i <= count; i++) stop[i] = fmax(stop[i - 1], (stop[i] + margin) * scale);
    stop[count + 1] = shown.px;
    return tops;
}

static double shift(double place, NSData *was, NSData *now, bool stretched) {
    const double *old = was.bytes, *new = now.bytes, middle = place + view.height / 2.0;
    NSUInteger last = was.length / sizeof(double) - 1, i = 0;
    if (place <= 0 || was.length != now.length) return 0;
    while (i + 1 < last && old[i + 1] <= middle) i++;
    double room = stretched ? old[i + 1] - old[i] : 0;
    return new[i] - old[i] + (room > 0 ? (middle - old[i]) * ((new[i + 1] - new[i]) / room - 1) : 0);
}

static void keep_place(void (^change)(void)) {
    NSData *was = stops();
    Look old_look = shown.look;
    double old_column = shown.column;
    long old_text = shown.text;
    change();
    if (shown.text != old_text) [returns removeAllObjects];
    double match;
    bool came = find_again(at, &match);
    if (!same_layout(&shown)) {
        folds_moved = true;
        settle_again(&shown);
    }
    NSData *now = stops();
    bool stretched = old_column != shown.column || !same_look(old_look, shown.look);
    double moved = shift(at, was, now, stretched);
    outline_from += shift(outline_from, was, now, stretched);
    at = clamp_scroll(at + moved);
    target = clamp_scroll(target + moved);
    show_find(came, match);
}

static void say(NSString *what, NSString *about) {
    note = [what stringByAppendingString:about];
    note_ends = now_ms() + 3000;
    dirty = true;
}

static double scroll_to(double y) { return clamp_scroll((y + top_margin(shown.look) - 12) * shown.look.scale); }

static bool find_place(double *place) {
    double y;
    if (sought && place_named(shown.core, sought, &y)) {
        if (follow_folds()) place_named(shown.core, sought, &y);
        *place = scroll_to(y);
    }
    else if (!sought && sought_at >= 0) *place = clamp_scroll(sought_px > 0 && !partial() ? sought_at * shown.px / sought_px : sought_at);
    else return false;
    return true;
}

static void miss(NSString *fragment) {
    say(@"No such place: #", fragment);
    if (tried) [history removeLastObject];
    tried = false;
}

static void forget_place(void) {
    sought = nil;
    sought_at = -1;
    sought_px = 0;
}

static void take_place(void) {
    if (!sought && sought_at < 0) return;
    if (find_place(&target)) at = target;
    else if (!working()) miss(sought);
    if (!working() && !downloading()) forget_place();
}

static void change_page(void (^change)(void)) {
    stop_painter();
    keep_place(change);
    take_place();
    frame_again(lround(at), title());
    flush_out();
    dirty = true;
}

static void take_layouts(void) {
    for (NSValue *value in take(laid, NSUIntegerMax)) {
        Layout made;
        [value getValue:&made size:sizeof made];
        if (made.number != wanted) {
            free(made.wide);
            dispatch_async(worker, ^{ mdcore_destroy(made.core); });
            continue;
        }
        change_page(^{
            adopt(made);
            part = made.shows;
            give_arrived(&shown, late);
            if (!partial()) [late removeAllObjects];
            lay_out_more();
        });
    }
}

static void take_pictures(void) {
    NSArray<NSString *> *addresses = take_arrived(large() ? INFINITY : 150);
    if (addresses.count == 0) {
        if (!working() && !downloading()) forget_place();
        return;
    }
    if (working()) [late addObjectsFromArray:addresses];
    change_page(^{ give_arrived(&shown, addresses); });
}

static void end_selection(void) {
    dragging = false;
    note = nil;
    mdcore_select_none(shown.core);
    forget_marks();
    dirty = true;
}

static void show_file(NSString *file, NSString *fragment, double place) {
    const char *state = getenv("MARKDOWN_REX_STATE");
    path = file;
    if (state && *state) [path writeToFile:@(state) atomically:YES encoding:NSUTF8StringEncoding error:nil];
    sought = fragment.length > 0 ? fragment : nil;
    sought_at = place;
    sought_px = 0;
    if (below.kind) emit(@"\x1b]22;\x1b\\");
    below = (Hit){HIT_NONE, nil, 0};
    look_again = true;
    pressed_at = 0;
    end_selection();
    close_find();
    close_outline();
    stop_painter();
    use_folder(path.stringByDeletingLastPathComponent);
    watch();
    version = changed_at();
    if (!load_text(false)) show_message("This file cannot be read.");
    mdcore_forget_images(shown.core);
    restart_movies();
    folds_moved = false;
    [returns removeAllObjects];
    at = target = 0;
    change_page(^{ lay_out(); });
}

static const char *last_end(const char *bytes, NSUInteger length) {
    while (length > 0 && bytes[length - 1] != 0) length--;
    return length > 0 ? bytes + length - 1 : NULL;
}

static bool take_orders(void) {
    static NSMutableData *orders;
    if (!orders) orders = [NSMutableData data];
    char part[PATH_MAX];
    ssize_t length = read(STDIN_FILENO, part, sizeof part);
    if (length <= 0) return false;
    [orders appendBytes:part length:(NSUInteger)length];
    const char *start = orders.bytes, *end = last_end(start, orders.length);
    if (!end) return true;
    const char *last = end;
    while (last > start && last[-1] != 0) last--;
    NSString *file = @(last);
    [orders replaceBytesInRange:NSMakeRange(0, (NSUInteger)(end - start) + 1) withBytes:NULL length:0];
    [history removeAllObjects];
    show_file(file, nil, 0);
    return true;
}

static void glide(double place) {
    double near = 2.0 * view.height;
    target = place;
    at = fmax(target - near, fmin(target + near, at));
    dirty = true;
}

typedef struct { double place, below; long block; } Spot;

static double top_of_block(long block) {
    mdcore_frame frame;
    return mdcore_block_frame(shown.core, block, -1, &frame) ? (frame.y + top_margin(shown.look)) * shown.look.scale : 0;
}

static Spot spot_at(double place) {
    long block, cell, byte;
    if (!mdcore_place_at(shown.core, 1, (place + view.cell_h) / shown.look.scale - top_margin(shown.look), &block, &cell, &byte)) return (Spot){place, 0, -1};
    return (Spot){place, place - top_of_block(block), block};
}

static double place_of(Spot spot) { return spot.block < 0 ? spot.place : top_of_block(spot.block) + spot.below; }

static void follow_note(long number, bool back) {
    double y = 0;
    Spot from_here = spot_at(at);
    NSValue *from = back ? returns[@(number)] : nil;
    if (!from && !mdcore_note_top(shown.core, number, back ? 1 : 0, &y)) return;
    if (follow_folds() && !from) mdcore_note_top(shown.core, number, back ? 1 : 0, &y);
    Spot saved = from_here;
    [from getValue:&saved size:sizeof saved];
    double place = from ? clamp_scroll(place_of(saved)) : scroll_to(y);
    if (back) [returns removeObjectForKey:@(number)];
    else {
        returns[@(number)] = [NSValue valueWithBytes:&from_here objCType:@encode(Spot)];
        [history addObject:@[path, @(place_of(from_here))]];
    }
    glide(place);
}

static bool same_version(struct timespec latest) {
    return latest.tv_sec == version.tv_sec && latest.tv_nsec == version.tv_nsec;
}

static void turn_task(long line) {
    size_t place;
    char mark[3];
    struct stat info;
    int file = open(path.fileSystemRepresentation, O_RDWR | O_CLOEXEC);
    bool same = file >= 0 && shown.text == text && fstat(file, &info) == 0 && same_version(info.st_mtimespec) && task_at_line(source, line, &place)
        && pread(file, mark, 3, (off_t)place) == 3 && memcmp(mark, (const char *)source.bytes + place, 3) == 0;
    bool written = same && pwrite(file, mark[1] == ' ' ? "x" : " ", 1, (off_t)place + 1) == 1;
    if (file >= 0) close(file);
    if (written) {
        turned = place + 1;
        atomic_store(&touched, true);
    }
    else if (file >= 0 && !same) say(@"The file changed. Click again.", @"");
    else say(@"Cannot write ", path.lastPathComponent);
}

static void go_to(NSString *fragment) {
    sought = fragment;
    sought_at = -1;
    double place;
    Spot from = spot_at(at);
    if (find_place(&place)) {
        if (history.count > 0) history[history.count - 1] = @[path, @(place_of(from))];
        glide(place);
        sought = nil;
    } else if (!working()) {
        sought = nil;
        miss(fragment);
    }
    dirty = true;
}

static void end_outline(void) {
    if (!outline_open()) return;
    close_outline();
    look_again = dirty = true;
}

static void show_heading(long step) {
    long count = outline_count(), heading = outline_move(step);
    NSMutableData *tops = [NSMutableData dataWithLength:(NSUInteger)count * sizeof(double)];
    if (mdcore_heading_tops(shown.core, tops.mutableBytes, count) > heading) glide(scroll_to(((double *)tops.mutableBytes)[heading]));
}

static void choose_heading(long heading) {
    double y;
    Spot from = spot_at(outline_from);
    bool there = mdcore_heading_top(shown.core, heading, &y);
    end_outline();
    if (follow_folds()) there = mdcore_heading_top(shown.core, heading, &y);
    if (!there) return;
    double place = scroll_to(y);
    [history addObject:@[path, @(place_of(from))]];
    glide(place);
}

static bool outline_keys(const char *keys, size_t sequence, size_t *used) {
    static const struct { const char *keys; long step; } moves[] = {
        {"\x1b[A", -1}, {"\x1b[B", 1}, {"k", -1}, {"j", 1}, {"\x1b[5~", -10}, {"\x1b[6~", 10},
        {"\x1b[H", LONG_MIN / 2}, {"g", LONG_MIN / 2}, {"\x1b[F", LONG_MAX / 2}, {"G", LONG_MAX / 2}};
    if (!outline_open()) {
        if (*keys != 'o' || find_open()) return false;
        outline_from = at;
        if (!open_outline((at + 1) / shown.look.scale - top_margin(shown.look) + 12)) say(outline_count() > 0 ? @"The pane is too small for the outline" : @"No headings in this file", @"");
        *used = 1;
        look_again = true;
        return true;
    }
    if (*keys == 'q' || *keys == 3) return false;
    *used = sequence ? sequence + 1 : 1;
    for (size_t i = 0; i < sizeof moves / sizeof *moves; i++) {
        if (strncmp(keys, moves[i].keys, strlen(moves[i].keys)) == 0) show_heading(moves[i].step);
    }
    if (*keys == '\r') choose_heading(outline_move(0));
    if (*keys == 'o') end_outline();
    return true;
}

static void go_back(void) {
    NSArray *last = history.lastObject;
    if (!last) return;
    [history removeLastObject];
    if (![last[0] isEqual:path]) show_file(last[0], nil, [last[1] doubleValue]);
    else {
        forget_place();
        at = target = clamp_scroll([last[1] doubleValue]);
    }
}

static void follow(NSString *link) {
    NSString *file, *fragment;
    LinkKind kind = link_kind(link, path.stringByDeletingLastPathComponent, &file, &fragment);
    if (kind == LINK_NONE) {
        say(@"Cannot open ", link);
        return;
    }
    if (kind == LINK_WEB) {
        open_web(link, ^(bool opened) { post(answers, @[opened ? @"Opened " : @"Cannot open ", link]); });
        return;
    }
    [history addObject:@[path, @(at)]];
    tried = kind != LINK_FILE || [file isEqual:path];
    if (!tried) show_file(file, fragment, 0);
    else go_to(fragment);
}

static bool same_hit(Hit a, Hit b) { return a.kind == b.kind && a.block == b.block && (a.text == b.text || [a.text isEqual:b.text]); }

static void look_below(void) {
    look_again = false;
    long row;
    bool listed = over_outline(mouse_x, mouse_y, &row);
    bool inside = !listed && mouse_x >= 0 && mouse_y < view.height && (!dragging || pressed.kind == HIT_COPY);
    Hit hit = {listed && row >= 0 ? HIT_HEADING : HIT_NONE, nil, listed ? row : 0};
    if (inside) prepare_wide(mouse_x, mouse_y + at, lround(at));
    int looked = look_at_button(inside, mouse_x, mouse_y + at, at);
    if (looked > 0) dirty = true;
    if (looked < 0) look_again = true;
    if (looked < 0 || !on_button(&hit)) hit = !inside ? hit : hit_at(&shown, view.width, mouse_x, mouse_y + at);
    if (same_hit(hit, below)) return;
    below = hit;
    note = nil;
    emit(@"\x1b]22;%@\x1b\\", hit.kind ? @"pointer" : @"");
    dirty = true;
}

static void look_surely(void) {
    look_below();
    for (int i = 0; i < 50 && look_again; i++) {
        usleep(1000);
        look_below();
    }
}

static double touched_x, touched_y, pointer_y;

static bool on_control(void) { return pressed.kind == HIT_COPY || pressed.kind == HIT_TASK || pressed.kind == HIT_HEADING; }

static void touch_text(int phase) {
    if (on_control()) return;
    double x = mouse_x, y = mouse_y + at;
    touched_x = mouse_x;
    touched_y = mouse_y + at;
    pointer_y = mouse_y;
    page_point(&shown, view.width, &x, &y);
    tell_sides();
    mdcore_mouse(shown.core, x, y, phase);
    forget_marks();
    dirty = true;
}

static bool near_press(void) { return fabs(mouse_x - pressed_x) < view.cell_w && fabs(mouse_y - pressed_y) < view.cell_h / 2.0; }

static void press(void) {
    bool again = now_ms() - pressed_at < 400 && near_press();
    clicks = again ? clicks % 3 + 1 : 1;
    pressed_at = now_ms();
    pressed_x = mouse_x;
    pressed_y = mouse_y;
    tell_sides();
    look_surely();
    forget_place();
    pressed = below;
    long row;
    if (over_outline(mouse_x, mouse_y, &row)) pressed.kind = HIT_HEADING;
    else end_outline();
    dragging = true;
    touch_text(0);
    if (clicks > 1) touch_text(clicks);
}

static void show_picture(NSString *address) {
    NSMutableArray<NSString *> *files = [NSMutableArray array];
    NSUInteger first = NSNotFound;
    for (NSString *each in pictures_near(&shown, mouse_y + at, address)) {
        NSString *file = picture_file(each);
        if (!file) continue;
        if ([each isEqual:address]) first = files.count;
        [files addObject:file];
    }
    if (first == NSNotFound || !open_preview(files, first)) say(@"Cannot open ", address);
}

static void show_figure(long block) {
    NSString *file = figure_file(&shown, block);
    if (!file || !open_preview(@[file], 0)) say(@"Cannot open the diagram", @"");
}

static bool copy_text(void) {
    NSString *answer = copy_selection();
    if (answer) say(answer, @"");
    return answer != nil;
}

static void release(void) {
    bool scrolled = mouse_y + at != touched_y && mdcore_has_selection(shown.core);
    if (mouse_x != touched_x || mouse_y != pointer_y || scrolled) touch_text(1);
    dragging = false;
    look_surely();
    if (pressed.kind == HIT_HEADING) {
        if (same_hit(pressed, below)) choose_heading(pressed.block);
    } else if (pressed.kind == HIT_COPY) {
        NSString *answer = same_hit(pressed, below) ? copy_code() : nil;
        if (answer) say(answer, @"");
    } else if (pressed.kind == HIT_TASK) {
        if (same_hit(pressed, below) && near_press()) turn_task(pressed.block);
    } else if (copy_text()) {
        if (clicks == 1) pressed_at = 0;
    } else if (same_hit(pressed, below) && near_press()) {
        if (pressed.kind == HIT_LINK) follow(pressed.text);
        if (pressed.kind == HIT_PICTURE) show_picture(pressed.text);
        if (pressed.kind == HIT_FIGURE) show_figure(pressed.block);
        if (pressed.kind == HIT_NOTE || pressed.kind == HIT_NOTE_TEXT) follow_note(pressed.block, pressed.kind == HIT_NOTE_TEXT);
        if (pressed.kind == HIT_FOLD) {
            double x = mouse_x, y = mouse_y + at;
            page_point(&shown, view.width, &x, &y);
            if (mdcore_fold_toggle(shown.core, x, y, false)) {
                [returns removeAllObjects];
                follow_folds();
            }
        }
    }
}

static void mouse(int button, int column, int row, bool down) {
    const int modifiers = 4 | 8 | 16;
    button &= ~modifiers;
    if (column < 1 && row < 1) return;
    mouse_x = mouse_in_pixels() ? column : (column - 0.5) * view.cell_w;
    mouse_y = mouse_in_pixels() ? row : (row - 0.5) * view.cell_h;
    static bool sideways;
    static double wheeled;
    long heading;
    if (button >= 64 && button <= 67 && over_outline(mouse_x, mouse_y, &heading)) {
        if (button < 66) outline_scroll(button == 64 ? -1 : 1);
        look_again = dirty = true;
        return;
    }
    if (button >= 64 && button <= 67) {
        if (sideways != (button > 65) && now_ms() - wheeled < 150) return;
        if (button > 65 && !move_sideways(mouse_x, mouse_y + at, button == 66 ? -view.cell_w : view.cell_w)) return;
        sideways = button > 65;
        wheeled = now_ms();
        if (sideways) { dirty = true; return; }
        target += button == 64 ? -view.cell_h : view.cell_h;
        forget_place();
    } else if (button == 32 && dragging) touch_text(1);
    else if (button == 35) look_again = true;
    else if (button == 0 && down && mouse_y < view.height) press();
    else if (button == 0 && !down && dragging) release();
}

static double edge_step(void) {
    if (!dragging || on_control() || clicks != 1 || !mdcore_has_selection(shown.core)) return 0;
    double step = mouse_y < view.cell_h ? -view.cell_h / 2.0 : mouse_y >= view.height - view.cell_h ? view.cell_h / 2.0 : 0;
    return clamp_scroll(at + step) - at;
}

static void follow_file(void) {
    if (!atomic_exchange(&touched, false)) return;
    watch();
    struct timespec latest = changed_at();
    if (latest.tv_sec == 0 || same_version(latest)) return;
    stop_painter();
    if (!load_text(true)) return;
    version = latest;
    forget_files();
    if (!large()) mdcore_forget_images(shown.core);
    change_page(^{ lay_out(); });
}

static bool find_keys(const char *keys, size_t sequence, size_t *used) {
    if (!find_open()) {
        if (*keys != '/' && *keys != 6) return false;
        open_find();
        *used = 1;
        return true;
    }
    double top = 0;
    *used = sequence ? sequence + 1 : 1;
    bool up = strncmp(keys, "\x1b[A", 3) == 0;
    if (*keys == 3 || (sequence && !up && strncmp(keys, "\x1b[B", 3) != 0)) return false;
    if (sequence || *keys == '\r' || *keys == 7) show_find(find_step(up, &top), top);
    else if (*keys == 0x7f || *keys == 0x15) {
        if (find_erase(*keys == 0x15)) show_find(find_now(target, &top), top);
    } else if ((unsigned char)*keys >= ' ') {
        while ((unsigned char)keys[*used] >= ' ' && keys[*used] != 0x7f) ++*used;
        NSString *words = [[NSString alloc] initWithBytes:keys length:*used encoding:NSUTF8StringEncoding];
        if (words && find_type(words)) show_find(find_now(target, &top), top);
    }
    return true;
}

static double escape_ends;

static void take_reply(const char *sequence) {
    Look next = look;
    if (!take_answer(sequence, &next.theme) || same_look(next, look)) return;
    look = next;
    change_page(^{ lay_out(); });
}

static size_t whole_length(const char *text, size_t length) {
    size_t start = length;
    while (start > 0 && length - start < 3 && (text[start - 1] & 0xc0) == 0x80) start--;
    if (start == 0) return length;
    unsigned char lead = (unsigned char)text[start - 1];
    size_t needed = lead >= 0xf0 ? 4 : lead >= 0xe0 ? 3 : lead >= 0xc0 ? 2 : 1;
    return length - start + 1 < needed ? start - 1 : length;
}

static void escape(void) {
    if (outline_open()) {
        end_outline();
        target = clamp_scroll(outline_from);
    } else if (find_open()) close_find();
    else end_selection();
    dirty = true;
}

static bool take_keys(void) {
    static const struct { const char *keys; double lines, pages; } moves[] = {
        {"\x1b[A", -3, 0}, {"\x1b[B", 3, 0}, {"k", -3, 0}, {"j", 3, 0}, {"\x1b[5~", 0, -1}, {"\x1b[6~", 0, 1},
        {"b", 0, -1}, {"u", 0, -1}, {" ", 0, 1}, {"d", 0, 1}, {"\x1b[H", 0, -1e9}, {"g", 0, -1e9}, {"\x1b[F", 0, 1e9}, {"G", 0, 1e9}};
    static char unfinished[64];
    bool late = escape_ends > 0 && poll(&(struct pollfd){input_fd(), POLLIN, 0}, 1, 0) <= 0;
    escape_ends = 0;
    if (late) {
        unfinished[0] = 0;
        escape();
        return true;
    }
    static char input[65536];
    size_t kept = strlcpy(input, unfinished, sizeof input);
    unfinished[0] = 0;
    ssize_t n = read_input(input + kept, sizeof input - 1 - kept);
    if (n < 0) return false;
    touch_movies();
    size_t length = kept + (size_t)n, whole = whole_length(input, length);
    snprintf(unfinished, sizeof unfinished, "%.*s", (int)(length - whole), input + whole);
    input[whole] = 0;
    for (char *c = input; *c;) {
        if (c[0] == '\x1b' && c[1] == ']') {
            char *end = strpbrk(c + 2, "\x07\x1b");
            if (!end || (*end == '\x1b' && !end[1])) { strlcpy(unfinished, c, sizeof unfinished); break; }
            take_reply(c);
            c = end + (*end == '\x1b' ? 2 : 1);
            continue;
        }
        if (c[0] == '\x1b' && c[1] == '\x1b') {
            escape();
            c++;
            continue;
        }
        size_t sequence = *c == '\x1b' ? strcspn(c + 1, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz~") + 1 : 0;
        if (sequence && !c[sequence]) { strlcpy(unfinished, c, sizeof unfinished); escape_ends = c[1] ? 0 : now_ms() + 50; break; }
        int button, x, y, length = 0;
        char kind;
        if (sscanf(c, "\x1b[<%d;%d;%d%c%n", &button, &x, &y, &kind, &length) == 4) {
            mouse(button, x, y, kind == 'M');
            target = clamp_scroll(target);
            c += length;
            continue;
        }
        if (sequence && strncmp(c, "\x1b[?", 3) == 0) {
            take_reply(c);
            c += sequence + 1;
            continue;
        }
        size_t used = 0;
        note = nil;
        forget_place();
        dirty = true;
        if (outline_keys(c, sequence, &used) || find_keys(c, sequence, &used)) {
            c += used;
            continue;
        }
        used = 0;
        for (size_t i = 0; i < sizeof moves / sizeof *moves && !used; i++) {
            if (strncmp(c, moves[i].keys, strlen(moves[i].keys)) != 0) continue;
            used = strlen(moves[i].keys);
            target += moves[i].lines * view.cell_h + moves[i].pages * view.height * 0.9;
            if (moves[i].pages > 1 && working()) sought_at = INFINITY;
        }
        if (!used) {
            if (sequence) {
                c += sequence + 1;
                continue;
            }
            if (!in_block() && (*c == 'q' || *c == 3)) return false;
            if (*c == 'q') close_block();
            if (*c == 0x7f) go_back();
            if (*c == 'y' || *c == 'c') copy_text();
            double zoom = *c == '+' || *c == '=' ? look.zoom * 1.1 : *c == '-' ? look.zoom / 1.1 : *c == '0' ? 1 : 0;
            if (zoom > 0) { look.zoom = clamp_zoom(zoom); resized = 1; }
            used = 1;
        }
        target = clamp_scroll(target);
        c += used;
    }
    return true;
}

static NSString *place_file(void) {
    const char *state = getenv("MARKDOWN_REX_STATE");
    return state && *state ? [@(state) stringByAppendingString:@".place"] : nil;
}

static void save_place(void) {
    bool waits = !sought && sought_at >= 0;
    NSArray *place = @[path, @(waits ? sought_at : at), @(waits ? sought_px : partial() ? 0 : shown.px), @(look.zoom)];
    if (place_file()) [place writeToURL:[NSURL fileURLWithPath:place_file()] error:nil];
}

static void find_saved_place(void) {
    NSArray *place = place_file() ? [NSArray arrayWithContentsOfURL:[NSURL fileURLWithPath:place_file()] error:nil] : nil;
    if (place.count != 4 || ![place[0] isEqual:path]) return;
    sought_at = [place[1] doubleValue];
    sought_px = [place[2] doubleValue];
    look.zoom = clamp_zoom([place[3] doubleValue]);
}

static void run(void) {
    double tempo = 1000.0 / fmax(60, NSScreen.mainScreen.maximumFramesPerSecond), tick = 0;
    prepare_button();
    while (!stopping) {
        @autoreleasepool {
            if (resized) {
                resized = 0;
                drop_strips();
                forget_layer();
                forget_button();
                if (!measure(&view)) return;
                forget_outline();
                emit(@"\x1b[2J");
                keep_place(^{ lay_out(); });
                take_place();
                dirty = true;
            }
            follow_file();
            take_layouts();
            take_pictures();
            for (NSArray *answer in take(answers, NSUIntegerMax)) say(answer[0], answer[1]);
            if (note && now_ms() >= note_ends) {
                note = nil;
                dirty = true;
            }
            if (copy_ends() > 0 && now_ms() >= copy_ends()) {
                forget_copy();
                dirty = true;
            }
            double step = now_ms() >= tick ? edge_step() : 0;
            if (step != 0) {
                at = target = at + step;
                touch_text(1);
            }
            static bool gliding;
            bool moving = at != target || gliding;
            long left = 0;
            if ((moving || dirty) && now_ms() >= tick) {
                tick = fmax(tick, now_ms() - tempo) + tempo;
                at += (target - at) * 0.3;
                if (fabs(target - at) < 1) at = target;
                gliding = sideways_step();
                moving = at != target || gliding;
                frame(lround(at), title());
                flush_out();
                dirty = false;
                look_again = true;
                prepare_next(lround(at), !moving);
            } else if (!moving && !dirty) {
                left = send_done(1);
                flush_out();
            }
            if (!moving && movies_ready()) dirty = true;
            if (!moving && now_ms() >= movies_due()) movies_step();
            if (look_again && !moving) look_below();
            struct pollfd ready[3] = {{input_fd(), POLLIN, 0}, {wake[0], POLLIN, 0}, {in_block() ? STDIN_FILENO : -1, POLLIN, 0}};
            double rest = moving || dirty ? fmax(0, tick - now_ms()) : left > 0 ? 4 : look_again || edge_step() != 0 ? 8 : downloading() ? 100 : -1;
            if (note) rest = fmin(rest < 0 ? INFINITY : rest, fmax(0, note_ends - now_ms()) + 1);
            if (copy_ends() > 0) rest = fmin(rest < 0 ? INFINITY : rest, fmax(0, copy_ends() - now_ms()) + 1);
            if (!moving && movies_due() < INFINITY) rest = fmin(rest < 0 ? INFINITY : rest, fmax(0, movies_due() - now_ms()));
            if (escape_ends > 0) rest = fmin(rest < 0 ? INFINITY : rest, fmax(0, escape_ends - now_ms()));
            if (resized || stopping) continue;
            if (poll(ready, 3, (int)rest) <= 0) {
                if (escape_ends > 0 && now_ms() >= escape_ends && !take_keys()) return;
                if (moving || dirty) usleep((useconds_t)(fmax(0, tick - now_ms()) * 1000));
                continue;
            }
            char skipped[64];
            if (ready[1].revents) while (read(wake[0], skipped, sizeof skipped) == sizeof skipped) {}
            if (ready[2].revents && !take_orders()) return;
            if (ready[0].revents && !take_keys()) return;
        }
    }
}

static int compare_times(const void *a, const void *b) {
    double x = *(const double *)a, y = *(const double *)b;
    return (x > y) - (x < y);
}

static void bench(FILE *report) {
    enum { COUNT = 600 };
    static double times[COUNT];
    size_t bytes = 0;
    frame(0, title());
    prepare_next(0, true);
    wait_painter();
    send_done(NSUIntegerMax);
    flush_out();
    usleep(1000000);
    double start = now_ms();
    for (int i = 0; i < COUNT; i++) {
        double begin = now_ms();
        @autoreleasepool {
            frame(clamp_scroll(i * 24.0), title());
            prepare_next(clamp_scroll(i * 24.0), false);
            bytes += flush_out();
        }
        times[i] = now_ms() - begin;
        usleep((useconds_t)(fmax(0, start + (i + 1) * 1000.0 / 120 - now_ms()) * 1000));
    }
    double total = now_ms() - start;
    qsort(times, COUNT, sizeof *times, compare_times);
    fprintf(report, "view %dx%d px, page %ld px, layout %.1f ms\n", view.width, view.height, shown.px, shown.ms);
    fprintf(report, "%d frames in %.0f ms (%.0f fps), frame p50 %.2f p95 %.2f max %.2f ms\n", COUNT, total, COUNT * 1000 / total,
            times[COUNT / 2], times[COUNT * 95 / 100], times[COUNT - 1]);
    fprintf(report, "%ld strips, %.1f ms each, %zu bytes to the terminal\n", strips_drawn, strips_ms / MAX(1, strips_drawn), bytes);
}

static bool write_png(NSString *file, int width, int height, long y) {
    view.width = width;
    lay_out_all();
    for (double limit = now_ms() + 20000; downloading() && now_ms() < limit; usleep(20000)) give_arrived(&shown, take_arrived(20));
    give_arrived(&shown, take_arrived(0));
    height = (int)MAX(1, MIN(height, shown.px - y));
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:width pixelsHigh:height
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:width * 4 bitsPerPixel:32];
    double start = now_ms();
    draw_strip(&shown, rep.bitmapData, width, height, y);
    fprintf(stderr, "layout %.1f ms, draw %.1f ms, page %ld px\n", shown.ms, now_ms() - start, shown.px);
    return [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file atomically:YES];
}

static int fail(const char *message) {
    fprintf(stderr, "%s\n", message);
    return 1;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (pipe(wake) != 0) return 1;
        for (int i = 0; i < 2; i++) {
            fcntl(wake[i], F_SETFL, O_NONBLOCK);
            fcntl(wake[i], F_SETFD, FD_CLOEXEC);
        }
        NSString *png = nil, *report = nil;
        int width = 1600, height = 2000;
        long y = 0;
        for (int i = 1; i < argc; i++) {
            bool more = i + 1 < argc;
            if (!strcmp(argv[i], "--rex-plugin")) return run_plugin();
            if (!strcmp(argv[i], "--preview") && more) return run_preview(argc - i - 1, argv + i + 1);
            if (!strcmp(argv[i], "--rex-page") && i + 7 < argc) {
                if (!open_block(argv + i + 1)) return 1;
                path = @(argv[i + 7]);
                break;
            }
            if (!strcmp(argv[i], "--png") && more) png = @(argv[++i]);
            else if (!strcmp(argv[i], "--bench") && more) report = @(argv[++i]);
            else if (!strcmp(argv[i], "--width") && more) width = MAX(64, atoi(argv[++i]));
            else if (!strcmp(argv[i], "--height") && more) height = atoi(argv[++i]);
            else if (!strcmp(argv[i], "--y") && more) y = atol(argv[++i]);
            else if (!strcmp(argv[i], "--zoom") && more) look.zoom = clamp_zoom(atof(argv[++i]));
            else if (!strcmp(argv[i], "--scale") && more) look.scale = fmax(1, fmin(4, atof(argv[++i])));
            else if (!strcmp(argv[i], "--dark")) look.theme.color = (Rgb){0.12, 0.12, 0.12};
            else path = [[NSURL fileURLWithFileSystemRepresentation:argv[i] isDirectory:NO relativeToURL:nil] path];
        }
        settle_theme(&look.theme);
        if (look.scale == 0) look.scale = NSScreen.mainScreen.backingScaleFactor ?: 2;
        worker = dispatch_queue_create("layout", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
        laid = [NSMutableArray array];
        late = [NSMutableArray array];
        history = [NSMutableArray array];
        returns = [NSMutableDictionary dictionary];
        answers = [NSMutableArray array];
        start_strips();
        use_folder(path.stringByDeletingLastPathComponent);
        shown.core = mdcore_create(NULL);
        watch();
        version = changed_at();
        if (!path || !load_text(false)) {
            if (!in_block()) return fail("usage: markdown-rex [--zoom N] [--scale N] file.md");
            show_message(path.length ? "This file cannot be read." : "Open a Markdown file here.");
        }
        if (png) return write_png(png, width, height, y) ? 0 : 1;
        if (!in_block() && !open_tty()) return fail("markdown-rex: needs a terminal");
        if (!measure(&view)) return fail("markdown-rex: this terminal does not report its size in pixels");
        start_screen(&look.theme);
        if (report) {
            FILE *file = fopen(report.fileSystemRepresentation, "w");
            lay_out_all();
            if (file) { bench(file); fclose(file); }
        } else {
            find_saved_place();
            run();
            save_place();
        }
        stop_screen();
    }
    return 0;
}
